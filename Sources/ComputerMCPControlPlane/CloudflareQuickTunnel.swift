import ComputerMCPAuthorization
import ComputerMCPConfiguration
import ComputerMCPCore
import ComputerMCPGateway
import ComputerMCPProcess
import ComputerMCPTunnels
import Foundation

package struct CloudflareQuickConnection: Equatable, Identifiable, Sendable {
  package let id: String
  package let publicURL: URL
  package let profileID: GatewayProfileID
  package let startedAt: Date
  package let oauthClients: [String]
  package var mcpURL: URL { publicURL.appendingPathComponent("mcp") }
}

/// The listener and process can both outlive the caller waiting for startup.
/// Closing this run seals ingress and authorization before any asynchronous cleanup.
struct QuickAdmission: Sendable {
  let endpoint: TemporaryHTTPEndpoint
  let store: EphemeralOAuthStore
  let token: String
  var id: String { endpoint.id }

  init(backing: any OAuthStore) {
    let id = "temporary:" + UUID().uuidString.lowercased()
    token = OAuthSecret.generate()
    endpoint = TemporaryHTTPEndpoint(id: id, accessToken: token)
    store = EphemeralOAuthStore(tunnelID: id, backing: backing)
  }

  func close() {
    endpoint.close()
    store.close()
  }
}

struct CloudflareQuickRuntime: Sendable {
  let connection: CloudflareQuickConnection
  let admission: QuickAdmission
  let server: OAuthAuthorizationServer
  let origin: GatewayHTTPRuntime
  let process: CloudflareQuickProcess
  let directory: URL

  /// Keep the closed endpoint's port bound until cloudflared can no longer forward to it.
  static func releaseResources(
    directory: URL?,
    stopConnector: @Sendable () async -> Void,
    stopOrigin: @Sendable () async -> Void
  ) async {
    await stopConnector()
    await stopOrigin()
    if let directory { try? FileManager.default.removeItem(at: directory) }
  }
}

extension AppControlPlaneService {
  package func cloudflareQuickConnection() -> CloudflareQuickConnection? {
    guard let runtime = quickRuntime, runtime.process.isRunning else { return nil }
    return runtime.connection
  }

  package func cloudflareQuickAccessToken(id: String) throws -> String {
    guard let runtime = quickRuntime, runtime.connection.id == id, runtime.process.isRunning else {
      throw CloudflareTunnelError.staleConfiguration(id)
    }
    return runtime.admission.token
  }

  package func startCloudflareQuickTunnel(
    gatewayService: AppGatewayService, profileID: GatewayProfileID = .cloudflareObserve,
    customPath: String? = nil
  ) async throws -> CloudflareQuickConnection {
    guard quickStart == nil, quickStop == nil, quickRuntime == nil else {
      throw CloudflareTunnelError.alreadyRunning("Quick Tunnel")
    }
    try Task.checkCancellation()
    let admission = QuickAdmission(backing: database)
    let task = Task {
      try await launchQuickTunnel(
        admission: admission, gatewayService: gatewayService, profileID: profileID,
        customPath: customPath)
    }
    quickStart = (admission, task)
    defer {
      if quickStart?.admission.id == admission.id { quickStart = nil }
    }
    return try await withTaskCancellationHandler {
      let connection = try await task.value
      guard cloudflareQuickConnection()?.id == admission.id else { throw CancellationError() }
      return connection
    } onCancel: {
      task.cancel()
    }
  }

  package func stopCloudflareQuickTunnel() async {
    if let quickStop { return await quickStop.value }
    let pending = quickStart
    let runtime = quickRuntime
    guard pending != nil || runtime != nil else { return }
    quickStart = nil
    quickRuntime = nil
    pending?.admission.close()
    pending?.task.cancel()
    runtime?.admission.close()
    let task = Task {
      _ = await pending?.task.result
      if let runtime {
        await CloudflareQuickRuntime.releaseResources(
          directory: runtime.directory,
          stopConnector: { await runtime.process.stop() },
          stopOrigin: { await runtime.origin.stop() })
      }
    }
    quickStop = task
    await task.value
    quickStop = nil
  }

  private func launchQuickTunnel(
    admission: QuickAdmission, gatewayService: AppGatewayService, profileID: GatewayProfileID,
    customPath: String?
  ) async throws -> CloudflareQuickConnection {
    let inputs = try gatewayInputs()
    var configuration = inputs.configuration
    guard profileID != .localAdmin,
      configuration.profileGrant(for: profileID).allowedCallers.contains(.cloudflareTunnel)
    else { throw CloudflareTunnelError.profileCallerMismatch(profileID.rawValue) }
    configuration.server.http = HTTPServerConfig()
    configuration.runtime = RuntimeBindingConfig(caller: .cloudflareTunnel, profileID: profileID)
    try configuration.validate()
    let executable = try await prepareCloudflared(customPath: customPath)
    try Task.checkCancellation()
    try requireCurrentGatewayInputs(inputs)
    let validation = try await prepareGateway(
      inputs: inputs, caller: .cloudflareTunnel, profileID: profileID, trustedPrincipalID: nil,
      terminalSessions: GatewayTerminalSessions(), artifactStorage: nil)
    await validation.runtime.shutdown()
    try Task.checkCancellation()
    try requireCurrentGatewayInputs(inputs)

    let id = admission.id
    let name = "Quick Tunnel"
    let sessions = try await gatewayService.makeHTTPSessions(
      profileID: profileID,
      trace: .init(transport: "cloudflare_tunnel", tunnelInstanceID: id, tunnelProfileID: name),
      allowsPersistentAccess: false)
    let origin = GatewayHTTPRuntime(
      configuration: configuration, source: .managed(sessions), host: "127.0.0.1",
      port: 0, publicBaseURL: nil, temporaryEndpoint: admission.endpoint)
    let directory = directories.runtime.appendingPathComponent(
      "quick-" + UUID().uuidString, isDirectory: true)
    var createdDirectory = false
    var child: CloudflareQuickProcess?
    do {
      try Task.checkCancellation()
      try FileManager.default.createDirectory(
        at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
      createdDirectory = true
      try await origin.startListening()
      guard let port = await origin.boundPort() else {
        throw CloudflareTunnelError.processLaunchFailed("No loopback listener.")
      }
      try requireCurrentGatewayInputs(inputs)
      let process = try await CloudflareQuickProcess.start(
        launcher: platform.launcher, executable: executable, originPort: port, directory: directory
      ) { [weak self] in
        admission.close()
        Task { await self?.quickTunnelExited(id: id) }
      }
      child = process
      try Task.checkCancellation()
      guard let host = process.publicURL.host else { throw OAuthError.invalidRequest }
      let oauthSessions = GatewayOAuthSessions()
      let server = OAuthAuthorizationServer(
        configuration: .init(
          tunnelID: id, tunnelName: name, hostname: host,
          clientAllowlist: OAuthServerConfiguration.guidedClients),
        store: admission.store, identifier: oauthClientIdentifier,
        endSessions: { principal in await oauthSessions.end(principalID: principal) })
      try requireCurrentGatewayInputs(inputs)
      let connection = CloudflareQuickConnection(
        id: id, publicURL: process.publicURL, profileID: profileID, startedAt: Date(),
        oauthClients: server.configuration.clientAllowlist)
      try await origin.activateTemporaryEndpoint(
        GatewayOAuthHTTP(server: server, sessions: oauthSessions))
      try Task.checkCancellation()
      try requireCurrentGatewayInputs(inputs)
      guard quickStart?.admission.id == id, process.isRunning else { throw CancellationError() }
      quickRuntime = CloudflareQuickRuntime(
        connection: connection, admission: admission, server: server, origin: origin,
        process: process, directory: directory)
      return connection
    } catch {
      admission.close()
      await CloudflareQuickRuntime.releaseResources(
        directory: createdDirectory ? directory : nil,
        stopConnector: { [child] in await child?.stop() },
        stopOrigin: { await origin.stop() })
      throw error
    }
  }

  private func quickTunnelExited(id: String) async {
    guard quickRuntime?.connection.id == id else { return }
    await stopCloudflareQuickTunnel()
  }
}

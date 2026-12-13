import ComputerMCPAuthorization
import ComputerMCPConfiguration
import ComputerMCPCore
import ComputerMCPDownstream
import ComputerMCPPersistence
import ComputerMCPPlatform
import ComputerMCPProcess
import ComputerMCPTestSupport
import ComputerMCPTunnels
import Foundation
import Testing

@testable import ComputerMCPControlPlane
@testable import ComputerMCPGateway

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

#if os(macOS)
  import ComputerMCPDarwinTestSupport
#endif
#if canImport(Darwin)
  import Darwin
#elseif canImport(Glibc)
  import Glibc
#elseif canImport(Musl)
  import Musl
#endif

@Suite(.nativeIntegration, .serialized, .timeLimit(.minutes(1)))
struct CloudflareQuickControlPlaneTests {
  #if os(macOS)
    @Test func quickAndNamedServersUseTheSharedMetadataProxyPolicy() async throws {
      let calls = QuickProxyCalls()
      let fixture = try QuickControlFixture(
        networkProxy: NetworkProxyPolicy(
          isEnabled: { true },
          resolve: { _ in
            calls.record()
            throw OAuthError.invalidClient
          }))
      defer { fixture.remove() }
      do {
        _ = try await fixture.service.startCloudflareQuickTunnel(
          gatewayService: fixture.gateway, customPath: fixture.executable.path)
        let quick = try #require(await fixture.service.quickRuntime?.server)
        let profile = CloudflareTunnelConfiguration(
          id: "named", tunnelName: "named", publicHostname: "gateway.example",
          oauthEnabled: true, oauthClientAllowlist: OAuthServerConfiguration.guidedClients,
          tunnelTokenReference: try SecretReference(account: "fixture.named.tunnel"),
          accessTokenReference: try SecretReference(account: "fixture.named.access"))
        let named = await fixture.service.oauthServer(for: profile)
        for server in [quick, named] {
          let configuration = server.configuration
          let fields = [
            "response_type": "code",
            "client_id": "https://antigravity.google/oauth/client-metadata.json",
            "redirect_uri": "https://antigravity.google/oauth-callback", "state": "fixture",
            "code_challenge": String(repeating: "a", count: 43), "code_challenge_method": "S256",
            "resource": configuration.resource,
          ]
          await #expect(throws: (any Error).self) {
            try await server.authorize(fields, address: "fixture")
          }
        }
        #expect(calls.count == 2)
        await fixture.service.stopCloudflareQuickTunnel()
      } catch {
        await fixture.service.stopCloudflareQuickTunnel()
        throw error
      }
    }
  #endif

  @Test func cleanupWaitsForConnectorAndOriginBeforeRemovingDirectory() async throws {
    let directory = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
      .appendingPathComponent(".build/quick-release-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let gate = QuickReleaseGate()
    let task = Task {
      await CloudflareQuickRuntime.releaseResources(
        directory: directory,
        stopConnector: { await gate.arrive("connector") },
        stopOrigin: { await gate.arrive("origin") })
    }
    let first = await gate.next()
    #expect(first == "connector")
    #expect(FileManager.default.fileExists(atPath: directory.path))
    await gate.release(first)
    let second = await gate.next()
    #expect(second == "origin")
    #expect(FileManager.default.fileExists(atPath: directory.path))
    await gate.release(second)
    await task.value
    #expect(!FileManager.default.fileExists(atPath: directory.path))
  }

  @Test func startStopRestartInvalidatesOldAuthorityAndNeverPersistsDesiredState() async throws {
    let fixture = try QuickControlFixture()
    defer { fixture.remove() }
    do {
      let first = try await fixture.service.startCloudflareQuickTunnel(
        gatewayService: fixture.gateway, customPath: fixture.executable.path)
      let firstToken = try await fixture.service.cloudflareQuickAccessToken(id: first.id)
      #expect(!firstToken.isEmpty)
      #expect(first.profileID == .cloudflareObserve)
      #expect(first.publicURL.absoluteString == "https://fixture.trycloudflare.com")
      #expect(first.mcpURL.absoluteString == "https://fixture.trycloudflare.com/mcp")
      #expect(await fixture.service.cloudflareQuickConnection() == first)
      let firstRuntime = try #require(await fixture.service.quickRuntime)
      #expect(
        firstRuntime.server.configuration.clientAllowlist == OAuthServerConfiguration.guidedClients)
      #expect(await firstRuntime.origin.boundPort() != nil)
      #expect(try await fixture.service.cloudflareVerifications()[first.id] == nil)
      let port = try #require(await firstRuntime.origin.boundPort())
      #expect(await fixture.service.cloudflareCredentialRejections().isEmpty)
      #expect(try await fixture.request(port: port, token: nil) == 401)
      #expect(await fixture.service.cloudflareCredentialRejections().isEmpty)
      #expect(try await fixture.request(port: port, token: "invalid-fixture-token") == 401)
      #expect(await fixture.service.cloudflareCredentialRejections() == [first.id: first.startedAt])
      #expect(try await fixture.service.cloudflareVerifications()[first.id] == nil)
      #expect(try await fixture.request(port: port, token: nil) == 401)
      #expect(await fixture.service.cloudflareCredentialRejections() == [first.id: first.startedAt])
      #expect(try await fixture.request(port: port, token: firstToken) == 400)
      #expect(await fixture.service.cloudflareCredentialRejections().isEmpty)
      #expect(try await fixture.service.cloudflareVerifications()[first.id] == nil)
      let principal = try #require(
        AuditEvent.verifiedPrincipalDigest("credential:sha256:" + OAuthSecret.digest(firstToken)))
      try fixture.database.recordAudit(
        AuditEvent(
          occurredAt: first.startedAt.addingTimeInterval(1), requestID: "admission",
          caller: .cloudflareTunnel, principalDigest: principal, tunnelInstanceID: first.id,
          tunnelProfileID: "Quick Tunnel", profileID: first.profileID,
          capabilityID: "system.time", decision: .allowed))
      #expect(try await fixture.service.cloudflareVerifications()[first.id] == nil)
      try fixture.database.recordAudit(
        AuditEvent(
          occurredAt: first.startedAt.addingTimeInterval(2), requestID: "successful-tool",
          caller: .cloudflareTunnel, principalDigest: principal, tunnelInstanceID: first.id,
          tunnelProfileID: "Quick Tunnel", profileID: first.profileID,
          capabilityID: "system.time", decision: .allowed,
          errorDetails: .object(["tool_result": .string("success")])))
      let verification = try #require(try await fixture.service.cloudflareVerifications()[first.id])
      #expect(verification.request.requestID == "successful-tool")
      #expect(verification.request.capability == "system.time")
      #expect(verification.startedAt == first.startedAt)
      #expect(verification.clientHost == nil)
      #expect(try await fixture.service.desiredCloudflareProfileIDs().isEmpty)
      await #expect(throws: (any Error).self) {
        try await fixture.service.startCloudflareQuickTunnel(
          gatewayService: fixture.gateway, customPath: fixture.executable.path)
      }
      await fixture.service.stopCloudflareQuickTunnel()
      #expect(await fixture.service.cloudflareQuickConnection() == nil)
      #expect(await fixture.service.quickRuntime?.origin.boundPort() == nil)
      #expect(await firstRuntime.origin.boundPort() == nil)
      #expect(!firstRuntime.process.isRunning)
      #expect(!FileManager.default.fileExists(atPath: firstRuntime.directory.path))
      #expect(try await fixture.service.cloudflareVerifications()[first.id] == nil)
      await #expect(throws: (any Error).self) {
        try await fixture.service.cloudflareQuickAccessToken(id: first.id)
      }
      #expect(try await fixture.service.desiredCloudflareProfileIDs().isEmpty)
      let second = try await fixture.service.startCloudflareQuickTunnel(
        gatewayService: fixture.gateway, customPath: fixture.executable.path)
      #expect(second.id != first.id)
      #expect(try await fixture.service.cloudflareVerifications()[second.id] == nil)
      #expect(try await fixture.service.cloudflareQuickAccessToken(id: second.id) != firstToken)
      await #expect(throws: (any Error).self) {
        try await fixture.service.cloudflareQuickAccessToken(id: first.id)
      }
      await fixture.service.stopCloudflareQuickTunnel()
      await fixture.service.stopCloudflareQuickTunnel()
      #expect(await fixture.service.cloudflareQuickConnection() == nil)
      #expect(await fixture.service.quickRuntime?.origin.boundPort() == nil)
      #expect(try await fixture.service.desiredCloudflareProfileIDs().isEmpty)
    } catch {
      await fixture.service.stopCloudflareQuickTunnel()
      throw error
    }
  }

  @Test func rejectsLocalAuthorityAndFailedProcessWithoutPublishing() async throws {
    let fixture = try QuickControlFixture()
    defer { fixture.remove() }
    await #expect(throws: (any Error).self) {
      try await fixture.service.startCloudflareQuickTunnel(
        gatewayService: fixture.gateway, profileID: .localAdmin, customPath: fixture.executable.path
      )
    }
    await #expect(throws: (any Error).self) {
      try await fixture.service.startCloudflareQuickTunnel(
        gatewayService: fixture.gateway, profileID: .chatGPTObserve,
        customPath: fixture.executable.path)
    }
    let failed = fixture.root.appendingPathComponent("failed-cloudflared")
    try fixture.writeExecutable(
      "if [ \"$1\" = version ]; then echo 'cloudflared version 2026.12.0'; exit 0; fi\nexit 9",
      at: failed)
    await #expect(throws: (any Error).self) {
      try await fixture.service.startCloudflareQuickTunnel(
        gatewayService: fixture.gateway, customPath: failed.path)
    }
    #expect(await fixture.service.cloudflareQuickConnection() == nil)
    #expect(await fixture.service.quickRuntime?.origin.boundPort() == nil)
    #expect(try await fixture.service.desiredCloudflareProfileIDs().isEmpty)
    await fixture.service.stopCloudflareQuickTunnel()
  }
}

private final class QuickControlFixture {
  let root: URL
  let executable: URL
  let database: GatewayDatabase
  let service: AppControlPlaneService
  let gateway: AppGatewayService

  init(networkProxy: NetworkProxyPolicy? = nil) throws {
    root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
      .appendingPathComponent(".build/q-" + String(UUID().uuidString.prefix(8)))
    executable = root.appendingPathComponent("cloudflared")
    let directories = AppControlPlaneServiceDirectories(
      applicationSupport: root.appendingPathComponent("support"),
      logs: root.appendingPathComponent("logs"))
    try directories.prepare()
    try Self.writeExecutable(
      """
      if [ "$1" = version ]; then echo 'cloudflared version 2026.12.0'; exit 0; fi
      echo '| https://fixture.trycloudflare.com |'
      echo 'INF Registered tunnel connection connIndex=0'
      trap 'exit 0' TERM INT
      while :; do sleep 1; done
      """, at: executable)
    let database = try GatewayDatabase(path: directories.database.path)
    self.database = database
    _ = database.permissionStore(counter: TestAuthorizationEpochCounter())
    let manifest = GatewayConfiguration()
    try Data(manifest.exportedTOML().utf8).write(to: directories.manifest)
    let platform = PlatformServices(
      launcher: testExecutionLauncher(), projectGrants: QuickUnusedPlatform(),
      pluginDirectories: QuickUnusedPlatform(), applications: TestApplicationBundleLocator(),
      toolProviders: QuickUnusedPlatform(), managementToolNames: [],
      executableSearchDirectories: [],
      gitExecutable: "git", fileChanges: { _ in QuickMonitor() },
      permissionPolicyReader: TestManagedPolicyReader())
    try database.bootstrapPermissionProfiles(
      GatewayProfileID.builtIns.map { manifest.profileGrant(for: $0) },
      declarations: manifest.profiles.map(\.grant))
    let runtime = try database.permissionRuntime(platform: platform)
    let owner = try GatewayPermissionOwner(
      context: .init(
        caller: .localApp, profileID: .localAdmin, trustedPrincipalID: "fixture-owner"),
      validate: {})
    let permissions = PermissionControlService(service: runtime.service, owner: { owner })
    let loader = GatewayManifestConfigurationLoader(
      database: database, applications: TestApplicationBundleLocator())
    let store = try AtomicManifestStore(
      manifestURL: directories.manifest, database: database, loader: loader)
    let secrets = QuickSecrets()
    service = AppControlPlaneService(
      directories: directories, database: database, permissionControl: permissions,
      manifestStore: store, defaultManifest: try manifest.exportedTOML(), secretStore: secrets,
      openAITunnelSupervisor: OpenAITunnelSupervisor(
        launcher: testExecutionLauncher(), secretStore: secrets, executableSearchDirectories: [],
        proxyResolver: FixedOpenAITunnelHTTPProxyResolver()),
      launchAtLoginController: QuickUnusedPlatform(),
      computerUsePermissionReader: FixedComputerUsePermissionReader(), platform: platform,
      networkProxy: networkProxy)
    gateway = AppGatewayService(
      controlPlane: service,
      socketConfiguration: .init(socketURL: root.appendingPathComponent("g.sock")))
  }

  func request(port: Int, token: String?) async throws -> Int {
    var request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/mcp")!)
    request.httpMethod = "POST"
    request.setValue("fixture.trycloudflare.com", forHTTPHeaderField: "Host")
    if let token { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
    request.httpBody = Data("{}".utf8)
    let session = URLSession(configuration: .ephemeral)
    defer { session.invalidateAndCancel() }
    let (_, response) = try await session.data(for: request)
    return try #require(response as? HTTPURLResponse).statusCode
  }

  static func writeExecutable(_ script: String, at url: URL) throws {
    try Data("#!/bin/sh\n\(script)\n".utf8).write(to: url)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
  }
  func writeExecutable(_ script: String, at url: URL) throws {
    try Self.writeExecutable(script, at: url)
  }
  func remove() { try? FileManager.default.removeItem(at: root) }
}

private actor QuickReleaseGate {
  private var events: [String] = []
  private var eventWaiter: CheckedContinuation<String, Never>?
  private var blocked: [String: CheckedContinuation<Void, Never>] = [:]

  func arrive(_ name: String) async {
    await withCheckedContinuation { continuation in
      blocked[name] = continuation
      if let waiter = eventWaiter {
        eventWaiter = nil
        waiter.resume(returning: name)
      } else {
        events.append(name)
      }
    }
  }

  func next() async -> String {
    if !events.isEmpty { return events.removeFirst() }
    return await withCheckedContinuation { eventWaiter = $0 }
  }

  func release(_ name: String) { blocked.removeValue(forKey: name)?.resume() }
}

private enum QuickFixtureFailure: Error { case unused }
private actor QuickSecrets: SecretStore {
  private var values: [String: String] = [:]
  func setAsynchronously(_ secret: String, for reference: SecretReference) {
    values[reference.account] = secret
  }
  func valueAsynchronously(
    for reference: SecretReference, authenticationUI: KeychainAuthenticationUI
  ) -> String? { values[reference.account] }
  func containsAsynchronously(
    _ reference: SecretReference, authenticationUI: KeychainAuthenticationUI
  ) -> Bool { values[reference.account] != nil }
  func deleteAsynchronously(_ reference: SecretReference) {
    values.removeValue(forKey: reference.account)
  }
}
private final class QuickMonitor: FileChangeMonitor, Sendable {
  let changes: AsyncStream<Void>
  private let continuation: AsyncStream<Void>.Continuation
  init() { (changes, continuation) = AsyncStream.makeStream() }
  func close() async { continuation.finish() }
}

private struct QuickUnusedPlatform: ProjectBookmarkServicing, PluginArchiveDirectoryFactory,
  GatewayToolProviderFactory, LaunchAtLoginControlling
{
  func registerFolder(at url: URL, displayName: String?) throws -> ComputerMCPCore.RegisteredProject
  {
    throw QuickFixtureFailure.unused
  }
  func resolve(_ project: ComputerMCPCore.RegisteredProject) throws -> ResolvedProjectAccess {
    throw ProjectBookmarkError.bookmarkResolutionFailed(projectID: project.id)
  }
  func create(at url: URL) throws -> any PluginArchiveStagingDirectory {
    throw QuickFixtureFailure.unused
  }
  func recover(_ identity: PluginDirectoryIdentity) throws -> any PluginArchiveStagingDirectory {
    throw QuickFixtureFailure.unused
  }
  func identity(url: URL, status: stat, descriptor: Int32) throws -> PluginDirectoryIdentity {
    throw QuickFixtureFailure.unused
  }
  func matches(_ identity: PluginDirectoryIdentity, status: stat, descriptor: Int32) throws -> Bool
  { throw QuickFixtureFailure.unused }
  func renameExclusively(
    from source: String, in sourceDirectory: Int32, to destination: String,
    in destinationDirectory: Int32
  ) throws { throw QuickFixtureFailure.unused }
  func makeProviders(
    configuration: GatewayConfiguration, commandRunner: any CommandRunning,
    processManager: any ProcessManaging, shellManager: any ShellManaging,
    mcpClient: any DownstreamMCPClient, hostContext: MCPHostContext
  ) -> GatewayToolRegistry {
    .init(providers: { [] }, downstreamPolicy: { _, _ in throw QuickFixtureFailure.unused })
  }
  func state() -> LaunchAtLoginState { .unavailable }
  func setEnabled(_ enabled: Bool) throws { throw QuickFixtureFailure.unused }
}

#if os(macOS)
  private final class QuickProxyCalls: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    var count: Int { lock.withLock { value } }
    func record() { lock.withLock { value += 1 } }
  }
#endif

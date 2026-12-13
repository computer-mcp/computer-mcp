import ComputerMCPAuthorization
import ComputerMCPConfiguration
import ComputerMCPCore
import ComputerMCPPermissions
import ComputerMCPTransport
import ComputerMCPTunnels
import Foundation
import Logging
import MCP
@preconcurrency import NIOCore
@preconcurrency import NIOHTTP1
@preconcurrency import NIOPosix
import Synchronization

package struct GatewayHTTPLimits: Sendable {
  package static let v1 = GatewayHTTPLimits(
    maxHeaderBytes: 16 * 1_024,
    maxBodyBytes: 8 * 1_024 * 1_024,
    maxOAuthBodyBytes: 16 * 1_024,
    requestBodyTimeout: 15,
    maxUnauthenticatedConnections: 32,
    maxSessions: 128,
    sessionIdleTimeout: 15 * 60,
    cleanupInterval: 60
  )

  let maxHeaderBytes: Int
  let maxBodyBytes: Int
  let maxOAuthBodyBytes: Int
  let requestBodyTimeout: TimeInterval
  let maxUnauthenticatedConnections: Int
  let maxSessions: Int
  let sessionIdleTimeout: TimeInterval
  let cleanupInterval: TimeInterval

  init(
    maxHeaderBytes: Int = GatewayHTTPLimits.v1.maxHeaderBytes,
    maxBodyBytes: Int = GatewayHTTPLimits.v1.maxBodyBytes,
    maxOAuthBodyBytes: Int = GatewayHTTPLimits.v1.maxOAuthBodyBytes,
    requestBodyTimeout: TimeInterval = GatewayHTTPLimits.v1.requestBodyTimeout,
    maxUnauthenticatedConnections: Int = GatewayHTTPLimits.v1.maxUnauthenticatedConnections,
    maxSessions: Int = GatewayHTTPLimits.v1.maxSessions,
    sessionIdleTimeout: TimeInterval = GatewayHTTPLimits.v1.sessionIdleTimeout,
    cleanupInterval: TimeInterval = GatewayHTTPLimits.v1.cleanupInterval
  ) {
    precondition(maxHeaderBytes > 0)
    precondition(maxBodyBytes > 0)
    precondition(maxOAuthBodyBytes > 0)
    precondition(requestBodyTimeout > 0)
    precondition(maxUnauthenticatedConnections > 0)
    precondition(maxSessions > 0)
    precondition(sessionIdleTimeout > 0)
    precondition(cleanupInterval > 0)
    self.maxHeaderBytes = maxHeaderBytes
    self.maxBodyBytes = maxBodyBytes
    self.maxOAuthBodyBytes = maxOAuthBodyBytes
    self.requestBodyTimeout = requestBodyTimeout
    self.maxUnauthenticatedConnections = maxUnauthenticatedConnections
    self.maxSessions = maxSessions
    self.sessionIdleTimeout = sessionIdleTimeout
    self.cleanupInterval = cleanupInterval
  }
}

/// An App listener borrows host generations while retaining its own session lifecycle.
package struct GatewayHTTPManagedSessions: Sendable {
  package let makeSession: @Sendable (String) async throws -> GatewayControlSessionServing
  package let makeOAuthSession:
    (@Sendable (String, GatewayProfileID) async throws -> GatewayControlSessionServing)?
  let closeSession: @Sendable (String) async -> Void
  package let shutdown: @Sendable () async -> Void

  package init(
    makeSession: @escaping @Sendable (String) async throws -> GatewayControlSessionServing,
    closeSession: @escaping @Sendable (String) async -> Void,
    shutdown: @escaping @Sendable () async -> Void,
    makeOAuthSession: (
      @Sendable (String, GatewayProfileID) async throws -> GatewayControlSessionServing
    )? = nil
  ) {
    self.makeSession = makeSession
    self.closeSession = closeSession
    self.shutdown = shutdown
    self.makeOAuthSession = makeOAuthSession
  }
}

package enum GatewayHTTPSessionSource: Sendable {
  case registry(any GatewayAsyncToolServing)
  case managed(GatewayHTTPManagedSessions)
}

package struct GatewayHTTPControlConfiguration: Sendable {
  package let socketURL: URL
  package let database: GatewayDatabase
  let clientControl: any GatewayClientControlProvider

  package init(
    socketURL: URL, database: GatewayDatabase, clientControl: any GatewayClientControlProvider
  ) {
    self.socketURL = socketURL
    self.database = database
    self.clientControl = clientControl
  }
}

package final class GatewayHTTPRuntime: HTTPOriginLifecycle, @unchecked Sendable {
  private let configuration: GatewayConfiguration
  private let host: String
  private let port: Int
  private let publicBaseURL: String?
  private let logger: Logger
  private let app: GatewayHTTPApp

  package convenience init(
    configuration: GatewayConfiguration,
    registry: any GatewayAsyncToolServing,
    host: String,
    port: Int,
    publicBaseURL: String?,
    accessToken: String? = nil,
    accessCredential: HTTPAccessTokenCredential? = nil,
    logger: Logger? = nil,
    limits: GatewayHTTPLimits = .v1,
    control: GatewayHTTPControlConfiguration? = nil,
    oauth: GatewayOAuthHTTP? = nil,
    temporaryEndpoint: TemporaryHTTPEndpoint? = nil
  ) {
    self.init(
      configuration: configuration, source: .registry(registry), host: host, port: port,
      publicBaseURL: publicBaseURL, accessToken: accessToken, accessCredential: accessCredential,
      logger: logger, limits: limits,
      control: control, oauth: oauth, temporaryEndpoint: temporaryEndpoint)
  }

  package init(
    configuration: GatewayConfiguration, source: GatewayHTTPSessionSource,
    host: String, port: Int, publicBaseURL: String?, accessToken: String? = nil,
    accessCredential: HTTPAccessTokenCredential? = nil,
    logger: Logger? = nil, limits: GatewayHTTPLimits = .v1,
    control: GatewayHTTPControlConfiguration? = nil,
    oauth: GatewayOAuthHTTP? = nil,
    temporaryEndpoint: TemporaryHTTPEndpoint? = nil
  ) {
    self.configuration = configuration
    self.host = host
    self.port = port
    self.publicBaseURL = publicBaseURL
    let resolvedLogger = logger ?? Logger(label: "computer-mcp.http")
    self.logger = resolvedLogger
    self.app = GatewayHTTPApp(
      configuration: configuration,
      source: source,
      listeningPort: port,
      publicBaseURL: publicBaseURL,
      accessToken: accessToken,
      logger: resolvedLogger,
      limits: limits,
      control: control,
      oauth: oauth,
      accessCredential: accessCredential, temporaryEndpoint: temporaryEndpoint
    )
  }

  package func hasRejectedCredential() async -> Bool {
    await app.credentialRejected
  }

  package func activateTemporaryEndpoint(_ oauth: GatewayOAuthHTTP) async throws {
    try await app.activateTemporaryEndpoint(oauth)
  }

  package func start() async throws {
    try await startListening()
    await waitUntilClosed()
  }

  package func startListening() async throws {
    try await app.startListening(host: host, port: port)
  }

  internal func waitUntilClosed() async {
    await app.waitUntilClosed()
  }

  package func stop() async {
    await app.stop()
  }

  internal func activeSessionCount() async -> Int {
    await app.activeSessionCount()
  }

  internal func activeOAuthRequestCount() async -> Int { await app.activeOAuthRequestCount() }

  package func boundPort() async -> Int? {
    await app.boundPort()
  }

  package func controlSessions() async -> [GatewayControlSessionSnapshot] {
    await app.controlSessions()
  }

  package func approveControlSession(
    id: String, lifetime: GatewayFullAccessLifetime = .thisSession,
    expectedRevision: Int64, expectedTrustRevision: Int64 = 0
  ) async throws -> GatewayControlSessionSnapshot {
    try await app.approveControlSession(
      id: id, lifetime: lifetime, expectedRevision: expectedRevision,
      expectedTrustRevision: expectedTrustRevision)
  }

  package func limitControlSession(
    id: String, to limits: ManagedPolicy, expectedRevision: Int64
  ) async throws -> GatewayControlSessionSnapshot {
    try await app.limitControlSession(id: id, to: limits, expectedRevision: expectedRevision)
  }

  package func endControlSession(id: String, expectedRevision: Int64) async throws {
    try await app.endControlSession(id: id, expectedRevision: expectedRevision)
  }
}

package actor GatewayHTTPApp {
  func activeOAuthRequestCount() -> Int { oauthRequestTasks.count }
  private struct SessionContext {
    let principalID: String
    let controlSession: GatewayControlSession?
    let server: MCP.Server
    let transport: StatefulHTTPServerTransport
    let eventTransport: MCPHTTPEventSubscriptionTransport
    var lastAccessedAt: Date
  }

  private struct FixedSessionIDGenerator: SessionIDGenerator {
    let sessionID: String
    func makeSessionID() -> String { sessionID }
  }

  private let configuration: GatewayConfiguration
  private let source: GatewayHTTPSessionSource
  private let authenticator: HTTPBearerAuthenticator
  private let configuredOAuth: GatewayOAuthHTTP?
  private let temporaryEndpoint: TemporaryHTTPEndpoint?
  private var oauth: GatewayOAuthHTTP? { temporaryEndpoint?.oauth ?? configuredOAuth }
  private var listeningPort: Int
  private let effectivePublicBaseURL: String?
  private let logger: Logger
  private let limits: GatewayHTTPLimits
  private var channel: Channel?
  private var eventLoopGroup: MultiThreadedEventLoopGroup?
  private var connections: GatewayHTTPConnections?
  private var sessions: [String: SessionContext] = [:]
  private var principalRegistries: [String: any GatewayAsyncToolServing] = [:]
  private var pendingSessions:
    [String: (principalID: String, transport: StatefulHTTPServerTransport)] = [:]
  private var oauthRequestTasks: [UUID: Task<HTTPResponse, Never>] = [:]
  /// Revocation tombstones remain until every admission for that principal returns.
  private var inFlightOAuthAdmissions: [String: Int] = [:]
  private var revokedPrincipals = Set<String>()
  private var pendingSessionWaiters: [CheckedContinuation<Void, Never>] = []
  private var retiringSessions: [String: Task<Void, Never>] = [:]
  private var cleanupTask: Task<Void, Never>?
  var credentialRejected: Bool { authenticator.credentialRejected }
  private var isStarting = false
  private var startupWaiters: [CheckedContinuation<Void, Never>] = []
  private var isStopping = false
  private var stopTask: Task<Void, Never>?
  private var stopCompleted = false
  private var generation = UUID()
  private let control: GatewayHTTPControlConfiguration?
  private var controlServer: GatewaySocketServer?

  package init(
    configuration: GatewayConfiguration,
    source: GatewayHTTPSessionSource,
    listeningPort: Int,
    publicBaseURL: String?,
    accessToken: String?,
    logger: Logger,
    limits: GatewayHTTPLimits,
    control: GatewayHTTPControlConfiguration?,
    oauth: GatewayOAuthHTTP? = nil,
    accessCredential: HTTPAccessTokenCredential? = nil,
    temporaryEndpoint: TemporaryHTTPEndpoint? = nil
  ) {
    self.configuration = configuration
    self.source = source
    self.listeningPort = listeningPort
    self.effectivePublicBaseURL = publicBaseURL ?? configuration.server.http.publicBaseURL
    self.authenticator = HTTPBearerAuthenticator(
      configuration: configuration.server.http,
      accessToken: accessToken,
      accessCredential: temporaryEndpoint?.credential ?? accessCredential
    )
    self.logger = logger
    self.limits = limits
    self.control = control
    self.configuredOAuth = temporaryEndpoint == nil ? oauth : nil
    self.temporaryEndpoint = temporaryEndpoint
  }

  private func attachRevocation(to oauth: GatewayOAuthHTTP) async {
    await oauth.sessions.attach { [weak self] principal in
      await self?.endOAuthSessions(principalID: principal)
    }
    await oauth.server.setSessionRevoker { [sessions = oauth.sessions] principal in
      await sessions.end(principalID: principal)
    }
  }

  func activateTemporaryEndpoint(_ oauth: GatewayOAuthHTTP) async throws {
    guard let temporaryEndpoint else { throw OAuthError.invalidRequest }
    await attachRevocation(to: oauth)
    try Task.checkCancellation()
    guard !isStopping, channel != nil else { throw OAuthError.accessDenied }
    try temporaryEndpoint.activate(oauth)
  }

  package func startListening(host: String, port: Int) async throws {
    if temporaryEndpoint != nil, host != "127.0.0.1" {
      throw ConfigurationError.invalid("Temporary HTTP endpoints require IPv4 loopback.")
    }
    guard channel == nil, !isStarting, !isStopping || stopCompleted else {
      throw ConfigurationError.invalid(
        "The HTTP gateway is already starting, listening, or stopping.")
    }
    isStarting = true
    isStopping = false
    stopCompleted = false
    stopTask = nil
    generation = UUID()
    if let oauth { await attachRevocation(to: oauth) }
    defer {
      isStarting = false
      let waiters = startupWaiters
      startupWaiters.removeAll()
      for waiter in waiters { waiter.resume() }
    }
    let group = MultiThreadedEventLoopGroup(numberOfThreads: System.coreCount)
    eventLoopGroup = group
    let decoderLimits: NIOHTTPDecoderLimitConfiguration = {
      var configuration = NIOHTTPDecoderLimitConfiguration()
      configuration.maxHeaderFieldSize = limits.maxHeaderBytes
      configuration.maxHeaderListSize = limits.maxHeaderBytes
      configuration.maxHeaderFieldCount = 128
      return configuration
    }()
    let ingressPolicy = GatewayHTTPIngressPolicy(
      mcpPath: configuration.server.http.path,
      healthPath: configuration.server.http.healthPath,
      authenticator: authenticator,
      oauth: configuredOAuth,
      limits: limits,
      temporaryEndpoint: temporaryEndpoint
    )
    let connections = GatewayHTTPConnections(limit: limits.maxUnauthenticatedConnections)
    self.connections = connections
    let bootstrap = ServerBootstrap(group: group)
      .serverChannelOption(ChannelOptions.backlog, value: 256)
      .serverChannelOption(ChannelOptions.socketOption(.so_reuseaddr), value: 1)
      .childChannelInitializer { channel in
        guard connections.insert(channel) else { return channel.close() }
        let readBoundary = ingressPolicy.usesOAuthBoundary ? GatewayHTTPReadBoundary() : nil
        let boundaryAdded =
          readBoundary.map { channel.pipeline.addHandler($0) }
          ?? channel.eventLoop.makeSucceededVoidFuture()
        return boundaryAdded.flatMap {
          channel.pipeline.configureHTTPServerPipeline(
            withDecoderLimitConfiguration: decoderLimits
          )
        }.flatMap {
          channel.pipeline.addHandler(
            GatewayHTTPHandler(
              app: self, ingressPolicy: ingressPolicy, connections: connections,
              readBoundary: readBoundary)
          )
        }
      }
      .childChannelOption(ChannelOptions.socketOption(.so_reuseaddr), value: 1)
      .childChannelOption(ChannelOptions.maxMessagesPerRead, value: 1)
      .childChannelOption(ChannelOptions.autoRead, value: false)
      .childChannelOption(
        ChannelOptions.recvAllocator,
        value: GatewayHTTPReadAllocator(capacity: ingressPolicy.usesOAuthBoundary ? 1 : 16 * 1_024))

    logger.info(
      "Starting computer-mcp HTTP gateway",
      metadata: ["host": "\(host)", "port": "\(port)", "path": "\(configuration.server.http.path)"]
    )
    do {
      if let control {
        let generation = generation
        let server = GatewaySocketServer(
          configuration: .init(socketURL: control.socketURL, clientIdentity: .localCLI),
          serverFactory: { identity in
            guard identity.origin == .localCLI else {
              throw GatewaySocketError.authenticationFailed(
                "the control socket requires local CLI identity")
            }
            return await MCPRuntimeAdapter.makeGatewayServer(
              configuration: GatewayConfiguration(
                server: ServerConfig(name: "computer-mcp-control")),
              registry: HTTPClientControlRegistry(
                clientControl: control.clientControl, owner: self, generation: generation,
                database: control.database, identity: identity)
            )
          })
        controlServer = server
        try await server.start()
        guard !isStopping else {
          throw ConfigurationError.invalid("The HTTP gateway stopped during startup.")
        }
      }
      let bound = try await bootstrap.bind(host: host, port: port).get()
      guard !isStopping else {
        try? await bound.close()
        throw ConfigurationError.invalid("The HTTP gateway stopped during startup.")
      }
      channel = bound
      listeningPort = channel?.localAddress?.port ?? port
      startCleanupTask()
    } catch {
      let ownerServer = controlServer
      controlServer = nil
      await ownerServer?.stop()
      await connections.beginShutdown().value
      self.connections = nil
      eventLoopGroup = nil
      try? await group.shutdownGracefully()
      throw error
    }
  }

  func boundPort() -> Int? { channel?.localAddress?.port }

  internal func waitUntilClosed() async {
    guard let bound = channel else { return }
    let observedGeneration = generation
    try? await bound.closeFuture.get()
    guard generation == observedGeneration else { return }
    await stop()
  }

  package func stop() async {
    if let stopTask {
      await stopTask.value
      return
    }
    isStopping = true
    temporaryEndpoint?.close()
    let stopping = Task { await self.finishStop() }
    stopTask = stopping
    await stopping.value
  }

  private func finishStop() async {
    if isStarting {
      await withCheckedContinuation { startupWaiters.append($0) }
    }
    cleanupTask?.cancel()
    cleanupTask = nil
    let ownerServer = controlServer
    controlServer = nil
    async let ownerStopped: Void? = ownerServer?.stop()
    let activeChannel = channel
    channel = nil
    if activeChannel?.isActive == true {
      try? await activeChannel?.close()
    }
    let connectionsStopped = connections?.beginShutdown()
    connections = nil
    // A disconnected channel can cancel its handler while OAuth still owns store work.
    // Admission is closed before this snapshot, and every admitted task is joined.
    let oauthTasks = Array(oauthRequestTasks.values)
    for task in oauthTasks { task.cancel() }
    for task in oauthTasks { _ = await task.value }
    oauthRequestTasks.removeAll()
    // Stop managed admission before joining in-progress MCP initialization.
    if case .managed(let owner) = source { await owner.shutdown() }
    for pending in pendingSessions.values { await pending.transport.disconnect() }
    await stopAllSessions()
    _ = await ownerStopped
    // A session being constructed still owns discovery work in the shared registry.
    if !pendingSessions.isEmpty {
      await withCheckedContinuation { pendingSessionWaiters.append($0) }
    }
    await connectionsStopped?.value
    if let group = eventLoopGroup {
      eventLoopGroup = nil
      try? await group.shutdownGracefully()
    }
    let admittedRegistries = principalRegistries.values
    principalRegistries.removeAll()
    for admitted in admittedRegistries { await admitted.shutdown() }
    if case .registry(let registry) = source { await registry.shutdown() }
    stopCompleted = true
  }

  func admit(_ request: HTTPRequest) async -> GatewayHTTPAdmissionResult {
    guard !isStopping else {
      return .rejected(gatewayHTTPError(statusCode: 503, code: "server_stopping"))
    }
    if let temporaryEndpoint,
      !temporaryEndpoint.accepts(host: request.value(forHeader: HTTPHeaderName.host))
    {
      return .rejected(gatewayHTTPError(statusCode: 404, code: "not_found"))
    }
    let path = normalizedHTTPPath(request.path ?? "/")
    let address = Self.clientAddress(request)
    if GatewayOAuthHTTP.paths.contains(path) {
      do {
        guard let oauth, try oauth.configuration(for: request) != nil else {
          return .rejected(gatewayHTTPError(statusCode: 404, code: "not_found"))
        }
        try await oauth.server.checkRate(address: address)
        return .accepted(.init(oauthRateChecked: true))
      } catch let error as OAuthError { return .rejected(GatewayOAuthHTTP.failure(error)) } catch {
        return .rejected(gatewayHTTPError(statusCode: 503, code: "admission_unavailable"))
      }
    }
    guard path == normalizedHTTPPath(configuration.server.http.path),
      request.method.uppercased() != "OPTIONS"
    else { return .accepted(.init()) }
    if let principal = authenticator.authenticatedPrincipalID(for: request) {
      authenticator.credentialRejected = false
      return .accepted(.init(principalID: principal))
    }
    let token = HTTPBearerAuthenticator.accessToken(from: request) ?? ""
    do {
      if let oauth, try oauth.enabledConfiguration() != nil {
        let active = try oauth.configuration(for: request)
        if active != nil,
          let grant = try await oauth.server.authenticate(
            accessToken: token, address: address)
        {
          authenticator.credentialRejected = false
          return .accepted(.init(principalID: grant.principalID, oauthProfileID: grant.profileID))
        }
        if active == nil { try await oauth.server.checkRate(address: address) }
        if active != nil && !token.isEmpty { authenticator.credentialRejected = true }
        try await oauth.server.authenticationFailed()
        return .rejected(cors(GatewayOAuthHTTP.unauthorized(active), request: request))
      }
    } catch let error as OAuthError {
      return .rejected(cors(GatewayOAuthHTTP.failure(error), request: request))
    } catch {
      return .rejected(gatewayHTTPError(statusCode: 503, code: "authentication_unavailable"))
    }
    if let error = authenticator.authorizationError(for: request) {
      return .rejected(cors(error, request: request))
    }
    return .accepted(.init(principalID: "http-anonymous:\(generation.uuidString)"))
  }

  package func handle(_ request: HTTPRequest, admission: GatewayHTTPRequestAdmission? = nil) async
    -> HTTPResponse
  {
    let admitted: GatewayHTTPRequestAdmission
    if let admission {
      admitted = admission
    } else {
      switch await admit(request) {
      case .accepted(let value): admitted = value
      case .rejected(let response): return response
      }
    }
    if let temporaryEndpoint,
      !temporaryEndpoint.accepts(host: request.value(forHeader: HTTPHeaderName.host))
    {
      return gatewayHTTPError(statusCode: 404, code: "not_found")
    }
    let path = normalizedHTTPPath(request.path ?? "/")
    if GatewayOAuthHTTP.paths.contains(path) {
      guard let oauth else { return gatewayHTTPError(statusCode: 404, code: "not_found") }
      guard !isStopping else { return gatewayHTTPError(statusCode: 503, code: "server_stopping") }
      let id = UUID()
      let task = Task {
        await oauth.handle(
          request, address: Self.clientAddress(request), rateChecked: admitted.oauthRateChecked)
      }
      oauthRequestTasks[id] = task
      defer { oauthRequestTasks.removeValue(forKey: id) }
      return await withTaskCancellationHandler {
        await task.value
      } onCancel: {
        task.cancel()
      }
    }
    if request.method.uppercased() == "OPTIONS" { return cors(.ok(headers: [:]), request: request) }
    if path == configuration.server.http.healthPath {
      return cors(json(["ok": true, "name": configuration.server.name]), request: request)
    }
    guard path == normalizedHTTPPath(configuration.server.http.path),
      let principalID = admitted.principalID
    else {
      return cors(.error(statusCode: 404, .invalidRequest("Not Found")), request: request)
    }
    // A request admitted before rotation must not use the retired static credential.
    if principalID.hasPrefix("credential:"),
      authenticator.authenticatedPrincipalID(for: request) != principalID
    {
      return cors(
        GatewayOAuthHTTP.unauthorized(try? oauth?.configuration(for: request)), request: request)
    }
    let isOAuthPrincipal = principalID.hasPrefix("oauth:")
    if isOAuthPrincipal { inFlightOAuthAdmissions[principalID, default: 0] += 1 }
    defer {
      if isOAuthPrincipal {
        let remaining = (inFlightOAuthAdmissions[principalID] ?? 1) - 1
        if remaining == 0 {
          inFlightOAuthAdmissions.removeValue(forKey: principalID)
          revokedPrincipals.remove(principalID)
        } else {
          inFlightOAuthAdmissions[principalID] = remaining
        }
      }
    }
    if isOAuthPrincipal {
      guard let oauth,
        (try? await oauth.server.grantIsLive(id: String(principalID.dropFirst("oauth:".count))))
          == true
      else {
        return cors(
          GatewayOAuthHTTP.unauthorized(try? oauth?.configuration(for: request)), request: request)
      }
    }
    return cors(
      await handleMCP(request, principalID: principalID, oauthProfileID: admitted.oauthProfileID),
      request: request)
  }

  private static func clientAddress(_ request: HTTPRequest) -> String {
    request.value(forHeader: "CF-Connecting-IP") ?? request.value(
      forHeader: "X-Computer-MCP-Peer-Address") ?? "unknown"
  }

  private func handleMCP(
    _ request: HTTPRequest, principalID: String, oauthProfileID: GatewayProfileID?
  ) async -> HTTPResponse {
    guard !revokedPrincipals.contains(principalID) else {
      return GatewayOAuthHTTP.unauthorized(nil)
    }
    guard !isStopping, channel != nil else {
      return gatewayHTTPError(statusCode: 503, code: "server_stopping")
    }
    await reapIdleSessions(at: Date())
    guard !revokedPrincipals.contains(principalID) else {
      return GatewayOAuthHTTP.unauthorized(nil)
    }
    guard !isStopping, channel != nil else {
      return gatewayHTTPError(statusCode: 503, code: "server_stopping")
    }
    if let temporaryEndpoint,
      !temporaryEndpoint.accepts(host: request.value(forHeader: HTTPHeaderName.host))
    {
      return gatewayHTTPError(statusCode: 404, code: "not_found")
    }
    let sessionID = request.value(forHeader: HTTPHeaderName.sessionID)

    if let sessionID, var session = sessions[sessionID] {
      guard session.principalID == principalID else {
        return gatewayHTTPError(statusCode: 403, code: "session_principal_mismatch")
      }
      session.lastAccessedAt = Date()
      sessions[sessionID] = session
      let response = await respond(to: request, via: session.transport)
      // A GET with a replay cursor may resume a POST response rather than subscribe to events.
      if request.method.uppercased() == "GET",
        request.value(forHeader: HTTPHeaderName.lastEventID) == nil,
        case .stream = response.body
      {
        do {
          try await session.eventTransport.eventStreamOpened()
        } catch {
          await removeSession(sessionID)
          return .error(statusCode: 503, .connectionClosed)
        }
      }
      if request.method.uppercased() == "DELETE" && response.statusCode == 200 {
        await removeSession(sessionID)
      }
      return response
    }

    if request.method.uppercased() == "POST", isInitializeRequest(request.body) {
      return await createSessionAndHandle(
        request, principalID: principalID, oauthProfileID: oauthProfileID)
    }

    if sessionID != nil {
      return .error(statusCode: 404, .invalidRequest("Not Found: Session not found or expired"))
    }
    return .error(
      statusCode: 400,
      .invalidRequest("Bad Request: Missing \(HTTPHeaderName.sessionID) header")
    )
  }

  private func respond(to request: HTTPRequest, via transport: StatefulHTTPServerTransport) async
    -> HTTPResponse
  {
    guard temporaryEndpoint != nil, request.method.uppercased() == "POST" else {
      return await transport.handleRequest(request)
    }
    // Activity on a second connection must not extend an outstanding JSON request.
    let timeout = limits.sessionIdleTimeout
    return await withTaskGroup(of: HTTPResponse.self) { group in
      group.addTask { await transport.handleRequest(request) }
      group.addTask {
        try? await Task.sleep(for: .seconds(timeout))
        return gatewayHTTPError(statusCode: 504, code: "response_timeout")
      }
      defer { group.cancelAll() }
      return await group.next() ?? .error(statusCode: 503, .connectionClosed)
    }
  }

  private func createSessionAndHandle(
    _ request: HTTPRequest, principalID: String, oauthProfileID: GatewayProfileID?
  ) async
    -> HTTPResponse
  {
    let sessionID = UUID().uuidString
    let admittedIDs = Set(sessions.keys).union(pendingSessions.keys).union(retiringSessions.keys)
    guard admittedIDs.count < limits.maxSessions else {
      return gatewayHTTPError(
        statusCode: 429,
        code: "session_capacity_exceeded",
        extraHeaders: ["Retry-After": "60"]
      )
    }
    let transport = StatefulHTTPServerTransport(
      responseMode: temporaryEndpoint == nil ? .sse : .json,
      sessionIDGenerator: FixedSessionIDGenerator(sessionID: sessionID),
      validators: makeValidators(),
      retryInterval: .seconds(1),
      logger: logger
    )
    pendingSessions[sessionID] = (principalID, transport)
    defer {
      pendingSessions.removeValue(forKey: sessionID)
      if pendingSessions.isEmpty {
        let waiters = pendingSessionWaiters
        pendingSessionWaiters.removeAll()
        for waiter in waiters { waiter.resume() }
      }
    }
    // Revocation and shutdown can disconnect a pending transport at any suspension point.
    func admissionFailure() -> HTTPResponse? {
      if revokedPrincipals.contains(principalID) { return GatewayOAuthHTTP.unauthorized(nil) }
      if isStopping || channel == nil || Task.isCancelled
        || (temporaryEndpoint != nil && temporaryEndpoint?.oauth == nil)
      {
        return gatewayHTTPError(statusCode: 503, code: "server_stopping")
      }
      if principalID.hasPrefix("credential:"),
        authenticator.authenticatedPrincipalID(for: request) != principalID
      {
        return GatewayOAuthHTTP.unauthorized(nil)
      }
      return nil
    }

    let controlSession: GatewayControlSession?
    let sessionRegistry: any GatewayAsyncToolServing
    do {
      (sessionRegistry, controlSession) = try await makeSessionRegistry(
        principalID: principalID, oauthProfileID: oauthProfileID)
    } catch {
      return admissionFailure()
        ?? gatewayHTTPError(statusCode: 500, code: "control_session_unavailable")
    }
    if let rejection = admissionFailure() {
      await closeControlSession(controlSession)
      return rejection
    }
    let server = await MCPRuntimeAdapter.makeGatewayServer(
      configuration: configuration,
      registry: sessionRegistry, supportsNotifications: temporaryEndpoint == nil
    )
    let eventTransport = MCPHTTPEventSubscriptionTransport(wrapping: transport, logger: logger)
    let normalizationTransport = MCPInitializeNormalizationTransport(wrapping: eventTransport)

    do {
      try await server.start(transport: normalizationTransport)
    } catch {
      await closeControlSession(controlSession)
      await server.stop()
      return admissionFailure()
        ?? .error(statusCode: 500, .internalError(error.localizedDescription))
    }

    if let rejection = admissionFailure() {
      await closeControlSession(controlSession)
      await server.stop()
      return rejection
    }
    let response = await respond(to: request, via: transport)
    guard response.statusCode == 200, response.headers[HTTPHeaderName.sessionID] == sessionID,
      admissionFailure() == nil
    else {
      await closeControlSession(controlSession)
      await server.stop()
      return admissionFailure() ?? response
    }
    sessions[sessionID] = SessionContext(
      principalID: principalID,
      controlSession: controlSession,
      server: server,
      transport: transport,
      eventTransport: eventTransport,
      lastAccessedAt: Date()
    )
    return response
  }

  private func makeSessionRegistry(principalID: String, oauthProfileID: GatewayProfileID?)
    async throws
    -> (any GatewayAsyncToolServing, GatewayControlSession?)
  {
    switch source {
    case .managed(let owner):
      if let oauthProfileID {
        guard let makeSession = owner.makeOAuthSession else { throw OAuthError.accessDenied }
        let serving = try await makeSession(principalID, oauthProfileID)
        return (serving, serving.session)
      }
      let serving = try await owner.makeSession(principalID)
      return (serving, serving.session)
    case .registry(let registry):
      guard oauthProfileID == nil else { throw OAuthError.accessDenied }
      let admitted: any GatewayAsyncToolServing
      if let existing = principalRegistries[principalID] {
        admitted = existing
      } else if let gateway = registry as? GatewayRuntime {
        let bound = try gateway.authenticatedSession(
          principalID: principalID,
          transportTrace: GatewayTransportTrace(transport: "http"), requiresControlSession: true)
        let generations = GatewayStandaloneGenerations(bound)
        principalRegistries[principalID] = generations
        admitted = generations
      } else {
        admitted = registry
      }
      if let generations = admitted as? GatewayStandaloneGenerations {
        let scope = try await generations.makeControlSession()
        return (GatewayControlSessionServing(base: generations, session: scope), scope)
      }
      guard let gateway = admitted as? GatewayRuntime else { return (admitted, nil) }
      let scope = try gateway.makeControlSession()
      return (GatewayControlSessionServing(base: gateway, session: scope), scope)
    }
  }

  private func closeControlSession(_ session: GatewayControlSession?) async {
    session?.end()
    if let session, case .managed(let owner) = source { await owner.closeSession(session.id) }
  }

  func activeSessionCount() -> Int {
    sessions.count
  }

  package func controlSessions() -> [GatewayControlSessionSnapshot] {
    sessions.values.compactMap { $0.controlSession?.snapshot }.sorted { $0.id < $1.id }
  }

  private func requireLocalControl(_ expectedGeneration: UUID) throws -> GatewayDatabase {
    guard expectedGeneration == generation, !isStopping, channel != nil, let control else {
      throw ConfigurationError.invalid("The HTTP owner connection is no longer active.")
    }
    return control.database
  }

  package func withLocalControl<Result: Sendable>(
    generation: UUID, operation: @Sendable () throws -> Result
  ) throws -> Result {
    _ = try requireLocalControl(generation)
    return try operation()
  }

  package func localControlSessions(generation: UUID) throws -> [GatewayControlSessionSnapshot] {
    _ = try requireLocalControl(generation)
    return controlSessions()
  }

  package func localClientTrusts(generation: UUID) throws -> [GatewayClientTrust] {
    try requireLocalControl(generation).clientTrusts()
  }

  package func approveLocalControlSession(
    id: String, lifetime: GatewayFullAccessLifetime,
    expectedRevision: Int64, expectedTrustRevision: Int64, generation: UUID
  ) throws -> GatewayControlSessionSnapshot {
    let database = try requireLocalControl(generation)
    if lifetime == .alwaysAllowClient {
      guard database.fileURL != nil,
        !((try controlSession(id: id)).principalID.hasPrefix("http-anonymous:"))
      else {
        throw GatewayToolError.invalidArguments(
          "Always Allow requires a persistent database and an authenticated HTTP client. Use This Session instead."
        )
      }
    }
    return try approveControlSession(
      id: id, lifetime: lifetime, expectedRevision: expectedRevision,
      expectedTrustRevision: expectedTrustRevision, approver: .localCLI)
  }

  package func limitLocalControlSession(
    id: String, to limits: ManagedPolicy, expectedRevision: Int64, generation: UUID
  ) throws -> GatewayControlSessionSnapshot {
    _ = try requireLocalControl(generation)
    return try limitControlSession(id: id, to: limits, expectedRevision: expectedRevision)
  }

  package func endLocalControlSession(id: String, expectedRevision: Int64, generation: UUID) throws
  {
    _ = try requireLocalControl(generation)
    try endControlSession(id: id, expectedRevision: expectedRevision)
  }

  package func revokeLocalClientTrust(id: String, expectedRevision: Int64, generation: UUID) throws
  {
    try requireLocalControl(generation).revokeClientTrust(
      id: id, expectedRevision: expectedRevision, approver: .localCLI)
  }

  package func approveControlSession(
    id: String, lifetime: GatewayFullAccessLifetime,
    expectedRevision: Int64, expectedTrustRevision: Int64, approver: GatewayCallerKind = .localApp
  ) throws -> GatewayControlSessionSnapshot {
    return try controlSession(id: id).approveFullAccess(
      lifetime: lifetime, expectedRevision: expectedRevision,
      expectedTrustRevision: expectedTrustRevision, approver: approver)
  }

  package func limitControlSession(
    id: String, to limits: ManagedPolicy, expectedRevision: Int64
  ) throws -> GatewayControlSessionSnapshot {
    let scope = try controlSession(id: id)
    try scope.limitAccess(to: limits, expectedRevision: expectedRevision)
    return scope.snapshot
  }

  package func endControlSession(id: String, expectedRevision: Int64) throws {
    let scope = try controlSession(id: id)
    try scope.requireRevision(expectedRevision)
    scope.end()
  }

  private func controlSession(id: String) throws -> GatewayControlSession {
    guard !isStopping, channel != nil else {
      throw ConfigurationError.invalid("The HTTP gateway is not listening.")
    }
    guard let scope = sessions.values.compactMap(\.controlSession).first(where: { $0.id == id })
    else { throw ConfigurationError.invalid("The HTTP control session is no longer connected.") }
    return scope
  }

  func removeSession(_ sessionID: String) async {
    if let retiring = retiringSessions[sessionID] {
      await retiring.value
      return
    }
    guard let session = sessions.removeValue(forKey: sessionID) else {
      return
    }
    session.controlSession?.end()
    let retiring = Task {
      await session.server.stop()
      await closeControlSession(session.controlSession)
    }
    retiringSessions[sessionID] = retiring
    await retiring.value
    retiringSessions.removeValue(forKey: sessionID)
  }

  private func endOAuthSessions(principalID: String) async {
    if inFlightOAuthAdmissions[principalID] != nil {
      revokedPrincipals.insert(principalID)
    }
    for pending in pendingSessions.values where pending.principalID == principalID {
      await pending.transport.disconnect()
    }
    let ids = sessions.filter { $0.value.principalID == principalID }.map(\.key)
    for id in ids { await removeSession(id) }
  }

  private func stopAllSessions() async {
    let sessionIDs = Set(sessions.keys).union(retiringSessions.keys)
    for sessionID in sessionIDs { await removeSession(sessionID) }
  }

  private func reapIdleSessions(at now: Date) async {
    let expiredIDs = sessions.compactMap { sessionID, session in
      now.timeIntervalSince(session.lastAccessedAt) >= limits.sessionIdleTimeout
        ? sessionID : nil
    }
    for sessionID in expiredIDs.sorted() {
      await removeSession(sessionID)
    }
  }

  private func startCleanupTask() {
    cleanupTask?.cancel()
    let intervalNanoseconds = UInt64(limits.cleanupInterval * 1_000_000_000)
    cleanupTask = Task { [weak self] in
      while !Task.isCancelled {
        try? await Task.sleep(nanoseconds: intervalNanoseconds)
        guard !Task.isCancelled else { return }
        await self?.reapIdleSessions(at: Date())
      }
    }
  }

  private func makeValidators() -> [any HTTPRequestValidator] {
    [
      OriginValidator(
        allowedHosts: allowedHostPatterns(),
        allowedOrigins: allowedOriginPatterns()
      ),
      AcceptHeaderValidator(mode: .requiresEventStream),
      ContentTypeValidator(),
      ProtocolVersionValidator(),
      SessionValidator(),
    ]
  }

  private func allowedHostPatterns() -> [String] {
    if let temporaryEndpoint { return [temporaryEndpoint.hostname].compactMap { $0 } }
    var hosts = [
      "127.0.0.1:\(listeningPort)",
      "localhost:\(listeningPort)",
      "[::1]:\(listeningPort)",
    ]
    if let publicBaseURL = publicBaseURLHostPattern() {
      hosts.append(publicBaseURL)
    }
    return Array(Set(hosts)).sorted()
  }

  private func allowedOriginPatterns() -> [String] {
    if let temporaryEndpoint { return [temporaryEndpoint.origin].compactMap { $0 } }
    var origins = [
      "http://127.0.0.1:\(listeningPort)",
      "http://localhost:\(listeningPort)",
      "http://[::1]:\(listeningPort)",
    ]
    if let origin = publicBaseURLOrigin() {
      origins.append(origin)
    }
    origins.append(contentsOf: configuration.server.http.allowedOrigins)
    return Array(Set(origins)).sorted()
  }

  private func publicBaseURLHostPattern() -> String? {
    guard let origin = publicBaseURLOrigin(),
      let components = URLComponents(string: origin),
      let host = components.host
    else {
      return nil
    }
    if let port = components.port {
      return "\(host):\(port)"
    }
    return host
  }

  private func publicBaseURLOrigin() -> String? {
    guard let base = effectivePublicBaseURL,
      let components = URLComponents(string: base),
      let scheme = components.scheme,
      let host = components.host
    else {
      return nil
    }
    var origin = "\(scheme)://\(host)"
    if let port = components.port {
      origin += ":\(port)"
    }
    return origin
  }

  private func cors(_ response: HTTPResponse, request: HTTPRequest) -> HTTPResponse {
    var response = response
    var headers = response.headers
    if let origin = request.value(forHeader: HTTPHeaderName.origin),
      temporaryEndpoint == nil
        ? configuration.server.http.allowedOrigins.isEmpty
          || configuration.server.http.allowedOrigins.contains(origin)
        : temporaryEndpoint?.origin == origin
    {
      headers["Access-Control-Allow-Origin"] = origin
      headers["Vary"] = "Origin"
      headers["Access-Control-Allow-Headers"] =
        "Authorization, Content-Type, Accept, MCP-Protocol-Version, MCP-Session-Id"
      headers["Access-Control-Allow-Methods"] = "GET, POST, DELETE, OPTIONS"
      headers["Access-Control-Expose-Headers"] = "MCP-Session-Id"
    }
    response.headers = headers
    return response
  }
}

package struct GatewayHTTPRequestAdmission: Sendable {
  var principalID: String?
  var oauthProfileID: GatewayProfileID?
  var oauthRateChecked = false
}

enum GatewayHTTPAdmissionResult: Sendable {
  case accepted(GatewayHTTPRequestAdmission)
  case rejected(HTTPResponse)
}

internal struct GatewayHTTPIngressPolicy: Sendable {
  let mcpPath: String
  let healthPath: String
  let authenticator: HTTPBearerAuthenticator
  let oauth: GatewayOAuthHTTP?
  let limits: GatewayHTTPLimits
  var temporaryEndpoint: TemporaryHTTPEndpoint? = nil

  var usesOAuthBoundary: Bool { oauth != nil || temporaryEndpoint != nil }

  func rejection(for head: HTTPRequestHead) -> HTTPResponse? {
    guard headerByteCount(head.headers) <= limits.maxHeaderBytes else {
      return gatewayHTTPError(statusCode: 431, code: "headers_too_large")
    }

    if let temporaryEndpoint {
      let hosts = headerValues(named: HTTPHeaderName.host, in: head.headers)
      guard hosts.count == 1, temporaryEndpoint.accepts(host: hosts.first) else {
        return gatewayHTTPError(statusCode: 404, code: "not_found")
      }
    }
    let path = normalizedHTTPPath(head.uri)
    let method = head.method.rawValue.uppercased()
    if path != normalizedHTTPPath(mcpPath),
      path != normalizedHTTPPath(healthPath),
      !(oauthEnabled && GatewayOAuthHTTP.paths.contains(path)),
      method != "OPTIONS"
    {
      return gatewayHTTPError(statusCode: 404, code: "not_found")
    }

    if path == normalizedHTTPPath(mcpPath), method != "OPTIONS" {
      guard headerValues(named: HTTPHeaderName.authorization, in: head.headers).count <= 1 else {
        return gatewayHTTPError(statusCode: 400, code: "ambiguous_authorization")
      }
      if !oauthEnabled {
        let request = HTTPRequest(
          method: method,
          headers: Dictionary(
            head.headers.map { ($0.name, $0.value) }, uniquingKeysWith: { _, value in value }),
          path: head.uri)
        if let rejection = authenticator.authorizationError(for: request) { return rejection }
      }
    }

    guard headerValues(named: "Host", in: head.headers).count == 1,
      headerValues(named: "CF-Connecting-IP", in: head.headers).count <= 1,
      headerValues(named: HTTPHeaderName.authorization, in: head.headers).count <= 1
    else { return gatewayHTTPError(statusCode: 400, code: "ambiguous_headers") }

    let contentLengths = headerValues(named: "Content-Length", in: head.headers)
    guard contentLengths.count <= 1 else {
      return gatewayHTTPError(statusCode: 400, code: "ambiguous_content_length")
    }
    if !contentLengths.isEmpty,
      !headerValues(named: "Transfer-Encoding", in: head.headers).isEmpty
    {
      return gatewayHTTPError(statusCode: 400, code: "ambiguous_body_framing")
    }
    if let contentLength = contentLengths.first {
      guard let byteCount = Int(contentLength), byteCount >= 0 else {
        return gatewayHTTPError(statusCode: 400, code: "invalid_content_length")
      }
      if byteCount > bodyLimit(for: head), !requiresAsynchronousAdmission(head) {
        return gatewayHTTPError(statusCode: 413, code: "request_body_too_large")
      }
    }
    return nil
  }

  var oauthEnabled: Bool { temporaryEndpoint != nil || (try? oauth?.enabledConfiguration()) != nil }

  func requiresAsynchronousAdmission(_ head: HTTPRequestHead) -> Bool {
    oauthEnabled
      && (GatewayOAuthHTTP.paths.contains(normalizedHTTPPath(head.uri))
        || (normalizedHTTPPath(head.uri) == normalizedHTTPPath(mcpPath) && head.method != .OPTIONS))
  }

  func bodyLimit(for head: HTTPRequestHead) -> Int {
    GatewayOAuthHTTP.paths.contains(normalizedHTTPPath(head.uri))
      ? limits.maxOAuthBodyBytes : limits.maxBodyBytes
  }

  private func headerValues(named name: String, in headers: HTTPHeaders) -> [String] {
    headers.compactMap { header in
      header.name.caseInsensitiveCompare(name) == .orderedSame ? header.value : nil
    }
  }

  private func headerByteCount(_ headers: HTTPHeaders) -> Int {
    headers.reduce(into: 0) { count, header in
      count += header.name.utf8.count + header.value.utf8.count + 4
    }
  }
}

/// Ingress can reject a static token before the listener actor sees the request.
internal final class HTTPBearerAuthenticator: Sendable {
  private let authenticationRequired: Bool
  private let credential: HTTPAccessTokenCredential
  private let rejection = Mutex(false)

  /// Scoped to this listener, even when a replacement reuses the same credential.
  var credentialRejected: Bool {
    get { rejection.withLock { $0 } }
    set { rejection.withLock { $0 = newValue } }
  }

  init(
    configuration: HTTPServerConfig,
    accessToken: String? = nil,
    accessCredential: HTTPAccessTokenCredential? = nil,
    environment: [String: String] = ProcessInfo.processInfo.environment
  ) {
    let explicitToken = accessToken.flatMap { $0.isEmpty ? nil : $0 }
    let environmentToken = configuration.accessTokenEnv.flatMap { environment[$0] }
      .flatMap { $0.isEmpty ? nil : $0 }
    self.authenticationRequired =
      accessCredential != nil || explicitToken != nil || configuration.accessTokenEnv != nil
    self.credential =
      accessCredential ?? HTTPAccessTokenCredential(token: explicitToken ?? environmentToken)
  }

  func authorizationError(for request: HTTPRequest) -> HTTPResponse? {
    guard authenticationRequired else {
      return nil
    }
    guard authenticatedPrincipalID(for: request) != nil
    else {
      // Missing credentials are part of discovery and leave the last explicit attempt intact.
      if let token = Self.accessToken(from: request), !token.isEmpty { credentialRejected = true }
      return unauthorized()
    }
    return nil
  }

  /// A credential identifies one shared principal, regardless of the HTTP session or client name.
  func authenticatedPrincipalID(for request: HTTPRequest) -> String? {
    guard authenticationRequired else { return nil }
    return credential.principalID(for: Self.accessToken(from: request))
  }

  static func accessToken(from request: HTTPRequest) -> String? {
    guard let header = request.value(forHeader: HTTPHeaderName.authorization),
      header.lowercased().hasPrefix("bearer ")
    else {
      return nil
    }
    return String(header.dropFirst("Bearer ".count))
  }

  internal static func constantTimeEqual(_ lhs: [UInt8], _ rhs: [UInt8]) -> Bool {
    let digestByteCount = 32
    var difference = UInt(lhs.count ^ rhs.count)
    difference |= UInt(lhs.count ^ digestByteCount)
    difference |= UInt(rhs.count ^ digestByteCount)
    for index in 0..<digestByteCount {
      let left = index < lhs.count ? lhs[index] : 0
      let right = index < rhs.count ? rhs[index] : 0
      difference |= UInt(left ^ right)
    }
    return difference == 0
  }

  private func unauthorized() -> HTTPResponse {
    gatewayHTTPError(
      statusCode: 401, code: "unauthorized",
      extraHeaders: [HTTPHeaderName.wwwAuthenticate: "Bearer"])
  }
}

/// Mutable channel state is confined to the channel's event loop. Async admission
/// returns through that loop; disconnect cancels the outstanding task and deadline.
private final class GatewayHTTPHandler: ChannelInboundHandler, @unchecked Sendable {
  typealias InboundIn = HTTPServerRequestPart
  typealias OutboundOut = HTTPServerResponsePart

  private struct RequestState {
    var head: HTTPRequestHead
    var body = ByteBuffer()
    var admission: GatewayHTTPRequestAdmission?
    var ended = false
  }

  private let app: GatewayHTTPApp
  private let ingressPolicy: GatewayHTTPIngressPolicy
  private let connections: GatewayHTTPConnections
  private let readBoundary: GatewayHTTPReadBoundary?
  private let allocator = ByteBufferAllocator()
  private var state: RequestState?
  private var rejectedRequest = false
  private var awaitingAdmission = false
  private var handlingRequest = false
  private var reservedConnection = false
  private var admissionTask: Task<Void, Never>?
  private var requestTask: Task<Void, Never>?
  private var deadline: Scheduled<Void>?

  init(
    app: GatewayHTTPApp, ingressPolicy: GatewayHTTPIngressPolicy,
    connections: GatewayHTTPConnections, readBoundary: GatewayHTTPReadBoundary?
  ) {
    self.app = app
    self.ingressPolicy = ingressPolicy
    self.connections = connections
    self.readBoundary = readBoundary
  }

  func channelActive(context: ChannelHandlerContext) {
    reservedConnection = connections.reserve()
    guard reservedConnection else {
      reject(
        gatewayHTTPError(statusCode: 503, code: "unauthenticated_connection_capacity_exceeded"),
        context: context)
      return
    }
    armDeadline(context: context)
    context.fireChannelActive()
    context.read()
  }

  func channelInactive(context: ChannelHandlerContext) {
    deadline?.cancel()
    deadline = nil
    admissionTask?.cancel()
    admissionTask = nil
    requestTask?.cancel()
    requestTask = nil
    state = nil
    releaseConnection()
    context.fireChannelInactive()
  }

  func channelReadComplete(context: ChannelHandlerContext) {
    context.fireChannelReadComplete()
    if !awaitingAdmission && !rejectedRequest && !handlingRequest { context.read() }
  }

  func channelRead(context: ChannelHandlerContext, data: NIOAny) {
    guard !rejectedRequest else { return }
    switch unwrapInboundIn(data) {
    case .head(let head):
      if let rejection = ingressPolicy.rejection(for: head) {
        reject(rejection, context: context, version: head.version)
        return
      }
      state = RequestState(head: head)
      armDeadline(context: context)
      if ingressPolicy.requiresAsynchronousAdmission(head) {
        awaitingAdmission = true
        let request = makeRequest(state!, peerAddress: context.remoteAddress?.ipAddress)
        let writer = SendableChannelContext(context: context)
        admissionTask = connections.start {
          let result = await self.app.admit(request)
          guard !Task.isCancelled else { return }
          writer.context.eventLoop.execute {
            guard writer.context.channel.isActive, !self.rejectedRequest else { return }
            self.admissionTask = nil
            self.awaitingAdmission = false
            switch result {
            case .rejected(let response):
              self.reject(response, context: writer.context, version: head.version)
            case .accepted(let admission):
              self.state?.admission = admission
              if admission.principalID != nil { self.releaseConnection() }
              if let length = head.headers.first(name: "Content-Length").flatMap(Int.init),
                length > self.ingressPolicy.bodyLimit(for: head)
              {
                self.reject(
                  gatewayHTTPError(statusCode: 413, code: "request_body_too_large"),
                  context: writer.context, version: head.version)
                return
              }
              if self.state?.ended == true {
                self.dispatch(context: writer.context)
              } else {
                self.configureBodyRead(context: writer.context)
                writer.context.read()
              }
            }
          }
        }
      } else {
        if normalizedHTTPPath(head.uri) == normalizedHTTPPath(ingressPolicy.mcpPath),
          head.method != .OPTIONS
        {
          releaseConnection()
        }
        configureBodyRead(context: context)
      }

    case .body(var body):
      // Header-granular reads prevent the decoder from reading ahead into a body
      // while admission is pending, even if TCP delivered head and body together.
      guard !awaitingAdmission, var requestState = state else {
        reject(gatewayHTTPError(statusCode: 400, code: "body_before_admission"), context: context)
        return
      }
      guard
        requestState.body.readableBytes + body.readableBytes
          <= ingressPolicy.bodyLimit(for: requestState.head)
      else {
        reject(
          gatewayHTTPError(statusCode: 413, code: "request_body_too_large"), context: context,
          version: requestState.head.version)
        return
      }
      requestState.body.writeBuffer(&body)
      state = requestState

    case .end:
      state?.ended = true
      if !awaitingAdmission { dispatch(context: context) }
    }
  }

  private func configureBodyRead(context: ChannelHandlerContext) {
    if let state { readBoundary?.beginBody(state.head, channel: context.channel) }
  }

  private func armDeadline(context: ChannelHandlerContext) {
    deadline?.cancel()
    let writer = SendableChannelContext(context: context)
    deadline = context.eventLoop.scheduleTask(
      in: .milliseconds(Int64(ingressPolicy.limits.requestBodyTimeout * 1_000))
    ) {
      self.reject(
        gatewayHTTPError(statusCode: 408, code: "request_body_timeout"), context: writer.context,
        version: self.state?.head.version ?? .http1_1)
    }
  }

  private func releaseConnection() {
    if reservedConnection {
      reservedConnection = false
      connections.release()
    }
  }

  private func reject(
    _ response: HTTPResponse, context: ChannelHandlerContext, version: HTTPVersion = .http1_1
  ) {
    guard !rejectedRequest else { return }
    rejectedRequest = true
    state = nil
    deadline?.cancel()
    deadline = nil
    admissionTask?.cancel()
    admissionTask = nil
    // Closing head responses also cover idle sockets, before the pipelining
    // handler has seen a request. Write through the HTTP encoder directly.
    let responseContext =
      (try? context.pipeline.syncOperations.context(
        handlerType: ByteToMessageHandler<HTTPRequestDecoder>.self)) ?? context
    write(
      response, writer: SendableChannelContext(context: responseContext), version: version,
      closeAfterWrite: true)
  }

  private func dispatch(context: ChannelHandlerContext) {
    guard let state else { return }
    self.state = nil
    deadline?.cancel()
    deadline = nil
    handlingRequest = true
    readBoundary?.finishRequest(channel: context.channel)
    let request = makeRequest(state, peerAddress: context.remoteAddress?.ipAddress)
    let writer = SendableChannelContext(context: context)
    requestTask = connections.start {
      let response = await self.app.handle(request, admission: state.admission)
      guard !Task.isCancelled else { return }
      self.write(response, writer: writer, version: state.head.version)
      writer.context.eventLoop.execute {
        self.handlingRequest = false
        if self.reservedConnection { self.armDeadline(context: writer.context) }
        if !self.rejectedRequest { writer.context.read() }
      }
    }
  }

  private func makeRequest(_ state: RequestState, peerAddress: String?) -> HTTPRequest {
    var body = state.body
    let data = Data(body.readBytes(length: body.readableBytes) ?? [])
    var headers = state.head.headers.filter {
      $0.name.caseInsensitiveCompare("X-Computer-MCP-Peer-Address") != .orderedSame
    }
    headers.append((name: "X-Computer-MCP-Peer-Address", value: peerAddress ?? "unknown"))
    return HTTPRequest(
      method: state.head.method.rawValue, headerFields: headers, body: data, path: state.head.uri)
  }

  private func write(
    _ response: HTTPResponse,
    writer: SendableChannelContext,
    version: HTTPVersion,
    closeAfterWrite: Bool = false
  ) {
    switch response.body {
    case .stream(let stream):
      var responseHeaders = HTTPHeaders()
      for (name, value) in response.headers {
        responseHeaders.add(name: name, value: value)
      }
      responseHeaders.replaceOrAdd(name: "Transfer-Encoding", value: "chunked")
      let head = HTTPResponseHead(
        version: version,
        status: NIOHTTP1.HTTPResponseStatus(statusCode: response.statusCode),
        headers: responseHeaders
      )
      guard
        let streamTask = connections.start({
          do {
            // SSE stays open; waiting for response end would buffer notifications indefinitely.
            try await self.writeStreamPart(.head(head), writer: writer)
            for try await data in stream {
              try Task.checkCancellation()
              var buffer = self.allocator.buffer(capacity: data.count)
              buffer.writeBytes(data)
              try await self.writeStreamPart(.body(.byteBuffer(buffer)), writer: writer)
            }
            try Task.checkCancellation()
            try await self.writeStreamPart(.end(nil), writer: writer)
          } catch {
            writer.context.eventLoop.execute { writer.context.close(promise: nil) }
          }
        })
      else { return }
      writer.context.eventLoop.execute {
        writer.context.channel.closeFuture.whenComplete { _ in streamTask.cancel() }
      }

    case .empty, .data:
      var responseHeaders = HTTPHeaders()
      let status = NIOHTTP1.HTTPResponseStatus(statusCode: response.statusCode)
      for (name, value) in response.headers {
        responseHeaders.add(name: name, value: value)
      }
      let body = response.bodyData ?? Data()
      responseHeaders.replaceOrAdd(name: "Content-Length", value: "\(body.count)")
      if closeAfterWrite { responseHeaders.replaceOrAdd(name: "Connection", value: "close") }
      let head = HTTPResponseHead(
        version: version,
        status: status,
        headers: responseHeaders
      )
      writePart(.head(head), writer: writer)
      if !body.isEmpty {
        var buffer = allocator.buffer(capacity: body.count)
        buffer.writeBytes(body)
        writePart(.body(.byteBuffer(buffer)), writer: writer)
      }
      writePart(
        .end(nil),
        writer: writer,
        flush: true,
        closeAfterWrite: closeAfterWrite
      )
    }
  }

  private func writeStreamPart(_ part: HTTPServerResponsePart, writer: SendableChannelContext)
    async throws
  {
    try await withCheckedThrowingContinuation {
      (continuation: CheckedContinuation<Void, any Error>) in
      writer.context.eventLoop.execute {
        guard writer.context.channel.isActive else {
          continuation.resume(throwing: CancellationError())
          return
        }
        writer.context.writeAndFlush(self.wrapOutboundOut(part)).whenComplete {
          continuation.resume(with: $0)
        }
      }
    }
  }

  private func writePart(
    _ part: HTTPServerResponsePart,
    writer: SendableChannelContext,
    flush: Bool = false,
    closeAfterWrite: Bool = false
  ) {
    writer.context.eventLoop.execute {
      if flush {
        let future = writer.context.writeAndFlush(self.wrapOutboundOut(part))
        if closeAfterWrite {
          future.whenComplete { _ in
            writer.context.close(promise: nil)
          }
        }
      } else {
        writer.context.write(self.wrapOutboundOut(part), promise: nil)
      }
    }
  }
}

private struct SendableChannelContext: @unchecked Sendable {
  let context: ChannelHandlerContext
}

func normalizedHTTPPath(_ path: String) -> String {
  var value = path.split(separator: "?", maxSplits: 1).first.map(String.init) ?? path
  if value.count > 1 && value.hasSuffix("/") {
    value.removeLast()
  }
  return value
}

private func isInitializeRequest(_ body: Data?) -> Bool {
  guard let body,
    let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
    json["method"] as? String == "initialize"
  else {
    return false
  }
  return true
}

private func gatewayHTTPError(
  statusCode: Int,
  code: String,
  extraHeaders: [String: String] = [:]
) -> HTTPResponse {
  let data =
    (try? JSONSerialization.data(
      withJSONObject: ["error": code],
      options: [.sortedKeys]
    )) ?? Data()
  var headers = extraHeaders
  headers[HTTPHeaderName.contentType] = "application/json"
  headers[HTTPHeaderName.cacheControl] = "no-store"
  return .data(data, statusCode: statusCode, headers: headers)
}

private func json(_ value: [String: Any]) -> HTTPResponse {
  let data = (try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])) ?? Data()
  return .data(data, headers: [HTTPHeaderName.contentType: "application/json"])
}

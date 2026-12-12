import Foundation
import MCP
import Testing

@testable import ComputerMCPTransport

#if canImport(Darwin)
  import Darwin
#elseif canImport(Glibc)
  import Glibc
#elseif canImport(Musl)
  import Musl
#endif

@Suite(.serialized)

final class GatewaySocketTests {
  @Test
  func credentialsContainIndependentRandom32ByteBase64Tokens() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(
      "socket-credentials-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    var credentials = Set<Data>()
    for index in 0..<16 {
      let url = root.appendingPathComponent("credential-\(index)")
      try GatewaySocketCredentialStore.create(at: url)
      let content = try String(contentsOf: url, encoding: .utf8)
      #expect(content.utf8.count == 45)
      #expect(content.last == "\n")
      let token = String(content.dropLast())
      let bytes = try #require(Data(base64Encoded: token))
      #expect(bytes.count == 32)
      #expect(bytes.base64EncodedString() == token)
      #expect(try GatewaySocketCredentialStore.read(at: url) == bytes)
      #expect(try fileStatus(at: url.path).st_mode & 0o777 == 0o600)
      credentials.insert(bytes)
    }
    #expect(credentials.count == 16)
    #expect(try fileStatus(at: root.path).st_mode & 0o777 == 0o700)
  }

  @Test(arguments: ["9007199254740993", "9223372036854775807", "-9223372036854775808"])
  func responseCorrelationRetainsExactNumericIdentifiers(_ literal: String) throws {
    let response = Data(
      "{\"jsonrpc\":\"2.0\",\"id\":\(literal),\"result\":{\"structuredContent\":{\"gateway_execution\":{\"request_id\":\"host:exact\"}}}}"
        .utf8)
    #expect(GatewaySocketMCPResponseCorrelation.parse(response)?.mcpRequestID == literal)
  }

  @Test
  func testParsesStringAndNumericMCPResponseCorrelations() throws {
    let stringResponse = try jsonData([
      "jsonrpc": "2.0",
      "id": "connector-request",
      "result": [
        "structuredContent": [
          "gateway_execution": ["request_id": "gateway-request"]
        ]
      ],
    ])
    #expect(
      (GatewaySocketMCPResponseCorrelation.parse(stringResponse))
        == (GatewaySocketMCPResponseCorrelation(
          mcpRequestID: "connector-request",
          gatewayRequestID: "gateway-request"
        )))

    let numericResponse = try jsonData([
      "jsonrpc": "2.0",
      "id": 42,
      "result": [
        "_meta": [
          "computer_mcp": ["request_id": "gateway-request-2"]
        ]
      ],
    ])
    #expect(
      (GatewaySocketMCPResponseCorrelation.parse(numericResponse))
        == (GatewaySocketMCPResponseCorrelation(
          mcpRequestID: "42",
          gatewayRequestID: "gateway-request-2"
        )))
  }

  @Test
  func testHashesUnsafeMCPResponseCorrelationIdentifiers() throws {
    let response = try jsonData([
      "jsonrpc": "2.0",
      "id": "token=do-not-persist",
      "result": [
        "structuredContent": [
          "gateway_execution": ["request_id": "gateway-request"]
        ]
      ],
    ])

    let correlation = try #require(GatewaySocketMCPResponseCorrelation.parse(response))
    #expect(correlation.mcpRequestID.hasPrefix("sha256:"))
    #expect(!correlation.mcpRequestID.contains("do-not-persist"))
    #expect(correlation.mcpRequestID.count == 71)
  }

  @Test
  func testOfficialMCPClientRoundTripsOverUnixSocket() async throws {
    let fixture = try SocketFixture()
    let server = makeServer(configuration: fixture.configuration)
    try await server.start()

    do {
      let transport = GatewaySocketTransport(configuration: fixture.configuration)
      let client = Client(name: "socket-test", version: "1", configuration: .handshake)
      let initialize = try await client.connect(transport: transport)

      #expect((initialize.serverInfo?.name) == ("socket-fixture"))
      try await client.ping()
      await client.disconnect()
      try await waitUntil { await server.connectionCount() == 0 }
    } catch {
      await server.stop()
      throw error
    }

    await server.stop()
    #expect(!(FileManager.default.fileExists(atPath: fixture.configuration.socketURL.path)))
  }

  @Test
  func testConnectionShutdownRunsExactlyOnceAfterClientDisconnects() async throws {
    let fixture = try SocketFixture()
    let shutdownProbe = SocketShutdownProbe()
    let server = GatewaySocketServer(
      configuration: fixture.configuration,
      sessionFactory: { _ in
        GatewaySocketServerSession(
          server: Server(name: "socket-fixture", version: "1", configuration: .handshake),
          shutdown: { await shutdownProbe.record() }
        )
      }
    )
    try await server.start()

    do {
      let client = Client(name: "socket-test", version: "1", configuration: .handshake)
      try await client.connect(
        transport: GatewaySocketTransport(configuration: fixture.configuration)
      )
      await client.disconnect()
      try await waitUntil { await shutdownProbe.count == 1 }
      #expect((await shutdownProbe.count) == 1)
    } catch {
      await server.stop()
      throw error
    }

    await server.stop()
    #expect((await shutdownProbe.count) == 1)
  }

  @Test(arguments: [false, true])
  func testStopJoinsSessionCreationAndCleanup(pauseCreation: Bool) async throws {
    let fixture = try SocketFixture()
    let creation = SocketLifecycleGate()
    let cleanup = SocketLifecycleGate()
    let server = GatewaySocketServer(
      configuration: fixture.configuration,
      sessionFactory: { _ in
        if pauseCreation { await creation.wait() }
        return GatewaySocketServerSession(
          server: Server(name: "socket-fixture", version: "1", configuration: .handshake),
          shutdown: { await cleanup.wait() })
      })
    try await server.start()
    let client = Client(name: "socket-test", version: "1", configuration: .handshake)
    let connecting = Task {
      try await client.connect(
        transport: GatewaySocketTransport(configuration: fixture.configuration))
    }
    do {
      if pauseCreation {
        try await waitUntil { await creation.entered }
      } else {
        _ = try await connecting.value
        await client.disconnect()
        try await waitUntil { await cleanup.entered }
      }
      #expect(await server.connectionCount() == 1)
      let stopping = Task { await server.stop() }
      await server.waitUntilClosed()
      let secondStop = Task { await server.stop() }
      await creation.release()
      try await waitUntil { await cleanup.entered }
      #expect(await server.connectionCount() == 1)
      await cleanup.release()
      await stopping.value
      await secondStop.value
      #expect(await cleanup.calls == 1)
      #expect(await server.connectionCount() == 0)
      #expect(!FileManager.default.fileExists(atPath: fixture.configuration.socketURL.path))
    } catch {
      await creation.release()
      await cleanup.release()
      await client.disconnect()
      _ = await connecting.result
      await server.stop()
      throw error
    }
    await client.disconnect()
    _ = await connecting.result
  }

  @Test
  func testAuthenticatesSecureTunnelSeparatelyFromOrdinarySameUserClients() async throws {
    let fixture = try SocketFixture()
    let credentialURL = fixture.rootURL.appendingPathComponent("tunnel-auth")
    try GatewaySocketCredentialStore.create(at: credentialURL)
    var serverConfiguration = fixture.configuration
    serverConfiguration.tunnelCredentialFile = credentialURL
    let identities = SocketIdentityProbe()
    let server = GatewaySocketServer(configuration: serverConfiguration) { identity in
      await identities.record(identity)
      return Server(name: "socket-fixture", version: "1", configuration: .handshake)
    }
    try await server.start()

    do {
      let localClient = Client(name: "local-client", version: "1", configuration: .handshake)
      try await localClient.connect(
        transport: GatewaySocketTransport(configuration: serverConfiguration)
      )
      try await localClient.ping()
      await localClient.disconnect()

      var tunnelConfiguration = serverConfiguration
      tunnelConfiguration.clientIdentity = .secureTunnel(
        credentialFile: credentialURL,
        tunnelInstanceID: "tunnel-instance-1",
        tunnelProfileID: "computer-mcp"
      )
      let tunnelClient = Client(name: "tunnel-client", version: "1", configuration: .handshake)
      try await tunnelClient.connect(
        transport: GatewaySocketTransport(configuration: tunnelConfiguration)
      )
      try await tunnelClient.ping()
      await tunnelClient.disconnect()

      try await waitUntil { await identities.values.count == 2 }
      let observed = await identities.values
      #expect((observed.map(\.origin)) == ([.localMCP, .secureTunnel]))
      #expect((observed[0].connectionID) != (observed[1].connectionID))
      #expect(observed[0].trustedPrincipalID == "local-user:\(getuid())")
      #expect(observed[0].trustedPrincipalID != observed[1].trustedPrincipalID)
      #expect((observed[1].tunnelInstanceID) == ("tunnel-instance-1"))
      #expect((observed[1].tunnelProfileID) == ("computer-mcp"))
    } catch {
      await server.stop()
      throw error
    }

    await server.stop()
  }

  @Test
  func testLocalPrincipalUsesVerifiedUserNotOriginOrClaimedIdentity() throws {
    let frame = try jsonData([
      "protocol": GatewaySocketHandshake.protocolName,
      "schema_version": GatewaySocketHandshake.schemaVersion,
      "origin": "local-cli",
      "trustedPrincipalID": "another-user",
      "connection_id": "model-supplied-connection",
    ])
    let cli = try GatewaySocketAuthenticator.resolve(
      firstFrame: frame, expectedCredentialFile: nil, expectedUserID: getuid())
    let mcp = try GatewaySocketAuthenticator.resolve(
      firstFrame: jsonData(["jsonrpc": "2.0", "id": 1, "method": "ping"]),
      expectedCredentialFile: nil, expectedUserID: getuid())
    #expect(cli.identity.trustedPrincipalID == "local-user:\(getuid())")
    #expect(cli.identity.trustedPrincipalID == mcp.identity.trustedPrincipalID)
    #expect(cli.identity.connectionID != mcp.identity.connectionID)
    #expect(cli.identity.connectionID != "model-supplied-connection")
    #expect(cli.identity.caller == .localCLI)
    #expect(mcp.identity.caller == .localMCP)
  }

  @Test
  func testCredentialPrincipalSurvivesReconnectAndIgnoresTunnelClaims() throws {
    let fixture = try SocketFixture()
    let credentialURL = fixture.rootURL.appendingPathComponent("tunnel-auth")
    try GatewaySocketCredentialStore.create(at: credentialURL)
    func resolve(instance: String, profile: String) throws -> GatewaySocketConnectionIdentity {
      let handshake = try GatewaySocketAuthenticator.clientHandshake(
        identity: .secureTunnel(
          credentialFile: credentialURL, tunnelInstanceID: instance, tunnelProfileID: profile),
        expectedUserID: getuid())
      return try GatewaySocketAuthenticator.resolve(
        firstFrame: handshake, expectedCredentialFile: credentialURL, expectedUserID: getuid()
      ).identity
    }
    let first = try resolve(instance: "first-connection", profile: "first-profile")
    let second = try resolve(instance: "new-connection", profile: "another-profile")
    #expect(first.connectionID != second.connectionID)
    #expect(first.trustedPrincipalID == second.trustedPrincipalID)
    #expect(first.trustedPrincipalID.hasPrefix("credential:sha256:"))

    try GatewaySocketCredentialStore.create(at: credentialURL)
    let rotated = try resolve(instance: "new-connection", profile: "another-profile")
    #expect(rotated.trustedPrincipalID != first.trustedPrincipalID)
  }

  @Test
  func testRegisteredTunnelPrincipalSurvivesCredentialRotationAndStillRequiresAuthentication()
    throws
  {
    let fixture = try SocketFixture()
    let credentialURL = fixture.rootURL.appendingPathComponent("tunnel-auth")
    try GatewaySocketCredentialStore.create(at: credentialURL)
    func handshake() throws -> Data {
      try GatewaySocketAuthenticator.clientHandshake(
        identity: .secureTunnel(
          credentialFile: credentialURL, tunnelInstanceID: "claimed-instance",
          tunnelProfileID: "claimed-profile"), expectedUserID: getuid())
    }
    let firstFrame = try handshake()
    let principal = "tunnel-bridge:host-registration"
    let first = try GatewaySocketAuthenticator.resolve(
      firstFrame: firstFrame, expectedCredentialFile: credentialURL, expectedUserID: getuid(),
      registeredTunnelPrincipalID: principal)
    try GatewaySocketCredentialStore.create(at: credentialURL)
    let second = try GatewaySocketAuthenticator.resolve(
      firstFrame: handshake(), expectedCredentialFile: credentialURL, expectedUserID: getuid(),
      registeredTunnelPrincipalID: principal)
    #expect(first.identity.connectionID != second.identity.connectionID)
    #expect(first.identity.trustedPrincipalID == principal)
    #expect(second.identity.trustedPrincipalID == principal)
    #expect(throws: GatewaySocketError.self) {
      try GatewaySocketAuthenticator.resolve(
        firstFrame: firstFrame, expectedCredentialFile: credentialURL, expectedUserID: getuid(),
        registeredTunnelPrincipalID: principal)
    }
  }

  @Test
  func testRejectsSecureTunnelHandshakeWithWrongCredential() async throws {
    let fixture = try SocketFixture()
    let credentialURL = fixture.rootURL.appendingPathComponent("tunnel-auth")
    let wrongCredentialURL = fixture.rootURL.appendingPathComponent("wrong-tunnel-auth")
    try GatewaySocketCredentialStore.create(at: credentialURL)
    try GatewaySocketCredentialStore.create(at: wrongCredentialURL)
    var serverConfiguration = fixture.configuration
    serverConfiguration.tunnelCredentialFile = credentialURL
    let server = makeServer(configuration: serverConfiguration)
    try await server.start()

    var clientConfiguration = serverConfiguration
    clientConfiguration.clientIdentity = .secureTunnel(
      credentialFile: wrongCredentialURL,
      tunnelInstanceID: "forged-instance",
      tunnelProfileID: "computer-mcp"
    )
    let transport = GatewaySocketTransport(configuration: clientConfiguration)
    try await transport.connect()
    var iterator = await transport.receive().makeAsyncIterator()
    do {
      _ = try await iterator.next()
      Issue.record("Expected the forged Tunnel credential to be rejected.")
    } catch GatewaySocketError.notConnected {
      // The server closes before accepting any MCP payload.
    }
    await transport.disconnect()

    await server.stop()
  }

  @Test
  func testAcceptsPartialAndCoalescedFramesWithoutChangingMCPPayloads() async throws {
    let fixture = try SocketFixture()
    let server = makeServer(configuration: fixture.configuration)
    try await server.start()

    do {
      let responses = try await runBlocking {
        let socket = try RawUnixSocket(path: fixture.configuration.socketURL.path)
        let first = try jsonData([
          "jsonrpc": "2.0",
          "id": 1,
          "method": "ping",
        ])
        let firstFrame = framed(first)
        try socket.write(Data(firstFrame.prefix(2)))
        try socket.write(Data(firstFrame.dropFirst(2).prefix(3)))
        try socket.write(Data(firstFrame.dropFirst(5)))

        let firstResponse = try decodeObject(socket.readFrame())
        let second = try jsonData([
          "jsonrpc": "2.0",
          "id": 2,
          "method": "ping",
        ])
        let third = try jsonData([
          "jsonrpc": "2.0",
          "id": 3,
          "method": "ping",
        ])
        try socket.write(framed(second) + framed(third))

        let laterResponses = try [socket.readFrame(), socket.readFrame()]
          .map(decodeObject)
        return (
          firstResponse["id"] as? Int,
          firstResponse["result"] != nil,
          Set(laterResponses.compactMap { $0["id"] as? Int })
        )
      }
      #expect((responses.0) == (1))
      #expect(responses.1)
      #expect((responses.2) == ([2, 3]))
    } catch {
      await server.stop()
      throw error
    }

    await server.stop()
  }

  @Test
  func testSupportsConcurrentIndependentMCPConnections() async throws {
    let fixture = try SocketFixture()
    let server = makeServer(configuration: fixture.configuration)
    try await server.start()

    do {
      let firstTransport = GatewaySocketTransport(configuration: fixture.configuration)
      let secondTransport = GatewaySocketTransport(configuration: fixture.configuration)
      let firstClient = Client(name: "first", version: "1", configuration: .handshake)
      let secondClient = Client(name: "second", version: "1", configuration: .handshake)

      async let firstInitialize = firstClient.connect(transport: firstTransport)
      async let secondInitialize = secondClient.connect(transport: secondTransport)
      let initializations = try await [firstInitialize, secondInitialize]
      #expect(initializations.allSatisfy { $0.serverInfo?.name == "socket-fixture" })
      try await waitUntil { await server.connectionCount() == 2 }

      async let firstPing: Void = firstClient.ping()
      async let secondPing: Void = secondClient.ping()
      _ = try await (firstPing, secondPing)

      await firstClient.disconnect()
      await secondClient.disconnect()
      try await waitUntil { await server.connectionCount() == 0 }
    } catch {
      await server.stop()
      throw error
    }

    await server.stop()
  }

  @Test
  func testCancellationIsHandledByOfficialMCPServerAndConnectionRemainsUsable() async throws {
    let fixture = try SocketFixture()
    let cancellationProbe = CancellationProbe()
    let server = GatewaySocketServer(configuration: fixture.configuration) { _ in
      let mcpServer = Server(
        name: "socket-fixture",
        version: "1",
        capabilities: .init(tools: .init()),
        configuration: .handshake
      )
      await mcpServer.setHandler(for: CallTool.self) { _, _ in
        do {
          try await Task.sleep(for: .seconds(10))
          return CallTool.Result(
            content: [
              .text(
                "unexpected completion"
              )
            ]
          )
        } catch is CancellationError {
          await cancellationProbe.markCancelled()
          throw CancellationError()
        }
      }
      return mcpServer
    }
    try await server.start()

    do {
      let socket = try RawUnixSocket(path: fixture.configuration.socketURL.path)
      let request = try jsonData([
        "jsonrpc": "2.0",
        "id": 41,
        "method": "tools/call",
        "params": [
          "name": "slow",
          "arguments": [:],
        ],
      ])
      try await runBlocking {
        try socket.write(framed(request))
      }
      try await Task.sleep(for: .milliseconds(50))

      let cancellation = try jsonData([
        "jsonrpc": "2.0",
        "method": "notifications/cancelled",
        "params": [
          "requestId": 41,
          "reason": "fixture cancellation",
        ],
      ])
      try await runBlocking {
        try socket.write(framed(cancellation))
      }
      try await waitUntil { await cancellationProbe.wasCancelled }

      let ping = try jsonData([
        "jsonrpc": "2.0",
        "id": 42,
        "method": "ping",
      ])
      let responseID = try await runBlocking {
        try socket.write(framed(ping))
        return try decodeObject(socket.readFrame())["id"] as? Int
      }
      #expect((responseID) == (42))
    } catch {
      await server.stop()
      throw error
    }

    await server.stop()
  }

  @Test
  func testDisconnectRemovesConnectionState() async throws {
    let fixture = try SocketFixture()
    let server = makeServer(configuration: fixture.configuration)
    try await server.start()

    let transport = GatewaySocketTransport(configuration: fixture.configuration)
    try await transport.connect()
    try await waitUntil { await server.connectionCount() == 1 }
    await transport.disconnect()
    try await waitUntil { await server.connectionCount() == 0 }

    await server.stop()
  }

  @Test
  func testReceiveAfterPeerClosureReturnsTerminalErrorInsteadOfSpinning() async throws {
    let fixture = try SocketFixture()
    let server = makeServer(configuration: fixture.configuration)
    try await server.start()

    let transport = GatewaySocketTransport(configuration: fixture.configuration)
    try await transport.connect()
    let initialStream = await transport.receive()
    await server.stop()

    var initialIterator = initialStream.makeAsyncIterator()
    _ = try? await initialIterator.next()

    let terminalStream = await transport.receive()
    var terminalIterator = terminalStream.makeAsyncIterator()
    await #expect(throws: (any Error).self) {
      _ = try await terminalIterator.next()
    }

    await transport.disconnect()
  }

  @Test
  func testRecoversOwnedStaleSocketButRefusesActiveListener() async throws {
    let fixture = try SocketFixture(createDirectory: true)
    try createStaleUnixSocket(at: fixture.configuration.socketURL.path)
    #expect(FileManager.default.fileExists(atPath: fixture.configuration.socketURL.path))

    let server = makeServer(configuration: fixture.configuration)
    try await server.start()
    let replacementStatus = try fileStatus(at: fixture.configuration.socketURL.path)
    #expect((replacementStatus.st_uid) == (getuid()))

    let competingServer = makeServer(configuration: fixture.configuration)
    do {
      try await competingServer.start()
      Issue.record("Expected the active listener to be rejected.")
    } catch {
      #expect(error is GatewaySocketError)
    }

    await server.stop()
  }

  @Test
  func testCreatesPrivateDirectoryAndSocketPermissions() async throws {
    let fixture = try SocketFixture()
    let server = makeServer(configuration: fixture.configuration)
    try await server.start()

    let directoryStatus = try fileStatus(
      at: fixture.configuration.socketURL.deletingLastPathComponent().path
    )
    let socketStatus = try fileStatus(at: fixture.configuration.socketURL.path)
    #expect((directoryStatus.st_uid) == (getuid()))
    #expect((directoryStatus.st_mode & 0o777) == (0o700))
    #expect((socketStatus.st_uid) == (getuid()))
    #expect((socketStatus.st_mode & 0o777) == (0o600))

    await server.stop()
  }

  @Test
  func testBoundedReceiveBufferFailsClosedInsteadOfDroppingMessages() async throws {
    let fixture = try SocketFixture()
    let server = makeServer(configuration: fixture.configuration)
    try await server.start()

    do {
      var clientConfiguration = fixture.configuration
      clientConfiguration.maximumBufferedMessages = 2
      let transport = GatewaySocketTransport(configuration: clientConfiguration)
      try await transport.connect()
      for identifier in 1...32 {
        let ping = try jsonData([
          "jsonrpc": "2.0",
          "id": identifier,
          "method": "ping",
        ])
        try? await transport.send(ping)
      }
      try await Task.sleep(for: .milliseconds(250))

      let stream = await transport.receive()
      var iterator = stream.makeAsyncIterator()
      var observedBackpressure = false
      do {
        while try await iterator.next() != nil {}
      } catch GatewaySocketError.backpressureExceeded(let limit) {
        observedBackpressure = limit == 2
      }
      #expect(observedBackpressure)
      await transport.disconnect()
    } catch {
      await server.stop()
      throw error
    }

    await server.stop()
  }

  @Test
  func testStdioBridgePumpsCompleteOfficialMCPMessagesOverRealSocket() async throws {
    let fixture = try SocketFixture()
    let server = makeServer(configuration: fixture.configuration)
    try await server.start()

    do {
      let inMemory = InMemoryTransport.makePair()
      let socketTransport = GatewaySocketTransport(configuration: fixture.configuration)
      let readyTransport = BridgeReadyTransport(wrapping: inMemory.server)
      let bridge = Task {
        try await GatewayStdioSocketBridge.run(
          stdioTransport: readyTransport,
          socketTransport: socketTransport
        )
      }
      try await readyTransport.waitUntilConnected()
      try await inMemory.client.connect()

      let ping = try jsonData([
        "jsonrpc": "2.0",
        "id": 91,
        "method": "ping",
      ])
      try await inMemory.client.send(ping)
      let responses = await inMemory.client.receive()
      var iterator = responses.makeAsyncIterator()
      let nextResponse = try await iterator.next()
      let responseData = try #require(nextResponse)
      let response = try decodeObject(responseData)
      #expect((response["id"] as? Int) == (91))

      await inMemory.client.disconnect()
      _ = try await bridge.value
    } catch {
      await server.stop()
      throw error
    }

    await server.stop()
  }

}

private actor BridgeReadyTransport: TransportWrapper {
  nonisolated let wrapped: any Transport
  private let ready = AsyncThrowingStream<Void, any Error>.makeStream()

  init(wrapping wrapped: any Transport) { self.wrapped = wrapped }

  func connect() async throws {
    do {
      try await wrapped.connect()
      ready.continuation.yield(())
      ready.continuation.finish()
    } catch {
      ready.continuation.finish(throwing: error)
      throw error
    }
  }

  func waitUntilConnected() async throws {
    for try await _ in ready.stream { return }
  }
}

private actor CancellationProbe {
  private(set) var wasCancelled = false

  func markCancelled() {
    wasCancelled = true
  }
}

private actor SocketLifecycleGate {
  private(set) var calls = 0
  var entered: Bool { calls > 0 }
  private var released = false
  private var waiters: [CheckedContinuation<Void, Never>] = []

  func wait() async {
    calls += 1
    guard !released else { return }
    await withCheckedContinuation { waiters.append($0) }
  }

  func release() {
    released = true
    let pending = waiters
    waiters.removeAll()
    for waiter in pending { waiter.resume() }
  }
}

private actor SocketShutdownProbe {
  private(set) var count = 0

  func record() {
    count += 1
  }
}

private actor SocketIdentityProbe {
  private(set) var values: [GatewaySocketConnectionIdentity] = []

  func record(_ identity: GatewaySocketConnectionIdentity) {
    values.append(identity)
  }
}

private struct SocketFixture {
  let rootURL: URL
  let configuration: GatewaySocketConfiguration

  init(
    createDirectory: Bool = false,
    maximumBufferedMessages: Int = GatewaySocketConfiguration.defaultBufferedMessages
  ) throws {
    let identifier = UUID().uuidString.prefix(8)
    rootURL = URL(fileURLWithPath: "/tmp/cm-\(identifier)", isDirectory: true)
    if createDirectory {
      try FileManager.default.createDirectory(
        at: rootURL,
        withIntermediateDirectories: true,
        attributes: [.posixPermissions: 0o700]
      )
    }
    configuration = GatewaySocketConfiguration(
      socketURL: rootURL.appendingPathComponent("gateway.sock"),
      maximumBufferedMessages: maximumBufferedMessages
    )
  }
}

private func makeServer(
  configuration: GatewaySocketConfiguration
) -> GatewaySocketServer {
  GatewaySocketServer(configuration: configuration) { _ in
    Server(name: "socket-fixture", version: "1", configuration: .handshake)
  }
}

private func waitUntil(
  timeout: Duration = .seconds(3),
  condition: @escaping @Sendable () async -> Bool
) async throws {
  let clock = ContinuousClock()
  let deadline = clock.now.advanced(by: timeout)
  while clock.now < deadline {
    if await condition() {
      return
    }
    try await Task.sleep(for: .milliseconds(10))
  }
  Issue.record("Timed out waiting for asynchronous socket state.")
  throw SocketTestError.timedOut
}

private enum SocketTestError: Error {
  case timedOut
}

private func jsonData(_ object: [String: Any]) throws -> Data {
  try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
}

private func decodeObject(_ data: Data) throws -> [String: Any] {
  try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
}

private func framed(_ payload: Data) -> Data {
  var length = UInt32(payload.count).bigEndian
  var result = withUnsafeBytes(of: &length) { Data($0) }
  result.append(payload)
  return result
}

private func fileStatus(at path: String) throws -> stat {
  var status = stat()
  guard lstat(path, &status) == 0 else {
    throw GatewaySocketError.ioError(operation: "lstat(\(path))", code: errno)
  }
  return status
}

#if canImport(Darwin)
  private let socketStreamType = SOCK_STREAM
#else
  private let socketStreamType = Int32(SOCK_STREAM.rawValue)
#endif

private func createStaleUnixSocket(at path: String) throws {
  let descriptor = socket(AF_UNIX, socketStreamType, 0)
  guard descriptor >= 0 else {
    throw GatewaySocketError.ioError(operation: "socket", code: errno)
  }
  defer { _ = close(descriptor) }

  var address = try unixSocketAddress(path: path)
  let addressLength = socklen_t(MemoryLayout<sa_family_t>.size + path.utf8.count + 1)
  let result = withUnsafePointer(to: &address) { pointer in
    pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
      #if canImport(Darwin)
        Darwin.bind(descriptor, $0, addressLength)
      #elseif canImport(Glibc)
        Glibc.bind(descriptor, $0, addressLength)
      #elseif canImport(Musl)
        Musl.bind(descriptor, $0, addressLength)
      #endif
    }
  }
  guard result == 0 else {
    throw GatewaySocketError.ioError(operation: "bind(\(path))", code: errno)
  }
}

private func runBlocking<T: Sendable>(
  _ operation: @escaping @Sendable () throws -> T
) async throws -> T {
  try await withCheckedThrowingContinuation { continuation in
    Thread.detachNewThread {
      let run = {
        do {
          continuation.resume(returning: try operation())
        } catch {
          continuation.resume(throwing: error)
        }
      }
      #if canImport(Darwin)
        autoreleasepool(invoking: run)
      #else
        run()
      #endif
    }
  }
}

private final class RawUnixSocket: @unchecked Sendable {
  private let descriptor: CInt

  init(path: String) throws {
    descriptor = socket(AF_UNIX, socketStreamType, 0)
    guard descriptor >= 0 else {
      throw GatewaySocketError.ioError(operation: "socket", code: errno)
    }

    var timeout = timeval(tv_sec: 3, tv_usec: 0)
    _ = withUnsafePointer(to: &timeout) {
      setsockopt(
        descriptor,
        SOL_SOCKET,
        SO_RCVTIMEO,
        $0,
        socklen_t(MemoryLayout<timeval>.size)
      )
    }

    var address = try unixSocketAddress(path: path)
    let addressLength = socklen_t(MemoryLayout<sa_family_t>.size + path.utf8.count + 1)
    let result = withUnsafePointer(to: &address) { pointer in
      pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        #if canImport(Darwin)
          Darwin.connect(descriptor, $0, addressLength)
        #elseif canImport(Glibc)
          Glibc.connect(descriptor, $0, addressLength)
        #elseif canImport(Musl)
          Musl.connect(descriptor, $0, addressLength)
        #endif
      }
    }
    guard result == 0 else {
      let code = errno
      _ = close(descriptor)
      throw GatewaySocketError.ioError(operation: "connect(\(path))", code: code)
    }
  }

  deinit {
    _ = close(descriptor)
  }

  func write(_ data: Data) throws {
    var remaining = data
    while !remaining.isEmpty {
      let count = remaining.withUnsafeBytes {
        #if canImport(Darwin)
          Darwin.write(descriptor, $0.baseAddress, $0.count)
        #elseif canImport(Glibc)
          Glibc.write(descriptor, $0.baseAddress, $0.count)
        #elseif canImport(Musl)
          Musl.write(descriptor, $0.baseAddress, $0.count)
        #endif
      }
      guard count > 0 else {
        throw GatewaySocketError.ioError(operation: "write", code: errno)
      }
      remaining.removeFirst(count)
    }
  }

  func readFrame() throws -> Data {
    let header = try readExactly(MemoryLayout<UInt32>.size)
    let length = header.withUnsafeBytes { bytes in
      UInt32(bigEndian: bytes.loadUnaligned(as: UInt32.self))
    }
    return try readExactly(Int(length))
  }

  private func readExactly(_ count: Int) throws -> Data {
    var result = Data()
    result.reserveCapacity(count)
    while result.count < count {
      var buffer = [UInt8](repeating: 0, count: count - result.count)
      #if canImport(Darwin)
        let bytesRead = Darwin.read(descriptor, &buffer, buffer.count)
      #elseif canImport(Glibc)
        let bytesRead = Glibc.read(descriptor, &buffer, buffer.count)
      #elseif canImport(Musl)
        let bytesRead = Musl.read(descriptor, &buffer, buffer.count)
      #endif
      guard bytesRead > 0 else {
        throw GatewaySocketError.ioError(operation: "read", code: errno)
      }
      result.append(contentsOf: buffer.prefix(bytesRead))
    }
    return result
  }
}

private func unixSocketAddress(path: String) throws -> sockaddr_un {
  var address = sockaddr_un()
  address.sun_family = sa_family_t(AF_UNIX)
  let bytes = Array(path.utf8)
  let maximum = MemoryLayout.size(ofValue: address.sun_path) - 1
  guard bytes.count <= maximum else {
    throw GatewaySocketError.invalidConfiguration(
      "socket path exceeds \(maximum) UTF-8 bytes"
    )
  }
  withUnsafeMutableBytes(of: &address.sun_path) { destination in
    destination.initializeMemory(as: UInt8.self, repeating: 0)
    destination.copyBytes(from: bytes)
  }
  return address
}

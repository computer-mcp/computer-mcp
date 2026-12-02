import ComputerMCPTestSupport
import Foundation
import NIOConcurrencyHelpers
import NIOCore
import NIOHTTP1
import NIOPosix
import Testing

@testable import ComputerMCPConfiguration
@testable import ComputerMCPCore
@testable import ComputerMCPGateway
@testable import ComputerMCPPlatform

#if os(macOS)
  import ComputerMCPDarwinTestSupport
#endif

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

struct MCPProxySecretStoreTests {
  @Test
  func injectedSecretStoreRetainsNoninteractiveAuthentication() async throws {
    let requests = NIOLockedValueBox(0)
    let listener = try await ServerBootstrap(group: MultiThreadedEventLoopGroup.singleton)
      .childChannelInitializer { channel in
        channel.pipeline.configureHTTPServerPipeline().flatMap {
          channel.pipeline.addHandler(SecretStoreRequestCounter(requests: requests))
        }
      }.bind(host: "127.0.0.1", port: 0).get()
    defer { listener.close(promise: nil) }
    let port = try #require(listener.localAddress?.port)
    let endpoint = try #require(URL(string: "http://127.0.0.1:\(port)/mcp"))
    let authentication = MCPHTTPAuthentication(
      endpoint: endpoint.absoluteString, keychainAccount: "mcp.fixture")
    let store = RecordingSecretStore()
    let client = MCPProxyClient(launcher: testExecutionLauncher(), secretStore: store)
    let server = MCPServerConfig(
      id: "remote", transport: .http, url: endpoint.absoluteString, authentication: authentication)
    await #expect(throws: MCPHTTPAuthenticationError.missing) {
      try await BlockingOperationExecutor(label: "gateway-secret-store-test").perform {
        try client.listTools(server: server, context: .empty)
      }
    }
    await client.shutdown()
    #expect(await store.interactions == [.fail])
    #expect(requests.withLockedValue { $0 } == 0)

    // A control request proves the same endpoint was reachable and the counter is active.
    let session = URLSession(configuration: .ephemeral)
    defer { session.invalidateAndCancel() }
    let (_, response) = try await session.data(for: URLRequest(url: endpoint, timeoutInterval: 5))
    #expect((response as? HTTPURLResponse)?.statusCode == 204)
    #expect(requests.withLockedValue { $0 } == 1)
  }
}

private final class SecretStoreRequestCounter: ChannelInboundHandler, Sendable {
  typealias InboundIn = HTTPServerRequestPart
  typealias OutboundOut = HTTPServerResponsePart
  let requests: NIOLockedValueBox<Int>

  init(requests: NIOLockedValueBox<Int>) { self.requests = requests }
  func channelRead(context: ChannelHandlerContext, data: NIOAny) {
    switch unwrapInboundIn(data) {
    case .head:
      requests.withLockedValue { $0 += 1 }
    case .body:
      break
    case .end:
      let head = HTTPResponseHead(
        version: .http1_1, status: .noContent, headers: .init([("Connection", "close")]))
      context.write(wrapOutboundOut(.head(head)), promise: nil)
      let channel = context.channel
      context.writeAndFlush(wrapOutboundOut(.end(nil))).whenComplete { _ in
        channel.close(promise: nil)
      }
    }
  }
}

private actor RecordingSecretStore: SecretStore {
  private(set) var interactions: [KeychainAuthenticationUI] = []
  func setAsynchronously(_ secret: String, for reference: SecretReference) async throws {}
  func valueAsynchronously(
    for reference: SecretReference, authenticationUI: KeychainAuthenticationUI
  ) async throws -> String? {
    interactions.append(authenticationUI)
    return nil
  }
  func containsAsynchronously(
    _ reference: SecretReference, authenticationUI: KeychainAuthenticationUI
  ) async throws -> Bool { false }
  func deleteAsynchronously(_ reference: SecretReference) async throws {}
}

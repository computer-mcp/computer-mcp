import ComputerMCPTestSupport
import ComputerMCPTransport
import Foundation
import NIOConcurrencyHelpers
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
    let endpoint = try #require(URL(string: "https://mcp.invalid/mcp"))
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

    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [SecretStoreRequestSpy.self]
    let transport = MCPHTTPClientTransport(
      endpoint: endpoint, configuration: configuration, streaming: false,
      bearerToken: { try await authentication.bearerToken(from: store) })
    let before = SecretStoreRequestSpy.count
    try await transport.connect()
    await #expect(throws: MCPHTTPAuthenticationError.missing) {
      try await transport.send(Data(#"{"jsonrpc":"2.0","id":1,"method":"initialize"}"#.utf8))
    }
    await transport.disconnect()
    #expect(await store.interactions == [.fail, .fail])
    #expect(SecretStoreRequestSpy.count == before)
  }
}

private final class SecretStoreRequestSpy: URLProtocol, @unchecked Sendable {
  private static let attempts = NIOLockedValueBox(0)
  static var count: Int { attempts.withLockedValue { $0 } }

  override class func canInit(with request: URLRequest) -> Bool {
    attempts.withLockedValue { $0 += 1 }
    return true
  }

  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

  override func startLoading() {
    client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
  }

  override func stopLoading() {}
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

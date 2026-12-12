import ComputerMCPAuthorization
import ComputerMCPConfiguration
import ComputerMCPCore
import Foundation
import NIOHTTP1
import Testing

@testable import ComputerMCPGateway

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

@Suite(.timeLimit(.minutes(1)))
struct TemporaryOAuthHTTPTests {
  @Test func listenerRequiresActivationAndServesAuthenticatedJSONSessions() async throws {
    let database = try GatewayDatabase(inMemory: ())
    let store = EphemeralOAuthStore(tunnelID: "quick", backing: database)
    let configuration = OAuthServerConfiguration(
      tunnelID: "quick", tunnelName: "quick", hostname: "quick.example",
      clientAllowlist: ["client.example"])
    let server = OAuthAuthorizationServer(
      configuration: configuration, store: store,
      identifier: CIMDClientIdentifier(fetcher: TemporaryDocument()))
    let endpoint = TemporaryHTTPEndpoint(id: "quick", accessToken: "fixture-static")
    let managed = GatewayHTTPManagedSessions(
      makeSession: { principal in
        GatewayControlSessionServing(
          base: TemporaryTools(),
          session: GatewayControlSession(
            principalID: principal, profileID: .cloudflareObserve, caller: .cloudflareTunnel))
      }, closeSession: { _ in }, shutdown: {},
      makeOAuthSession: { principal, profile in
        GatewayControlSessionServing(
          base: TemporaryTools(),
          session: GatewayControlSession(
            principalID: principal, profileID: profile, caller: .cloudflareTunnel))
      })
    let runtime = GatewayHTTPRuntime(
      configuration: .init(), source: .managed(managed), host: "127.0.0.1", port: 0,
      publicBaseURL: nil, limits: .init(maxSessions: 1), temporaryEndpoint: endpoint)
    try await runtime.startListening()
    do {
      let port = try #require(await runtime.boundPort())
      #expect(try await send(port, host: "quick.example").response.statusCode == 404)
      let mismatched = OAuthAuthorizationServer(
        configuration: .init(tunnelID: "other", tunnelName: "quick", hostname: "quick.example"),
        store: store)
      await #expect(throws: OAuthError.invalidRequest) {
        try await runtime.activateTemporaryEndpoint(GatewayOAuthHTTP(server: mismatched))
      }
      try await runtime.activateTemporaryEndpoint(GatewayOAuthHTTP(server: server))
      #expect(try await send(port, host: "wrong.example").response.statusCode == 404)
      #expect(
        try await send(port, host: "quick.example", token: "wrong").response.statusCode == 401)
      let verifier = String(repeating: "a", count: 43)
      let pairing = try await server.authorize(
        [
          "response_type": "code", "client_id": "https://client.example/cimd",
          "redirect_uri": "https://client.example/callback", "state": "fixture",
          "code_challenge": OAuthSecret.challenge(verifier), "code_challenge_method": "S256",
          "resource": configuration.resource,
        ], address: "fixture")
      _ = try await server.approve(pairingCode: pairing.request.pairingCode, approver: .localApp)
      guard
        case .redirect(let redirect) = try await server.status(
          statusToken: pairing.statusToken, address: "fixture"),
        let code = URLComponents(string: redirect)?.queryItems?.first(where: { $0.name == "code" })?
          .value
      else { throw OAuthError.invalidGrant }
      let issued = try await server.token(
        [
          "grant_type": "authorization_code", "client_id": "https://client.example/cimd",
          "code": code, "redirect_uri": "https://client.example/callback",
          "code_verifier": verifier,
          "resource": configuration.resource,
        ], address: "fixture")
      // Invalid typed parameters must not consume the single session slot.
      let invalidInitializations = [
        #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":42}}"#,
        #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"capabilities":"invalid"}}"#,
        #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"clientInfo":42}}"#,
      ]
      for body in invalidInitializations {
        let invalid = try await send(port, token: issued.accessToken, body: body)
        #expect(invalid.response.statusCode == 400)
        #expect(invalid.response.value(forHTTPHeaderField: "MCP-Session-Id") == nil)
      }
      #expect(await runtime.activeSessionCount() == 0)
      let defaulted = try await send(
        port, token: issued.accessToken,
        body: #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}"#)
      #expect(defaulted.response.statusCode == 200)
      let defaultedSession = try #require(
        defaulted.response.value(forHTTPHeaderField: "MCP-Session-Id"))
      let defaultedDelete = try await send(
        port, method: "DELETE", token: issued.accessToken, session: defaultedSession)
      #expect(
        defaultedDelete.response.statusCode == 200 || defaultedDelete.response.statusCode == 204)
      #expect(await runtime.activeSessionCount() == 0)
      let initialized = try await send(
        port, token: issued.accessToken,
        body:
          #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25","capabilities":{},"clientInfo":{"name":"fixture","version":"1"}}}"#
      )
      #expect(initialized.response.statusCode == 200)
      #expect(
        initialized.response.value(forHTTPHeaderField: "Content-Type")?.contains("application/json")
          == true)
      let result = try object(initialized.data)
      let capabilities = try #require(
        (result["result"] as? [String: Any])?["capabilities"] as? [String: Any])
      let tools = try #require(capabilities["tools"] as? [String: Any])
      #expect(tools["listChanged"] as? Bool != true)
      let session = try #require(initialized.response.value(forHTTPHeaderField: "MCP-Session-Id"))
      let notification = try await send(
        port, token: issued.accessToken, session: session,
        body: #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#)
      #expect(notification.response.statusCode == 202)
      let list = try await send(
        port, token: issued.accessToken, session: session,
        body: #"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#)
      #expect(list.response.statusCode == 200)
      #expect(String(decoding: list.data, as: UTF8.self).contains("fixture.echo"))
      let call = try await send(
        port, token: issued.accessToken, session: session,
        body:
          #"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"fixture.echo","arguments":{}}}"#
      )
      #expect(call.response.statusCode == 200)
      #expect(String(decoding: call.data, as: UTF8.self).contains("fixture-result"))
      let get = try await send(port, method: "GET", token: issued.accessToken, session: session)
      #expect(get.response.statusCode == 405)
      let deleted = try await send(
        port, method: "DELETE", token: issued.accessToken, session: session)
      #expect(deleted.response.statusCode == 200 || deleted.response.statusCode == 204)
      #expect(await runtime.activeSessionCount() == 0)
      // Static bearer also creates a valid session on this endpoint.
      let staticSession = try await send(
        port, token: "fixture-static",
        body:
          #"{"jsonrpc":"2.0","id":4,"method":"initialize","params":{"protocolVersion":"2025-11-25","capabilities":{},"clientInfo":{"name":"fixture","version":"1"}}}"#
      )
      #expect(staticSession.response.statusCode == 200)
      await runtime.stop()
      #expect(await runtime.activeSessionCount() == 0)
      #expect(endpoint.hostname == nil)
      store.close()
      await #expect(throws: OAuthError.accessDenied) {
        try await server.authenticate(accessToken: issued.accessToken, address: "fixture")
      }
    } catch {
      await runtime.stop()
      store.close()
      throw error
    }
  }

  @Test func stopClosesAdmissionBeforePendingSessionCompletes() async throws {
    let database = try GatewayDatabase(inMemory: ())
    let server = OAuthAuthorizationServer(
      configuration: .init(tunnelID: "quick", tunnelName: "quick", hostname: "quick.example"),
      store: database)
    let endpoint = TemporaryHTTPEndpoint(id: "quick", accessToken: "fixture-static")
    let gate = TemporarySessionGate()
    let managed = GatewayHTTPManagedSessions(
      makeSession: { principal in
        await gate.wait()
        return GatewayControlSessionServing(
          base: TemporaryTools(),
          session: GatewayControlSession(
            principalID: principal, profileID: .cloudflareObserve, caller: .cloudflareTunnel))
      }, closeSession: { _ in }, shutdown: {})
    let runtime = GatewayHTTPRuntime(
      configuration: .init(), source: .managed(managed), host: "127.0.0.1", port: 0,
      publicBaseURL: nil, temporaryEndpoint: endpoint)
    try await runtime.startListening()
    try await runtime.activateTemporaryEndpoint(GatewayOAuthHTTP(server: server))
    let port = try #require(await runtime.boundPort())
    let request = Task {
      try await send(
        port, token: "fixture-static",
        body:
          #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25","capabilities":{},"clientInfo":{"name":"fixture","version":"1"}}}"#
      )
    }
    for _ in 0..<500 {
      if await gate.entered { break }
      try await Task.sleep(for: .milliseconds(10))
    }
    guard await gate.entered else {
      await gate.resume()
      await runtime.stop()
      _ = await request.result
      throw OAuthError.invalidRequest
    }
    let stopping = Task { await runtime.stop() }
    for _ in 0..<100 where endpoint.hostname != nil {
      try await Task.sleep(for: .milliseconds(10))
    }
    #expect(endpoint.hostname == nil)
    await gate.resume()
    let result = await request.result
    if case .success(let response) = result {
      #expect(response.response.value(forHTTPHeaderField: "MCP-Session-Id") == nil)
    }
    await stopping.value
    #expect(await runtime.activeSessionCount() == 0)
  }

  @Test func duplicateHostHeadersAreRejected() throws {
    let database = try GatewayDatabase(inMemory: ())
    let server = OAuthAuthorizationServer(
      configuration: .init(tunnelID: "quick", tunnelName: "quick", hostname: "quick.example"),
      store: database)
    let endpoint = TemporaryHTTPEndpoint(id: "quick", accessToken: "fixture-static")
    try endpoint.activate(GatewayOAuthHTTP(server: server))
    let policy = GatewayHTTPIngressPolicy(
      mcpPath: "/mcp", healthPath: "/health",
      authenticator: HTTPBearerAuthenticator(
        configuration: .init(), accessToken: "fixture-static"), oauth: nil, limits: .v1,
      temporaryEndpoint: endpoint)
    var headers = HTTPHeaders()
    headers.add(name: "Host", value: "quick.example")
    headers.add(name: "host", value: "quick.example")
    let head = HTTPRequestHead(version: .http1_1, method: .POST, uri: "/mcp", headers: headers)
    #expect(policy.rejection(for: head)?.statusCode == 404)
  }

  private func send(
    _ port: Int, method: String = "POST", host: String = "quick.example", token: String? = nil,
    session: String? = nil, body: String = "{}"
  ) async throws -> (data: Data, response: HTTPURLResponse) {
    var request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/mcp")!)
    request.timeoutInterval = 5
    request.httpMethod = method
    request.setValue(host, forHTTPHeaderField: "Host")
    if let token { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
    if let session { request.setValue(session, forHTTPHeaderField: "MCP-Session-Id") }
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
    if method == "POST" { request.httpBody = Data(body.utf8) }
    let urlSession = URLSession(configuration: .ephemeral)
    defer { urlSession.invalidateAndCancel() }
    let (data, response) = try await urlSession.data(for: request)
    return (data, try #require(response as? HTTPURLResponse))
  }
  private func object(_ data: Data) throws -> [String: Any] {
    try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
  }
}

private struct TemporaryDocument: CIMDFetching {
  func fetch(_ url: URL, maxBytes: Int, timeout: TimeInterval) async throws -> Data {
    Data(
      #"{"client_id":"https://client.example/cimd","redirect_uris":["https://client.example/callback"]}"#
        .utf8)
  }
}
private struct TemporaryTools: GatewayToolServing {
  func listTools(context: InvocationContext) throws -> [MCPTool] {
    [.init(name: "fixture.echo", description: "Fixture", inputSchema: .object([:]))]
  }
  func callTool(name: String, arguments: JSONValue?, context: InvocationContext) throws -> JSONValue
  {
    .string("fixture-result")
  }
}

private actor TemporarySessionGate {
  private var resumed = false
  private(set) var entered = false
  private var continuation: CheckedContinuation<Void, Never>?
  func wait() async {
    entered = true
    if !resumed { await withCheckedContinuation { continuation = $0 } }
  }
  func resume() {
    resumed = true
    continuation?.resume()
    continuation = nil
  }
}

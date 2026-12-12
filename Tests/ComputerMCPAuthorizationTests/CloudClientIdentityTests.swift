import Foundation
import Testing

@testable import ComputerMCPAuthorization

private let antigravityID = "https://antigravity.google/oauth/client-metadata.json"
private let antigravityCallback = "https://antigravity.google/oauth-callback"
private let geminiPrefix = "https://accountlinking.google.com/clientidmetadata/user_bound_provider/"
private let redirectPrefix = "https://oauth-redirect.googleusercontent.com/"
private let account = "user_bound_custom-mcp-0123456789abcdef01234567"
private let cloudHosts = ["antigravity.google", "accountlinking.google.com"]

struct CloudClientIdentityTests {
  @Test(arguments: ["0123456789abcdef01234567", "0123456789abcdef01234567-example_com-123"])
  func geminiExactPairAcceptsBothCallbackPaths(suffix: String) async throws {
    let id = geminiPrefix + "user_bound_custom-mcp-" + suffix
    for path in ["r/", "a/"] {
      let redirect = redirectPrefix + path + "user_bound_custom-mcp-" + suffix
      let fetcher = CountedMetadata(clientID: id, redirects: [redirect])
      try await CIMDClientIdentifier(fetcher: fetcher).identify(
        clientID: id, redirectURI: redirect, allowlist: cloudHosts)
      #expect(await fetcher.calls == 1)
    }
  }

  @Test func antigravityExactPairIsAccepted() async throws {
    let fetcher = CountedMetadata(clientID: antigravityID, redirects: [antigravityCallback])
    try await CIMDClientIdentifier(fetcher: fetcher).identify(
      clientID: antigravityID, redirectURI: antigravityCallback, allowlist: cloudHosts)
    #expect(await fetcher.calls == 1)
  }

  @Test func reservedIdentityAliasesAreRejectedBeforeFetch() async {
    let geminiID = geminiPrefix + account
    let geminiCallback = redirectPrefix + "r/" + account
    let pairs: [(String, String)] = [
      (antigravityID, geminiCallback),
      (antigravityID, antigravityCallback + "?x=1"),
      (antigravityID, antigravityCallback + "#fragment"),
      (antigravityID, "https://antigravity.google:443/oauth-callback"),
      (antigravityID, "https://user@antigravity.google/oauth-callback"),
      (antigravityID, "https://antigravity.google/oauth%2Dcallback"),
      (antigravityID, "https://attacker.example/oauth-callback"),
      ("https://ANTIGRAVITY.google/oauth/client-metadata.json", antigravityCallback),
      ("https://antigravity.google:443/oauth/client-metadata.json", antigravityCallback),
      ("https://user@antigravity.google/oauth/client-metadata.json", antigravityCallback),
      (antigravityID + "?x=1", antigravityCallback),
      (antigravityID + "#fragment", antigravityCallback),
      ("https://antigravity.google/oauth/client%2Dmetadata.json", antigravityCallback),
      ("https://antigravity.google/other", "https://antigravity.google/callback"),
      (geminiID, redirectPrefix + "r/" + account + "-other"),
      (geminiID, redirectPrefix + "a/user_bound_custom-mcp-1123456789abcdef01234567"),
      (geminiID, redirectPrefix + "other/" + account),
      (geminiID, geminiCallback + "?x=1"),
      (geminiID, geminiCallback + "#fragment"),
      (geminiID, "https://oauth-redirect.googleusercontent.com:443/r/" + account),
      (geminiID, "https://user@oauth-redirect.googleusercontent.com/r/" + account),
      (geminiID, redirectPrefix + "r/user_bound_custom%2Dmcp-0123456789abcdef01234567"),
      (geminiID, "https://attacker.example/r/" + account),
      (geminiPrefix + "user_bound_custom-mcp-0123456789ABCDEF01234567", geminiCallback),
      (geminiPrefix + "user_bound_custom-mcp-0123456789abcdef0123456", geminiCallback),
      (geminiPrefix + "user_bound_custom-mcp-0123456789abcdef01234567-Example.com", geminiCallback),
      (geminiPrefix + "user_bound_custom-mcp-0123456789abcdef01234567-", geminiCallback),
      (geminiPrefix + account + String(repeating: "a", count: 2048), geminiCallback),
      ("https://accountlinking.google.com/other", "https://accountlinking.google.com/callback"),
    ]
    for (id, redirect) in pairs {
      let fetcher = CountedMetadata(clientID: id, redirects: [redirect])
      await #expect(throws: OAuthError.invalidClient, "\(id) -> \(redirect)") {
        try await CIMDClientIdentifier(fetcher: fetcher).identify(
          clientID: id, redirectURI: redirect, allowlist: cloudHosts)
      }
      #expect(await fetcher.calls == 0, "\(id) -> \(redirect)")
    }
  }

  @Test func exactPairsStillRequireAllowlistAndMatchingMetadata() async throws {
    let redirect = redirectPrefix + "r/" + account
    let id = geminiPrefix + account
    let disallowed = CountedMetadata(clientID: id, redirects: [redirect])
    await #expect(throws: OAuthError.invalidClient) {
      try await CIMDClientIdentifier(fetcher: disallowed).identify(
        clientID: id, redirectURI: redirect, allowlist: ["claude.ai"])
    }
    #expect(await disallowed.calls == 0)
    let wrongID = CountedMetadata(clientID: id + "-other", redirects: [redirect])
    await #expect(throws: OAuthError.invalidClient) {
      try await CIMDClientIdentifier(fetcher: wrongID).identify(
        clientID: id, redirectURI: redirect, allowlist: cloudHosts)
    }
    #expect(await wrongID.calls == 1)
    let wrongRedirect = CountedMetadata(clientID: id, redirects: [redirect + "-other"])
    await #expect(throws: OAuthError.invalidRequest) {
      try await CIMDClientIdentifier(fetcher: wrongRedirect).identify(
        clientID: id, redirectURI: redirect, allowlist: cloudHosts)
    }
    #expect(await wrongRedirect.calls == 1)
  }
}

private actor CountedMetadata: CIMDFetching {
  let clientID: String
  let redirects: [String]
  private(set) var calls = 0

  init(clientID: String, redirects: [String]) {
    self.clientID = clientID
    self.redirects = redirects
  }

  func fetch(_ url: URL, maxBytes: Int, timeout: TimeInterval) async throws -> Data {
    calls += 1
    return try JSONSerialization.data(withJSONObject: [
      "client_id": clientID, "redirect_uris": redirects,
    ])
  }
}

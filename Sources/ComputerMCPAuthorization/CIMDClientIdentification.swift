import Foundation
import NIOCore

/// Fetchers enforce HTTPS, no redirects or ambient credentials, and byte and time bounds.
/// Direct connections pin a public address. An approved proxy resolves the target itself.
package protocol CIMDFetching: Sendable {
  func fetch(_ url: URL, maxBytes: Int, timeout: TimeInterval) async throws -> Data
}

package protocol OAuthClientIdentifying: Sendable {
  func identify(clientID: String, redirectURI: String, allowlist: [String]) async throws
}

package struct CIMDClientIdentifier: OAuthClientIdentifying {
  private let fetcher: any CIMDFetching

  package init(fetcher: any CIMDFetching = URLSessionCIMDFetcher()) { self.fetcher = fetcher }

  private static func metadataURL(clientID: String, allowlist: [String]) throws -> URL {
    guard clientID.utf8.count <= 2_048,
      let components = URLComponents(string: clientID), components.scheme == "https",
      components.user == nil, components.password == nil, components.fragment == nil,
      let host = components.host, !host.isEmpty,
      allowlist.contains(where: { $0.lowercased() == host.lowercased() }),
      !host.lowercased().hasSuffix(".localhost"), host.lowercased() != "localhost",
      let url = components.url
    else { throw OAuthError.invalidClient }
    if let address = try? SocketAddress(
      ipAddress: host.trimmingCharacters(in: CharacterSet(charactersIn: "[]")), port: 443),
      !CIMDAddressPolicy.isPublic(address)
    {
      throw OAuthError.invalidClient
    }
    return url
  }

  /// Google hosts metadata for multiple clients. Bind the account and callback before fetching it.
  /// Other providers use their registered redirect URIs, including the loopback port exception.
  static func pinnedRedirects(clientID: String, url: URL) throws -> [String]? {
    guard let name = url.host else { throw OAuthError.invalidClient }
    let host = name.lowercased()
    if OAuthServerConfiguration.guidedClients.contains(host) {
      // Foundation can hide escapes or normalize IDNA when parsing the original authority.
      let authority = clientID.dropFirst("https://".count).prefix { !"/?#".contains($0) }
      let expected = name + (url.port.map { ":\($0)" } ?? "")
      guard clientID.hasPrefix("https://"), authority.utf8.elementsEqual(expected.utf8) else {
        throw OAuthError.invalidClient
      }
    }
    switch host {
    case OAuthServerConfiguration.antigravityClient:
      guard clientID == "https://antigravity.google/oauth/client-metadata.json" else {
        throw OAuthError.invalidClient
      }
      return ["https://antigravity.google/oauth-callback"]
    case OAuthServerConfiguration.geminiClient:
      let prefix = "https://accountlinking.google.com/clientidmetadata/user_bound_provider/"
      guard clientID.hasPrefix(prefix) else { throw OAuthError.invalidClient }
      let account = clientID.dropFirst(prefix.count)
      guard
        account.wholeMatch(
          of: #/user_bound_custom-mcp-[0-9a-f]{24}(-[a-z0-9][a-z0-9_-]{0,251}[a-z0-9])?/#
        ) != nil
      else { throw OAuthError.invalidClient }
      return ["r", "a"].map { "https://oauth-redirect.googleusercontent.com/\($0)/\(account)" }
    default:
      return nil
    }
  }

  static func authorizedURL(clientID: String, redirectURI: String, allowlist: [String]) throws
    -> URL
  {
    let url = try metadataURL(clientID: clientID, allowlist: allowlist)
    if let redirects = try pinnedRedirects(clientID: clientID, url: url),
      !redirects.contains(redirectURI)
    {
      throw OAuthError.invalidClient
    }
    return url
  }

  package static func clientHost(for grant: OAuthGrant, allowlist: [String]) -> String? {
    guard let url = try? metadataURL(clientID: grant.clientID, allowlist: allowlist),
      let host = url.host?.lowercased()
    else { return nil }
    do {
      if let redirects = try pinnedRedirects(clientID: grant.clientID, url: url),
        !redirects.contains(where: { URL(string: $0)?.host == grant.redirectHost })
      {
        return nil
      }
      return host
    } catch { return nil }
  }

  package func identify(clientID: String, redirectURI: String, allowlist: [String]) async throws {
    let url = try Self.authorizedURL(
      clientID: clientID, redirectURI: redirectURI, allowlist: allowlist)
    let data: Data
    do {
      data = try await fetcher.fetch(
        url, maxBytes: OAuthLimits.metadataMaxBytes,
        timeout: OAuthLimits.metadataTimeout)
    } catch is CancellationError { throw CancellationError() } catch {
      throw OAuthError.invalidClient
    }
    struct Metadata: Decodable {
      let clientID: String
      let redirectURIs: [String]
      enum CodingKeys: String, CodingKey {
        case clientID = "client_id"
        case redirectURIs = "redirect_uris"
      }
    }
    guard data.count <= OAuthLimits.metadataMaxBytes,
      let document = try? JSONDecoder().decode(Metadata.self, from: data),
      document.clientID == clientID
    else { throw OAuthError.invalidClient }
    guard
      document.redirectURIs.contains(where: { Self.redirectMatches(redirectURI, registered: $0) })
    else { throw OAuthError.invalidRequest }
  }

  package static func redirectMatches(_ requested: String, registered: String) -> Bool {
    guard requested.utf8.count <= 2_048,
      var lhs = URLComponents(string: requested), var rhs = URLComponents(string: registered),
      let host = lhs.host, lhs.user == nil, lhs.password == nil, lhs.fragment == nil,
      lhs.scheme == "https" || (lhs.scheme == "http" && isLoopback(host))
    else { return false }
    if isLoopback(host), rhs.host == host {
      lhs.port = nil
      rhs.port = nil
      return lhs.string == rhs.string
    }
    return requested == registered
  }

  private static func isLoopback(_ host: String) -> Bool {
    ["127.0.0.1", "[::1]", "::1", "localhost"].contains(host.lowercased())
  }
}

package enum CIMDAddressPolicy {
  package static func isPublic(_ address: SocketAddress) -> Bool {
    guard let ip = address.ipAddress else { return false }
    if ip.contains(":") {
      // Global unicast only. Exclude transition mechanisms and special-use space,
      // which can route to private IPv4 destinations.
      let parts = ip.lowercased().split(separator: ":", omittingEmptySubsequences: false)
      guard let first = parts.first.flatMap({ UInt16($0, radix: 16) }),
        (0x2000...0x3fff).contains(first),
        first != 0x2002
      else { return false }
      if first == 0x2001 {
        let second = parts.count > 1 ? UInt16(parts[1], radix: 16) ?? 0 : 0
        return second > 0x01ff && second != 0x0db8
      }
      return true
    }
    let bytes = ip.split(separator: ".").compactMap { UInt8($0) }
    guard bytes.count == 4 else { return false }
    let a = bytes[0]
    let b = bytes[1]
    let c = bytes[2]
    if a == 0 || a == 10 || a == 127 || a >= 224 { return false }
    if a == 100 && (64...127).contains(b) { return false }
    if a == 169 && b == 254 { return false }
    if a == 172 && (16...31).contains(b) { return false }
    if a == 192 && (b == 168 || b == 0 || (b == 88 && c == 99)) { return false }
    if a == 198 && (b == 18 || b == 19 || (b == 51 && c == 100)) { return false }
    if a == 203 && b == 0 && c == 113 { return false }
    return true
  }
}

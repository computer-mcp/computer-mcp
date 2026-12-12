import ComputerMCPAuthorization
import Foundation

/// One listener binds loopback before its public name is known. Its request-head parser
/// and its session actor share this single-use publication point.
package final class TemporaryHTTPEndpoint: @unchecked Sendable {
  private enum State {
    case waiting
    case serving(GatewayOAuthHTTP)
    case closed
  }

  private let lock = NSLock()
  private var state: State = .waiting
  package let id: String
  let credential: HTTPAccessTokenCredential

  package init(id: String, accessToken: String) {
    self.id = id
    self.credential = HTTPAccessTokenCredential(token: accessToken)
  }

  var oauth: GatewayOAuthHTTP? {
    lock.withLock {
      guard case .serving(let oauth) = state else { return nil }
      return oauth
    }
  }

  var hostname: String? { oauth?.server.configuration.hostname }
  var origin: String? { oauth?.server.configuration.issuer }

  func activate(_ oauth: GatewayOAuthHTTP) throws {
    try lock.withLock {
      guard case .waiting = state, let config = try oauth.enabledConfiguration(),
        config.tunnelID == id, !config.hostname.isEmpty
      else { throw OAuthError.invalidRequest }
      state = .serving(oauth)
    }
  }

  func accepts(host: String?) -> Bool {
    guard let host, let hostname else { return false }
    return host.lowercased() == hostname.lowercased()
  }

  package func close() {
    lock.withLock { state = .closed }
    credential.replace(with: nil)
  }
}

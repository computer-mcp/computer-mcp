import CFNetwork
import ComputerMCPPlatformDarwin
import Foundation

package func loopbackProxyConfiguration(port: Int, socks: Bool) throws
  -> @Sendable (URLSessionConfiguration) -> Void
{
  let route = try SystemNetworkProxyResolver.firstRoute(in: [
    [
      kCFProxyTypeKey as String: (socks ? kCFProxyTypeSOCKS : kCFProxyTypeHTTPS) as String,
      kCFProxyHostNameKey as String: "127.0.0.1",
      kCFProxyPortNumberKey as String: port,
    ]
  ])
  guard case .proxy(let configure) = route else { throw URLError(.badURL) }
  return configure
}

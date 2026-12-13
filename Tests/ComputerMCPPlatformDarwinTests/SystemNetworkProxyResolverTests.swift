import CFNetwork
import ComputerMCPCore
import Foundation
import Testing

@testable import ComputerMCPPlatformDarwin

struct SystemNetworkProxyResolverTests {
  private let type = kCFProxyTypeKey as String
  private let host = kCFProxyHostNameKey as String
  private let port = kCFProxyPortNumberKey as String

  @Test func firstRouteIsAuthoritativeAndRejectsUnsupportedEntries() throws {
    let direct = [type: kCFProxyTypeNone as String]
    let proxy: [String: Any] = [
      type: kCFProxyTypeHTTPS as String, host: "127.0.0.1", port: 8080,
    ]
    if case .direct = try SystemNetworkProxyResolver.firstRoute(in: [direct, proxy]) {
    } else {
      Issue.record("Expected the first DIRECT route")
    }
    for proxyType in [kCFProxyTypeHTTP, kCFProxyTypeHTTPS, kCFProxyTypeSOCKS] {
      var entry = proxy
      entry[type] = proxyType as String
      if case .proxy = try SystemNetworkProxyResolver.firstRoute(in: [entry, direct]) {
      } else {
        Issue.record("Expected the first proxy route")
      }
    }
    let invalid: [[String: Any]] = [
      [:], [type: kCFProxyTypeAutoConfigurationURL as String],
      [type: kCFProxyTypeHTTPS as String, host: "proxy.example", port: 0],
      [type: kCFProxyTypeHTTPS as String, host: "user@proxy.example", port: 8080],
      [type: kCFProxyTypeHTTPS as String, host: "proxy.example", port: true],
      [
        type: kCFProxyTypeHTTPS as String, host: "proxy.example", port: 8080,
        kCFProxyUsernameKey as String: "user",
      ],
      [type: kCFProxyTypeNone as String, host: "proxy.example"],
    ]
    for entry in invalid {
      #expect(throws: (any Error).self) {
        try SystemNetworkProxyResolver.firstRoute(in: [entry, direct])
      }
    }
    #expect(throws: (any Error).self) {
      try SystemNetworkProxyResolver.firstRoute(in: [])
    }
  }

  @Test func settingsRejectPACAndMalformedEnabledProxy() throws {
    let url = try #require(URL(string: "https://antigravity.google/oauth/client-metadata.json"))
    for settings: [String: Any] in [
      ["ProxyAutoConfigEnable": 1], ["ProxyAutoDiscoveryEnable": 1],
      ["HTTPSEnable": 1, "HTTPSProxy": "proxy.example"],
      ["SOCKSEnable": 1, "SOCKSProxy": "bad host", "SOCKSPort": 1080],
    ] {
      #expect(throws: (any Error).self) {
        try SystemNetworkProxyResolver.route(for: url, settings: settings)
      }
    }
    if case .direct = try SystemNetworkProxyResolver.route(for: url, settings: [:]) {
    } else {
      Issue.record("Expected direct route for empty settings")
    }
  }
}

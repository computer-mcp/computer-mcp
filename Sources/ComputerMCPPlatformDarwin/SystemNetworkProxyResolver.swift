import CFNetwork
import ComputerMCPCore
import Foundation
import Network
import SystemConfiguration

package struct SystemNetworkProxyResolver: Sendable {
  package init() {}

  package func proxySettings() -> [String: Any] {
    SCDynamicStoreCopyProxies(nil) as? [String: Any] ?? [:]
  }

  package func route(for url: URL) throws -> NetworkProxyPolicy.Route {
    guard
      let settings = CFNetworkCopySystemProxySettings()?.takeRetainedValue()
        as? [String: Any]
    else { throw URLError(.cannotLoadFromNetwork) }
    return try Self.route(for: url, settings: settings)
  }

  package static func route(for url: URL, settings: [String: Any]) throws
    -> NetworkProxyPolicy.Route
  {
    // CFNetwork can report DIRECT for incomplete settings or synthesize missing ports.
    for key in ["ProxyAutoConfigEnable", "ProxyAutoDiscoveryEnable"] {
      if let flag = settings[key], flag as? Int != 0 { throw URLError(.unsupportedURL) }
    }
    for kind in ["HTTPS", "SOCKS"] {
      guard let flag = settings[kind + "Enable"], flag as? Int != 0 else { continue }
      guard flag as? Int == 1, let host = settings[kind + "Proxy"] as? String,
        validHost(host), port(settings[kind + "Port"]) != nil
      else { throw URLError(.badURL) }
      break
    }
    let routes =
      CFNetworkCopyProxiesForURL(url as CFURL, settings as CFDictionary)
      .takeRetainedValue() as NSArray
    return try firstRoute(in: routes)
  }

  package static func firstRoute(in routes: NSArray) throws -> NetworkProxyPolicy.Route {
    guard let first = routes.firstObject as? [String: Any],
      let type = first[kCFProxyTypeKey as String] as? String,
      first[kCFProxyUsernameKey as String] == nil, first[kCFProxyPasswordKey as String] == nil,
      first[kCFProxyAutoConfigurationURLKey as String] == nil,
      first[kCFProxyAutoConfigurationJavaScriptKey as String] == nil
    else { throw URLError(.badURL) }
    if type == kCFProxyTypeNone as String {
      guard first.count == 1 else { throw URLError(.badURL) }
      return .direct
    }
    guard let host = first[kCFProxyHostNameKey as String] as? String, validHost(host),
      let port = port(first[kCFProxyPortNumberKey as String])
    else { throw URLError(.badURL) }
    let endpoint = NWEndpoint.hostPort(host: .init(host), port: port)
    var proxy: ProxyConfiguration
    if type == kCFProxyTypeHTTP as String || type == kCFProxyTypeHTTPS as String {
      // CFNetwork's HTTPS type denotes a CONNECT tunnel for an HTTPS destination.
      proxy = ProxyConfiguration(httpCONNECTProxy: endpoint)
    } else if type == kCFProxyTypeSOCKS as String {
      proxy = ProxyConfiguration(socksv5Proxy: endpoint)
    } else {
      throw URLError(.unsupportedURL)
    }
    proxy.allowFailover = false
    return .proxy { [proxy] configuration in configuration.proxyConfigurations = [proxy] }
  }

  private static func port(_ value: Any?) -> NWEndpoint.Port? {
    guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
      !CFNumberIsFloatType(number), let raw = UInt16(exactly: number), raw > 0
    else { return nil }
    return NWEndpoint.Port(rawValue: raw)
  }

  private static func validHost(_ host: String) -> Bool {
    guard (1...253).contains(host.utf8.count), !host.contains("%"), !host.contains("\0") else {
      return false
    }
    if IPv4Address(host) != nil || IPv6Address(host) != nil { return true }
    guard host.contains(where: { $0 != "." && !$0.isNumber }) else { return false }
    return host.split(separator: ".", omittingEmptySubsequences: false).allSatisfy {
      $0.wholeMatch(of: #/[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?/#) != nil
    }
  }
}

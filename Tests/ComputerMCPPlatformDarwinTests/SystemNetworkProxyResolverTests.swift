import CFNetwork
import ComputerMCPCore
import Foundation
import NIOCore
import NIOPosix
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

  @Test func realResolverProxySupportsCancellationDuringDownload() async throws {
    let group = MultiThreadedEventLoopGroup(numberOfThreads: 1)
    let proxy = ProxyWireObservations()
    let listener = try await ServerBootstrap(group: group).childChannelInitializer { channel in
      channel.pipeline.addHandler(StalledProxy(observations: proxy))
    }.bind(host: "127.0.0.1", port: 0).get()
    do {
      let proxyPort = try #require(listener.localAddress?.port)
      let route = try SystemNetworkProxyResolver.firstRoute(in: [
        [
          type: kCFProxyTypeHTTPS as String, host: "127.0.0.1", port: proxyPort,
        ], [type: kCFProxyTypeNone as String],
      ])
      guard case .proxy(let configure) = route else {
        Issue.record("Expected proxy route")
        try await listener.close()
        try await group.shutdownGracefully()
        return
      }
      let configuration = URLSessionConfiguration.ephemeral
      configure(configuration)
      configuration.timeoutIntervalForRequest = 2
      let session = URLSession(configuration: configuration)
      defer { session.invalidateAndCancel() }
      let url = try #require(URL(string: "https://proxy-test.invalid/metadata"))
      let request = Task { try await session.data(from: url) }
      for _ in 0..<100 where !proxy.request.contains("\r\n") {
        try await Task.sleep(for: .milliseconds(10))
      }
      #expect(proxy.request.contains("CONNECT proxy-test.invalid:443 HTTP/1.1"))
      request.cancel()
      await #expect(throws: (any Error).self) { try await request.value }
      proxy.close()
      try await listener.close()
      try await group.shutdownGracefully()
    } catch {
      proxy.close()
      try? await listener.close()
      try? await group.shutdownGracefully()
      throw error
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

private final class ProxyWireObservations: @unchecked Sendable {
  private let lock = NSLock()
  private var received = ""
  private var channel: Channel?
  var request: String { lock.withLock { received } }
  func record(_ request: String, channel: Channel) {
    lock.withLock {
      received += request
      self.channel = channel
    }
  }
  func close() { lock.withLock { channel }?.close(promise: nil) }
}

private final class StalledProxy: ChannelInboundHandler, Sendable {
  typealias InboundIn = ByteBuffer
  let observations: ProxyWireObservations
  init(observations: ProxyWireObservations) { self.observations = observations }
  func channelRead(context: ChannelHandlerContext, data: NIOAny) {
    let input = unwrapInboundIn(data)
    if let request = input.getString(at: input.readerIndex, length: input.readableBytes) {
      observations.record(request, channel: context.channel)
    }
  }
}

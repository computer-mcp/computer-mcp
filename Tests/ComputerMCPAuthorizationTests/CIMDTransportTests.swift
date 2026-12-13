import ComputerMCPCore
import Foundation
import NIOCore
import NIOPosix
import Testing

@testable import ComputerMCPAuthorization

#if os(macOS)
  import Network
#endif

struct CIMDTransportTests {
  #if os(macOS)
    @Test func proxyPolicyIsReadForEachEligibleRequestAndCustomHostsStayDirect() async throws {
      let state = CIMDProxyState()
      let policy = NetworkProxyPolicy(
        isEnabled: { state.enabled },
        resolve: { _ in
          state.recordRoute()
          throw OAuthError.invalidClient
        })
      let fetcher = URLSessionCIMDFetcher(networkProxy: policy) { _, _ in
        state.recordDNS()
        throw OAuthError.invalidClient
      }
      let builtin = try #require(
        URL(string: "https://antigravity.google/oauth/client-metadata.json"))
      let custom = try #require(URL(string: "https://custom.example:8443/metadata"))
      for _ in 0..<2 {
        await #expect(throws: (any Error).self) {
          try await fetcher.fetch(builtin, maxBytes: 1024, timeout: 1)
        }
        state.enabled = true
      }
      await #expect(throws: (any Error).self) {
        try await fetcher.fetch(custom, maxBytes: 1024, timeout: 1)
      }
      #expect(state.routes == 1)
      #expect(state.dns == 2)
    }

    @Test func invalidBuiltinMetadataDoesNotResolveProxyOrDNS() async throws {
      let state = CIMDProxyState()
      state.enabled = true
      let fetcher = URLSessionCIMDFetcher(
        networkProxy: NetworkProxyPolicy(
          isEnabled: { state.enabled },
          resolve: { _ in
            state.recordRoute()
            throw OAuthError.invalidClient
          })
      ) { _, _ in
        state.recordDNS()
        throw OAuthError.invalidClient
      }
      let url = try #require(URL(string: "https://antigravity.google/other"))
      await #expect(throws: (any Error).self) {
        try await fetcher.fetch(url, maxBytes: 1024, timeout: 1)
      }
      #expect(state.routes == 0 && state.dns == 0)
    }

    @Test func explicitDirectUsesPinnedResolution() async throws {
      let state = CIMDProxyState()
      let fetcher = URLSessionCIMDFetcher(
        networkProxy: NetworkProxyPolicy(
          isEnabled: { true },
          resolve: { _ in
            state.recordRoute()
            return .direct
          })
      ) { _, _ in
        state.recordDNS()
        throw OAuthError.invalidClient
      }
      let url = try #require(URL(string: "https://antigravity.google/oauth/client-metadata.json"))
      await #expect(throws: (any Error).self) {
        try await fetcher.fetch(url, maxBytes: 1024, timeout: 1)
      }
      #expect(state.routes == 1 && state.dns == 1)
    }

    @Test func cancellationAndDeadlineInterruptSlowRouteLookup() async throws {
      let url = try #require(URL(string: "https://antigravity.google/oauth/client-metadata.json"))
      for cancel in [true, false] {
        let started = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        let returning = DispatchSemaphore(value: 0)
        let dnsCalled = DispatchSemaphore(value: 0)
        let fetcher = URLSessionCIMDFetcher(
          networkProxy: NetworkProxyPolicy(
            isEnabled: { true },
            resolve: { _ in
              started.signal()
              release.wait()
              returning.signal()
              return .direct
            })
        ) { _, _ in
          dnsCalled.signal()
          throw OAuthError.invalidClient
        }
        let task = Task { try await fetcher.fetch(url, maxBytes: 1024, timeout: cancel ? 2 : 0.1) }
        defer {
          task.cancel()
          release.signal()
        }
        try #require(waitForSignal(started))
        if cancel {
          task.cancel()
          await #expect(throws: CancellationError.self) { try await task.value }
        } else {
          await #expect(throws: OAuthError.invalidClient) { try await task.value }
        }
        release.signal()
        try #require(waitForSignal(returning))
        #expect(!waitForSignal(dnsCalled))
      }
    }

    @Test(arguments: [false, true])
    func realProxyUsesHostnameAndDoesNotFallBack(socks: Bool) async throws {
      let group = MultiThreadedEventLoopGroup(numberOfThreads: 1)
      let state = CIMDProxyState()
      let listener = try await ServerBootstrap(group: group).childChannelInitializer { channel in
        channel.pipeline.addHandler(RecordingProxy(state: state, socks: socks))
      }.bind(host: "127.0.0.1", port: 0).get()
      do {
        let port = try #require(listener.localAddress?.port)
        let endpoint = NWEndpoint.hostPort(
          host: "127.0.0.1", port: NWEndpoint.Port(rawValue: UInt16(port))!)
        var proxy =
          socks
          ? ProxyConfiguration(socksv5Proxy: endpoint)
          : ProxyConfiguration(httpCONNECTProxy: endpoint)
        proxy.allowFailover = false
        let selectedProxy = proxy
        let fetcher = URLSessionCIMDFetcher(
          networkProxy: NetworkProxyPolicy(
            isEnabled: { true },
            resolve: { _ in
              .proxy { $0.proxyConfigurations = [selectedProxy] }
            })
        ) { _, _ in
          state.recordDNS()
          throw OAuthError.invalidClient
        }
        let url = try #require(URL(string: "https://antigravity.google/oauth/client-metadata.json"))
        await #expect(throws: (any Error).self) {
          try await fetcher.fetch(url, maxBytes: 1024, timeout: 3)
        }
        #expect(
          state.proxyRequest.contains(
            socks ? "antigravity.google" : "CONNECT antigravity.google:443 HTTP/1.1"))
        #expect(state.dns == 0)
        try await listener.close()
        try await group.shutdownGracefully()
      } catch {
        try? await listener.close()
        try? await group.shutdownGracefully()
        throw error
      }
    }

    @Test func realFetcherRejectsAllowlistedLocalhostWithoutConnecting() async throws {
      let group = MultiThreadedEventLoopGroup(numberOfThreads: 1)
      let connections = CIMDConnectionCount()
      let listener: Channel
      do {
        listener = try await ServerBootstrap(group: group).childChannelInitializer { channel in
          connections.connected()
          return channel.pipeline.addHandler(LocalCIMDDocument())
        }.bind(host: "localhost", port: 0).get()
      } catch {
        try? await group.shutdownGracefully()
        throw error
      }
      do {
        let port = try #require(listener.localAddress?.port)
        let url = try #require(URL(string: "https://localhost:\(port)/metadata"))
        let fetcher = URLSessionCIMDFetcher()
        let identifier = CIMDClientIdentifier(fetcher: fetcher)
        await #expect(throws: OAuthError.invalidClient) {
          try await identifier.identify(
            clientID: url.absoluteString, redirectURI: "https://consumer.example/callback",
            allowlist: ["localhost"])
        }
        // Exercise DNS/public-address validation in the real adapter too, beyond
        // the identifier's lexical localhost rejection.
        await #expect(throws: OAuthError.invalidClient) {
          try await fetcher.fetch(
            url, maxBytes: OAuthLimits.metadataMaxBytes, timeout: OAuthLimits.metadataTimeout)
        }
        try await listener.close()
        try await group.shutdownGracefully()
        #expect(connections.count == 0)
      } catch {
        try? await listener.close()
        try? await group.shutdownGracefully()
        throw error
      }
    }
  #else
    @Test func networkAdapterFailsBeforeSendingOnLinux() async throws {
      await #expect(throws: OAuthError.networkUnavailable) {
        try await URLSessionCIMDFetcher().fetch(
          URL(string: "https://localhost/metadata")!, maxBytes: OAuthLimits.metadataMaxBytes,
          timeout: OAuthLimits.metadataTimeout)
      }
    }
  #endif
}

#if os(macOS)
  private func waitForSignal(_ semaphore: DispatchSemaphore) -> Bool {
    semaphore.wait(timeout: .now() + 1) == .success
  }

  private final class CIMDProxyState: @unchecked Sendable {
    private let lock = NSLock()
    private var isEnabled = false
    private var routeCount = 0
    private var dnsCount = 0
    private var request = ""
    var enabled: Bool {
      get { lock.withLock { isEnabled } }
      set { lock.withLock { isEnabled = newValue } }
    }
    var routes: Int { lock.withLock { routeCount } }
    var dns: Int { lock.withLock { dnsCount } }
    var proxyRequest: String { lock.withLock { request } }
    func recordRequest(_ value: String) { lock.withLock { request = value } }
    func recordRoute() { lock.withLock { routeCount += 1 } }
    func recordDNS() { lock.withLock { dnsCount += 1 } }
  }

  private final class RecordingProxy: ChannelInboundHandler, @unchecked Sendable {
    typealias InboundIn = ByteBuffer
    typealias OutboundOut = ByteBuffer
    private let state: CIMDProxyState
    private let socks: Bool
    private var buffer = ByteBuffer()
    private var greeted = false

    init(state: CIMDProxyState, socks: Bool) {
      self.state = state
      self.socks = socks
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
      var input = unwrapInboundIn(data)
      buffer.writeBuffer(&input)
      if socks && !greeted {
        guard buffer.readableBytes >= 2, let count: UInt8 = buffer.getInteger(at: 1),
          buffer.readableBytes >= Int(count) + 2
        else { return }
        buffer.moveReaderIndex(forwardBy: Int(count) + 2)
        greeted = true
        var reply = context.channel.allocator.buffer(capacity: 2)
        reply.writeBytes([5, 0])
        context.writeAndFlush(wrapOutboundOut(reply), promise: nil)
      }
      if socks {
        guard buffer.readableBytes >= 5,
          buffer.getInteger(at: buffer.readerIndex + 3, as: UInt8.self) == 3,
          let count: UInt8 = buffer.getInteger(at: buffer.readerIndex + 4),
          buffer.readableBytes >= 7 + Int(count),
          let hostname = buffer.getString(at: buffer.readerIndex + 5, length: Int(count))
        else { return }
        state.recordRequest(hostname)
      } else {
        guard let request = buffer.getString(at: buffer.readerIndex, length: buffer.readableBytes),
          request.contains("\r\n\r\n")
        else { return }
        state.recordRequest(request)
      }
      context.close(promise: nil)
    }
  }

  private final class CIMDConnectionCount: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    var count: Int { lock.withLock { value } }
    func connected() { lock.withLock { value += 1 } }
  }

  private final class LocalCIMDDocument: ChannelInboundHandler, Sendable {
    typealias InboundIn = ByteBuffer
    typealias OutboundOut = ByteBuffer
    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
      let port = context.localAddress!.port!
      let document =
        #"{"client_id":"https://localhost:\#(port)/metadata","redirect_uris":["https://consumer.example/callback"]}"#
      var response = context.channel.allocator.buffer(capacity: document.utf8.count + 128)
      response.writeString(
        "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: \(document.utf8.count)\r\nConnection: close\r\n\r\n"
          + document)
      let channel = context.channel
      context.writeAndFlush(wrapOutboundOut(response)).whenComplete { _ in
        channel.close(promise: nil)
      }
    }
  }
#endif

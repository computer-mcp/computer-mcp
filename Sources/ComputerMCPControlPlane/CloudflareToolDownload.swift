import ComputerMCPTunnels
import Foundation

/// Only public, pinned artifacts are downloaded. A signed asset URL never leaves this request.
enum CloudflareToolDownload {
  static func fetch(_ asset: CloudflareToolReleases.Asset) async throws -> Data {
    #if os(macOS)
      guard let architecture = CloudflareToolReleases.Architecture.current else {
        throw CloudflareToolError.unsupportedPlatform
      }
      let pins = CloudflareToolReleases(architecture: architecture)
      guard [pins.cloudflared, pins.cf, pins.node].contains(asset) else {
        throw CloudflareToolError.invalidDownload
      }
      let configuration = URLSessionConfiguration.ephemeral
      configuration.httpCookieStorage = nil
      configuration.httpShouldSetCookies = false
      configuration.urlCredentialStorage = nil
      configuration.urlCache = nil
      configuration.timeoutIntervalForRequest = 30
      configuration.timeoutIntervalForResource = 120
      let session = URLSession(configuration: configuration)
      defer { session.invalidateAndCancel() }
      var url = asset.url
      for hop in 0...1 {
        try Task.checkCancellation()
        var request = URLRequest(url: url)
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        let (bytes, raw) = try await session.bytes(for: request, delegate: PublicAssetDelegate())
        defer { bytes.task.cancel() }
        guard let response = raw as? HTTPURLResponse, response.url == url else {
          throw CloudflareToolError.invalidDownload
        }
        if hop == 0, response.statusCode == 302,
          let location = response.value(forHTTPHeaderField: "Location"),
          location.utf8.count <= 16_384, let next = URL(string: location),
          asset.permitsRedirect(to: next)
        {
          url = next
          continue
        }
        let encoding = response.value(forHTTPHeaderField: "Content-Encoding")?.lowercased()
        guard response.statusCode == 200, encoding == nil || encoding == "identity",
          response.expectedContentLength <= asset.byteLimit
        else { throw CloudflareToolError.invalidDownload }
        var data = Data()
        if response.expectedContentLength > 0 {
          data.reserveCapacity(Int(response.expectedContentLength))
        }
        for try await byte in bytes {
          guard data.count < asset.byteLimit else { throw CloudflareToolError.invalidDownload }
          if data.count.isMultiple(of: 65_536) { try Task.checkCancellation() }
          data.append(byte)
        }
        return data
      }
      throw CloudflareToolError.invalidDownload
    #else
      throw CloudflareToolError.unsupportedPlatform
    #endif
  }
}

#if os(macOS)
  private final class PublicAssetDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(
      _ session: URLSession, task: URLSessionTask,
      willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
      completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
      completionHandler(nil)
    }

    func urlSession(
      _ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
      completionHandler:
        @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
      let serverTrust =
        challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust
      completionHandler(serverTrust ? .performDefaultHandling : .cancelAuthenticationChallenge, nil)
    }
  }
#endif

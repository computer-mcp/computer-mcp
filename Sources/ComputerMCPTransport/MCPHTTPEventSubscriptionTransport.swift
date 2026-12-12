import Foundation
import Logging
import MCP

/// Keeps one catalog invalidation until the HTTP client's first GET event subscription.
/// Later stream reconnections use the underlying transport's event IDs and replay store.
package actor MCPHTTPEventSubscriptionTransport: TransportWrapper {
  package nonisolated let logger: Logger
  package nonisolated let wrapped: any Transport
  private var subscribed = false
  private var disconnected = false
  private var pendingCatalogChange: (data: Data, options: TransportSendOptions)?

  package init(
    wrapping underlying: any Transport,
    logger: Logger = Logger(label: "computer-mcp.http-event-subscription")
  ) {
    self.wrapped = underlying
    self.logger = logger
  }

  package func disconnect() async {
    disconnected = true
    pendingCatalogChange = nil
    await wrapped.disconnect()
  }

  package func send(_ data: Data, options: TransportSendOptions) async throws {
    guard !disconnected else { throw MCPError.connectionClosed }
    if !subscribed, options.relatedRequestID == nil,
      let message = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      message["id"] == nil,
      message["method"] as? String == "notifications/tools/list_changed"
    {
      pendingCatalogChange = (data, options)
      return
    }
    try await wrapped.send(data, options: options)
  }

  package func eventStreamOpened() async throws {
    guard !disconnected else { throw MCPError.connectionClosed }
    subscribed = true
    if let pendingCatalogChange {
      self.pendingCatalogChange = nil
      try await wrapped.send(pendingCatalogChange.data, options: pendingCatalogChange.options)
    }
  }
}

import Foundation

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

package struct NetworkProxyPolicy: Sendable {
  package enum Route: Sendable {
    case direct
    case proxy(@Sendable (URLSessionConfiguration) -> Void)
  }

  package let isEnabled: @Sendable () -> Bool
  package let resolve: @Sendable (URL) throws -> Route

  package init(
    isEnabled: @escaping @Sendable () -> Bool,
    resolve: @escaping @Sendable (URL) throws -> Route
  ) {
    self.isEnabled = isEnabled
    self.resolve = resolve
  }
}

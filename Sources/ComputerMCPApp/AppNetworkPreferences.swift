import Foundation

/// UserDefaults supports concurrent access from settings and metadata requests.
final class AppNetworkPreferences: @unchecked Sendable {
  private static let key = "network.useSystemProxy"
  private let defaults: UserDefaults

  init(defaults: UserDefaults) {
    self.defaults = defaults
  }

  var useSystemProxy: Bool {
    get { defaults.bool(forKey: Self.key) }
    set { defaults.set(newValue, forKey: Self.key) }
  }
}

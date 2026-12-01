import ComputerMCPPersistence
import Foundation

/// Seeds disposable databases with the schema produced by the current migrator.
/// The test opens and writes each private file through the normal durable connection.
package enum GatewayDatabaseFixture {
  private static let schema = Result {
    let directory = try ScopedTemporaryDirectory()
    let file = directory.url.appendingPathComponent("schema.sqlite")
    _ = try GatewayDatabaseConnection(path: file.path)
    return try Data(contentsOf: file)
  }
  private static let provisioning = NSLock()

  package static func open(path: String) throws -> GatewayDatabaseConnection {
    try provisioning.withLock {
      guard !FileManager.default.fileExists(atPath: path) else { return }
      try schema.get().write(to: URL(fileURLWithPath: path), options: .atomic)
    }
    return try GatewayDatabaseConnection(path: path)
  }
}

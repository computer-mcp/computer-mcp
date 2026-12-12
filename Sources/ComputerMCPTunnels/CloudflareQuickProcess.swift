import ComputerMCPProcess
import Foundation
import Synchronization

package final class CloudflareQuickProcess: Sendable {
  package let publicURL: URL
  package var isRunning: Bool { process.isRunning }
  package var processIdentifier: Int32 { process.processIdentifier }

  private let process: ManagedServiceProcess
  private let reader: ProcessOutputReader
  private let stopping = Mutex<Task<Void, Never>?>(nil)

  private init(publicURL: URL, process: ManagedServiceProcess, reader: ProcessOutputReader) {
    self.publicURL = publicURL
    self.process = process
    self.reader = reader
  }

  /// The owner keeps the fresh private directory alive until startup fails or stop returns.
  package static func start(
    launcher: ExecutionLauncher, executable: String, originPort: Int, directory: URL,
    onExit: @escaping @Sendable () -> Void
  ) async throws -> CloudflareQuickProcess {
    try Task.checkCancellation()
    guard (1...65_535).contains(originPort), directory.isFileURL,
      try PreparedExecutionContext.current() == nil
    else { throw CloudflareTunnelError.processLaunchFailed("Invalid Quick Tunnel launch context.") }

    // Both streams share one ordered pipe. Keep draining after discovery without retaining logs.
    let pipe = Pipe()
    let writer = pipe.fileHandleForWriting
    let discovery = Mutex<Discovery?>(Discovery())
    let (ready, signal) = AsyncThrowingStream<URL, Error>.makeStream(
      bufferingPolicy: .bufferingOldest(1))
    let reader = try ProcessOutputReader(
      handle: pipe.fileHandleForReading,
      consume: { data in
        try discovery.withLock { parser in
          guard let url = try parser?.consume(data) else { return }
          parser = nil
          signal.yield(url)
          signal.finish()
        }
      },
      onError: { _ in signal.finish(throwing: Discovery.invalid) })
    reader.start()

    // Publish ownership before awaiting readiness, even if cancellation wins the race.
    let launched = Mutex<ManagedServiceProcess?>(nil)
    do {
      let url = try await withThrowingTaskGroup(of: URL.self) { group in
        group.addTask {
          let process = try await launch(
            launcher: launcher, executable: executable, originPort: originPort,
            directory: directory,
            output: writer.fileDescriptor
          ) {
            signal.finish(throwing: exited)
            onExit()
          }
          launched.withLock { $0 = process }
          try writer.close()
          var iterator = ready.makeAsyncIterator()
          guard let url = try await iterator.next() else { throw CancellationError() }
          return url
        }
        group.addTask {
          try await Task.sleep(for: .seconds(30))
          throw CloudflareTunnelError.processLaunchFailed("Quick Tunnel startup timed out.")
        }
        defer { group.cancelAll() }
        return try await group.next()!
      }
      try Task.checkCancellation()
      guard let process = launched.withLock({ $0 }), process.isRunning else { throw exited }
      return CloudflareQuickProcess(publicURL: url, process: process, reader: reader)
    } catch {
      try? writer.close()
      await shutdown(launched.withLock { $0 }, reader: reader).value
      try Task.checkCancellation()
      // The execution backend's errors can include bootstrap diagnostics.
      throw error as? CloudflareTunnelError ?? .processLaunchFailed("Could not start Quick Tunnel.")
    }
  }

  private static let exited = CloudflareTunnelError.processLaunchFailed(
    "Quick Tunnel exited during startup.")

  private static func launch(
    launcher: ExecutionLauncher, executable: String, originPort: Int, directory: URL,
    output: Int32, onExit: @escaping @Sendable () -> Void
  ) async throws -> ManagedServiceProcess {
    try Task.checkCancellation()
    // An isolated HOME alone still permits cloudflared's system-wide config search.
    let config = directory.appendingPathComponent("config.yml")
    try Data("{}\n".utf8).write(to: config, options: .withoutOverwriting)
    let arguments = [
      "tunnel", "--no-autoupdate", "--metrics", "127.0.0.1:0",
      "--url", "http://127.0.0.1:\(originPort)", "--config", config.path,
    ]
    let environment = [
      "HOME": directory.path, "XDG_CONFIG_HOME": directory.path, "TMPDIR": directory.path,
      "PATH": "/usr/bin:/bin",
    ]
    return try await ExecutionAdministration.$current.withValue(
      .init(mode: .fullAccess, environment: try .init(fullAccessVariables: environment))
    ) {
      try await HostCommandEnvironment.$current.withValue(nil) {
        try await ManagedServiceProcess.start(
          launcher: launcher, executable: executable, arguments: arguments, directory: directory,
          environment: environment, output: output, error: output
        ) { _ in onExit() }
      }
    }
  }

  package func stop() async {
    let task = stopping.withLock { current in
      if let current { return current }
      let task = Self.shutdown(process, reader: reader)
      current = task
      return task
    }
    await task.value
  }

  // Cancellation of a caller must not interrupt cleanup or the join of the exit callback.
  private static func shutdown(_ process: ManagedServiceProcess?, reader: ProcessOutputReader)
    -> Task<Void, Never>
  {
    Task {
      await process?.stop()
      await reader.stop(drainRemainingOutput: false)
    }
  }

  struct Discovery {
    private var line: [UInt8] = []
    private var remaining = 262_144
    private var candidate: URL?
    private var registered = false

    /// Validate complete records before publishing a URL. A later chunk can extend a hostname.
    mutating func consume(_ data: Data) throws -> URL? {
      guard data.count <= remaining else { throw Self.invalid }
      remaining -= data.count
      for byte in data {
        if byte == 10 {
          try parseLine()
          line.removeAll(keepingCapacity: true)
        } else {
          guard line.count < 8_192 else { throw Self.invalid }
          line.append(byte)
        }
      }
      return registered && line.isEmpty ? candidate : nil
    }

    static let invalid = CloudflareTunnelError.processLaunchFailed(
      "Invalid Quick Tunnel output.")

    private mutating func parseLine() throws {
      guard !line.isEmpty else { return }
      guard let text = String(bytes: line, encoding: .utf8) else { throw Self.invalid }
      let message =
        text
        .replacing(#/\u{1B}\[[0-9;]*m/#, with: "")
        .trimmingCharacters(in: CharacterSet(charactersIn: " \t\r"))
        .replacing(#/^(?:[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:.+-]+Z?[ \t]+)?INF[ \t]+/#, with: "")
      let registration = #/Registered tunnel connection(?:[ \t]+[A-Za-z0-9_]+=\S+)*/#
      if !message.contains("://"), message.wholeMatch(of: registration) != nil {
        registered = true
        return
      }

      // The service notice and request status mention other links and the bare domain.
      var value = message
      if value.hasPrefix("|"), value.hasSuffix("|"), value.count >= 2 {
        value = value.dropFirst().dropLast().trimmingCharacters(in: .whitespaces)
      }
      guard
        value.hasPrefix("https://") || value.hasPrefix("http://")
          || (value.contains("://") && value.lowercased().contains("trycloudflare"))
      else { return }
      guard
        value.wholeMatch(
          of: #/https://[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.trycloudflare\.com/#) != nil,
        let url = URL(string: value), candidate == nil || candidate == url
      else { throw Self.invalid }
      candidate = url
    }
  }
}

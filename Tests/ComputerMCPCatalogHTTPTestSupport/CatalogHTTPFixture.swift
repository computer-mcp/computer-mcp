import ComputerMCPPlugins
import Foundation
import Testing

package final class CatalogHTTPFixture {
  package let process = Process()
  package let origin: URL
  private let termination = DispatchSemaphore(value: 0)
  private let queuedAt: DispatchTime
  private let workerStartedAt: DispatchTime
  private let launchStartedAt: DispatchTime
  private let launchFinishedAt: DispatchTime
  private let readyAt: DispatchTime

  package static func start(script: String? = nil) async throws -> CatalogHTTPFixture {
    // Process launch and the ready-pipe read are blocking I/O, not cooperative-executor work.
    try await withCheckedThrowingContinuation { continuation in
      let queuedAt = DispatchTime.now()
      DispatchQueue.global(qos: .userInitiated).async {
        let workerStartedAt = DispatchTime.now()
        do {
          let fixture = try CatalogHTTPFixture(
            script: script, queuedAt: queuedAt, workerStartedAt: workerStartedAt)
          continuation.resume(returning: fixture)
        } catch {
          continuation.resume(throwing: error)
        }
      }
    }
  }

  private init(script: String?, queuedAt: DispatchTime, workerStartedAt: DispatchTime) throws {
    self.queuedAt = queuedAt
    self.workerStartedAt = workerStartedAt
    let output = Pipe()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = [
      "python3", "-u", "-c", Self.loopbackServer + "\n" + (script ?? Self.script),
    ]
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    let termination = termination
    process.terminationHandler = { _ in termination.signal() }
    launchStartedAt = .now()
    try process.run()
    launchFinishedAt = .now()
    var line = Data()
    while let byte = try output.fileHandleForReading.read(upToCount: 1), !byte.isEmpty {
      if byte == Data([10]) { break }
      line.append(byte)
      if line.count > 16 { break }
    }
    guard let port = Int(String(decoding: line, as: UTF8.self)), (1...65535).contains(port),
      let url = URL(string: "http://127.0.0.1:\(port)")
    else {
      if process.isRunning { process.terminate() }
      if termination.wait(timeout: .now() + .seconds(5)) != .success {
        Issue.record("Catalog HTTP fixture did not report termination after startup failure.")
      }
      throw PluginCatalogError.invalidResponse
    }
    origin = url
    readyAt = .now()
  }

  package func stop() {
    let stopStartedAt = DispatchTime.now()
    let isRunning = process.isRunning
    let statusCheckedAt = DispatchTime.now()
    if isRunning { process.terminate() }
    let terminateFinishedAt = DispatchTime.now()
    // Async tests may resume on a different thread from Process.run(). Arm
    // completion before launch instead of entering a different thread's run
    // loop after the process's termination notification has already arrived.
    let terminated = termination.wait(timeout: .now() + .seconds(5))
    let stopFinishedAt = DispatchTime.now()
    if terminated != .success {
      Issue.record("Catalog HTTP fixture did not report termination before its cleanup deadline.")
    }
    if stopFinishedAt >= queuedAt + .seconds(2) {
      func milliseconds(_ start: DispatchTime, _ end: DispatchTime) -> UInt64 {
        (end.uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000
      }
      let phases = [
        "queue_ms=\(milliseconds(queuedAt, workerStartedAt))",
        "setup_ms=\(milliseconds(workerStartedAt, launchStartedAt))",
        "launch_ms=\(milliseconds(launchStartedAt, launchFinishedAt))",
        "ready_ms=\(milliseconds(launchFinishedAt, readyAt))",
        "active_ms=\(milliseconds(readyAt, stopStartedAt))",
        "status_ms=\(milliseconds(stopStartedAt, statusCheckedAt))",
        "terminate_ms=\(milliseconds(statusCheckedAt, terminateFinishedAt))",
        "termination_wait_ms=\(milliseconds(terminateFinishedAt, stopFinishedAt))",
      ]
      let message = "CatalogHTTPFixture \(phases.joined(separator: " "))\n"
      try? FileHandle.standardError.write(contentsOf: Data(message.utf8))
    }
  }

  private static let loopbackServer = """
    import http.server, socketserver

    class CatalogLoopbackHTTPServer(http.server.ThreadingHTTPServer):
      def server_bind(self):
        # The bound numeric loopback address is the fixture's server name.
        socketserver.TCPServer.server_bind(self)
        self.server_name, self.server_port = self.server_address[:2]
    """

  private static let script = #"""
    import gzip, http.server, json, os, threading, urllib.parse
    threading.Timer(40, lambda: os._exit(0)).start()
    paths = []
    slow = threading.Event()
    release = threading.Event()
    class Handler(http.server.BaseHTTPRequestHandler):
      def log_message(self, *args): pass
      def do_GET(self):
        url = urllib.parse.urlsplit(self.path)
        path = url.path
        if path != '/stats': paths.append(path)
        if path == '/wait-slow': slow.wait(5)
        body = json.dumps({'headers': dict((k.lower(), v) for k, v in self.headers.items()),
                           'query': urllib.parse.parse_qs(url.query, keep_blank_values=True)}).encode()
        if path == '/stats': body = json.dumps({'paths': paths}).encode()
        if path == '/wait-slow': body = b'{}'
        if path.startswith('/large') or path == '/rate-limit': body = b'x' * 4096
        self.send_response(302 if path == '/redirect' else 429 if path == '/rate-limit' else 401 if path == '/auth' else 200)
        self.send_header('Content-Type', 'application/json')
        self.send_header('Set-Cookie', 'session=server-fixture-cookie')
        if path == '/redirect': self.send_header('Location', '/must-not-be-requested')
        if path == '/rate-limit': self.send_header('Retry-After', '42')
        if path == '/auth': self.send_header('WWW-Authenticate', 'Basic realm="fixture"')
        if path == '/large-gzip':
          body = gzip.compress(body)
          self.send_header('Content-Encoding', 'gzip')
        if path == '/slow': body = b'{}'
        if path != '/large-stream': self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        if path == '/slow':
          self.wfile.flush()
          slow.set()
          release.wait(15)
        try: self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError): pass
    server = CatalogLoopbackHTTPServer(('127.0.0.1', 0), Handler)
    print(server.server_port, flush=True)
    server.serve_forever()
    """#
}

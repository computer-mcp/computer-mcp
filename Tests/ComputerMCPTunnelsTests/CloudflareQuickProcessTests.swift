import ComputerMCPTestSupport
import Foundation
import Testing

@testable import ComputerMCPTunnels

#if os(macOS)
  import ComputerMCPDarwinTestSupport
#endif

@Suite(.serialized)
struct CloudflareQuickDiscoveryTests {
  @Test func discoversOnlyCompleteRegisteredHost() throws {
    var parser = CloudflareQuickProcess.Discovery()
    #expect(
      try parser.consume(
        Data(
          "2026-12-01T12:00:00Z INF Visit https://developers.cloudflare.com\n| https://alpha-123.trycloudflare.com"
            .utf8)) == nil)
    #expect(try parser.consume(Data(" |\n".utf8)) == nil)
    #expect(
      try parser.consume(
        Data("2026-12-01T12:00:00Z INF Registered tunnel connection connIndex=0\n".utf8))?
        .absoluteString == "https://alpha-123.trycloudflare.com")
  }

  @Test func acceptsDuplicateIdenticalHostAndRegistrationBeforeHost() throws {
    var parser = CloudflareQuickProcess.Discovery()
    #expect(try parser.consume(Data("INF Registered tunnel connection connIndex=0\n".utf8)) == nil)
    let output = "| https://one.trycloudflare.com |\n| https://one.trycloudflare.com |\n"
    #expect(try parser.consume(Data(output.utf8))?.host == "one.trycloudflare.com")
  }

  @Test(arguments: [
    "http://one.trycloudflare.com", "https://one.trycloudflare.com.evil.example",
    "https://one.trycloudflare.com/path", "https://one.trycloudflare.com?x=1",
    "https://user@one.trycloudflare.com", "https://one.trycloudflare.com:443",
    "https://one.two.trycloudflare.com", "https://ONE.trycloudflare.com",
    "https://-one.trycloudflare.com", "https://one-.trycloudflare.com",
    "https://one.trycloudflare.com#fragment",
  ])
  func rejectsUntrustedHostRecords(_ record: String) throws {
    var parser = CloudflareQuickProcess.Discovery()
    #expect(throws: (any Error).self) { try parser.consume(Data("\(record)\n".utf8)) }
  }

  @Test func rejectsConflictingHostsAndInvalidOrExcessiveLogs() throws {
    var conflicting = CloudflareQuickProcess.Discovery()
    #expect(throws: (any Error).self) {
      try conflicting.consume(
        Data("https://one.trycloudflare.com\nhttps://two.trycloudflare.com\n".utf8))
    }
    var invalidUTF8 = CloudflareQuickProcess.Discovery()
    #expect(throws: (any Error).self) { try invalidUTF8.consume(Data([0xff, 0x0a])) }
    var longLine = CloudflareQuickProcess.Discovery()
    #expect(throws: (any Error).self) { try longLine.consume(Data(repeating: 65, count: 8_193)) }
    var excessive = CloudflareQuickProcess.Discovery()
    #expect(throws: (any Error).self) { try excessive.consume(Data(repeating: 10, count: 262_145)) }
  }
}

@Suite(.nativeIntegration, .serialized, .timeLimit(.minutes(1)))
struct CloudflareQuickProcessTests {
  @Test func launchesWithIsolatedHomeAndConfigurationAndStops() async throws {
    let fixture = try QuickProcessFixture(
      script: """
        if [ "$1" = version ]; then echo 'cloudflared version 2026.12.0'; exit 0; fi
        [ "$HOME" = "$XDG_CONFIG_HOME" ] && [ "$HOME" = "$TMPDIR" ] || exit 20
        [ "$PATH" = /usr/bin:/bin ] || exit 21
        [ "$1" = tunnel ] && [ "$2" = --no-autoupdate ] && [ "$3" = --metrics ] || exit 22
        [ "$4" = 127.0.0.1:0 ] && [ "$5" = --url ] && [ "$6" = http://127.0.0.1:8765 ] || exit 23
        [ "$7" = --config ] && [ "$8" = "$HOME/config.yml" ] && [ "$(cat "$8")" = '{}' ] || exit 24
        echo '| https://fixture.trycloudflare.com |'
        echo 'INF Registered tunnel connection connIndex=0'
        trap 'exit 0' TERM INT
        while :; do sleep 1; done
        """)
    defer { fixture.remove() }
    let process = try await fixture.start()
    #expect(process.publicURL.absoluteString == "https://fixture.trycloudflare.com")
    #expect(process.isRunning)
    await process.stop()
    await process.stop()
    #expect(!process.isRunning)
  }

  @Test func earlyExitAndCancellationDoNotPublishAConnection() async throws {
    let exited = try QuickProcessFixture(script: "exit 7")
    defer { exited.remove() }
    await #expect(throws: (any Error).self) { try await exited.start() }

    let waiting = try QuickProcessFixture(
      script: """
        trap 'exit 0' TERM INT
        while :; do sleep 1; done
        """)
    defer { waiting.remove() }
    let task = Task { try await waiting.start() }
    task.cancel()
    await #expect(throws: CancellationError.self) { try await task.value }
  }
}

private struct QuickProcessFixture {
  let root: URL
  let executable: URL
  let home: URL

  init(script: String) throws {
    root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
      .appendingPathComponent(".build/quick-process-\(UUID().uuidString)")
    executable = root.appendingPathComponent("cloudflared")
    home = root.appendingPathComponent("home")
    try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    try Data("#!/bin/sh\n\(script)\n".utf8).write(to: executable)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
  }

  func start() async throws -> CloudflareQuickProcess {
    try await CloudflareQuickProcess.start(
      launcher: testExecutionLauncher(), executable: executable.path, originPort: 8765,
      directory: home, onExit: {})
  }

  func remove() { try? FileManager.default.removeItem(at: root) }
}

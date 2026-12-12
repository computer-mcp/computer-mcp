import ComputerMCPPlatform
import ComputerMCPTunnels
import Foundation
import Testing

@testable import ComputerMCPControlPlane

#if canImport(Darwin)
  import Darwin
#elseif canImport(Glibc)
  import Glibc
#elseif canImport(Musl)
  import Musl
#endif

@Suite struct CloudflareToolSafetyTests {
  private func fixture() throws -> URL {
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
      .appendingPathComponent(".build/cloudflare-tool-tests/\(UUID().uuidString)")
    try FileManager.default.createDirectory(
      at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    return root
  }

  private func store(_ root: URL) -> CloudflareToolStore {
    CloudflareToolStore(applicationSupport: root, tool: .cloudflared, architecture: .arm64)
  }

  private func executable() -> Data {
    Data(
      [0xcf, 0xfa, 0xed, 0xfe, 12, 0, 0, 1, 0, 0, 0, 0, 2, 0, 0, 0] + Array(repeating: 0, count: 16)
    )
  }

  private func publish(
    _ store: CloudflareToolStore, old: CloudflareToolStore.Selection? = nil,
    previous: CloudflareToolStore.Installation? = nil
  ) throws -> CloudflareToolStore.Selection {
    let stage = try store.makeStage()
    defer { stage.discard() }
    let payload = try CloudflareToolStore.Stage(at: stage.url.appendingPathComponent("payload"))
    try executable().write(to: payload.url.appendingPathComponent("cloudflared"))
    let files = try store.inventory(at: payload.url, staging: true)
    let active = CloudflareToolStore.Installation(
      id: UUID(), version: "2026.1.0", nodeVersion: nil, files: files)
    let selection = CloudflareToolStore.Selection(active: active, previous: previous)
    try store.publish(selection, replacing: old, stage: stage, payload: payload)
    return selection
  }

  @Test func storePublishesPrivatelyAndDetectsTampering() throws {
    let root = try fixture()
    defer { try? FileManager.default.removeItem(at: root) }
    let store = store(root)
    let lock = try store.acquire()
    defer { lock.release() }
    let selection = try publish(store)
    #expect(try store.selection() == selection)
    let directory = try store.verifiedDirectory(for: selection.active)
    let binary = directory.appendingPathComponent("cloudflared")
    let attributes = try FileManager.default.attributesOfItem(atPath: binary.path)
    #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o700)
    try Data("changed".utf8).write(to: binary)
    #expect(throws: (any Error).self) { try store.verifiedDirectory(for: selection.active) }
  }

  @Test func inventoryRejectsSymlinksAndHardLinks() throws {
    let root = try fixture()
    defer { try? FileManager.default.removeItem(at: root) }
    let store = store(root)
    let lock = try store.acquire()
    defer { lock.release() }
    let stage = try store.makeStage()
    defer { stage.discard() }
    let file = stage.url.appendingPathComponent("other")
    try Data("fixture".utf8).write(to: file)
    let alias = stage.url.appendingPathComponent("alias")
    try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: file)
    #expect(throws: (any Error).self) { try store.inventory(at: stage.url, staging: true) }
    try FileManager.default.removeItem(at: alias)
    try FileManager.default.linkItem(at: file, to: alias)
    #expect(throws: (any Error).self) { try store.inventory(at: stage.url, staging: true) }
  }

  @Test func interruptedWorkIsReclaimedAndSelectedReleasesSurvive() throws {
    let root = try fixture()
    defer { try? FileManager.default.removeItem(at: root) }
    let store = store(root)
    var lock = try store.acquire()
    let first = try publish(store)
    let second = try publish(store, old: first, previous: first.active)
    let abandoned = try store.makeStage().url
    let orphan = store.directory(for: .init(id: UUID(), version: "0", nodeVersion: nil, files: [:]))
    try FileManager.default.createDirectory(
      at: orphan, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    lock.release()
    lock = try store.acquire()
    defer { lock.release() }
    #expect(!FileManager.default.fileExists(atPath: abandoned.path))
    #expect(!FileManager.default.fileExists(atPath: orphan.path))
    #expect(try store.selection() == second)
    #expect(try store.verifiedDirectory(for: first.active) == store.directory(for: first.active))
    #expect(try store.verifiedDirectory(for: second.active) == store.directory(for: second.active))
  }

  @Test func lockAndStalePublicationProtectExistingSelection() throws {
    let root = try fixture()
    defer { try? FileManager.default.removeItem(at: root) }
    let store = store(root)
    let lock = try store.acquire()
    defer { lock.release() }
    let first = try publish(store)
    #expect(throws: CloudflareToolError.busy) { try store.acquire() }
    let stage = try store.makeStage()
    defer { stage.discard() }
    #expect(throws: CloudflareToolError.busy) {
      try store.publish(first, replacing: nil, stage: stage)
    }
    #expect(try store.selection() == first)
  }

  @Test func archiveListingRejectsUnsafeEntries() throws {
    let releases = CloudflareToolReleases(architecture: .arm64)
    func line(_ name: String, kind: String = "-") -> String {
      "\(kind)rw-r--r-- 0/0 10 2026-01-01 00:00 \(name)"
    }
    #expect(
      try CloudflareToolCommands.members(of: releases.cloudflared, listing: line("cloudflared"))
        == ["cloudflared"])
    for listing in [
      line("../cloudflared"), line("cloudflared", kind: "l"),
      line("cloudflared") + "\n" + line("cloudflared"), line("cloudflared", kind: "d"),
    ] {
      #expect(throws: CloudflareToolError.invalidArchive) {
        try CloudflareToolCommands.members(of: releases.cloudflared, listing: listing)
      }
    }
    let required = [
      "package/bin/cf", "package/package.json", "package/dist/index.mjs",
      "package/dist/delegate.mjs",
    ]
    let valid = required.map { line($0) }.joined(separator: "\n")
    #expect(try CloudflareToolCommands.members(of: releases.cf, listing: valid) == Set(required))
    for name in [
      "package/dist/../../escape", "/package/dist/x", "package/dist//x", "package/dist/x y",
      "package/bin/other",
    ] {
      #expect(throws: CloudflareToolError.invalidArchive) {
        try CloudflareToolCommands.members(of: releases.cf, listing: valid + "\n" + line(name))
      }
    }
    #expect(throws: CloudflareToolError.invalidArchive) {
      try CloudflareToolCommands.members(of: releases.cf, listing: line("package/bin/cf"))
    }
  }
}

private struct CloudflareFixtureRunner: CommandRunning {
  var output: String = "cloudflared version 2025.1.0"

  func run(
    executable: String, arguments: [String], workingDirectory: URL?,
    environment: [String: String], timeoutMilliseconds: Int, maxOutputBytes: Int
  ) throws -> CommandResult {
    CommandResult(
      executable: executable, arguments: arguments, exitCode: 0, timedOut: false,
      stdout: output, stderr: "", stdoutTruncated: false, stderrTruncated: false)
  }

  func runData(
    executable: String, arguments: [String], workingDirectory: URL?,
    environment: [String: String], timeoutMilliseconds: Int, maxOutputBytes: Int
  ) throws -> CommandDataResult {
    throw CloudflareToolError.invalidVersion
  }
}

extension CloudflareToolSafetyTests {
  @Test func customAndSystemExecutablesAreNeverOverwritten() async throws {
    let root = try fixture()
    defer { try? FileManager.default.removeItem(at: root) }
    let binary = root.appendingPathComponent("cloudflared")
    let original = Data("user-owned fixture".utf8)
    try original.write(to: binary)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: binary.path)
    let installer = CloudflareToolInstaller(
      applicationSupport: root, searchDirectories: [root.path],
      releases: .init(architecture: .arm64), commandRunner: CloudflareFixtureRunner(),
      download: { _ in Data("corrupt".utf8) })
    let custom = await installer.cloudflaredToolStatus(customPath: binary.path)
    #expect(custom.source == .custom)
    #expect(custom.installedVersion == "2025.1.0")
    #expect(try await installer.prepareCloudflared(customPath: binary.path) == binary.path)
    await #expect(throws: CloudflareToolError.customUpdate) {
      try await installer.prepareCloudflared(customPath: binary.path, update: true)
    }
    let system = await installer.cloudflaredToolStatus()
    #expect(system.source == .system)
    #expect(system.updateAvailable)
    await #expect(throws: CloudflareToolError.checksumMismatch) {
      try await installer.prepareCloudflared(update: true)
    }
    #expect(try Data(contentsOf: binary) == original)
    #expect(await installer.cloudflaredToolStatus().path == binary.path)
    let toolRoot = root.appendingPathComponent("Tools/cloudflared")
    let remaining = try FileManager.default.contentsOfDirectory(atPath: toolRoot.path)
    #expect(!remaining.contains { $0.hasPrefix(".stage-") || $0.hasPrefix("release-") })
  }

  @Test func corruptUpdatePreservesManagedSelectionAndRollback() async throws {
    let root = try fixture()
    defer { try? FileManager.default.removeItem(at: root) }
    let store = store(root)
    let lock = try store.acquire()
    let first = try publish(store)
    let second = try publish(store, old: first, previous: first.active)
    lock.release()
    let installer = CloudflareToolInstaller(
      applicationSupport: root, searchDirectories: [], releases: .init(architecture: .arm64),
      commandRunner: CloudflareFixtureRunner(output: "cloudflared version 2026.1.0"),
      download: { _ in Data("corrupt".utf8) })
    await #expect(throws: CloudflareToolError.checksumMismatch) {
      try await installer.prepareCloudflared(update: true)
    }
    #expect(try store.selection() == second)
    #expect(try store.verifiedDirectory(for: first.active) == store.directory(for: first.active))
    #expect(try store.verifiedDirectory(for: second.active) == store.directory(for: second.active))
    try await installer.rollbackCloudflared()
    #expect(try store.selection()?.active == first.active)
    #expect(try store.selection()?.previous == nil)
  }
}

private final class CloudflareRecordingRunner: CommandRunning, @unchecked Sendable {
  struct Call: Sendable {
    let executable: String
    let arguments: [String]
    let directory: URL?
    let environment: [String: String]
  }
  private let lock = NSLock()
  private var recorded: [Call] = []
  var calls: [Call] {
    lock.lock()
    defer { lock.unlock() }
    return recorded
  }
  func run(
    executable: String, arguments: [String], workingDirectory: URL?,
    environment: [String: String], timeoutMilliseconds: Int, maxOutputBytes: Int
  ) throws -> CommandResult {
    lock.lock()
    recorded.append(
      .init(
        executable: executable, arguments: arguments, directory: workingDirectory,
        environment: environment))
    lock.unlock()
    return CommandResult(
      executable: executable, arguments: arguments, exitCode: 0, timedOut: false,
      stdout: arguments == ["--version"] ? "v24.24.0" : "1.1.0", stderr: "",
      stdoutTruncated: false, stderrTruncated: false)
  }
  func runData(
    executable: String, arguments: [String], workingDirectory: URL?,
    environment: [String: String], timeoutMilliseconds: Int, maxOutputBytes: Int
  ) throws -> CommandDataResult { throw CloudflareToolError.invalidVersion }
}

extension CloudflareToolSafetyTests {
  @Test func cliVersionProbesUseInjectedRunnerAndPrivateEnvironment() async throws {
    let root = try fixture()
    defer { try? FileManager.default.removeItem(at: root) }
    let runner = CloudflareRecordingRunner()
    let releases = CloudflareToolReleases(architecture: .arm64)
    try await CloudflareToolCommands(runner: runner).verifyCLI(
      in: root, home: root, releases: releases)
    let calls = runner.calls
    #expect(calls.count == 2)
    #expect(
      calls.map(\.executable) == [
        root.appendingPathComponent("node").path, root.appendingPathComponent("node").path,
      ])
    #expect(calls[0].arguments == ["--version"])
    #expect(
      calls[1].arguments == [
        root.appendingPathComponent("package/bin/cf").path, "--version", "--quiet",
      ])
    for call in calls {
      #expect(call.directory == root)
      #expect(call.environment["HOME"] == root.path)
      #expect(call.environment["XDG_CONFIG_HOME"] == root.path)
      #expect(call.environment["CF_SEND_TELEMETRY"] == "false")
    }
  }
}

import ComputerMCPCore
import ComputerMCPPlatform
import ComputerMCPPlatformPOSIX
import ComputerMCPProcess
import ComputerMCPTunnels
import Foundation

struct CloudflareToolCommands: Sendable {
  let runner: any CommandRunning
  static let operations = BlockingOperationExecutor(
    label: "computer-mcp.cloudflare-tools", serial: false)

  func cloudflaredVersion(_ path: String, expected: String? = nil) async throws -> String {
    let output = try await run(path, ["version"], in: URL(fileURLWithPath: "/"))
    guard let version = CloudflareToolReleases.cloudflaredVersion(output),
      expected == nil || expected == version
    else { throw CloudflareToolError.invalidVersion }
    return version
  }

  func verifyCLI(
    in directory: URL, home: URL, releases: CloudflareToolReleases
  ) async throws {
    let node = directory.appendingPathComponent("node").path
    let entry = directory.appendingPathComponent("package/bin/cf").path
    let runtime = try await run(node, ["--version"], in: home, privateHome: true)
    guard runtime == "v" + releases.node.version else { throw CloudflareToolError.invalidVersion }
    let version = try await run(node, [entry, "--version", "--quiet"], in: home, privateHome: true)
    guard version == releases.cf.version else { throw CloudflareToolError.invalidVersion }
  }

  /// Only the system tar sees verified archive bytes. In particular, never unpack Node's npm tree.
  func extract(
    _ asset: CloudflareToolReleases.Asset, archive: URL, into payload: CloudflareToolStore.Stage
  ) async throws -> Set<String> {
    try payload.verify()
    let directory = payload.url
    guard let snapshot = FileFingerprint.current(of: archive) else {
      throw CloudflareToolError.invalidArchive
    }
    let inspection = ExecutableInspection.inspect(
      "tar", workingDirectory: directory, environment: [:])
    guard inspection.status == .passed, let tar = inspection.path else {
      throw CloudflareToolError.invalidArchive
    }
    var list = ["--numeric-owner", "-tvzf", archive.path]
    if asset.kind == .node { list.append(asset.nodeMember) }
    let listing = try await run(tar, list, in: directory, archive: true)
    let members = try Self.members(of: asset, listing: listing)
    var options = [
      "-xzf", archive.path, "--no-same-owner", "--no-same-permissions", "--no-acls", "--no-xattrs",
    ]
    if asset.kind == .node { options.append("--strip-components=2") }
    try payload.verify()
    guard FileFingerprint.current(of: archive) == snapshot else {
      throw CloudflareToolError.invalidArchive
    }
    _ = try await run(tar, options + members.sorted(), in: directory, archive: true)
    return asset.kind == .node ? ["node"] : members
  }

  static func members(of asset: CloudflareToolReleases.Asset, listing: String) throws -> Set<String>
  {
    var members = Set<String>()
    var remaining = (asset.kind == .node ? 192 : 64) * 1_024 * 1_024
    for line in listing.split(separator: "\n") {
      let columns = line.split(whereSeparator: \.isWhitespace)
      guard line.first == "-", columns.count >= 6 else { throw CloudflareToolError.invalidArchive }
      // Numeric owners occupy two fields on BSD tar and one uid/gid field on GNU tar.
      let gnu = columns[1].contains("/")
      guard columns.count == (gnu ? 6 : 9), let size = Int(columns[gnu ? 2 : 4]),
        size > 0, size <= remaining, let last = columns.last
      else { throw CloudflareToolError.invalidArchive }
      remaining -= size
      let name = String(last)
      switch asset.kind {
      case .cloudflared:
        guard name == "cloudflared" else { throw CloudflareToolError.invalidArchive }
      case .node:
        guard name == asset.nodeMember else { throw CloudflareToolError.invalidArchive }
      case .cf:
        if ["package/LICENSE-APACHE", "package/LICENSE-MIT", "package/README.md"].contains(name) {
          continue
        }
        guard
          name == "package/bin/cf" || name == "package/package.json"
            || name.hasPrefix("package/dist/"),
          name.utf8.count <= 255,
          name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "-_./".contains($0)) }),
          name.components(separatedBy: "/").allSatisfy({ !["", ".", ".."].contains($0) })
        else { throw CloudflareToolError.invalidArchive }
      }
      guard members.count < 1_000, members.insert(name).inserted else {
        throw CloudflareToolError.invalidArchive
      }
    }
    if asset.kind == .cf {
      guard
        members.isSuperset(of: [
          "package/bin/cf", "package/package.json", "package/dist/index.mjs",
          "package/dist/delegate.mjs",
        ])
      else { throw CloudflareToolError.invalidArchive }
    } else if members.count != 1 {
      throw CloudflareToolError.invalidArchive
    }
    return members
  }

  private func run(
    _ executable: String, _ arguments: [String], in directory: URL,
    privateHome: Bool = false, archive: Bool = false
  ) async throws -> String {
    try Task.checkCancellation()
    let failure: CloudflareToolError = archive ? .invalidArchive : .invalidVersion
    do {
      let result = try await Self.operations.perform {
        var environment = ["PATH": "/usr/bin:/bin", "LC_ALL": "C"]
        if privateHome {
          environment["HOME"] = directory.path
          environment["XDG_CONFIG_HOME"] = directory.path
          environment["TMPDIR"] = directory.path
          environment["CF_DELEGATION"] = "1"
          environment["CF_SEND_TELEMETRY"] = "false"
          environment["CI"] = "1"
          environment["NO_COLOR"] = "1"
        }
        return try ExecutionAdministration.$current.withValue(
          .init(mode: .fullAccess, environment: try .init(fullAccessVariables: environment))
        ) {
          try runner.runIsolated(
            executable: executable, arguments: arguments, workingDirectory: directory,
            environment: environment, timeoutMilliseconds: archive ? 30_000 : 5_000,
            maxOutputBytes: archive ? 131_072 : 16_384)
        }
      }
      try Task.checkCancellation()
      guard result.exitCode == 0, !result.timedOut, !result.stdoutTruncated, !result.stderrTruncated
      else { throw failure }
      return result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
    } catch {
      try Task.checkCancellation()
      throw failure
    }
  }
}

import ComputerMCPCore
import ComputerMCPPlatform
import ComputerMCPPlatformPOSIX
import ComputerMCPTunnels
import Crypto
import Foundation

package struct CloudflaredToolStatus: Equatable, Sendable {
  package enum Source: String, Sendable {
    case custom, managed, system, missing
  }

  package var path: String?
  package var source: Source
  package var installedVersion: String?
  package var managedVersion: String
  package var updateAvailable: Bool
  package var canRollback: Bool
  package var error: String?

  package init(
    path: String? = nil, source: Source = .missing, installedVersion: String? = nil,
    managedVersion: String, updateAvailable: Bool = false, canRollback: Bool = false,
    error: String? = nil
  ) {
    self.path = path
    self.source = source
    self.installedVersion = installedVersion
    self.managedVersion = managedVersion
    self.updateAvailable = updateAvailable
    self.canRollback = canRollback
    self.error = error
  }
}

package enum CloudflareToolError: Error, LocalizedError, Equatable {
  case unsupportedPlatform
  case invalidCustomPath
  case customUpdate
  case unsafeStorage
  case busy
  case invalidDownload
  case checksumMismatch
  case invalidArchive
  case wrongArchitecture
  case invalidVersion
  case invalidInstallation
  case noRollback

  package var errorDescription: String? {
    switch self {
    case .unsupportedPlatform:
      "Cloudflare tool installation requires an Apple silicon or Intel Mac."
    case .invalidCustomPath:
      "Choose an absolute path to an executable cloudflared file or clear the path."
    case .customUpdate: "Update the selected executable yourself or clear the custom path."
    case .unsafeStorage:
      "Check ownership and permissions of the private Cloudflare tools directory."
    case .busy: "Another Cloudflare tool operation is in progress. Try again."
    case .invalidDownload: "Could not download the official Cloudflare tool release."
    case .checksumMismatch: "The downloaded package failed SHA-256 verification."
    case .invalidArchive: "The Cloudflare tool archive could not be safely extracted."
    case .wrongArchitecture: "The downloaded executable does not match this Mac's architecture."
    case .invalidVersion: "Cloudflare tool version verification failed."
    case .invalidInstallation:
      "The private Cloudflare tool installation failed integrity verification."
    case .noRollback: "There is no previous private cloudflared installation to restore."
    }
  }
}

package struct CloudflareToolInstaller: Sendable {
  package typealias Download = @Sendable (CloudflareToolReleases.Asset) async throws -> Data

  private let applicationSupport: URL
  private let searchDirectories: [String]
  private let releases: CloudflareToolReleases
  private let commands: CloudflareToolCommands
  private let download: Download

  package init(
    applicationSupport: URL, searchDirectories: [String], releases: CloudflareToolReleases,
    commandRunner: any CommandRunning, download: Download? = nil
  ) {
    self.applicationSupport = applicationSupport
    self.searchDirectories = searchDirectories
    self.releases = releases
    self.commands = CloudflareToolCommands(runner: commandRunner)
    self.download = download ?? CloudflareToolDownload.fetch
  }

  private var daemon: CloudflareToolStore {
    .init(
      applicationSupport: applicationSupport, tool: .cloudflared,
      architecture: releases.architecture)
  }

  private struct Candidate: Sendable {
    let path: String
    let source: CloudflaredToolStatus.Source
    let selection: CloudflareToolStore.Selection?
  }

  private func candidate(customPath: String?) throws -> Candidate? {
    if let customPath { return Candidate(path: customPath, source: .custom, selection: nil) }
    if let selection = try daemon.selection() {
      let path = daemon.directory(for: selection.active).appendingPathComponent("cloudflared").path
      return Candidate(path: path, source: .managed, selection: selection)
    }
    for directory in searchDirectories where directory.hasPrefix("/") && !directory.contains("\0") {
      let path = URL(fileURLWithPath: directory).appendingPathComponent("cloudflared").path
      if CloudflareToolStore.isExecutable(path) {
        return Candidate(path: path, source: .system, selection: nil)
      }
    }
    return nil
  }

  private func checkedPath(_ candidate: Candidate) throws -> String {
    guard CloudflareToolStore.isExecutable(candidate.path) else {
      throw candidate.source == .custom
        ? CloudflareToolError.invalidCustomPath : CloudflareToolError.invalidInstallation
    }
    if let selection = candidate.selection {
      _ = try daemon.verifiedDirectory(for: selection.active)
    } else {
      // A PATH entry or custom alias into private storage must pass the same integrity check.
      let file = URL(fileURLWithPath: candidate.path)
      let canonical = file.resolvingSymlinksInPath()
      if ProjectPathResolver.contains(file, in: daemon.tools)
        || ProjectPathResolver.contains(canonical, in: daemon.tools.resolvingSymlinksInPath())
      {
        guard let active = try daemon.selection()?.active,
          try daemon.verifiedDirectory(for: active).appendingPathComponent("cloudflared")
            .resolvingSymlinksInPath().path == canonical.path
        else { throw CloudflareToolError.invalidInstallation }
      }
    }
    return candidate.path
  }

  /// Existing Named launch and diagnostics own their own version probes. Resolution never installs.
  func resolveCloudflared(_ customPath: String?) -> String? {
    guard let candidate = try? candidate(customPath: customPath) else { return nil }
    return try? checkedPath(candidate)
  }

  private func version(_ candidate: Candidate) async throws -> String {
    let path = try await CloudflareToolCommands.operations.perform { try checkedPath(candidate) }
    return try await commands.cloudflaredVersion(
      path, expected: candidate.selection?.active.version)
  }

  package func cloudflaredToolStatus(customPath: String? = nil) async -> CloudflaredToolStatus {
    var status = CloudflaredToolStatus(managedVersion: releases.cloudflared.version)
    do {
      guard let candidate = try candidate(customPath: customPath) else { return status }
      status.source = candidate.source
      status.path = candidate.path
      if let previous = candidate.selection?.previous {
        status.canRollback =
          (try? await CloudflareToolCommands.operations.perform {
            try daemon.verifiedDirectory(for: previous)
          }) != nil
      }
      let observed = try await version(candidate)
      status.installedVersion = observed
      status.updateAvailable = candidate.source != .custom && precedesPin(observed)
    } catch {
      status.error = (error as? CloudflareToolError ?? .invalidInstallation).errorDescription
      status.updateAvailable = status.source == .managed || status.source == .system
    }
    return status
  }

  private func precedesPin(_ version: String) -> Bool {
    version.compare(releases.cloudflared.version, options: .numeric) == .orderedAscending
  }

  package func prepareCloudflared(customPath: String? = nil, update: Bool = false) async throws
    -> String
  {
    try Task.checkCancellation()
    let selected = try candidate(customPath: customPath)
    var previous: CloudflareToolStore.Installation?
    if let selected {
      if update && selected.source == .custom { throw CloudflareToolError.customUpdate }
      do {
        let observed = try await version(selected)
        if !update || !precedesPin(observed) { return selected.path }
        previous = selected.selection?.active
      } catch {
        try Task.checkCancellation()
        guard update else { throw error }
        previous = selected.selection?.previous
      }
    }

    let lock = try daemon.acquire()
    defer { lock.release() }
    let old = try daemon.selection()
    guard old?.active == selected?.selection?.active else { throw CloudflareToolError.busy }
    let stage = try daemon.makeStage()
    defer { stage.discard() }
    let directory = try await install(daemon, stage: stage, replacing: old, previous: previous)
    return directory.appendingPathComponent("cloudflared").path
  }

  package func rollbackCloudflared() async throws {
    try Task.checkCancellation()
    let lock = try daemon.acquire()
    defer { lock.release() }
    guard let old = try daemon.selection(), let previous = old.previous else {
      throw CloudflareToolError.noRollback
    }
    let directory = try await CloudflareToolCommands.operations.perform {
      try daemon.verifiedDirectory(for: previous)
    }
    _ = try await commands.cloudflaredVersion(
      directory.appendingPathComponent("cloudflared").path, expected: previous.version)
    let stage = try daemon.makeStage()
    defer { stage.discard() }
    try daemon.publish(.init(active: previous, previous: nil), replacing: old, stage: stage)
  }

  package func prepareCloudflareCLI() async throws -> (node: String, entry: String) {
    try Task.checkCancellation()
    let cli = CloudflareToolStore(
      applicationSupport: applicationSupport, tool: .cf, architecture: releases.architecture)
    let lock = try cli.acquire()
    defer { lock.release() }
    let stage = try cli.makeStage()
    defer { stage.discard() }
    let old = try cli.selection()
    let directory: URL
    if let active = old?.active, active.version == releases.cf.version,
      active.nodeVersion == releases.node.version,
      let verified = try? await CloudflareToolCommands.operations.perform({
        try cli.verifiedDirectory(for: active)
      })
    {
      try stage.verify()
      try await commands.verifyCLI(in: verified, home: stage.url, releases: releases)
      directory = verified
    } else {
      directory = try await install(cli, stage: stage, replacing: old, previous: nil)
    }
    return (
      directory.appendingPathComponent("node").path,
      directory.appendingPathComponent("package/bin/cf").path
    )
  }

  private func install(
    _ store: CloudflareToolStore, stage: CloudflareToolStore.Stage,
    replacing old: CloudflareToolStore.Selection?,
    previous: CloudflareToolStore.Installation?
  ) async throws -> URL {
    let payload = try CloudflareToolStore.Stage(
      at: stage.url.appendingPathComponent("payload", isDirectory: true))
    let isCLI = store.tool == .cf
    let assets = isCLI ? [releases.node, releases.cf] : [releases.cloudflared]
    var expected = Set<String>()
    for asset in assets {
      let archive = try await verifiedArchive(asset, in: stage)
      let files = try await commands.extract(asset, archive: archive, into: payload)
      expected.formUnion(files)
    }
    let files = try await CloudflareToolCommands.operations.perform {
      try payload.verify()
      return try store.inventory(at: payload.url, staging: true)
    }
    guard Set(files.keys) == expected else { throw CloudflareToolError.invalidArchive }
    if isCLI {
      try await commands.verifyCLI(in: payload.url, home: stage.url, releases: releases)
    } else {
      _ = try await commands.cloudflaredVersion(
        payload.url.appendingPathComponent("cloudflared").path,
        expected: releases.cloudflared.version)
    }
    // The version commands ran from the payload. Only publish the exact files they probed.
    let probed = try await CloudflareToolCommands.operations.perform {
      try store.inventory(at: payload.url, staging: false)
    }
    guard probed == files else { throw CloudflareToolError.invalidInstallation }
    let installed = CloudflareToolStore.Installation(
      id: UUID(), version: isCLI ? releases.cf.version : releases.cloudflared.version,
      nodeVersion: isCLI ? releases.node.version : nil, files: files)
    try store.publish(
      .init(active: installed, previous: previous), replacing: old, stage: stage, payload: payload)
    return store.directory(for: installed)
  }

  private func verifiedArchive(
    _ asset: CloudflareToolReleases.Asset, in stage: CloudflareToolStore.Stage
  ) async throws
    -> URL
  {
    try Task.checkCancellation()
    let data: Data
    do {
      data = try await download(asset)
    } catch {
      if error is CancellationError || Task.isCancelled { throw CancellationError() }
      throw error as? CloudflareToolError ?? .invalidDownload
    }
    try Task.checkCancellation()
    guard !data.isEmpty, data.count <= asset.byteLimit else {
      throw CloudflareToolError.invalidDownload
    }
    return try await CloudflareToolCommands.operations.perform {
      let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
      guard digest == asset.sha256 else { throw CloudflareToolError.checksumMismatch }
      try stage.verify()
      let archive = stage.url.appendingPathComponent(asset.url.lastPathComponent)
      try CloudflareToolStore.write(data, to: archive)
      return archive
    }
  }
}

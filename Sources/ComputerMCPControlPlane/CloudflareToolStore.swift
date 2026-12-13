import ComputerMCPPlatformPOSIX
import ComputerMCPTunnels
import Crypto
import Foundation

#if canImport(Darwin)
  import Darwin
#elseif canImport(Glibc)
  import Glibc
#elseif canImport(Musl)
  import Musl
#endif

struct CloudflareToolStore: Sendable {
  enum Tool: String, Sendable {
    case cloudflared
    case cf
  }

  struct Installation: Codable, Equatable, Sendable {
    let id: UUID
    let version: String
    let nodeVersion: String?
    let files: [String: String]
  }

  /// A single rename publishes both the new selection and its rollback target.
  struct Selection: Codable, Equatable, Sendable {
    let active: Installation
    let previous: Installation?
  }

  let applicationSupport: URL
  let tool: Tool
  let architecture: CloudflareToolReleases.Architecture

  var tools: URL { applicationSupport.appendingPathComponent("Tools", isDirectory: true) }
  private var root: URL { tools.appendingPathComponent(tool.rawValue, isDirectory: true) }
  private var receipt: URL { root.appendingPathComponent("active.json") }

  func directory(for installation: Installation) -> URL {
    root.appendingPathComponent("release-" + installation.id.uuidString, isDirectory: true)
  }

  static func isExecutable(_ path: String) -> Bool {
    var status = stat()
    return path.hasPrefix("/") && !path.contains("\0") && stat(path, &status) == 0
      && status.st_mode & S_IFMT == S_IFREG && access(path, X_OK) == 0
  }

  func selection() throws -> Selection? {
    guard try checkRoot(create: false) else { return nil }
    let fd = open(receipt.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
    guard fd >= 0 else {
      if errno == ENOENT { return nil }
      throw CloudflareToolError.unsafeStorage
    }
    let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    defer { try? handle.close() }
    var info = stat()
    guard fstat(fd, &info) == 0, info.st_uid == geteuid(), info.st_mode & S_IFMT == S_IFREG,
      info.st_nlink == 1, info.st_mode & 0o7777 == 0o600,
      info.st_size > 0, info.st_size <= 256 * 1_024,
      let data = try? handle.read(upToCount: Int(info.st_size) + 1), data.count == info.st_size,
      let result = try? JSONDecoder().decode(Selection.self, from: data),
      result.active.id != result.previous?.id
    else { throw CloudflareToolError.unsafeStorage }
    return result
  }

  func acquire() throws -> FileLock {
    guard try checkRoot(create: true) else { throw CloudflareToolError.unsafeStorage }
    do {
      let lock = try FileLock(
        path: root.appendingPathComponent("install.lock").path, mode: .exclusive)
      try reclaimInterruptedInstall()
      return lock
    } catch FileLockError.held {
      throw CloudflareToolError.busy
    } catch {
      throw CloudflareToolError.unsafeStorage
    }
  }

  /// Only a writer may reclaim a process's abandoned staging or unpublished release.
  private func reclaimInterruptedInstall() throws {
    let current = try selection()
    for name in try FileManager.default.contentsOfDirectory(atPath: root.path) {
      guard let dash = name.firstIndex(of: "-"),
        [".stage", "release"].contains(String(name[..<dash])),
        let id = UUID(uuidString: String(name[name.index(after: dash)...])),
        id != current?.active.id, id != current?.previous?.id
      else { continue }
      let child = root.appendingPathComponent(name, isDirectory: true)
      guard let info = try Self.metadata(child), info.st_mode & S_IFMT == S_IFDIR,
        info.st_mode & 0o077 == 0
      else { throw CloudflareToolError.unsafeStorage }
      try FileManager.default.removeItem(at: child)
    }
  }

  struct Stage: Sendable {
    let url: URL
    let device: dev_t
    let inode: ino_t

    init(at url: URL) throws {
      guard mkdir(url.path, 0o700) == 0, let info = try CloudflareToolStore.metadata(url),
        info.st_mode & S_IFMT == S_IFDIR
      else { throw CloudflareToolError.unsafeStorage }
      self.url = url
      device = info.st_dev
      inode = info.st_ino
    }

    func verify() throws {
      guard let info = try CloudflareToolStore.metadata(url), info.st_mode & S_IFMT == S_IFDIR,
        info.st_dev == device, info.st_ino == inode, info.st_mode & 0o077 == 0
      else { throw CloudflareToolError.unsafeStorage }
    }

    func discard() {
      guard (try? verify()) != nil else { return }
      try? FileManager.default.removeItem(at: url)
    }
  }

  func makeStage() throws -> Stage {
    try Stage(at: root.appendingPathComponent(".stage-\(UUID().uuidString)", isDirectory: true))
  }

  static func write(_ data: Data, to file: URL) throws {
    let fd = open(file.path, O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC | O_NOFOLLOW, 0o600)
    guard fd >= 0 else { throw CloudflareToolError.unsafeStorage }
    let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    try handle.write(contentsOf: data)
    try handle.synchronize()
    try handle.close()
  }

  /// The exclusive lock spans staging, validation and publication, including every suspension.
  func publish(
    _ selection: Selection, replacing old: Selection?, stage: Stage, payload: Stage? = nil
  ) throws {
    try stage.verify()
    guard try self.selection() == old else { throw CloudflareToolError.busy }
    let pending = stage.url.appendingPathComponent("active.json")
    try Self.write(JSONEncoder().encode(selection), to: pending)
    let destination = directory(for: selection.active)
    try Task.checkCancellation()
    if let payload {
      try payload.verify()
      try FileManager.default.moveItem(at: payload.url, to: destination)
    }
    guard rename(pending.path, receipt.path) == 0 else {
      if payload != nil { try? FileManager.default.removeItem(at: destination) }
      throw CloudflareToolError.unsafeStorage
    }
    for obsolete in [old?.active, old?.previous].compactMap({ $0 })
    where obsolete.id != selection.active.id && obsolete.id != selection.previous?.id {
      try? FileManager.default.removeItem(at: directory(for: obsolete))
    }
  }

  func verifiedDirectory(for installation: Installation) throws -> URL {
    let location = directory(for: installation)
    guard try inventory(at: location, staging: false) == installation.files else {
      throw CloudflareToolError.invalidInstallation
    }
    return location
  }

  /// Walk the actual tree on reuse, including every module that Node could import.
  func inventory(at directory: URL, staging: Bool) throws -> [String: String] {
    var files: [String: String] = [:]
    var remaining = 256 * 1_024 * 1_024
    var entries = 1_024

    func visit(_ url: URL, path: String, depth: Int) throws {
      guard depth <= 8, entries > 0, let info = try Self.metadata(url) else {
        throw CloudflareToolError.invalidInstallation
      }
      entries -= 1
      if info.st_mode & S_IFMT == S_IFDIR {
        guard staging ? chmod(url.path, 0o700) == 0 : info.st_mode & 0o7777 == 0o700 else {
          throw CloudflareToolError.unsafeStorage
        }
        for name in try FileManager.default.contentsOfDirectory(atPath: url.path) {
          try visit(
            url.appendingPathComponent(name), path: path.isEmpty ? name : path + "/" + name,
            depth: depth + 1)
        }
        return
      }
      guard info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1,
        info.st_size >= 0, info.st_size <= remaining
      else { throw CloudflareToolError.invalidInstallation }
      remaining -= Int(info.st_size)
      let executable = path == (tool == .cloudflared ? "cloudflared" : "node")
      let mode: mode_t = executable ? 0o700 : 0o600
      let fd = open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
      guard fd >= 0 else { throw CloudflareToolError.invalidInstallation }
      let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
      defer { try? file.close() }
      var opened = stat()
      guard fstat(fd, &opened) == 0, opened.st_dev == info.st_dev, opened.st_ino == info.st_ino,
        opened.st_nlink == 1, staging ? fchmod(fd, mode) == 0 : opened.st_mode & 0o7777 == mode
      else {
        throw CloudflareToolError.unsafeStorage
      }
      var hash = SHA256()
      var count = 0
      while let chunk = try file.read(upToCount: 256 * 1_024), !chunk.isEmpty {
        if executable && count == 0 && !architecture.acceptsExecutable(chunk) {
          throw CloudflareToolError.wrongArchitecture
        }
        count += chunk.count
        guard count <= info.st_size else { throw CloudflareToolError.invalidInstallation }
        hash.update(data: chunk)
      }
      guard count == info.st_size, !executable || count > 0 else {
        throw CloudflareToolError.invalidInstallation
      }
      files[path] = hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    try visit(directory, path: "", depth: 0)
    return files
  }

  private func checkRoot(create: Bool) throws -> Bool {
    for directory in [applicationSupport, tools, root] {
      if create && directory != applicationSupport {
        guard mkdir(directory.path, 0o700) == 0 || errno == EEXIST else {
          throw CloudflareToolError.unsafeStorage
        }
      }
      guard let info = try Self.metadata(directory) else { return false }
      let forbidden: mode_t = directory == applicationSupport ? 0o022 : 0o077
      guard info.st_mode & S_IFMT == S_IFDIR, info.st_mode & forbidden == 0 else {
        throw CloudflareToolError.unsafeStorage
      }
    }
    return true
  }

  private static func metadata(_ url: URL) throws -> stat? {
    var info = stat()
    guard lstat(url.path, &info) == 0 else {
      if errno == ENOENT { return nil }
      throw CloudflareToolError.unsafeStorage
    }
    guard info.st_uid == geteuid() else { throw CloudflareToolError.unsafeStorage }
    return info
  }
}

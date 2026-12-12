import ComputerMCPPlatformPOSIX
import Crypto
import Foundation

#if canImport(Darwin)
  import Darwin
#elseif canImport(Glibc)
  import Glibc
#elseif canImport(Musl)
  import Musl
#endif

/// Only immutable routing choices and Cloudflare resource identities survive a session.
package struct CloudflareProvisioningReceipt: Codable, Equatable, Sendable {
  package enum Phase: Codable, Equatable, Sendable {
    case creatingTunnel
    case configuring(tunnelID: String)
    case creatingDNS(tunnelID: String)
    case saving(tunnelID: String, dnsRecordID: String)
  }

  private let requestID: UUID
  package let accountID: String
  package let zoneID: String
  package let hostname: String
  package let localPort: Int
  package internal(set) var phase: Phase
  package var tunnelName: String { "computer-mcp-" + requestID.uuidString.lowercased() }
  package var origin: String { "http://127.0.0.1:\(localPort)" }
  package var tunnelID: String? {
    switch phase {
    case .creatingTunnel: nil
    case .configuring(let id), .creatingDNS(let id), .saving(let id, _): id
    }
  }
  package var dnsRecordID: String? {
    if case .saving(_, let id) = phase { return id }
    return nil
  }

  init(accountID: String, zone: CloudflareZone, subdomain: String, localPort: Int) throws {
    let relative = subdomain.trimmingCharacters(in: .whitespacesAndNewlines)
    let name = relative + "." + zone.name
    guard (1...65_535).contains(localPort), name.utf8.count <= 253,
      name.split(separator: ".", omittingEmptySubsequences: false).allSatisfy({
        (1...63).contains($0.utf8.count) && $0.first != "-" && $0.last != "-"
          && $0.utf8.allSatisfy { byte in
            (65...90).contains(byte) || (97...122).contains(byte)
              || (48...57).contains(byte) || byte == 45
          }
      })
    else { throw CloudflareProvisioningError.invalidRoute }
    requestID = UUID()
    self.accountID = accountID
    zoneID = zone.id
    hostname = name.lowercased()
    self.localPort = localPort
    phase = .creatingTunnel
  }

  func matches(_ request: Self) -> Bool {
    accountID == request.accountID && zoneID == request.zoneID && hostname == request.hostname
      && localPort == request.localPort
      && (tunnelID.map { UUID(uuidString: $0)?.uuidString.lowercased() == $0 } ?? true)
      && (dnsRecordID.map(Self.isResourceID) ?? true)
  }

  static func isResourceID(_ id: String) -> Bool {
    id.utf8.count == 32 && id.allSatisfy { $0.isASCII && $0.isHexDigit }
  }
}

struct CloudflareProvisioningJournal: Sendable {
  let directory: URL

  func acquire() throws -> FileLock {
    do {
      return try FileLock(
        path: directory.appendingPathComponent(".cloudflare-provision.lock").path, mode: .exclusive)
    } catch FileLockError.held {
      throw CloudflareProvisioningError.busy
    } catch {
      throw CloudflareProvisioningError.storage
    }
  }

  // Key by hostname so changing accounts, zones or local ports cannot strand an unfinished route.
  private func location(_ hostname: String) -> URL {
    let key = SHA256.hash(data: Data(hostname.utf8)).map { String(format: "%02x", $0) }.joined()
    return directory.appendingPathComponent(".cloudflare-provision-\(key).json")
  }

  func read(hostname: String) throws -> CloudflareProvisioningReceipt? {
    let fd = open(location(hostname).path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
    guard fd >= 0 else {
      if errno == ENOENT { return nil }
      throw CloudflareProvisioningError.storage
    }
    let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    defer { try? file.close() }
    var info = stat()
    guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
      info.st_mode & 0o777 == 0o600, info.st_uid == getuid(), info.st_nlink == 1,
      let data = try? file.read(upToCount: 8193), data.count <= 8192,
      let receipt = try? JSONDecoder().decode(CloudflareProvisioningReceipt.self, from: data),
      receipt.hostname == hostname
    else { throw CloudflareProvisioningError.storage }
    return receipt
  }

  func write(_ receipt: CloudflareProvisioningReceipt) throws {
    let url = location(receipt.hostname)
    let temporary = url.appendingPathExtension(UUID().uuidString)
    defer { _ = unlink(temporary.path) }
    do {
      try ManifestFileTransaction.writeAndSynchronize(JSONEncoder().encode(receipt), to: temporary)
      guard rename(temporary.path, url.path) == 0 else { throw CloudflareProvisioningError.storage }
      try DurableDirectory.synchronize(directory)
    } catch {
      throw CloudflareProvisioningError.storage
    }
  }

  func finish(_ receipt: CloudflareProvisioningReceipt) -> Bool {
    guard unlink(location(receipt.hostname).path) == 0 else { return false }
    return (try? DurableDirectory.synchronize(directory)) != nil
  }
}

import ComputerMCPCore
import Foundation

extension CloudflareProvisioningCLI {
  private struct Zone: Decodable, Identifiable {
    let id: String
    let name: String
    let account: Resource

    func checked(accountID: String) throws -> CloudflareZone {
      guard account.id == accountID, CloudflareProvisioningReceipt.isResourceID(id),
        !name.isEmpty
      else { throw CloudflareProvisioningError.invalidSelection }
      return CloudflareZone(id: id, name: name)
    }
  }

  private struct Resource: Decodable, Identifiable {
    let id: String
  }

  private struct Tunnel: Decodable {
    let id: String
    let name: String
    let accountTag: String?
    let configSource: String?
    let remoteConfig: Bool?
    let deletedAt: String?

    enum CodingKeys: String, CodingKey {
      case id, name
      case accountTag = "account_tag"
      case configSource = "config_src"
      case remoteConfig = "remote_config"
      case deletedAt = "deleted_at"
    }
  }

  private struct Record: Decodable, Identifiable {
    let id: String
    let zoneID: String?
    let name: String
    let type: String
    let content: String?
    let proxied: Bool?

    enum CodingKeys: String, CodingKey {
      case id, name, type, content, proxied
      case zoneID = "zone_id"
    }
  }

  private struct Page: Decodable {
    let page: Int?
    let perPage: Int?
    let count: Int?
    let totalCount: Int?
    let totalPages: Int?

    enum CodingKeys: String, CodingKey {
      case page, count
      case perPage = "per_page"
      case totalCount = "total_count"
      case totalPages = "total_pages"
    }
  }

  /// cf unwraps the API envelope to stdout and prints pagination separately on stderr.
  private func list<Item: Decodable & Identifiable>(
    _ type: Item.Type, _ arguments: [String], accountID: String? = nil
  ) async throws -> [Item] {
    var items = [Item]()
    var seen = Set<Item.ID>()
    let size = 50
    var index = 1
    // Per-process limits alone would let an endless succession of full pages grow this list.
    var remainingBytes = 16 * 1024 * 1024
    while true {
      let response = try await request(
        arguments + ["--page", String(index), "--per-page", String(size)], accountID: accountID)
      remainingBytes -= response.stdout.count
      guard remainingBytes >= 0 else { throw CloudflareProvisioningError.invalidResponse }
      let values = try response.decode([Item].self)
      let prefix = "result_info: "
      let metadata = String(decoding: response.stderr, as: UTF8.self)
        .split(whereSeparator: \.isNewline).first { $0.hasPrefix(prefix) }
      let info = try metadata.map {
        guard
          let info = try? JSONDecoder().decode(
            Page.self, from: Data($0.dropFirst(prefix.count).utf8))
        else { throw CloudflareProvisioningError.invalidResponse }
        return info
      }
      let pageSize = info?.perPage ?? size
      guard info?.page ?? index == index, info?.count ?? values.count == values.count,
        pageSize > 0, values.count <= pageSize, values.allSatisfy({ seen.insert($0.id).inserted })
      else { throw CloudflareProvisioningError.invalidResponse }
      items.append(contentsOf: values)
      if let total = info?.totalCount {
        guard items.count <= total else { throw CloudflareProvisioningError.invalidResponse }
        if items.count == total { return items }
      } else if let last = info?.totalPages {
        if index >= last { return items }
      } else if values.count < pageSize {
        return items
      }
      guard !values.isEmpty else { throw CloudflareProvisioningError.invalidResponse }
      index += 1
    }
  }

  func accounts() async throws -> [CloudflareAccount] {
    let accounts = try await list(CloudflareAccount.self, ["accounts", "list"])
    guard
      accounts.allSatisfy({ CloudflareProvisioningReceipt.isResourceID($0.id) && !$0.name.isEmpty })
    else {
      throw CloudflareProvisioningError.invalidResponse
    }
    return accounts
  }

  func zones(accountID: String) async throws -> [CloudflareZone] {
    try await list(Zone.self, ["zones", "list", "--account-id", accountID], accountID: accountID)
      .map { try $0.checked(accountID: accountID) }
  }

  func verifyZone(_ receipt: CloudflareProvisioningReceipt, zone: CloudflareZone) async throws {
    let current = try await request(
      ["zones", "get", "--zone", receipt.zoneID], accountID: receipt.accountID
    )
    .decode(Zone.self).checked(accountID: receipt.accountID)
    guard current == zone else { throw CloudflareProvisioningError.invalidSelection }
  }

  /// A random name is a collision check, never sufficient evidence to adopt a remote resource.
  func preflight(_ receipt: CloudflareProvisioningReceipt, zone: CloudflareZone) async throws
    -> Bool
  {
    try await verifyZone(receipt, zone: zone)
    try await verifyDNS(receipt)
    guard let id = receipt.tunnelID else {
      let matches = try await list(
        Resource.self, ["tunnels", "list", "--name", receipt.tunnelName, "--is-deleted", "false"],
        accountID: receipt.accountID)
      guard matches.isEmpty else { throw CloudflareProvisioningError.conflict }
      return true
    }
    try await verifyTunnel(receipt, id: id)
    return try await needsIngress(receipt, id: id)
  }

  func createTunnel(_ receipt: CloudflareProvisioningReceipt) async throws -> String {
    let tunnel = try await request(
      ["tunnels", "create", "--name", receipt.tunnelName, "--config-source", "cloudflare"],
      accountID: receipt.accountID
    ).decode(Resource.self)
    guard let id = UUID(uuidString: tunnel.id) else {
      throw CloudflareProvisioningError.invalidResponse
    }
    return id.uuidString.lowercased()
  }

  func verifyTunnel(_ receipt: CloudflareProvisioningReceipt, id: String) async throws {
    let tunnel = try await request(["tunnels", "get", id], accountID: receipt.accountID)
      .decode(Tunnel.self)
    guard tunnel.id.lowercased() == id, tunnel.name == receipt.tunnelName,
      tunnel.accountTag == receipt.accountID, tunnel.deletedAt == nil,
      tunnel.configSource == "cloudflare"
        || (tunnel.configSource == nil && tunnel.remoteConfig == true),
      tunnel.remoteConfig != false
    else { throw CloudflareProvisioningError.conflict }
  }

  private func ingress(_ receipt: CloudflareProvisioningReceipt) -> [JSONValue] {
    [
      .object(["hostname": .string(receipt.hostname), "service": .string(receipt.origin)]),
      .object(["service": .string("http_status:404")]),
    ]
  }

  /// A lost PUT response can be reconciled without issuing a second replacement.
  private func needsIngress(_ receipt: CloudflareProvisioningReceipt, id: String) async throws
    -> Bool
  {
    let result = try await request(["tunnels", "config", "get", id], accountID: receipt.accountID)
      .decode([String: JSONValue].self)
    guard result["tunnel_id"] == .string(id),
      result["source"] == nil || result["source"] == .string("cloudflare"),
      let stored = result["config"]
    else {
      throw CloudflareProvisioningError.conflict
    }
    if case .configuring = receipt.phase, stored == .null { return true }
    guard var config = stored.objectValue else { throw CloudflareProvisioningError.conflict }
    if config["originRequest"] == .object([:]) { config.removeValue(forKey: "originRequest") }
    if config["warp-routing"] == .object(["enabled": .bool(false)]) {
      config.removeValue(forKey: "warp-routing")
    }
    let ingressValue = config.removeValue(forKey: "ingress")
    guard config.isEmpty else { throw CloudflareProvisioningError.conflict }
    if case .configuring = receipt.phase,
      ingressValue == nil || ingressValue == .null || ingressValue == .array([])
    {
      return true
    }
    guard let rules = ingressValue?.arrayValue else {
      throw CloudflareProvisioningError.conflict
    }
    let normalized = rules.map { rule -> JSONValue in
      guard var fields = rule.objectValue else { return rule }
      if fields["originRequest"] == .object([:]) { fields.removeValue(forKey: "originRequest") }
      if fields["path"] == .string("") { fields.removeValue(forKey: "path") }
      if fields["hostname"] == .string("") { fields.removeValue(forKey: "hostname") }
      return .object(fields)
    }
    guard normalized == ingress(receipt) else { throw CloudflareProvisioningError.conflict }
    return false
  }

  func configure(_ receipt: CloudflareProvisioningReceipt, id: String) async throws {
    // A fresh tunnel has no ID at preflight, and the PUT replaces its entire configuration.
    let needsUpdate = try await needsIngress(receipt, id: id)
    try Task.checkCancellation()
    guard needsUpdate else { return }

    let body = JSONValue.object(["config": .object(["ingress": .array(ingress(receipt))])])
    _ = try await request(
      ["tunnels", "config", "update", id, "--body", try encode(body)], accountID: receipt.accountID)
    guard try await !needsIngress(receipt, id: id) else {
      throw CloudflareProvisioningError.conflict
    }
  }

  func verifyDNS(_ receipt: CloudflareProvisioningReceipt) async throws {
    let records = try await list(
      Record.self,
      ["dns", "records", "list", "--zone", receipt.zoneID, "--name", receipt.hostname],
      accountID: receipt.accountID)
    guard let recordID = receipt.dnsRecordID, let id = receipt.tunnelID else {
      guard records.isEmpty else { throw CloudflareProvisioningError.conflict }
      return
    }
    guard records.count == 1, let record = records.first, record.id == recordID,
      record.zoneID ?? receipt.zoneID == receipt.zoneID,
      record.type == "CNAME", record.name.lowercased() == receipt.hostname,
      record.content?.lowercased() == "\(id).cfargotunnel.com", record.proxied == true
    else { throw CloudflareProvisioningError.conflict }
  }

  func createDNS(_ receipt: CloudflareProvisioningReceipt, id: String) async throws -> String {
    let body = JSONValue.object([
      "type": .string("CNAME"), "name": .string(receipt.hostname),
      "content": .string("\(id).cfargotunnel.com"), "proxied": .bool(true),
    ])
    let record = try await request(
      ["dns", "records", "create", "--zone", receipt.zoneID, "--body", try encode(body)],
      accountID: receipt.accountID
    ).decode(Resource.self)
    guard CloudflareProvisioningReceipt.isResourceID(record.id) else {
      throw CloudflareProvisioningError.invalidResponse
    }
    return record.id
  }

  private func encode(_ body: JSONValue) throws -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    return String(decoding: try encoder.encode(body), as: UTF8.self)
  }

  func token(_ receipt: CloudflareProvisioningReceipt, id: String) async throws -> String {
    let token = try await request(["tunnels", "token", "get", id], accountID: receipt.accountID)
      .decode(String.self)
    guard !token.isEmpty, token.utf8.allSatisfy({ (33...126).contains($0) }) else {
      throw CloudflareProvisioningError.invalidResponse
    }
    return token
  }
}

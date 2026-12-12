import ComputerMCPCore
import Foundation

/// One tunnel run. The lock spans the backing commit so close and the next
/// transaction can only observe a complete authorization decision.
package final class EphemeralOAuthStore: OAuthStore, @unchecked Sendable {
  private let tunnelID: String
  private let backing: any OAuthStore
  private let lock = NSRecursiveLock()
  private var writing = false
  private var records: RunRecords? = RunRecords()

  package init(tunnelID: String, backing: any OAuthStore) {
    self.tunnelID = tunnelID
    self.backing = backing
  }

  package func close() {
    lock.withLock { records = nil }
  }

  package func oauthTransaction<Result>(
    _ body: (any OAuthStoreTransaction) throws -> Result
  ) throws -> Result {
    try lock.withLock {
      // Reject a nested write before it can reenter the database writer.
      guard !writing, let snapshot = records else { throw OAuthError.accessDenied }
      writing = true
      defer { writing = false }
      let (result, committed) = try backing.oauthTransaction { database in
        let transaction = RunTransaction(tunnelID: tunnelID, records: snapshot, database: database)
        defer { transaction.invalidate() }
        let result = try body(transaction)
        guard records != nil else { throw OAuthError.accessDenied }
        return (result, transaction.records)
      }
      guard records != nil else { throw OAuthError.accessDenied }
      records = committed
      return result
    }
  }
}

private struct RunRecords {
  var requests: [String: OAuthAuthorizationRequest] = [:]
  var grants: [String: OAuthGrant] = [:]
  var codes: [String: OAuthAuthorizationCode] = [:]
  var tokens: [String: OAuthToken] = [:]
}

private final class RunTransaction: OAuthStoreTransaction {
  private let tunnelID: String
  private(set) var records: RunRecords
  private var database: (any OAuthStoreTransaction)?

  init(tunnelID: String, records: RunRecords, database: any OAuthStoreTransaction) {
    self.tunnelID = tunnelID
    self.records = records
    self.database = database
  }

  // The caller can return the transaction itself from the closure. Release
  // both the borrowed database handle and the run snapshot before commit.
  func invalidate() {
    database = nil
    records = RunRecords()
  }

  private func access<Result>(
    _ body: (inout RunRecords, any OAuthStoreTransaction) throws -> Result
  ) throws -> Result {
    guard let database else { throw OAuthError.accessDenied }
    return try body(&records, database)
  }

  func profile(id: GatewayProfileID) throws -> ProfileGrant? {
    try access { try $1.profile(id: id) }
  }

  func projectIDs() throws -> Set<String> {
    try access { try $1.projectIDs() }
  }

  func audit(_ event: AuditEvent) throws {
    try access { _, database in
      if let id = event.tunnelInstanceID, id != tunnelID { throw OAuthError.accessDenied }
      try database.audit(event)
    }
  }

  func requests(tunnelID: String) throws -> [OAuthAuthorizationRequest] {
    try access { records, _ in
      guard tunnelID == self.tunnelID else { return [] }
      return records.requests.values.sorted { $0.id < $1.id }
    }
  }

  func save(_ request: OAuthAuthorizationRequest) throws {
    try access { records, _ in
      guard request.tunnelID == tunnelID else { throw OAuthError.accessDenied }
      guard
        !records.requests.values.contains(where: {
          $0.id != request.id
            && ($0.pairingCode == request.pairingCode || $0.statusDigest == request.statusDigest)
        })
      else { throw OAuthError.invalidRequest }
      try Self.save(request, key: request.id, in: &records.requests)
    }
  }

  func grant(id: String) throws -> OAuthGrant? {
    try access { records, _ in records.grants[id] }
  }

  func grants(tunnelID: String) throws -> [OAuthGrant] {
    try access { records, _ in
      guard tunnelID == self.tunnelID else { return [] }
      return records.grants.values.sorted { $0.id < $1.id }
    }
  }

  func save(_ grant: OAuthGrant) throws {
    try access { records, _ in
      guard grant.tunnelID == tunnelID else { throw OAuthError.accessDenied }
      try Self.save(grant, key: grant.id, in: &records.grants)
    }
  }

  func code(digest: String) throws -> OAuthAuthorizationCode? {
    try access { records, _ in records.codes[digest] }
  }

  func save(_ code: OAuthAuthorizationCode) throws {
    try access { records, _ in
      guard records.grants[code.grantID] != nil else { throw OAuthError.invalidGrant }
      try Self.save(code, key: code.digest, in: &records.codes)
    }
  }

  func token(digest: String) throws -> OAuthToken? {
    try access { records, _ in records.tokens[digest] }
  }

  func save(_ token: OAuthToken) throws {
    try access { records, _ in
      guard records.grants[token.grantID] != nil else { throw OAuthError.invalidGrant }
      try Self.save(token, key: token.digest, in: &records.tokens)
    }
  }

  func endAuthorizations(tunnelID: String) throws {
    try access { records, _ in
      guard tunnelID == self.tunnelID else { return }
      records.requests.removeAll()
      records.codes.removeAll()
    }
  }

  func prune(before now: Date) throws {
    try access { records, _ in
      let cutoff = now.addingTimeInterval(-OAuthLimits.requestLifetime)
      records.requests = records.requests.filter { $0.value.expiresAt >= cutoff }
      records.codes = records.codes.filter { $0.value.expiresAt >= now }
      records.tokens = records.tokens.filter {
        $0.value.kind == .refresh || $0.value.expiresAt >= now
      }
    }
  }

  // Bound each collection independently. At capacity, allow revocations and
  // other updates, and refuse new rows instead of evicting replay evidence.
  private static func save<Value>(_ value: Value, key: String, in rows: inout [String: Value])
    throws
  {
    guard rows.count < 4_096 || rows[key] != nil else { throw OAuthError.rateLimited }
    rows[key] = value
  }
}

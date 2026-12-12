import ComputerMCPCore
import ComputerMCPPersistence
import Foundation
import GRDB
import Testing

@testable import ComputerMCPAuthorization
@testable import ComputerMCPGateway

@Suite(.timeLimit(.minutes(1)))
struct EphemeralOAuthStoreTests {
  @Test func commitFailureRollsBackRunAndDatabaseTogether() throws {
    let connection = try GatewayDatabaseConnection(inMemory: ())
    let database = GatewayDatabase(connection: connection)
    let store = EphemeralOAuthStore(
      tunnelID: "quick", backing: FailingCommitStore(database: database))
    #expect(throws: CommitFailure.injected) {
      try store.oauthTransaction { tx in
        try tx.save(grant())
        try tx.audit(event())
      }
    }
    // The failure is injected after the body succeeds, inside the backing transaction.
    let reader = EphemeralOAuthStore(tunnelID: "quick", backing: database)
    #expect(try reader.oauthTransaction { try $0.grant(id: "grant") } == nil)
    try connection.writer.read { (db: Database) throws in
      #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM auditEvents") == 0)
    }
    #expect(throws: CommitFailure.injected) {
      try store.oauthTransaction { tx in
        #expect(try tx.grant(id: "grant") == nil)
      }
    }
  }

  @Test func runRecordsStayIsolatedWhileProfileProjectAndAuditUseBackingTransaction() throws {
    let connection = try GatewayDatabaseConnection(inMemory: ())
    let database = GatewayDatabase(connection: connection)
    try database.saveProject(.init(id: "project", displayName: "Project", rootPath: "/tmp/project"))
    let profile = ProfileGrant(id: .cloudflareObserve, allowedCallers: [.cloudflareTunnel])
    try database.saveProfile(profile)
    let persistedProfile = try database.oauthTransaction { try $0.profile(id: .cloudflareObserve) }
    let store = EphemeralOAuthStore(tunnelID: "quick", backing: database)
    let other = EphemeralOAuthStore(tunnelID: "quick", backing: database)
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    try store.oauthTransaction { tx in
      #expect(
        try tx.profile(id: .cloudflareObserve)
          == persistedProfile)
      #expect(try tx.projectIDs().contains("project"))
      try tx.save(request(expiry: now))
      try tx.save(grant())
      try tx.save(code(expiry: now))
      try tx.save(token("access", kind: .access, expiry: now))
      try tx.save(token("refresh", kind: .refresh, expiry: now))
      try tx.audit(event())
    }
    try other.oauthTransaction { tx in
      #expect(try tx.requests(tunnelID: "quick").isEmpty)
      #expect(try tx.grants(tunnelID: "quick").isEmpty)
      #expect(try tx.code(digest: "code") == nil)
      #expect(try tx.token(digest: "access") == nil)
    }
    try database.oauthTransaction { tx in
      #expect(try tx.requests(tunnelID: "quick").isEmpty)
      #expect(try tx.grants(tunnelID: "quick").isEmpty)
      #expect(try tx.code(digest: "code") == nil)
      #expect(try tx.token(digest: "access") == nil)
      #expect(try tx.token(digest: "refresh") == nil)
    }
    try connection.writer.read { (db: Database) throws in
      #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM auditEvents") == 1)
    }
    try store.oauthTransaction { tx in
      #expect(try tx.requests(tunnelID: "other").isEmpty)
      #expect(try tx.grants(tunnelID: "other").isEmpty)
      try tx.prune(before: now.addingTimeInterval(OAuthLimits.requestLifetime + 1))
      #expect(try tx.requests(tunnelID: "quick").isEmpty)
      #expect(try tx.code(digest: "code") == nil)
      #expect(try tx.token(digest: "access") == nil)
      #expect(try tx.token(digest: "refresh") != nil)
      #expect(try tx.grant(id: "grant") != nil)
    }
    store.close()
    #expect(throws: OAuthError.accessDenied) { try store.oauthTransaction { _ in } }
  }

  @Test func closeWaitsForTransactionAndRejectsFutureWrites() async throws {
    let database = try GatewayDatabase(inMemory: ())
    let store = EphemeralOAuthStore(tunnelID: "quick", backing: database)
    let state = CloseTestState()
    let release = DispatchSemaphore(value: 0)
    let writer = Task {
      try await offExecutor {
        try store.oauthTransaction { tx in
          try tx.save(grant())
          state.markEntered()
          guard release.wait(timeout: .now() + 10) == .success else { throw CommitFailure.timeout }
          try tx.audit(event())
        }
      }
    }
    guard await waitUntil({ state.entered }) else {
      release.signal()
      _ = await writer.result
      throw CommitFailure.timeout
    }
    let closer = Task {
      try await offExecutor {
        state.markClosing()
        store.close()
        state.markClosed()
      }
    }
    let closing = await waitUntil({ state.closing })
    #expect(closing)
    if closing { try? await Task.sleep(for: .milliseconds(100)) }
    #expect(!state.closed)
    release.signal()
    let writerResult = await writer.result
    let closerResult = await closer.result
    try writerResult.get()
    try closerResult.get()
    #expect(state.closed)
    #expect(try database.auditEvents(limit: 10).contains { $0.capabilityID == "oauth.test" })
    #expect(throws: OAuthError.accessDenied) { try store.oauthTransaction { _ in } }
  }
}

private final class CloseTestState: @unchecked Sendable {
  private let lock = NSLock()
  private var values = (entered: false, closing: false, closed: false)
  var entered: Bool { lock.withLock { values.entered } }
  var closing: Bool { lock.withLock { values.closing } }
  var closed: Bool { lock.withLock { values.closed } }
  func markEntered() { lock.withLock { values.entered = true } }
  func markClosing() { lock.withLock { values.closing = true } }
  func markClosed() { lock.withLock { values.closed = true } }
}

private func offExecutor<Value: Sendable>(
  _ operation: @escaping @Sendable () throws -> Value
) async throws -> Value {
  try await withCheckedThrowingContinuation { continuation in
    DispatchQueue.global().async {
      continuation.resume(with: Result { try operation() })
    }
  }
}

private func waitUntil(_ condition: () -> Bool) async -> Bool {
  for _ in 0..<500 {
    if condition() { return true }
    try? await Task.sleep(for: .milliseconds(10))
  }
  return condition()
}

private enum CommitFailure: Error, Equatable { case injected, timeout }
private struct FailingCommitStore: OAuthStore {
  let database: GatewayDatabase
  func oauthTransaction<Result>(_ body: (any OAuthStoreTransaction) throws -> Result) throws
    -> Result
  {
    try database.oauthTransaction { tx in
      _ = try body(tx)
      throw CommitFailure.injected
    }
  }
}
private func grant() -> OAuthGrant {
  .init(
    id: "grant", tunnelID: "quick", clientID: "https://client.example/cimd",
    redirectHost: "client.example", profileID: .cloudflareObserve,
    resource: "https://quick.example/mcp", scope: "mcp",
    createdAt: Date(timeIntervalSince1970: 1_800_000_000))
}
private func request(expiry: Date) -> OAuthAuthorizationRequest {
  .init(
    id: "request", pairingCode: "ABCDEF", statusDigest: "status", tunnelID: "quick",
    clientID: "https://client.example/cimd", redirectURI: "https://client.example/callback",
    state: "state", codeChallenge: "challenge", resource: "https://quick.example/mcp", scope: "mcp",
    createdAt: expiry, expiresAt: expiry, status: .pending)
}
private func code(expiry: Date) -> OAuthAuthorizationCode {
  .init(
    digest: "code", grantID: "grant", clientID: "https://client.example/cimd",
    redirectURI: "https://client.example/callback", codeChallenge: "challenge",
    resource: "https://quick.example/mcp", scope: "mcp", expiresAt: expiry)
}
private func token(_ digest: String, kind: OAuthToken.Kind, expiry: Date) -> OAuthToken {
  .init(
    digest: digest, kind: kind, grantID: "grant", resource: "https://quick.example/mcp",
    scope: "mcp", expiresAt: expiry)
}
private func event() -> AuditEvent {
  .init(
    requestID: "fixture", caller: .localApp, tunnelInstanceID: "quick",
    profileID: .cloudflareObserve, capabilityID: "oauth.test", decision: .allowed)
}

import ComputerMCPCore
import Testing

@testable import ComputerMCPGateway

struct TemporaryFullAccessTests {
  @Test func quickSessionCannotPersistOrRestoreFullAccess() throws {
    let database = try GatewayDatabase(inMemory: ())
    let profile = ProfileGrant(
      id: .cloudflareOperate, fullAccess: true, allowedCallers: [.cloudflareTunnel])
    try database.saveProfile(profile)
    let session = GatewayControlSession(
      principalID: "quick-client", profileID: .cloudflareOperate, caller: .cloudflareTunnel,
      database: database, allowsPersistentAccess: false)
    #expect(session.snapshot.maximumConsentLifetime == .thisSession)
    #expect(throws: (any Error).self) {
      try session.approveFullAccess(lifetime: .alwaysAllowClient, expectedRevision: 0)
    }
    #expect(session.snapshot.fullAccessConsent == nil)
    let approved = try session.approveFullAccess(lifetime: .thisSession, expectedRevision: 0)
    #expect(approved.fullAccessConsent?.lifetime == .thisSession)
    #expect(try database.clientTrusts().isEmpty)
    session.end()
    let replacement = GatewayControlSession(
      principalID: "quick-client", profileID: .cloudflareOperate, caller: .cloudflareTunnel,
      database: database, allowsPersistentAccess: false)
    try replacement.restoreTrustedAccess()
    #expect(replacement.snapshot.fullAccessConsent == nil)
  }
}

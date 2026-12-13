import ComputerMCPCore
import ComputerMCPPermissions
import ComputerMCPPersistence
import ComputerMCPPlatform
import ComputerMCPTestSupport
import Foundation
import Testing

@testable import ComputerMCPGateway

struct TemporaryFullAccessTests {
  @Test func quickSessionCannotPersistOrRestoreFullAccess() throws {
    let directory = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
      .appendingPathComponent(".build/quick-consent-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let root = try ProjectPathResolver.canonicalProject(directory)
    let database = try GatewayDatabase(inMemory: ())
    let counter = TestAuthorizationEpochCounter()
    let store = database.permissionStore(counter: counter)
    let service = GatewayPermissionService(store: store, policyReader: TestManagedPolicyReader())
    var profile = ProfileGrant(
      id: .cloudflareOperate, fullAccess: true, allowedCallers: [.cloudflareTunnel])
    profile.projectNetworks["*"] = .trusted
    try profile.permissions.set(.granted(.access), for: .screen)
    try profile.permissions.set(.granted(.read), for: .project("fixture"))
    try database.saveProfile(profile)
    let savedProfile = try #require(database.profiles().first)
    try database.saveProject(.init(id: "fixture", displayName: "Fixture", rootPath: root.path))
    try store.transactionWithDatabase { _, ledger in
      var environment = ledger.environment
      environment.paths = try PathEnvironmentSnapshot(projects: [
        .init(id: "fixture", root: CanonicalPath(root.path))
      ])
      _ = try ledger.reconcile(environment: environment, expectedRevision: ledger.revision)
    }
    let context = ExecutionContext(
      caller: .cloudflareTunnel, profileID: .cloudflareOperate, trustedPrincipalID: "quick-client")
    let subject = try GatewayPermissionSubject(context: context)
    let requirements = try InvocationRequirements(
      actions: [
        .init(requirement: .init(.screen, .access)),
        .init(requirement: .init(.project("fixture"), .read)),
      ], mode: .fullAccess(.standing), sandboxProjectID: "fixture", execution: .background)
    func admit(_ session: GatewayControlSession) throws -> AuthorizationDecision {
      try service.admit(
        subject: subject, tool: "fixture", projectID: nil, argumentsDigest: UUID().uuidString,
        requirements: requirements, connectionID: session.id)
    }
    let session = GatewayControlSession(
      principalID: "quick-client", profileID: .cloudflareOperate, caller: .cloudflareTunnel,
      database: database, permissionService: service, allowsPersistentAccess: false)
    #expect(session.snapshot.maximumConsentLifetime == .thisSession)
    #expect(try !session.apply(to: savedProfile, context: context).fullAccess)
    #expect(try admit(session) == .denied(.fullAccessRequiresConsent))
    #expect(
      throws: GatewayToolError.invalidArguments(
        "[policy.control_session_denied] A temporary connection can only be approved for this session."
      )
    ) {
      try session.approveFullAccess(lifetime: .alwaysAllowClient, expectedRevision: 0)
    }
    #expect(session.snapshot.fullAccessConsent == nil)
    #expect(try admit(session) == .denied(.fullAccessRequiresConsent))
    let approved = try session.approveFullAccess(lifetime: .thisSession, expectedRevision: 0)
    #expect(approved.fullAccessConsent?.lifetime == .thisSession)
    #expect(try session.apply(to: savedProfile, context: context).fullAccess)
    if case .allowed = try admit(session) {
    } else {
      Issue.record("Session approval must authorize the configured Full Access operation")
    }
    #expect(try database.clientTrusts().isEmpty)
    session.end()
    let replacement = GatewayControlSession(
      principalID: "quick-client", profileID: .cloudflareOperate, caller: .cloudflareTunnel,
      database: database, permissionService: service, allowsPersistentAccess: false)
    try replacement.restoreTrustedAccess()
    #expect(replacement.snapshot.fullAccessConsent == nil)
    #expect(try !replacement.apply(to: savedProfile, context: context).fullAccess)
    #expect(try admit(replacement) == .denied(.fullAccessRequiresConsent))
  }
}

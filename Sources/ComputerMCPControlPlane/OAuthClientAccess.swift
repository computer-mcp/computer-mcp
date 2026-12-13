import ComputerMCPAuthorization
import ComputerMCPCore
import ComputerMCPGateway
import ComputerMCPTunnels
import Foundation

package struct OAuthPendingAuthorization: Codable, Equatable, Sendable, Identifiable {
  package let id: String
  package let tunnelID: String
  package let pairingCode: String
  package let clientHost: String
  package let redirectHost: String
  package let createdAt: Date
  package let expiresAt: Date

  package init(
    id: String, tunnelID: String, pairingCode: String, clientHost: String, redirectHost: String,
    createdAt: Date, expiresAt: Date
  ) {
    self.id = id
    self.tunnelID = tunnelID
    self.pairingCode = pairingCode
    self.clientHost = clientHost
    self.redirectHost = redirectHost
    self.createdAt = createdAt
    self.expiresAt = expiresAt
  }

  init(_ request: OAuthAuthorizationRequest) {
    id = request.id
    tunnelID = request.tunnelID
    pairingCode = request.pairingCode
    clientHost = request.clientHost
    redirectHost = request.redirectHost
    createdAt = request.createdAt
    expiresAt = request.expiresAt
  }
}

extension AppControlPlaneService {
  func oauthServer(for profile: CloudflareTunnelConfiguration) -> OAuthAuthorizationServer {
    let sessions = cloudflareOAuthSessions[profile.id] ?? GatewayOAuthSessions()
    cloudflareOAuthSessions[profile.id] = sessions
    return OAuthAuthorizationServer(
      configuration: .init(
        tunnelID: profile.id, tunnelName: profile.tunnelName,
        hostname: profile.publicHostname, clientAllowlist: profile.oauthClientAllowlist),
      store: database, identifier: oauthClientIdentifier,
      endSessions: { principalID in await sessions.end(principalID: principalID) })
  }

  private func oauthServers(
    tunnelID: String?, includeDisabled: Bool = false
  ) throws -> [OAuthAuthorizationServer] {
    var servers = try cloudflareTunnelConfigurations().filter {
      (includeDisabled || $0.oauthEnabled) && (tunnelID == nil || $0.id == tunnelID)
    }.map { oauthServer(for: $0) }
    if let runtime = quickRuntime, runtime.process.isRunning,
      tunnelID == nil || tunnelID == runtime.connection.id
    {
      servers.append(runtime.server)
    }
    return servers
  }

  package func oauthAuthorizations(tunnelID: String? = nil, approver: GatewayCallerKind = .localApp)
    async throws -> [OAuthPendingAuthorization]
  {
    try requireOAuthOwner(approver)
    var requests: [OAuthPendingAuthorization] = []
    for server in try oauthServers(tunnelID: tunnelID) {
      requests += try await server.pendingRequests(approver: approver).map(
        OAuthPendingAuthorization.init)
    }
    return requests.sorted { $0.id < $1.id }
  }

  package func authorizeOAuthClient(
    pairingCode: String, tunnelID: String? = nil,
    profileID: GatewayProfileID, expectedAuthorizationDigest: String? = nil,
    approver: GatewayCallerKind = .localApp
  ) async throws -> OAuthGrant {
    let requests = try await oauthAuthorizations(tunnelID: tunnelID, approver: approver)
      .filter { $0.pairingCode == pairingCode.uppercased() }
    guard requests.count == 1, let request = requests.first else { throw OAuthError.invalidRequest }
    await beginCloudflareCredentialMutation(profileID: request.tunnelID)
    defer { endCloudflareCredentialMutation(profileID: request.tunnelID) }
    await manifestStore.publicationLock.acquire()
    defer { manifestStore.publicationLock.release() }
    try Task.checkCancellation()
    let inputs = try gatewayInputs()
    guard
      let server = try oauthServers(tunnelID: request.tunnelID).first,
      let base = try await baseProfileGrants(inputs: inputs).first(where: {
        $0.id == profileID
      })
    else { throw OAuthError.invalidRequest }
    let willCommit = oauthApprovalWillCommit
    return try await server.approve(
      pairingCode: request.pairingCode,
      profile: { transaction in
        guard
          try transaction.requests(tunnelID: request.tunnelID).contains(where: {
            $0.id == request.id && $0.status == .pending
          })
        else { throw OAuthError.invalidRequest }
        guard let profile = try transaction.profile(id: base.id),
          profile.allowedCallers.contains(.cloudflareTunnel)
        else { throw OAuthError.invalidRequest }
        if let expectedAuthorizationDigest,
          try OAuthApprovalProfile(grant: profile).authorizationDigest
            != expectedAuthorizationDigest
        {
          throw GatewayToolError.invalidArguments(
            "Profile authorization changed. Reload the profile and review it before approving.")
        }
        try willCommit()
        try Task.checkCancellation()
        return profile
      }, approver: approver)
  }

  package func denyOAuthAuthorization(
    pairingCode: String, tunnelID: String? = nil,
    approver: GatewayCallerKind = .localApp
  ) async throws {
    let requests = try await oauthAuthorizations(tunnelID: tunnelID, approver: approver)
      .filter { $0.pairingCode == pairingCode.uppercased() }
    guard requests.count == 1, let request = requests.first,
      let server = try oauthServers(tunnelID: request.tunnelID).first
    else { throw OAuthError.invalidRequest }
    try await server.deny(pairingCode: request.pairingCode, approver: approver)
  }

  package func oauthGrants(tunnelID: String? = nil, approver: GatewayCallerKind = .localApp)
    async throws -> [OAuthGrant]
  {
    try requireOAuthOwner(approver)
    var grants: [OAuthGrant] = []
    for server in try oauthServers(tunnelID: tunnelID, includeDisabled: true) {
      grants += try await server.grants(approver: approver)
    }
    return grants.sorted { $0.id < $1.id }
  }

  package func revokeOAuthGrant(id: String, approver: GatewayCallerKind = .localApp) async throws {
    try requireOAuthOwner(approver)
    let grant =
      try database.oauthTransaction { try $0.grant(id: id) }
      ?? quickRuntime?.admission.store.oauthTransaction { try $0.grant(id: id) }
    guard let grant,
      let server = try oauthServers(tunnelID: grant.tunnelID, includeDisabled: true).first
    else { throw OAuthError.invalidRequest }
    try await server.revokeGrant(id: id, approver: approver)
  }

  private func requireOAuthOwner(_ caller: GatewayCallerKind) throws {
    guard caller == .localApp || caller == .localCLI else { throw OAuthError.accessDenied }
  }
}

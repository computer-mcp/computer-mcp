import ComputerMCPCore
import ComputerMCPPermissions
import ComputerMCPPersistence
import ComputerMCPProcess
import Foundation
import GRDB

extension GatewayPermissionService {
  static func executionApproval(
    review: GatewayProviderReview, database: Database, ledger: PermissionLedger
  ) throws -> GatewayProviderApproval {
    guard try GatewayDatabase.configurationState(in: database) == review.configuration else {
      throw GatewayPermissionError.invalidBinding
    }
    guard let approval = try currentExecutionApproval(review, database: database, ledger: ledger)
    else {
      throw GatewayToolError.disabled(
        "[provider.approval_required] This provider requires owner approval before discovery or execution. "
          + "Approve the provider in Privacy & Security on the host, then retry through that host.")
    }
    return approval
  }

  private static func currentExecutionApproval(
    _ review: GatewayProviderReview, database: Database, ledger: PermissionLedger
  ) throws -> GatewayProviderApproval? {
    guard let record = try ProviderAuthorityRecord.load(review.identity, in: database) else {
      return nil
    }
    let approval = try providerApproval(record)
    guard approval.enabled, approval.sourceDigest == review.sourceDigest,
      approval.epoch == ledger.authorizationEpochID
    else { throw GatewayPermissionError.invalidBinding }
    return approval
  }

  static func providerRequirements(
    approval: GatewayProviderApproval, caller: InvocationAuthorization?
  ) -> InvocationRequirements {
    let permission: Permission =
      switch approval.identity {
      case .package(let name): .plugin(name)
      case .localServer(let name): .mcpServer(name)
      }
    let required = caller?.requirements
    let effects =
      caller?.basis.compactMap { element -> PermissionAction? in
        guard case .permission(let grant) = element, grant.requirement.permission != permission
        else { return nil }
        return PermissionAction(
          requirement: grant.requirement, scope: grant.scope, pluginPurpose: grant.pluginPurpose)
      } ?? []
    return InvocationRequirements(
      actions: (required?.actions.filter { $0.requirement.permission != permission } ?? [])
        + effects,
      paths: required?.paths ?? [], networks: required?.networks ?? [],
      mode: caller == nil ? .sandbox : (approval.fullAccessConsent?.mode ?? .sandbox),
      sandboxProjectID: required?.sandboxProjectID, execution: required?.execution,
      providers: [
        ProviderRequirement(
          provider: approval.identity, digest: approval.requirementDigest, conservative: false)
      ])
  }

  /// Commit consumption only when both principals admit this call. A missing
  /// provider permission must not spend the delegator's one-time grant.
  static func admitProviderCall(
    source: GatewayProviderSource, invocation: InvocationIdentity,
    requirements: InvocationRequirements, retryIDs: Set<UUID>, connectionID: String?,
    now: Date, database: Database, ledger: inout PermissionLedger,
    callbackExecutionID: UUID? = nil
  ) throws -> (AuthorizationDecision, ProviderExecutionBinding?) {
    let approval: GatewayProviderApproval
    do {
      approval = try executionApproval(review: source.review, database: database, ledger: ledger)
    } catch GatewayPermissionError.invalidBinding {
      guard source.registrationKind == .mcp, callbackExecutionID == nil,
        let projectID = invocation.projectID,
        try observedDependentRemoval(
          from: source.review.configuration, sourceProjectID: projectID, in: database),
        let current = try currentExecutionApproval(
          source.review, database: database, ledger: ledger)
      else { throw GatewayPermissionError.invalidBinding }

      // Check simultaneous refusals on a copy so the stale call cannot spend a grant.
      var observation = ledger
      do {
        let (_, binding) = try authorizeProviderCall(
          source: source, approval: current, invocation: invocation, requirements: requirements,
          retryIDs: retryIDs, connectionID: connectionID, now: now, ledger: &observation)
        guard binding != nil else { throw GatewayPermissionError.invalidBinding }
      } catch is PermissionModelError {
        throw GatewayPermissionError.invalidBinding
      }
      throw GatewayDatabaseError.configurationChanged
    }
    return try authorizeProviderCall(
      source: source, approval: approval, invocation: invocation, requirements: requirements,
      retryIDs: retryIDs, connectionID: connectionID, now: now, ledger: &ledger,
      callbackExecutionID: callbackExecutionID)
  }

  private static func observedDependentRemoval(
    from reviewed: GatewayDatabase.ConfigurationState,
    sourceProjectID: String, in database: Database
  ) throws -> Bool {
    let current = try GatewayDatabase.configurationState(in: database)
    let currentByID = Dictionary(
      uniqueKeysWithValues: current.derivedProjects.map { ($0.projectID, $0) })
    var projects = reviewed.projects
    var derived = reviewed.derivedProjects
    guard let index = derived.firstIndex(where: { currentByID[$0.projectID] != $0 }),
      let source = projects.first(where: { $0.id == sourceProjectID }),
      !derived.contains(where: { $0.projectID == sourceProjectID })
    else { return false }
    let child = derived[index]
    guard child.source.id == sourceProjectID,
      child.source.registeredAt.databaseValue == source.createdAt.databaseValue,
      child.source.root == GatewayDatabase.canonicalProjectRoot(source.rootPath),
      child.worktree != nil,
      let project = projects.first(where: { $0.id == child.projectID && $0.rootPath == child.root })
    else { return false }

    let observed = currentByID[child.projectID]
    switch (child.state, observed) {
    case (.active, let next?) where next.beginsRemoval(of: child) || next.isPublication(of: child):
      derived[index] = next
    case (.active, nil), (.removing, nil):
      derived.remove(at: index)
      projects.removeAll { $0.id == child.projectID }
    default:
      return false
    }
    guard
      current
        == .init(
          projects: projects, projectAliases: reviewed.projectAliases, profiles: reviewed.profiles,
          plugins: reviewed.plugins, profileSource: reviewed.profileSource, derivedProjects: derived
        )
    else { return false }
    guard observed?.state == .active else { return true }

    // A matching running operation establishes removal context for the publication window.
    return try HostOperationStore.unfinished(in: database).contains { operation in
      let binding = operation.binding
      return operation.state == .running && binding.action == .projectRemoval
        && binding.admission.sourceProjectID == sourceProjectID
        && binding.admission.projectID == project.id
        && binding.sourceRegisteredAt == source.createdAt
        && binding.projectRegisteredAt == project.createdAt
        && binding.worktreeID == child.provenance.worktreeID
    }
  }

  private static func authorizeProviderCall(
    source: GatewayProviderSource, approval: GatewayProviderApproval,
    invocation: InvocationIdentity,
    requirements: InvocationRequirements, retryIDs: Set<UUID>, connectionID: String?,
    now: Date, ledger: inout PermissionLedger, callbackExecutionID: UUID? = nil
  ) throws -> (AuthorizationDecision, ProviderExecutionBinding?) {
    let callerRetries = retryIDs.filter {
      ledger.requests[$0]?.invocation.principal == invocation.principal
        || ledger.requests[$0] == nil
    }
    let providerRetries = retryIDs.filter {
      ledger.requests[$0]?.invocation.principal == approval.principal
    }
    func caller(_ ledger: inout PermissionLedger) throws -> AuthorizationDecision {
      try ledger.authorize(
        invocation: invocation, requirements: requirements,
        retryIDs: callerRetries, connectionID: connectionID,
        callbackExecutionID: callbackExecutionID, now: now)
    }
    var candidate = ledger
    let decision: AuthorizationDecision
    do { decision = try caller(&candidate) } catch {
      return (try caller(&ledger), nil)
    }
    guard case .allowed(let callerProof) = decision else {
      ledger = candidate
      return (decision, nil)
    }
    let ownRequirements = providerRequirements(approval: approval, caller: callerProof)
    let ownInvocation = InvocationIdentity(
      principal: approval.principal, tool: invocation.tool,
      projectID: invocation.projectID, argumentsDigest: invocation.argumentsDigest)
    func provider(_ ledger: inout PermissionLedger) throws -> AuthorizationDecision {
      try ledger.authorize(
        invocation: ownInvocation, requirements: ownRequirements,
        retryIDs: providerRetries, callbackExecutionID: callbackExecutionID, now: now)
    }
    let own: AuthorizationDecision
    do { own = try provider(&candidate) } catch {
      return (try provider(&ledger), nil)
    }
    guard case .allowed(let providerProof) = own else {
      return (try provider(&ledger), nil)
    }
    let binding = try ProviderExecutionBinding(
      identity: source.review.identity,
      registrationID: source.registrationID, sourceDigest: source.review.sourceDigest,
      providerAuthorization: providerProof, delegatingAuthorization: callerProof)
    ledger = candidate
    return (.allowed(callerProof), binding)
  }

  func authorizeProviderExecution(
    review: GatewayProviderReview, registrationID: String,
    caller: InvocationAuthorization?, retryIDs: Set<UUID>,
    replacement: GatewayDiscoveryReplacement? = nil, discoveryCaller: GatewayDiscoveryCaller? = nil
  ) throws -> ProviderExecutionBinding {
    let result: Result<ProviderExecutionBinding, any Error> = try transactionWithPolicy {
      database, ledger, policies in
      _ = try refresh(database, ledger: &ledger, snapshot: policies, now: Date())
      return Result {
        if let replacement {
          let selected = replacement.selected
          guard caller == nil, retryIDs.isEmpty, selected.provider == review.identity,
            selected.registrationID == registrationID, selected.sourceDigest == review.sourceDigest
          else { throw PermissionModelError.invalidAuthorization }
          try selected.validateExpiry(in: &ledger, now: Date())
          try replacement.caller.checkLedger(&ledger, Date())
        }
        let approval = try Self.executionApproval(
          review: review, database: database, ledger: ledger)
        if let reuse = replacement?.reuse {
          guard let binding = reuse.provider,
            let selected = GatewayDiscoverySelection(
              executionID: reuse.executionID, binding: binding),
            selected.provider == review.identity, selected.registrationID == registrationID,
            selected.sourceDigest == review.sourceDigest,
            selected.authorizationIDs == reuse.authority.authorizationIDs
          else { throw PermissionModelError.invalidAuthorization }
          try selected.validate(in: &ledger, operation: .writeInput, now: Date())
          return binding
        }
        if let caller {
          guard try ledger.invocationAccess(caller.id) == caller else {
            throw PermissionModelError.invalidAuthorization
          }
        }
        let requirements = Self.providerRequirements(approval: approval, caller: caller)
        try (replacement?.caller ?? discoveryCaller)?.checkLedger(&ledger, Date())
        let decision = try ledger.authorize(
          invocation: InvocationIdentity(
            principal: approval.principal, tool: caller?.invocation.tool ?? "provider.discovery",
            projectID: caller?.invocation.projectID,
            argumentsDigest: caller?.invocation.argumentsDigest ?? review.sourceDigest),
          requirements: requirements,
          retryIDs: retryIDs.filter {
            ledger.requests[$0]?.invocation.principal == approval.principal
          },
          now: Date())
        switch decision {
        case .allowed(let provider):
          return try ProviderExecutionBinding(
            identity: review.identity, registrationID: registrationID,
            sourceDigest: review.sourceDigest, providerAuthorization: provider,
            delegatingAuthorization: caller)
        case .requests(let requests): throw GatewayPermissionCallError.required(requests)
        case .denied(let reason): throw GatewayPermissionCallError.denied(reason)
        }
      }
    }
    return try result.get()
  }

  func validateProviderExecution(_ binding: ProviderExecutionBinding) throws {
    try store.readWithDatabase { database, ledger in
      guard let record = try ProviderAuthorityRecord.load(binding.identity, in: database) else {
        throw GatewayPermissionError.invalidBinding
      }
      let approval = try Self.providerApproval(record)
      guard approval.enabled, approval.sourceDigest == binding.sourceDigest,
        approval.epoch == ledger.authorizationEpochID,
        binding.authorizationIDs.allSatisfy({ ledger.authorizations[$0] != nil })
      else { throw GatewayPermissionError.invalidBinding }
    }
  }
}

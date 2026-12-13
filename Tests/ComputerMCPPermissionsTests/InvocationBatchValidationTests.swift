import ComputerMCPPermissions
import Foundation
import Testing

struct InvocationBatchValidationTests {
  private func compare(_ original: PermissionLedger, ids: Set<UUID>, succeeds: Bool) {
    var individual = original
    var batch = original
    var individualError: PermissionModelError?
    var batchError: PermissionModelError?
    do {
      for id in ids { _ = try individual.invocationAccess(id) }
    } catch let error as PermissionModelError {
      individualError = error
    } catch {
      Issue.record("Unexpected individual validation error: \(error)")
    }
    do {
      try batch.validateInvocationAccess(ids)
    } catch let error as PermissionModelError {
      batchError = error
    } catch {
      Issue.record("Unexpected batch validation error: \(error)")
    }
    #expect(individualError == batchError)
    #expect(individualError == (succeeds ? nil : .invalidAuthorization))
    #expect(batchError == (succeeds ? nil : .invalidAuthorization))
    #expect(individual == batch)
  }

  @Test func emptyAndMultipleDelegatedProofsMatchIndividualValidation() throws {
    var ledger = PermissionLedger()
    let provider = PluginIdentity.package("worker")
    try ledger.setPermission(
      .granted(.use), for: .plugin("worker"), principal: client,
      expectedRevision: ledger.revision)
    let caller = try authorization(
      from: ledger.authorize(
        invocation: invocation(), actions: [action(.plugin("worker"), .use)], now: instant))
    let worker = try authorization(
      from: ledger.authorize(
        invocation: invocation(principal: .plugin(provider)), actions: [action(.skills)],
        now: instant))
    _ = try ledger.startExecution(
      owner: client, delegatedTo: provider, authorizationIDs: [caller.id, worker.id])
    compare(ledger, ids: [], succeeds: true)
    compare(ledger, ids: [caller.id, worker.id], succeeds: true)
    compare(ledger, ids: [caller.id, worker.id, UUID()], succeeds: false)
    try ledger.finishInvocation(caller.id)
    compare(ledger, ids: [caller.id, worker.id], succeeds: false)
    _ = try ledger.revokeAuthorization(worker.id)
    compare(ledger, ids: [caller.id, worker.id], succeeds: false)
    #expect(!ledger.pendingExecutionTerminations.isEmpty)
  }

  @Test func callbackAfterParentRevocationMatchesIndividualValidation() throws {
    var ledger = PermissionLedger()
    let provider = PluginIdentity.package("worker")
    try ledger.setPermission(
      .granted(.use), for: .plugin("worker"), principal: client,
      expectedRevision: ledger.revision)
    try ledger.setPermission(
      .granted(.access), for: .screen, principal: .plugin(provider),
      expectedRevision: ledger.revision)
    let parentProof = try authorization(
      from: ledger.authorize(
        invocation: invocation(), actions: [action(.plugin("worker"), .use)], now: instant))
    let parentActor = try authorization(
      from: ledger.authorize(
        invocation: invocation(principal: .plugin(provider)), actions: [action(.screen)],
        now: instant))
    let parent = try ledger.startExecution(
      owner: client, delegatedTo: provider, authorizationIDs: [parentProof.id, parentActor.id])
    let callback = try authorization(
      from: ledger.authorize(
        invocation: invocation(digest: "callback"),
        requirements: .init(actions: [action(.plugin("worker"), .use)]),
        callbackExecutionID: parent.id, now: instant))
    let worker = try authorization(
      from: ledger.authorize(
        invocation: invocation(principal: .plugin(provider)), actions: [action(.skills)],
        now: instant))
    compare(ledger, ids: [callback.id, worker.id], succeeds: true)
    _ = try ledger.revokeAuthorization(parentProof.id)
    #expect(ledger.pendingExecutionTerminations.contains(parent.id))
    compare(ledger, ids: [callback.id, worker.id], succeeds: false)
  }

  @Test func invalidFirstIDLeavesLedgerUnchanged() throws {
    var ledger = PermissionLedger()
    let proof = try authorization(
      from: ledger.authorize(invocation: invocation(), actions: [action(.skills)], now: instant))
    try ledger.finishInvocation(proof.id)
    let ids: Set<UUID> = [proof.id]
    let before = ledger
    #expect(throws: PermissionModelError.invalidAuthorization) {
      try ledger.validateInvocationAccess(ids)
    }
    #expect(ledger == before)
    compare(before, ids: ids, succeeds: false)
  }
}

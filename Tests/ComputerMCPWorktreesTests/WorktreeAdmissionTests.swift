import ComputerMCPTestSupport
import Foundation
import Testing

@testable import ComputerMCPWorktrees

@Suite(.nativeIntegration)
struct WorktreeAdmissionTests {
  @Test func bestEffortReleaseRequiresItsRecordedKindAndRetainsWarnings() throws {
    try fixture { directory in
      let journal = try admissionJournal(at: directory)
      let admission = try WorktreeAdmission(topology: VerifiedWorktreeTopology(journal))
      let sandbox = try admission.reserve(ownerID: UUID(), executionID: UUID())
      let program = try admission.reserve(ownerID: UUID(), executionID: UUID(), unconfined: true)
      let operation = UUID()
      _ = try admission.close(operationID: operation)
      #expect(throws: WorktreeError.self) {
        try admission.acknowledgeUnconfined(
          sandbox, operationID: operation, unconfirmedTermination: "not stopped")
      }
      #expect(throws: WorktreeError.self) {
        try admission.acknowledgeUnconfined(
          program, operationID: UUID(), unconfirmedTermination: nil)
      }
      try admission.acknowledgeUnconfined(
        program, operationID: operation, unconfirmedTermination: "PID 42 exit unconfirmed")
      #expect(throws: WorktreeError.self) { try admission.requireDrained(operationID: operation) }
      try admission.acknowledge(sandbox)
      try admission.requireDrained(operationID: operation)
      let restored = try JSONDecoder().decode(
        WorktreeAdmission.self, from: JSONEncoder().encode(admission))
      let warnings = try restored.terminationWarnings(operationID: operation)
      #expect(warnings.contains { $0.contains("outside process-group observation") })
      #expect(
        warnings.contains { $0.contains("PID 42") && $0.contains(program.executionID.uuidString) })
      try restored.reopen(operationID: operation)
      let completed = try restored.reserve(ownerID: UUID(), executionID: UUID(), unconfined: true)
      try restored.acknowledge(completed)
      let retry = UUID()
      _ = try restored.close(operationID: retry)
      #expect(try restored.terminationWarnings(operationID: retry) == warnings)
    }
  }

  @Test func closureSurvivesReopenAndRequiresEveryOwnersAcknowledgement() throws {
    try fixture { directory in
      let journal = try admissionJournal(at: directory)
      let admission = try WorktreeAdmission(topology: VerifiedWorktreeTopology(journal))
      let a = try admission.reserve(ownerID: UUID(), executionID: UUID())
      let b = try admission.reserve(ownerID: UUID(), executionID: UUID())
      let operation = UUID()
      #expect(
        Set(try admission.close(operationID: operation).map(\.executionID)) == [
          a.executionID, b.executionID,
        ])
      let recovered = try WorktreeAdmission(topology: VerifiedWorktreeTopology(journal))
      #expect(recovered == admission)
      #expect(throws: WorktreeError.self) { try recovered.requireOpen(a) }
      #expect(throws: WorktreeError.self) {
        try recovered.reserve(ownerID: UUID(), executionID: UUID())
      }
      #expect(throws: WorktreeError.self) { try recovered.close(operationID: UUID()) }
      try recovered.acknowledge(a)
      try recovered.acknowledge(a)
      #expect(throws: WorktreeError.self) { try recovered.requireDrained(operationID: operation) }
      #expect(throws: WorktreeError.self) { try recovered.reopen(operationID: operation) }
      try recovered.acknowledge(b)
      try recovered.requireDrained(operationID: operation)
      try recovered.reopen(operationID: operation)
      let next = try recovered.reserve(ownerID: UUID(), executionID: UUID())
      try recovered.requireOpen(next)
      try recovered.acknowledge(next)
    }
  }

  @Test func anotherWorktreeCannotAcknowledgeAndLostStateFailsClosed() throws {
    try fixture { directory in
      let f = try WorktreeFixture(directory)
      let service = try f.service()
      let a = try service.admission(projectID: service.create(name: "first").projectID)
      let b = try service.admission(projectID: service.create(name: "second").projectID)
      let use = try a.reserve(ownerID: UUID(), executionID: UUID())
      #expect(throws: WorktreeError.self) { try b.acknowledge(use) }
      let state = f.repository.appendingPathComponent(
        ".git/computer-mcp/admission/\(a.generation.uuidString.lowercased())/state.json")
      try FileManager.default.removeItem(at: state)
      #expect(throws: WorktreeError.self) { try a.close(operationID: UUID()) }
      #expect(throws: WorktreeError.self) { try service.admission(projectID: a.projectID) }
    }
  }
}

private func admissionJournal(at directory: URL) throws -> WorktreeCreationJournal {
  let f = try WorktreePolicyFixture(directory)
  let workspace = try WorktreeDirectory(directory)
  let content = try workspace.child("content", create: true)
  let root = try content.child("checkout", create: true)
  let repositories = try workspace.child("private", create: true)
  let repository = try repositories.child("repository", create: true)
  let objects = try repository.child("objects", create: true)
  let runtime = try workspace.child("runtime", create: true)
  let worktreeID = UUID()
  return WorktreeCreationJournal(
    version: 2, operationID: worktreeID, repository: f.identity,
    record: .init(
      projectID: "worktree-\(worktreeID.uuidString.lowercased())", source: f.source,
      root: root.url.path, provenance: .host(worktreeID: worktreeID, storageGeneration: UUID())),
    branchID: UUID(), branch: "refs/heads/worktree", base: "refs/heads/main",
    baseOID: String(repeating: "a", count: 40), phase: .active, contentParent: content.identity,
    root: root.identity, repositoryParent: repositories.identity, objects: objects.identity,
    runtime: runtime.identity, gitDirectory: repository.identity)
}

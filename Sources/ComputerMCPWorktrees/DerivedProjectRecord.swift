import Foundation

/// Registration generation and canonical root are captured together. A source ID
/// reused for another registration does not confer authority over retained children.
package struct DerivedProjectSource: Codable, Hashable, Sendable {
  package let id: String
  package let root: String
  package let registeredAt: Date

  package init(id: String, root: String, registeredAt: Date) {
    self.id = id
    self.root = root
    self.registeredAt = registeredAt
  }
}

/// The host worktree lifecycle is the only owner of derived project authority.
package enum DerivedProjectProvenance: Codable, Equatable, Sendable {
  case host(worktreeID: UUID, storageGeneration: UUID)

  package var worktreeID: UUID {
    switch self {
    case .host(let worktreeID, _): worktreeID
    }
  }
}

package struct DerivedProjectRecord: Codable, Equatable, Sendable {
  package enum State: String, Codable, Sendable {
    case creating, active, removing, recoveryRequired, sourceUnavailable
  }

  package let projectID: String
  package let source: DerivedProjectSource
  package let root: String
  package let provenance: DerivedProjectProvenance
  package var state: State
  package var revision: Int64
  package var worktree: WorktreeRegistration?

  package init(
    projectID: String, source: DerivedProjectSource, root: String,
    provenance: DerivedProjectProvenance, state: State = .active, revision: Int64 = 1
  ) {
    self.projectID = projectID
    self.source = source
    self.root = root
    self.provenance = provenance
    self.state = state
    self.revision = revision
  }

  package func validate() throws {
    guard !projectID.isEmpty, projectID != "*", !source.id.isEmpty, source.id != "*",
      source.id != projectID, source.registeredAt.timeIntervalSince1970.isFinite,
      revision > 0, revision < Int64.max,
      [root, source.root].allSatisfy({ $0.hasPrefix("/") && !$0.contains("\0") })
    else { throw DerivedProjectStoreError.invalidRecord }
    if state == .active, worktree == nil { throw DerivedProjectStoreError.invalidRecord }
    try worktree?.validate(record: self)
  }

  package func isPublication(of active: Self) -> Bool {
    guard active.state == .active, active.revision > 0, revision > active.revision,
      revision - active.revision == 1, let publishedOID = worktree?.publishedOID
    else { return false }
    var expected = active
    expected.revision = revision
    expected.worktree?.publishedOID = publishedOID
    return self == expected
  }

  package func beginsRemoval(of active: Self) -> Bool {
    guard active.state == .active, active.revision > 0, state == .removing,
      revision > active.revision, worktree?.publishedOID != nil
    else { return false }
    // The preceding active record can include the final publication for removal.
    var beforeRemoval = self
    beforeRemoval.state = .active
    beforeRemoval.revision -= 1
    return beforeRemoval == active || beforeRemoval.isPublication(of: active)
  }
}

package struct ProtectedWorktreeBranch: Codable, Equatable, Sendable {
  package let repository: WorktreeDirectoryIdentity
  package let branchID: UUID
  package let branch: String
  package let base: String
  package let baseOID: String
  package let publishedOID: String
  package let mergedOID: String?
  package let worktreeID: UUID
  package let baseHistory: WorktreeRefHistory?

  package init(
    repository: WorktreeDirectoryIdentity, branchID: UUID, branch: String, base: String,
    baseOID: String, publishedOID: String, worktreeID: UUID, mergedOID: String? = nil,
    baseHistory: WorktreeRefHistory? = nil
  ) {
    self.repository = repository
    self.branchID = branchID
    self.branch = branch
    self.base = base
    self.baseOID = baseOID
    self.publishedOID = publishedOID
    self.mergedOID = mergedOID
    self.worktreeID = worktreeID
    self.baseHistory = baseHistory
  }

  package var repositoryKey: String {
    "\(repository.device):\(repository.inode):\(repository.path)"
  }
}

package enum DerivedProjectStoreError: Error, Equatable {
  case invalidRecord, revisionConflict, activationRequired
}

/// Calls are short atomic transactions. No Git, filesystem, process or runtime
/// work may execute while the store's write transaction is held.
package protocol DerivedProjectStore: Sendable {
  func records() throws -> [DerivedProjectRecord]
  func commit(
    _ record: DerivedProjectRecord, expecting revision: Int64?,
    protecting branch: ProtectedWorktreeBranch?
  ) throws
  func remove(_ id: String, expecting revision: Int64) throws
  func protectedBranches() throws -> [ProtectedWorktreeBranch]
  func releaseProtection(_ branch: ProtectedWorktreeBranch) throws
}

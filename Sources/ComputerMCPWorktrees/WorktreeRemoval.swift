import Foundation

package struct WorktreeRemovalResult: Equatable, Sendable {
  package let projectID: String
  package let branch: String
  package let oid: String
  package let terminationWarnings: [String]
}

package struct ManagedWorktreeRemovalTarget: Equatable, Sendable {
  package let source: DerivedProjectSource
  package let projectID: String
  package let worktreeID: UUID
  package let generation: UUID
  package let revision: Int64

  package init(
    source: DerivedProjectSource, projectID: String, worktreeID: UUID, generation: UUID,
    revision: Int64
  ) {
    self.source = source
    self.projectID = projectID
    self.worktreeID = worktreeID
    self.generation = generation
    self.revision = revision
  }

  func matches(_ record: DerivedProjectRecord) -> Bool {
    record.source == source && record.projectID == projectID && record.state == .active
      && record.provenance == .host(worktreeID: worktreeID, storageGeneration: generation)
      && record.revision == revision
  }
}

package struct ManagedWorktreeRemovalReview: Equatable, Sendable {
  package let operationID: UUID
  package let target: ManagedWorktreeRemovalTarget
  package let path: String
  package let branch: String
  package let head: String
  package let hasUncommittedChanges: Bool
  let repository: WorktreeRepositoryIdentity
  let statusDigest: String
}

struct WorktreeRemovalJournal: Codable {
  enum Phase: String, Codable {
    case closing, preserved, content, repository, runtime, reconciling, unregistering, finished,
      abandoned
  }
  let operationID: UUID
  let repository: WorktreeRepositoryIdentity
  var record: DerivedProjectRecord
  let admission: WorktreeAdmission
  let force: Bool
  var phase: Phase
  var oid: String?
  var terminationWarnings: [String]?
  var guards: WorktreeSourceGuardJournal?
  var repositoryArmed: Bool?
  var reconciliation: WorktreeRecoveryReconciliation?
  var terminal: WorktreeRecoveryTerminal?

  func requireCompletionSpace(limit: Int = WorktreeRecoveryCatalog.byteLimit) throws {
    guard terminal?.receipts != nil, reconciliation != nil else { throw invalidRecoveryMetadata() }
    var largest = self
    largest.repositoryArmed = true
    largest.phase = .unregistering
    // Keep the live guards and the longer unfinished flag in the projection.
    guard try recoveryJSON(largest).count <= limit else {
      throw WorktreeError.busy("Removal completion exceeds its journal byte bound.")
    }
  }
}

private enum WorktreeRemovalPreparation {
  case finished(WorktreeRemovalResult)
  case draining(WorktreeRemovalJournal)
}

extension WorktreeRepository {
  package func reviewRemoval(_ target: ManagedWorktreeRemovalTarget) throws
    -> ManagedWorktreeRemovalReview
  {
    try withLock(validateHead: false) { _ in
      try removalReview(target, operationID: UUID())
    }
  }

  private func removalReview(_ target: ManagedWorktreeRemovalTarget, operationID: UUID) throws
    -> ManagedWorktreeRemovalReview
  {
    guard target.source == source,
      let record = try store.records().first(where: target.matches),
      let creation = try readJournal(target.projectID), creation.phase == .active,
      try matchesActiveRecord(creation, record)
    else { throw WorktreeError.identityChanged("The worktree changed since it was listed.") }
    let topology = try verifyTopology(
      creation, repository: identity, source: source, validateHead: false)
    let head = try privateMetadata(topology).head
    let status = try status(topology)
    try topology.verifyDirectories()
    return .init(
      operationID: operationID, target: target, path: record.root, branch: creation.result.branch,
      head: head, hasUncommittedChanges: !status.isEmpty, repository: identity,
      statusDigest: WorktreeObjectSnapshot.digest(status))
  }

  /// The caller supplies the execution owner's termination barrier and live
  /// authorization, including main-checkout destinations needed by recovery.
  /// A host-reserved `operationID` names a new removal journal; an incomplete
  /// journal of another operation is never adopted under that ID.
  package func remove(
    projectID: String, force: Bool = false, operationID: UUID? = nil,
    limits: WorktreePromotionLimits = .init(),
    review: ManagedWorktreeRemovalReview? = nil,
    terminate: (WorktreeAdmission, UUID) async throws -> Void,
    authorize: (DerivedProjectRecord, [URL]) throws -> Void
  ) async throws -> WorktreeRemovalResult {
    try limits.validate()
    let lock = try acquireLock(validateHead: false)
    defer { lock.release() }
    switch try prepareRemoval(
      projectID: projectID, force: force, operationID: operationID, review: review, lock: lock,
      authorize: authorize)
    {
    case .finished(let result): return result
    case .draining(var journal):
      try await terminate(journal.admission, journal.operationID)
      return try finishDrainedRemoval(
        &journal, lock: lock, limits: limits, review: review,
        authorize: authorize)
    }
  }

  /// A blocking caller keeps Git and the repository lock on its worker while
  /// the execution owner drains writers independently.
  package func remove(
    projectID: String, force: Bool = false, operationID: UUID? = nil,
    limits: WorktreePromotionLimits = .init(),
    terminateSynchronously: (WorktreeAdmission, UUID) throws -> Void,
    authorize: (DerivedProjectRecord, [URL]) throws -> Void
  ) throws -> WorktreeRemovalResult {
    try limits.validate()
    return try withLock(validateHead: false) { lock in
      switch try prepareRemoval(
        projectID: projectID, force: force, operationID: operationID, review: nil, lock: lock,
        authorize: authorize)
      {
      case .finished(let result): return result
      case .draining(var journal):
        try terminateSynchronously(journal.admission, journal.operationID)
        return try finishDrainedRemoval(
          &journal, lock: lock, limits: limits, review: nil,
          authorize: authorize)
      }
    }
  }

  private func prepareRemoval(
    projectID: String, force: Bool, operationID: UUID?, review: ManagedWorktreeRemovalReview?,
    lock: RepositoryLock, authorize: (DerivedProjectRecord, [URL]) throws -> Void
  ) throws -> WorktreeRemovalPreparation {
    if let review {
      guard review.target.projectID == projectID, review.operationID == operationID,
        review.repository == identity, force == review.hasUncommittedChanges
      else { throw WorktreeError.identityChanged("The confirmed removal target changed.") }
    }
    try WorktreeRecoveryStore(storage: storage, io: io).requireMaintenanceIdle(repository: identity)
    var pending = try readRemoval(projectID)
    if let operationID, let other = pending, other.operationID != operationID,
      other.phase != .abandoned
    {
      throw WorktreeError.busy("Another removal operation is incomplete for this worktree.")
    }
    if var completed = pending, completed.phase == .finished {
      try authorize(completed.record, [])
      try synchronizeRemoval(completed)
      try cleanRemovalGuards(&completed, lock: lock)
      return try .finished(removalResult(completed))
    }
    if let abandoned = pending, abandoned.phase == .abandoned {
      try authorize(abandoned.record, [])
      try abandoned.admission.reopen(operationID: abandoned.operationID)
      pending = nil
    }
    if pending == nil {
      if let review, try removalReview(review.target, operationID: review.operationID) != review {
        throw WorktreeError.identityChanged("The worktree changed since removal was reviewed.")
      }
      guard let record = try store.records().first(where: { $0.projectID == projectID }),
        record.state == .active, let creation = try readJournal(projectID),
        creation.phase == .active, try matchesActiveRecord(creation, record)
      else { throw WorktreeError.recoveryRequired("No active host worktree to remove.") }
      try authorize(record, [])
      let topology = try verifyTopology(
        creation, repository: identity, source: source, validateHead: false)
      let admission = try WorktreeAdmission(topology: topology)
      let next = WorktreeRemovalJournal(
        operationID: operationID ?? UUID(), repository: identity, record: record,
        admission: admission, force: force, phase: .closing)
      try saveRemoval(next, replacing: try readRemoval(projectID).map(removalBytes))
      pending = next
    }
    let journal = pending!
    guard journal.force == force else {
      throw WorktreeError.invalidRequest("Retry must use the recorded removal inputs.")
    }
    try authorize(journal.record, [])
    _ = try journal.admission.close(operationID: journal.operationID)
    return .draining(journal)
  }

  private func finishDrainedRemoval(
    _ journal: inout WorktreeRemovalJournal, lock: RepositoryLock, limits: WorktreePromotionLimits,
    review: ManagedWorktreeRemovalReview?, authorize: (DerivedProjectRecord, [URL]) throws -> Void
  ) throws -> WorktreeRemovalResult {
    let projectID = journal.record.projectID
    try journal.admission.requireDrained(operationID: journal.operationID)
    let warnings = try journal.admission.terminationWarnings(operationID: journal.operationID)
    if journal.terminationWarnings != warnings {
      let previous = try removalBytes(journal)
      journal.terminationWarnings = warnings
      try saveRemoval(journal, replacing: previous)
    }
    try lock.verify()
    if journal.phase == .closing {
      try reconcileRemovalDependencies(projectID, lock: lock, limits: limits, authorize: authorize)
      guard let creation = try readJournal(projectID),
        let current = try store.records().first(where: { $0.projectID == projectID }),
        current.state == .active, try matchesActiveRecord(creation, current)
      else { throw WorktreeError.recoveryRequired("Removal registration changed.") }
      let topology = try verifyTopology(
        creation, repository: identity, source: source, validateHead: false)
      func abandonBeforeCapture() throws {
        let publication = try readPublication(projectID)
        if publication?.removalID != journal.operationID || publication?.phase == .rejected {
          try advanceRemoval(&journal, to: .abandoned)
          try journal.admission.reopen(operationID: journal.operationID)
        }
      }
      let capturedByThisRemoval =
        try readPublication(projectID).map {
          $0.removalID == journal.operationID && $0.phase != .rejected
        } ?? false
      if let review, !capturedByThisRemoval {
        do {
          guard try removalReview(review.target, operationID: review.operationID) == review else {
            throw WorktreeError.identityChanged("The worktree changed since removal was reviewed.")
          }
        } catch {
          try abandonBeforeCapture()
          throw error
        }
      } else if review == nil, !journal.force, try !status(topology).isEmpty {
        try abandonBeforeCapture()
        throw WorktreeError.busy("Worktree contains tracked, staged, untracked or ignored changes.")
      }
      let publication: WorktreePublication
      do {
        publication = try publishLocked(
          projectID: projectID, preserving: [], limits: limits, lock: lock,
          removalID: journal.operationID, reviewedHead: review?.head,
          authorize: { try authorize($0, []) })
      } catch let error as WorktreeError {
        if review != nil, case .identityChanged = error { try abandonBeforeCapture() }
        throw error
      }
      guard review.map({ $0.head == publication.oid }) ?? true,
        let published = try store.records().first(where: { $0.projectID == projectID }),
        published.worktree?.lastPublishedOID == publication.oid
      else { throw WorktreeError.recoveryRequired("Worktree changed after removal capture.") }
      try authorize(published, [])
      try topology.verifyDirectories()
      let old = try removalBytes(journal)
      journal.record = published
      journal.oid = publication.oid
      journal.phase = .preserved
      try saveRemoval(journal, replacing: old)
    }
    return try finishRemoval(&journal, lock: lock, limits: limits, authorize: authorize)
  }

  private func reconcileRemovalDependencies(
    _ id: String, lock: RepositoryLock, limits: WorktreePromotionLimits,
    authorize: (DerivedProjectRecord, [URL]) throws -> Void
  ) throws {
    _ = try recoverMerge(id, lock: lock, limits: limits, authorize: authorize)
    if var pending = try readPublication(id),
      ![.finished, .rejected].contains(pending.phase) || pending.sourcePublication?.guards != nil
    {
      _ = try recoverPublication(&pending, lock: lock, authorize: { try authorize($0, []) })
    }
  }

  private func finishRemoval(
    _ journal: inout WorktreeRemovalJournal, lock: RepositoryLock, limits: WorktreePromotionLimits,
    authorize: (DerivedProjectRecord, [URL]) throws -> Void
  ) throws -> WorktreeRemovalResult {
    var state = journal
    defer { journal = state }
    let original = state.record
    let id = state.operationID
    guard let registration = original.worktree, let oid = state.oid,
      var creation = try readJournal(original.projectID),
      let publication = try readPublication(original.projectID),
      publication.version == 2, publication.phase == .finished, publication.capturedOID == oid,
      publication.removalID == id, publication.operationID == id,
      publication.sourcePublication?.guards == nil, let handoff = publication.handoff,
      handoff.retention.kind == .removal, handoff.retention.operationID == id,
      try readMerge(original.projectID).map({ [.finished, .abandoned].contains($0.phase) }) ?? true
    else { throw WorktreeError.recoveryRequired("Removal preservation receipt is incomplete.") }
    try synchronizeRemoval(state)
    try savePublication(publication, replacing: publicationBytes(publication))
    try state.admission.requireDrained(operationID: id)
    let retention = handoff.retention
    if let reconciliation = state.reconciliation {
      guard reconciliation.removalID == id, reconciliation.generation == retention.generation,
        reconciliation.owner == retention.owner, reconciliation.finalCapture == retention.capture
      else { throw invalidRecoveryMetadata() }
    }
    let branch = registration.branch
    guard original.revision < Int64.max - 1 else { throw invalidRecoveryMetadata() }
    var removing = original
    removing.state = .removing
    removing.revision += 1
    let expectedProtection = ProtectedWorktreeBranch(
      repository: identity.common, branchID: registration.branchID, branch: branch,
      base: registration.base, baseOID: registration.baseOID, publishedOID: oid,
      worktreeID: original.provenance.worktreeID, mergedOID: registration.mergedOID,
      baseHistory: registration.baseHistory)
    let metadata = try sourceMetadata()
    let budget = try WorktreeObjectBudget(limits)
    func save(_ change: (inout WorktreeRemovalJournal) throws -> Void) throws {
      let previous = try removalBytes(state)
      var next = state
      try change(&next)
      try saveRemoval(next, replacing: previous)
      state = next
    }
    func unregister() throws -> WorktreeRemovalResult {
      try lock.verify()
      try identity.verify()
      try authorize(original, [])
      guard state.phase == .unregistering, state.guards == nil,
        state.reconciliation?.finished == true, state.terminal?.receipts != nil,
        try store.protectedBranches().contains(expectedProtection)
      else { throw invalidRecoveryMetadata() }
      let current = try store.records().first(where: { $0.projectID == original.projectID })
      guard current == nil || current == removing else {
        throw DerivedProjectStoreError.revisionConflict
      }
      if creation.phase != .removed {
        let old = try encoded(creation)
        creation.phase = .removed
        try saveJournal(creation, replacing: old)
      } else {
        try io.synchronize(
          creation.id + ".json", in: WorktreeDirectory(storage.journals),
          expecting: encoded(creation))
      }
      if let current {
        try store.remove(current.projectID, expecting: current.revision)
      }
      try save { $0.phase = .finished }
      return try removalResult(state)
    }
    return try WorktreeRecoveryStore(storage: storage, io: io)
      .withExclusive(repository: identity) { recovery in
        guard retention.generation == recovery.generation else { throw invalidRecoveryMetadata() }
        if state.phase == .unregistering {
          try authorize(original, [])
          try cleanRemovalGuards(&state, lock: lock)
          return try unregister()
        }
        var ownership =
          try state.guards
          ?? .init(
            operationID: id, common: identity.common, branches: [branch], guardingHead: false)
        let protection = try WorktreeSourceGuards.acquire(
          &ownership, metadata: metadata, repositoryLock: lock, branches: [branch],
          guardingHead: false, persist: { next in try save { $0.guards = next } })
        func verifyAuthority() throws {
          try lock.verify()
          try protection.verify()
          try identity.verify()
          try authorize(original, [])
          guard try metadata.direct(branch).oid == oid,
            try store.protectedBranches().contains(expectedProtection)
          else { throw sourceMetadataChanged() }
          let current = try store.records().first { $0.projectID == original.projectID }
          if state.phase == .preserved {
            guard current == original || current == removing else {
              throw DerivedProjectStoreError.revisionConflict
            }
          } else {
            guard current == removing else { throw DerivedProjectStoreError.revisionConflict }
          }
        }
        func verifyPrivate() throws {
          try verifyAuthority()
          try verifyFinalRecoveryCapture(handoff, record: original, store: recovery, budget: budget)
        }
        func sealed(_ recordID: UUID, _ evidence: WorktreeRecoveryRecord.Acknowledgement)
          throws -> Bool
        {
          try requireAcknowledgementSeal(
            recordID, evidence: evidence, owner: retention.owner, generation: retention.generation)
        }
        try verifyAuthority()
        if state.phase == .preserved {
          let topology = try verifyTopology(
            creation, repository: identity, source: source, validateHead: false)
          guard try state.force || status(topology).isEmpty else {
            throw WorktreeError.busy("Worktree became dirty after final capture.")
          }
          try verifyPrivate()
          if state.reconciliation == nil {
            let reconciliation = try WorktreeRecoveryReconciliation(
              operationID: UUID(), final: retention, catalog: recovery.catalog(), sealed: sealed)
            try save { $0.reconciliation = reconciliation }
          }
          guard let reconciliation = state.reconciliation else { throw invalidRecoveryMetadata() }
          try reconciliation.prepare(
            in: recovery, verifyFinalRetention: verifyPrivate, sealed: sealed,
            persist: { next in try save { $0.reconciliation = next } })
          let final = try recovery.retentionCompletion(retention)
          guard final.pending else { throw invalidRecoveryMetadata() }
          let terminal = try (state.terminal ?? WorktreeRecoveryTerminal()).planning(
            retention, records: final.records, sealed: sealed)
          let completion = try reconciliation.planning(
            in: recovery.catalog(), afterRetiring: final.records, sealed: sealed)
          try save {
            $0.terminal = terminal
            $0.reconciliation = completion
            try $0.requireCompletionSpace()
          }
          try verifyAuthority()
          if try store.records().first(where: { $0.projectID == removing.projectID }) != removing {
            try store.commit(removing, expecting: original.revision, protecting: nil)
          }
          if creation.phase == .active {
            let old = try encoded(creation)
            creation.phase = .removing
            try saveJournal(creation, replacing: old)
          }
          try save { $0.phase = .content }
        }
        let steps:
          [(WorktreeRemovalJournal.Phase, WorktreeDirectoryIdentity, WorktreeRemovalJournal.Phase)] =
            [
              (.content, registration.contentParent, .repository),
              (.repository, registration.repositoryParent, .runtime),
              (.runtime, registration.runtime, .reconciling),
            ]
        for (phase, directory, next) in steps where state.phase == phase {
          try verifyAuthority()
          if phase == .content {
            if state.terminal?.receipts != nil { try state.requireCompletionSpace() }
            try requireRemovalChild(registration.root)
            try verifyPrivate()
          }
          if phase == .repository {
            try requireRemovalChild(registration.gitDirectory)
            if state.repositoryArmed != true {
              try verifyPrivate()
              try save { $0.repositoryArmed = true }
            } else if try removalMetadataStillIntact(registration.gitDirectory) {
              // HEAD is the first entry removed by the owned Git directory traversal.
              try verifyPrivate()
            }
          }
          let parent = try WorktreeDirectory(
            URL(fileURLWithPath: directory.path).deletingLastPathComponent())
          try parent.removeOwnedTree(directory, io: io) { path in
            if phase == .content {
              let root = URL(fileURLWithPath: original.root)
              if path.path == root.path || path.path.hasPrefix(root.path + "/") {
                try authorize(original, [path])
              }
            }
          }
          try io.beforeDirectorySync()
          try parent.synchronize()
          try save { $0.phase = next }
        }
        if state.phase == .reconciling {
          func verifyTeardown() throws {
            try verifyAuthority()
            try synchronizeRemoval(state)
            guard state.phase == .reconciling, state.repositoryArmed == true
            else { throw invalidRecoveryMetadata() }
            for removed in [
              registration.contentParent, registration.repositoryParent, registration.runtime,
            ] {
              let target = URL(fileURLWithPath: removed.path)
              let parent = try WorktreeDirectory(target.deletingLastPathComponent())
              guard try !parent.hasEntry(target.lastPathComponent) else {
                throw invalidRecoveryMetadata()
              }
            }
          }
          try verifyTeardown()
          guard var reconciliation = state.reconciliation else { throw invalidRecoveryMetadata() }
          var terminal = state.terminal ?? WorktreeRecoveryTerminal()
          if state.terminal == nil { try save { $0.terminal = terminal } }
          try terminal.complete(
            retention, store: recovery, verifyTerminalOutcome: verifyTeardown, sealed: sealed,
            persist: { next in try save { $0.terminal = next } })
          try reconciliation.complete(
            in: recovery, verifyTeardown: verifyTeardown, sealed: sealed,
            persist: { next in
              try save {
                $0.reconciliation = next
                try $0.requireCompletionSpace()
              }
            })
          try save { $0.phase = .unregistering }
        }
        guard state.phase == .unregistering else { throw invalidRecoveryMetadata() }
        try verifyAuthority()
        try protection.release(
          &ownership, branches: [branch], guardingHead: false,
          persist: { next in try save { $0.guards = next } })
        try save { $0.guards = nil }
        return try unregister()
      }
  }

  private func removalMetadataStillIntact(_ expected: WorktreeDirectoryIdentity) throws -> Bool {
    let path = URL(fileURLWithPath: expected.path)
    let parent = try WorktreeDirectory(path.deletingLastPathComponent())
    guard try parent.hasEntry(path.lastPathComponent) else { return false }
    let directory = try parent.child(path.lastPathComponent)
    guard directory.identity == expected else { throw invalidRecoveryMetadata() }
    return try directory.hasEntry("HEAD")
  }

  private func cleanRemovalGuards(
    _ journal: inout WorktreeRemovalJournal, lock: RepositoryLock
  ) throws {
    guard var ownership = journal.guards, let branch = journal.record.worktree?.branch else {
      return
    }
    let metadata = try sourceMetadata()
    func persist(_ next: WorktreeSourceGuardJournal?) throws {
      let previous = try removalBytes(journal)
      journal.guards = next
      try saveRemoval(journal, replacing: previous)
    }
    if ownership.cleaning {
      try WorktreeSourceGuards.finishCleanup(
        ownership, metadata: metadata, repositoryLock: lock, branches: [branch], guardingHead: false
      )
    } else {
      let protection = try WorktreeSourceGuards.acquire(
        &ownership, metadata: metadata, repositoryLock: lock, branches: [branch],
        guardingHead: false, persist: { try persist($0) })
      try protection.release(
        &ownership, branches: [branch], guardingHead: false, persist: { try persist($0) })
    }
    try persist(nil)
  }

  private func requireRemovalChild(_ expected: WorktreeDirectoryIdentity) throws {
    do {
      guard try WorktreeDirectory(URL(fileURLWithPath: expected.path)).identity == expected else {
        throw WorktreeError.identityChanged("A recorded removal child was replaced.")
      }
    } catch let error as POSIXError where error.code == .ENOENT {
      return
    }
  }

  private func removalResult(_ journal: WorktreeRemovalJournal) throws -> WorktreeRemovalResult {
    guard journal.phase == .finished, let oid = journal.oid,
      let branch = journal.record.worktree?.branch
    else {
      throw WorktreeError.recoveryRequired("Removal has no terminal outcome.")
    }
    return .init(
      projectID: journal.record.projectID, branch: branch, oid: oid,
      terminationWarnings: journal.terminationWarnings ?? [])
  }

  func removalDirectory() throws -> WorktreeDirectory {
    try WorktreeDirectory(storage.journals).child("removals", create: true)
  }

  func removalBytes(_ journal: WorktreeRemovalJournal) throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    return try encoder.encode(journal)
  }

  func saveRemoval(_ journal: WorktreeRemovalJournal, replacing previous: Data?) throws {
    let bytes = try removalBytes(journal)
    guard bytes.count <= WorktreeRecoveryCatalog.byteLimit else {
      throw WorktreeError.busy("Removal journal exceeds its byte bound.")
    }
    if bytes == previous {
      try synchronizeRemoval(journal)
    } else {
      try io.write(
        bytes, name: journal.record.projectID + ".json", in: removalDirectory(), replacing: previous
      )
    }
  }

  func readRemoval(_ id: String, account: (Int) throws -> Void = { _ in }) throws
    -> WorktreeRemovalJournal?
  {
    guard let root = try WorktreeDirectory.openIfPresent(storage.journals),
      let directory = try root.childIfPresent("removals")
    else { return nil }
    guard
      let data = try io.read(
        id + ".json", in: directory, limit: WorktreeRecoveryCatalog.byteLimit)
    else {
      return nil
    }
    try account(data.count)
    let journal = try JSONDecoder().decode(WorktreeRemovalJournal.self, from: data)
    try journal.record.validate()
    guard journal.repository == identity, journal.record.projectID == id,
      journal.record.source == source, journal.record.worktree != nil,
      journal.admission.projectID == id,
      case .host(_, let generation) = journal.record.provenance,
      journal.admission.generation == generation,
      let creation = try readJournal(id, account: account),
      try matchesActiveRecord(creation, journal.record)
    else {
      throw WorktreeError.recoveryRequired("Removal journal identity is invalid.")
    }
    return journal
  }

  private func synchronizeRemoval(_ journal: WorktreeRemovalJournal) throws {
    try io.synchronize(
      journal.record.projectID + ".json", in: removalDirectory(), expecting: removalBytes(journal))
  }

  private func advanceRemoval(
    _ journal: inout WorktreeRemovalJournal, to phase: WorktreeRemovalJournal.Phase
  ) throws {
    let old = try removalBytes(journal)
    journal.phase = phase
    try saveRemoval(journal, replacing: old)
  }
}

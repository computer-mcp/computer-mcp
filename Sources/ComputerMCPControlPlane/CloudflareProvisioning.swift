import ComputerMCPGateway
import ComputerMCPPlatformPOSIX
import Foundation

package struct CloudflareDeviceCode: Equatable, Sendable {
  package let verificationURL: URL
  package let userCode: String
  package let expiresAt: Date
}

package struct CloudflareAccount: Decodable, Equatable, Identifiable, Sendable {
  package let id: String
  package let name: String
}

package struct CloudflareZone: Equatable, Identifiable, Sendable {
  package let id: String
  package let name: String
}

package struct CloudflareProvisioningPreview: Equatable, Sendable {
  package let account: CloudflareAccount
  package let zone: CloudflareZone
  package let isResume: Bool
  package let willConfigureIngress: Bool
  package var hostname: String { receipt.hostname }
  package var localPort: Int { receipt.localPort }
  package var tunnelName: String { receipt.tunnelName }
  package var tunnelID: String? { receipt.tunnelID }
  package var dnsRecordID: String? { receipt.dnsRecordID }
  package var origin: String { receipt.origin }

  fileprivate let receipt: CloudflareProvisioningReceipt
  fileprivate let confirmationID = UUID()
}

package enum CloudflareProvisioningError: LocalizedError, Equatable, Sendable {
  case busy, closed, loginRequired, invalidSelection, invalidRoute, confirmationRequired
  case timeout, loginFailed, commandFailed, invalidResponse, storage, conflict

  package var errorDescription: String? {
    switch self {
    case .busy: "Another Cloudflare setup operation is in progress."
    case .closed: "Start a new Cloudflare sign-in session."
    case .loginRequired: "Sign in to Cloudflare first."
    case .invalidSelection: "Select an account and a zone belonging to that account."
    case .invalidRoute: "Enter a valid subdomain and a local port between 1 and 65535."
    case .confirmationRequired: "Preview the current changes and confirm them again."
    case .timeout: "The Cloudflare operation timed out."
    case .loginFailed: "Cloudflare device authorization failed or expired."
    case .commandFailed:
      "The Cloudflare command failed. Check your connection and account permissions."
    case .invalidResponse: "Cloudflare returned an unexpected response."
    case .storage: "Cloudflare setup could not use its private local storage."
    case .conflict:
      "The hostname, tunnel or recovery details conflict. Check the resources in Cloudflare before continuing."
    }
  }
}

/// One sign-in and at most one successful setup. The owner closes the session on dismissal.
package actor CloudflareProvisioning {
  private let cli: CloudflareProvisioningCLI
  private let journal: CloudflareProvisioningJournal
  private var ownsHome = false
  private var accounts: [CloudflareAccount]?
  private var zonesByAccount: [String: [CloudflareZone]] = [:]
  private var pending: CloudflareProvisioningPreview?
  private var active: (cancel: @Sendable () -> Void, join: @Sendable () async -> Void)?
  private var cleanup: Task<Bool, Never>?

  /// The last unfinished request inspected by this session, including on conflict.
  package private(set) var recovery: CloudflareProvisioningReceipt?

  package init(
    node: String, entry: String, directories: AppControlPlaneServiceDirectories,
    platform: PlatformServices
  ) {
    self.init(node: node, entry: entry, directories: directories) {
      [launcher = platform.launcher] command in
      try await command.execute(using: launcher)
    }
  }

  package init(
    node: String, entry: String, directories: AppControlPlaneServiceDirectories,
    run: @escaping @Sendable (CloudflareProvisioningCommand) async throws -> Void
  ) {
    cli = CloudflareProvisioningCLI(
      node: node, entry: entry, runtime: directories.runtime, run: run)
    journal = CloudflareProvisioningJournal(directory: directories.applicationSupport)
  }

  package func login(onCode: @escaping @Sendable (CloudflareDeviceCode) -> Void) async throws
    -> [CloudflareAccount]
  {
    guard cleanup == nil else { throw CloudflareProvisioningError.closed }
    guard active == nil, !ownsHome else { throw CloudflareProvisioningError.busy }
    do {
      return try await perform { session in
        try session.cli.prepare()
        session.ownsHome = true
        try await session.cli.authorize(onCode: onCode)
        let accounts = try await session.cli.accounts()
        try Task.checkCancellation()
        session.accounts = accounts
        return accounts
      }
    } catch {
      await close()
      throw error
    }
  }

  package func zones(accountID: String) async throws -> [CloudflareZone] {
    try await perform { session in
      session.pending = nil
      session.recovery = nil
      _ = try session.account(accountID)
      session.zonesByAccount[accountID] = nil
      let zones = try await session.cli.zones(accountID: accountID)
      try Task.checkCancellation()
      session.zonesByAccount[accountID] = zones
      return zones
    }
  }

  package func preview(accountID: String, zoneID: String, subdomain: String, localPort: Int)
    async throws -> CloudflareProvisioningPreview
  {
    try await perform { session in
      session.pending = nil
      session.recovery = nil
      let account = try session.account(accountID)
      guard let zone = session.zonesByAccount[accountID]?.first(where: { $0.id == zoneID }) else {
        throw CloudflareProvisioningError.invalidSelection
      }
      let request = try CloudflareProvisioningReceipt(
        accountID: accountID, zone: zone, subdomain: subdomain, localPort: localPort)
      let saved = try session.journal.read(hostname: request.hostname)
      session.recovery = saved
      let receipt = saved ?? request
      guard receipt.matches(request) else { throw CloudflareProvisioningError.conflict }
      let configure = try await session.cli.preflight(receipt, zone: zone)
      try Task.checkCancellation()
      let preview = CloudflareProvisioningPreview(
        account: account, zone: zone, isResume: saved != nil,
        willConfigureIngress: configure, receipt: receipt)
      session.pending = preview
      return preview
    }
  }

  /// The save transaction must insert a new local profile under its mutation lock and reject
  /// existing profiles. Its successful return commits setup, even if cancellation races publication.
  package func provision<Result: Sendable>(
    _ confirmed: CloudflareProvisioningPreview,
    save: @escaping @Sendable (_ tunnelID: String, _ token: String) async throws -> Result
  ) async throws -> Result {
    let result = try await perform { session in
      guard session.pending == confirmed else {
        throw CloudflareProvisioningError.confirmationRequired
      }
      session.pending = nil
      let lock = try session.journal.acquire()
      defer { lock.release() }
      var receipt = confirmed.receipt
      let saved = try session.journal.read(hostname: receipt.hostname)
      session.recovery = saved
      guard saved == (confirmed.isResume ? receipt : nil),
        try await session.cli.preflight(receipt, zone: confirmed.zone)
          == confirmed.willConfigureIngress
      else { throw CloudflareProvisioningError.confirmationRequired }
      try Task.checkCancellation()

      if receipt.tunnelID == nil {
        if saved == nil { try session.checkpoint(receipt) }
        let id = try await session.cli.createTunnel(receipt)
        receipt.phase = .configuring(tunnelID: id)
        try session.checkpoint(receipt)
        try await session.cli.verifyTunnel(receipt, id: id)
      }
      guard let id = receipt.tunnelID else { throw CloudflareProvisioningError.storage }
      if confirmed.willConfigureIngress {
        try await session.cli.configure(receipt, id: id)
      }
      if case .configuring = receipt.phase {
        receipt.phase = .creatingDNS(tunnelID: id)
        try session.checkpoint(receipt)
      }
      if case .creatingDNS = receipt.phase {
        try await session.cli.verifyZone(receipt, zone: confirmed.zone)
        try await session.cli.verifyDNS(receipt)
        let recordID = try await session.cli.createDNS(receipt, id: id)
        receipt.phase = .saving(tunnelID: id, dnsRecordID: recordID)
        try session.checkpoint(receipt)
        _ = try await session.cli.preflight(receipt, zone: confirmed.zone)
      }
      let token = try await session.cli.token(receipt, id: id)
      try Task.checkCancellation()
      let result = try await save(id, token)
      // A cleanup error cannot roll back a committed local profile.
      if session.journal.finish(receipt) { session.recovery = nil }
      return result
    }
    await close()
    return result
  }

  @discardableResult
  package func cancel() async -> Bool { await close() }

  /// Join the command and both output readers before deleting only this session's profile.
  @discardableResult
  package func close() async -> Bool {
    if let cleanup { return await cleanup.value }
    active?.cancel()
    let cleanup = Task { [active] in
      await active?.join()
      pending = nil
      accounts = nil
      zonesByAccount.removeAll()
      guard ownsHome else { return true }
      return await cli.removeProfile()
    }
    self.cleanup = cleanup
    return await cleanup.value
  }

  private func account(_ id: String) throws -> CloudflareAccount {
    guard let accounts else { throw CloudflareProvisioningError.loginRequired }
    guard let account = accounts.first(where: { $0.id == id }) else {
      throw CloudflareProvisioningError.invalidSelection
    }
    return account
  }

  private func checkpoint(_ receipt: CloudflareProvisioningReceipt) throws {
    recovery = receipt
    try journal.write(receipt)
  }

  /// Actor reentrancy must not admit another command between a readback and its write.
  private func perform<Value: Sendable>(
    _ body: @escaping @Sendable (isolated CloudflareProvisioning) async throws -> Value
  ) async throws -> Value {
    guard cleanup == nil else { throw CloudflareProvisioningError.closed }
    guard active == nil else { throw CloudflareProvisioningError.busy }
    try Task.checkCancellation()
    let task = Task {
      try Task.checkCancellation()
      return try await body(self)
    }
    active = (cancel: { task.cancel() }, join: { _ = await task.result })
    defer { active = nil }
    do {
      return try await withTaskCancellationHandler {
        try await task.value
      } onCancel: {
        task.cancel()
      }
    } catch {
      if Task.isCancelled || error is CancellationError {
        await close()
        throw CancellationError()
      }
      throw error
    }
  }
}

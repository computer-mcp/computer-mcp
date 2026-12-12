import Foundation
import Testing

@testable import ComputerMCPControlPlane

private let accountID = String(repeating: "a", count: 32)
private let zoneID = String(repeating: "b", count: 32)
private let recordID = String(repeating: "c", count: 32)
private let tunnelID = "12345678-1234-1234-1234-123456789abc"
private let fixtureToken = "fixture-single-use-token"

private actor ProvisioningServer {
  var commands: [CloudflareProvisioningCommand] = []
  var tunnelName: String?
  var ingress: String?
  var dns = false
  var conflictDNS = false
  var foreignTunnel = false
  var foreignZone = false
  var blockLogin = false
  var timeoutLogin = false
  var failOnce: String?
  var prompt = """
    To authorize cf, please visit:
    https://dash.cloudflare.com/device
    and enter the code:
    ABCD-1234
    You have 5 minutes to approve this request.
    """

  func setFailure(_ value: String?) { failOnce = value }
  func setConflictDNS(_ value: Bool) { conflictDNS = value }
  func setForeignTunnel(_ value: Bool) { foreignTunnel = value }
  func setPrompt(_ value: String) { prompt = value }
  func setForeignZone(_ value: Bool) { foreignZone = value }
  func setBlockLogin(_ value: Bool) { blockLogin = value }
  func setTimeoutLogin(_ value: Bool) { timeoutLogin = value }
  func history() -> [CloudflareProvisioningCommand] { commands }

  func run(_ command: CloudflareProvisioningCommand) async throws {
    commands.append(command)
    let args = Array(command.arguments.dropFirst())
    let operation = args.prefix(3).joined(separator: " ")
    if let failure = failOnce, operation.hasPrefix(failure) {
      failOnce = nil
      throw NSError(domain: "secret diagnostic \(fixtureToken)", code: 1)
    }
    if args.starts(with: ["auth", "create"]) {
      if timeoutLogin { throw CloudflareProvisioningError.timeout }
      if blockLogin { try await Task.sleep(for: .seconds(300)) }
      let bytes = Array(prompt.utf8)
      let middle = bytes.count / 2
      try await command.stderr(Data(bytes[..<middle]))
      try await command.stderr(Data(bytes[middle...]))
      return
    }
    if args.starts(with: ["auth", "delete"]) { return }
    let result: String
    if args.starts(with: ["accounts", "list"]) {
      result = "[{\"id\":\"\(accountID)\",\"name\":\"Account\"}]"
    } else if args.starts(with: ["zones", "list"]) {
      result =
        "[{\"id\":\"\(zoneID)\",\"name\":\"example.com\",\"account\":{\"id\":\"\(foreignZone ? String(repeating: "d", count: 32) : accountID)\"}}]"
    } else if args.starts(with: ["zones", "get"]) {
      result =
        "{\"id\":\"\(zoneID)\",\"name\":\"example.com\",\"account\":{\"id\":\"\(accountID)\"}}"
    } else if args.starts(with: ["dns", "records", "list"]) {
      result =
        (dns || conflictDNS)
        ? "[{\"id\":\"\(recordID)\",\"zone_id\":\"\(zoneID)\",\"name\":\"mcp.example.com\",\"type\":\"CNAME\",\"content\":\"\(tunnelID).cfargotunnel.com\",\"proxied\":true}]"
        : "[]"
    } else if args.starts(with: ["tunnels", "list"]) {
      result = tunnelName == nil ? "[]" : "[{\"id\":\"\(tunnelID)\"}]"
    } else if args.starts(with: ["tunnels", "create"]) {
      tunnelName = args[3]
      result = "{\"id\":\"\(tunnelID)\"}"
    } else if args.starts(with: ["tunnels", "get"]) {
      result =
        "{\"id\":\"\(tunnelID)\",\"name\":\"\(foreignTunnel ? "foreign" : tunnelName ?? "")\",\"account_tag\":\"\(accountID)\",\"config_src\":\"cloudflare\"}"
    } else if args.starts(with: ["tunnels", "config", "get"]) {
      result =
        "{\"tunnel_id\":\"\(tunnelID)\",\"source\":\"cloudflare\",\"config\":\(ingress ?? "null")}"
    } else if args.starts(with: ["tunnels", "config", "update"]) {
      let body = try #require(args.firstIndex(of: "--body"))
      let object = try #require(
        JSONSerialization.jsonObject(with: Data(args[body + 1].utf8)) as? [String: Any])
      let config = try #require(object["config"])
      ingress = String(
        decoding: try JSONSerialization.data(withJSONObject: config, options: [.sortedKeys]),
        as: UTF8.self)
      result = "{}"
    } else if args.starts(with: ["dns", "records", "create"]) {
      dns = true
      result = "{\"id\":\"\(recordID)\"}"
    } else if args.starts(with: ["tunnels", "token", "get"]) {
      result = "\"\(fixtureToken)\""
    } else {
      throw CloudflareProvisioningError.invalidResponse
    }
    try await command.stdout(Data(result.utf8))
  }
}

private final class ProvisioningFixture {
  let root: URL
  let directories: AppControlPlaneServiceDirectories
  let server = ProvisioningServer()

  init() throws {
    root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
      .appendingPathComponent(".build/provision-test-" + UUID().uuidString)
    directories = AppControlPlaneServiceDirectories(
      applicationSupport: root.appendingPathComponent("support"),
      logs: root.appendingPathComponent("logs"))
    try directories.prepare()
  }

  func session() -> CloudflareProvisioning {
    CloudflareProvisioning(node: "/fixture/node", entry: "/fixture/cf", directories: directories) {
      [server] command in try await server.run(command)
    }
  }

  func ready(_ session: CloudflareProvisioning) async throws {
    _ = try await session.login { _ in }
    _ = try await session.zones(accountID: accountID)
  }

  func preview(_ session: CloudflareProvisioning) async throws -> CloudflareProvisioningPreview {
    try await session.preview(
      accountID: accountID, zoneID: zoneID, subdomain: "MCP", localPort: 8080)
  }

  func remove() { try? FileManager.default.removeItem(at: root) }
}

@Suite struct CloudflareProvisioningTests {
  @Test func loginUsesIsolatedProfileAndOfficialDevicePrompt() async throws {
    let fixture = try ProvisioningFixture()
    defer { fixture.remove() }
    let session = fixture.session()
    let codes = CodeBox()
    let accounts = try await session.login { code in codes.set(code) }
    #expect(accounts == [CloudflareAccount(id: accountID, name: "Account")])
    let code = try #require(codes.get())
    #expect(code.userCode == "ABCD-1234")
    #expect(
      code.verificationURL.absoluteString
        == "https://dash.cloudflare.com/device?user_code=ABCD-1234")
    #expect(code.expiresAt > Date())
    let commands = await fixture.server.history()
    let login = try #require(commands.first)
    let profile = login.arguments[3]
    #expect(login.executable == "/fixture/node")
    #expect(
      login.arguments == [
        "/fixture/cf", "auth", "create", profile, "--device", "--no-browser", "--scopes",
        "account:read", "zone:read", "cfone:read", "cfone:write", "dns_records:read",
        "dns_records:edit",
      ])
    #expect(login.directory.path == login.environment["HOME"])
    #expect(
      login.environment["XDG_CONFIG_HOME"] == login.directory.appendingPathComponent(".config").path
    )
    #expect(login.environment["TMPDIR"] == login.directory.path)
    #expect(login.environment["CLOUDFLARE_AUTH_USE_KEYRING"] == "true")
    #expect(
      Set(login.environment.keys)
        == Set([
          "HOME", "XDG_CONFIG_HOME", "TMPDIR", "NO_COLOR", "CLOUDFLARE_AUTH_USE_KEYRING",
          "CF_SEND_TELEMETRY", "CF_DELEGATION", "CLOUDFLARE_COMPLIANCE_REGION",
        ]))
    #expect(
      commands[1].arguments == [
        "/fixture/cf", "accounts", "list", "--page", "1", "--per-page", "50", "--profile", profile,
      ])
    #expect(await session.close())
    #expect(!FileManager.default.fileExists(atPath: login.directory.path))
    #expect(
      await fixture.server.history().last?.arguments == ["/fixture/cf", "auth", "delete", profile])
  }

  @Test func rejectsUntrustedDeviceLinkAndRedactsRunnerErrors() async throws {
    let fixture = try ProvisioningFixture()
    defer { fixture.remove() }
    await fixture.server.setPrompt(
      """
      To authorize cf, please visit:
      https://evil.example/device
      and enter the code:
      ABCD-1234
      You have 5 minutes to approve this request.
      """)
    let session = fixture.session()
    await #expect(throws: CloudflareProvisioningError.loginFailed) {
      try await session.login { _ in }
    }
    let other = fixture.session()
    await fixture.server.setFailure("auth create")
    do {
      _ = try await other.login { _ in }
      Issue.record("Expected login failure")
    } catch {
      #expect(error as? CloudflareProvisioningError == .loginFailed)
      #expect(!error.localizedDescription.contains(fixtureToken))
    }
  }

  @Test func previewIsReadOnlyAndConfirmationIsSingleUse() async throws {
    let fixture = try ProvisioningFixture()
    defer { fixture.remove() }
    let session = fixture.session()
    try await fixture.ready(session)
    let preview = try await fixture.preview(session)
    #expect(preview.hostname == "mcp.example.com")
    #expect(preview.origin == "http://127.0.0.1:8080")
    #expect(!preview.isResume && preview.willConfigureIngress)
    let before = await fixture.server.history()
    #expect(!before.contains { $0.arguments.contains("create") && !$0.arguments.contains("auth") })
    let saved = try await session.provision(preview) { id, token in
      #expect(id == tunnelID)
      #expect(token == fixtureToken)
      return true
    }
    #expect(saved)
    await #expect(throws: CloudflareProvisioningError.closed) {
      try await session.provision(preview) { _, _ in true }
    }
    let commands = await fixture.server.history()
    let zoneList = try #require(
      commands.first { $0.arguments.contains("zones") && $0.arguments.contains("list") })
    #expect(
      Array(zoneList.arguments.prefix(5)) == [
        "/fixture/cf", "zones", "list", "--account-id", accountID,
      ])
    for command in commands
    where command.arguments.contains("zones") || command.arguments.contains("tunnels")
      || command.arguments.contains("dns")
    {
      #expect(command.environment["CLOUDFLARE_ACCOUNT_ID"] == accountID)
    }
    let create = try #require(
      commands.first { $0.arguments.starts(with: ["/fixture/cf", "tunnels", "create"]) })
    #expect(
      Array(create.arguments.prefix(7)) == [
        "/fixture/cf", "tunnels", "create", "--name", preview.tunnelName, "--config-source",
        "cloudflare",
      ])
    let config = try #require(
      commands.first { $0.arguments.starts(with: ["/fixture/cf", "tunnels", "config", "update"]) })
    let configBody = try #require(config.arguments.firstIndex(of: "--body"))
    #expect(
      config.arguments[configBody + 1]
        == "{\"config\":{\"ingress\":[{\"hostname\":\"mcp.example.com\",\"service\":\"http://127.0.0.1:8080\"},{\"service\":\"http_status:404\"}]}}"
    )
    let dns = try #require(
      commands.first { $0.arguments.starts(with: ["/fixture/cf", "dns", "records", "create"]) })
    let dnsBody = try #require(dns.arguments.firstIndex(of: "--body"))
    #expect(
      Array(dns.arguments.prefix(6)) == [
        "/fixture/cf", "dns", "records", "create", "--zone", zoneID,
      ])
    #expect(
      dns.arguments[dnsBody + 1]
        == "{\"content\":\"\(tunnelID).cfargotunnel.com\",\"name\":\"mcp.example.com\",\"proxied\":true,\"type\":\"CNAME\"}"
    )
  }

  @Test func conflictRefusesChangesAndInvalidSelection() async throws {
    let fixture = try ProvisioningFixture()
    defer { fixture.remove() }
    let session = fixture.session()
    try await fixture.ready(session)
    await #expect(throws: CloudflareProvisioningError.invalidSelection) {
      try await session.preview(
        accountID: accountID, zoneID: String(repeating: "d", count: 32), subdomain: "mcp",
        localPort: 8080)
    }
    await fixture.server.setConflictDNS(true)
    await #expect(throws: CloudflareProvisioningError.conflict) {
      try await fixture.preview(session)
    }
    let commands = await fixture.server.history()
    #expect(
      !commands.contains {
        $0.arguments.starts(with: ["/fixture/cf", "tunnels", "create"])
          || $0.arguments.starts(with: ["/fixture/cf", "dns", "records", "create"])
      })
    _ = await session.close()
  }

  @Test func confirmationRechecksForNewConflictsBeforeMutation() async throws {
    let fixture = try ProvisioningFixture()
    defer { fixture.remove() }
    let session = fixture.session()
    try await fixture.ready(session)
    let preview = try await fixture.preview(session)
    await fixture.server.setConflictDNS(true)
    await #expect(throws: CloudflareProvisioningError.conflict) {
      try await session.provision(preview) { _, _ in true }
    }
    let commands = await fixture.server.history()
    #expect(!commands.contains { $0.arguments.starts(with: ["/fixture/cf", "tunnels", "create"]) })
    _ = await session.close()
  }

  @Test func cancellationAndTimeoutCleanThePrivateProfile() async throws {
    let fixture = try ProvisioningFixture()
    defer { fixture.remove() }
    await fixture.server.setTimeoutLogin(true)
    let timed = fixture.session()
    await #expect(throws: CloudflareProvisioningError.timeout) { try await timed.login { _ in } }
    let timeoutCommands = await fixture.server.history()
    let timedHome = try #require(timeoutCommands.first?.directory)
    #expect(!FileManager.default.fileExists(atPath: timedHome.path))
    await fixture.server.setTimeoutLogin(false)
    await fixture.server.setBlockLogin(true)
    let cancelled = fixture.session()
    let task = Task { try await cancelled.login { _ in } }
    for _ in 0..<10_000 {
      if await fixture.server.history().filter({ $0.arguments.contains("create") }).count >= 2 {
        break
      }
      await Task.yield()
    }
    task.cancel()
    await #expect(throws: CancellationError.self) { try await task.value }
    let commands = await fixture.server.history()
    let login = try #require(commands.last { $0.arguments.contains("create") })
    #expect(!FileManager.default.fileExists(atPath: login.directory.path))
    #expect(commands.last?.arguments.prefix(3) == ["/fixture/cf", "auth", "delete"])
  }

  @Test func rejectsForeignZoneAndStaleConfirmation() async throws {
    let fixture = try ProvisioningFixture()
    defer { fixture.remove() }
    let session = fixture.session()
    _ = try await session.login { _ in }
    await fixture.server.setForeignZone(true)
    await #expect(throws: CloudflareProvisioningError.invalidSelection) {
      try await session.zones(accountID: accountID)
    }
    await fixture.server.setForeignZone(false)
    _ = try await session.zones(accountID: accountID)
    let old = try await fixture.preview(session)
    _ = try await fixture.preview(session)
    await #expect(throws: CloudflareProvisioningError.confirmationRequired) {
      try await session.provision(old) { _, _ in true }
    }
    let commands = await fixture.server.history()
    #expect(!commands.contains { $0.arguments.starts(with: ["/fixture/cf", "tunnels", "create"]) })
    _ = await session.close()
  }

  @Test func saveFailureResumesWithoutRepeatingRemoteMutations() async throws {
    let fixture = try ProvisioningFixture()
    defer { fixture.remove() }
    let first = fixture.session()
    try await fixture.ready(first)
    let preview = try await fixture.preview(first)
    await #expect(throws: CloudflareProvisioningError.storage) {
      try await first.provision(preview) { _, _ in throw CloudflareProvisioningError.storage }
    }
    let receipt = try #require(await first.recovery)
    #expect(receipt.dnsRecordID == recordID)
    let files = try FileManager.default.contentsOfDirectory(
      at: fixture.directories.applicationSupport, includingPropertiesForKeys: nil)
    let journal = try #require(files.first { $0.lastPathComponent.hasSuffix(".json") })
    #expect(!String(decoding: try Data(contentsOf: journal), as: UTF8.self).contains(fixtureToken))
    _ = await first.close()
    let second = fixture.session()
    try await fixture.ready(second)
    let resumed = try await fixture.preview(second)
    #expect(resumed.isResume && !resumed.willConfigureIngress)
    let before = await fixture.server.history().count
    #expect(
      try await second.provision(resumed) { id, token in id == tunnelID && token == fixtureToken })
    let later = Array(await fixture.server.history().dropFirst(before))
    #expect(
      !later.contains {
        $0.arguments.starts(with: ["/fixture/cf", "tunnels", "create"])
          || $0.arguments.starts(with: ["/fixture/cf", "tunnels", "config", "update"])
          || $0.arguments.starts(with: ["/fixture/cf", "dns", "records", "create"])
      })
    #expect(!FileManager.default.fileExists(atPath: journal.path))
  }

  @Test func failurePersistsSecretFreeReceiptAndResumeRequiresOwnership() async throws {
    let fixture = try ProvisioningFixture()
    defer { fixture.remove() }
    let first = fixture.session()
    try await fixture.ready(first)
    let preview = try await fixture.preview(first)
    await fixture.server.setFailure("tunnels config update")
    await #expect(throws: CloudflareProvisioningError.commandFailed) {
      try await first.provision(preview) { _, _ in true }
    }
    let receipt = try #require(await first.recovery)
    #expect(receipt.tunnelID == tunnelID)
    let files = try FileManager.default.contentsOfDirectory(
      at: fixture.directories.applicationSupport, includingPropertiesForKeys: nil)
    let journal = try #require(files.first { $0.lastPathComponent.hasSuffix(".json") })
    #expect(!String(decoding: try Data(contentsOf: journal), as: UTF8.self).contains(fixtureToken))
    _ = await first.close()
    let second = fixture.session()
    try await fixture.ready(second)
    await fixture.server.setForeignTunnel(true)
    await #expect(throws: CloudflareProvisioningError.conflict) {
      try await fixture.preview(second)
    }
    let before = await fixture.server.history().count
    await fixture.server.setForeignTunnel(false)
    let resumed = try await fixture.preview(second)
    #expect(resumed.isResume && resumed.tunnelID == tunnelID)
    #expect(
      try await second.provision(resumed) { id, token in id == tunnelID && token == fixtureToken })
    let later = Array(await fixture.server.history().dropFirst(before))
    #expect(!later.contains { $0.arguments.starts(with: ["/fixture/cf", "tunnels", "create"]) })
    #expect(!FileManager.default.fileExists(atPath: journal.path))
  }
}

private final class CodeBox: @unchecked Sendable {
  private let lock = NSLock()
  private var code: CloudflareDeviceCode?
  func set(_ value: CloudflareDeviceCode) {
    lock.lock()
    defer { lock.unlock() }
    code = value
  }
  func get() -> CloudflareDeviceCode? {
    lock.lock()
    defer { lock.unlock() }
    return code
  }
}

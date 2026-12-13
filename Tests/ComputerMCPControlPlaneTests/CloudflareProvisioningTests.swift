import ComputerMCPAuthorization
import ComputerMCPConfiguration
import ComputerMCPCore
import ComputerMCPDownstream
import ComputerMCPPersistence
import ComputerMCPPlatform
import ComputerMCPProcess
import ComputerMCPTestSupport
import ComputerMCPTunnels
import Foundation
import Testing

@testable import ComputerMCPControlPlane
@testable import ComputerMCPGateway

#if os(macOS)
  import ComputerMCPDarwinTestSupport
#endif

#if canImport(Darwin)
  import Darwin
#elseif canImport(Glibc)
  import Glibc
#elseif canImport(Musl)
  import Musl
#endif

private let accountID = String(repeating: "a", count: 32)
private let zoneID = String(repeating: "b", count: 32)
private let recordID = String(repeating: "c", count: 32)
private let tunnelID = "12345678-1234-1234-1234-123456789abc"
private let fixtureToken = "fixture-single-use-token"

private actor ProvisioningServer {
  var commands: [CloudflareProvisioningCommand] = []
  var tunnelName: String?
  var ingress: String?
  var ingressAfterCreate: String?
  var dns = false
  var conflictDNS = false
  var foreignTunnel = false
  var foreignZone = false
  var blockLogin = false
  var timeoutLogin = false
  var failOnce: String?
  var onToken: (@Sendable () async throws -> Void)?
  var prompt = """
    To authorize cf, please visit:
    https://dash.cloudflare.com/device
    and enter the code:
    ABCD-1234
    You have 5 minutes to approve this request.
    """

  func setFailure(_ value: String?) { failOnce = value }
  func setIngressAfterCreate(_ value: String?) { ingressAfterCreate = value }
  func setIngress(_ value: String?) { ingress = value }
  func currentIngress() -> String? { ingress }
  func setConflictDNS(_ value: Bool) { conflictDNS = value }
  func setForeignTunnel(_ value: Bool) { foreignTunnel = value }
  func setPrompt(_ value: String) { prompt = value }
  func setForeignZone(_ value: Bool) { foreignZone = value }
  func setBlockLogin(_ value: Bool) { blockLogin = value }
  func setTimeoutLogin(_ value: Bool) { timeoutLogin = value }
  func setOnToken(_ callback: @escaping @Sendable () async throws -> Void) { onToken = callback }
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
      ingress = ingressAfterCreate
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
      if let onToken {
        self.onToken = nil
        try await onToken()
      }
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
    await #expect(throws: CloudflareProvisioningError.loginFailed) { () async throws -> Void in
      _ = try await session.login { _ in }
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
    await #expect(throws: CloudflareProvisioningError.closed) { () async throws -> Void in
      _ = try await session.provision(preview) { _, _ in true }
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
    let createIndex = try #require(
      commands.firstIndex { $0.arguments.starts(with: ["/fixture/cf", "tunnels", "create"]) })
    let updateIndex = try #require(
      commands.firstIndex {
        $0.arguments.starts(with: ["/fixture/cf", "tunnels", "config", "update"])
      })
    #expect(
      commands[(createIndex + 1)..<updateIndex].contains {
        $0.arguments.starts(with: ["/fixture/cf", "tunnels", "config", "get"])
      })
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
    await #expect(throws: CloudflareProvisioningError.invalidSelection) { () async throws -> Void in
      _ = try await session.preview(
        accountID: accountID, zoneID: String(repeating: "d", count: 32), subdomain: "mcp",
        localPort: 8080)
    }
    await fixture.server.setConflictDNS(true)
    await #expect(throws: CloudflareProvisioningError.conflict) { () async throws -> Void in
      _ = try await fixture.preview(session)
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
    await #expect(throws: CloudflareProvisioningError.conflict) { () async throws -> Void in
      _ = try await session.provision(preview) { _, _ in true }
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
    await #expect(throws: CloudflareProvisioningError.timeout) { () async throws -> Void in
      _ = try await timed.login { _ in }
    }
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
    await #expect(throws: CancellationError.self) { () async throws -> Void in
      _ = try await task.value
    }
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
    await #expect(throws: CloudflareProvisioningError.invalidSelection) { () async throws -> Void in
      _ = try await session.zones(accountID: accountID)
    }
    await fixture.server.setForeignZone(false)
    _ = try await session.zones(accountID: accountID)
    let old = try await fixture.preview(session)
    _ = try await fixture.preview(session)
    await #expect(throws: CloudflareProvisioningError.confirmationRequired) {
      () async throws -> Void in
      _ = try await session.provision(old) { _, _ in true }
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
    await #expect(throws: CloudflareProvisioningError.storage) { () async throws -> Void in
      _ = try await first.provision(preview) { _, _ async throws -> Bool in
        throw CloudflareProvisioningError.storage
      }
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
    await #expect(throws: CloudflareProvisioningError.commandFailed) { () async throws -> Void in
      _ = try await first.provision(preview) { _, _ in true }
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
    await #expect(throws: CloudflareProvisioningError.conflict) { () async throws -> Void in
      _ = try await fixture.preview(second)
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

private enum ProvisioningFixtureError: Error { case unused, injected }

private actor ProvisioningSecrets: SecretStore {
  private var values: [String: String] = [:]
  private var failAccessWrite = false

  func failNextAccessWrite() { failAccessWrite = true }
  func snapshot() -> [String: String] { values }
  func setAsynchronously(_ secret: String, for reference: SecretReference) throws {
    if failAccessWrite && reference.account.hasSuffix(".access-token") {
      failAccessWrite = false
      throw ProvisioningFixtureError.injected
    }
    values[reference.account] = secret
  }
  func valueAsynchronously(
    for reference: SecretReference, authenticationUI: KeychainAuthenticationUI
  ) -> String? { values[reference.account] }
  func containsAsynchronously(
    _ reference: SecretReference, authenticationUI: KeychainAuthenticationUI
  ) -> Bool { values[reference.account] != nil }
  func deleteAsynchronously(_ reference: SecretReference) {
    values.removeValue(forKey: reference.account)
  }
}

private final class ProvisioningMonitor: FileChangeMonitor, Sendable {
  let changes: AsyncStream<Void>
  private let continuation: AsyncStream<Void>.Continuation
  init() { (changes, continuation) = AsyncStream.makeStream() }
  func close() async { continuation.finish() }
}

private struct ProvisioningUnusedPlatform: ProjectBookmarkServicing, PluginArchiveDirectoryFactory,
  GatewayToolProviderFactory, LaunchAtLoginControlling
{
  func registerFolder(at url: URL, displayName: String?) throws -> ComputerMCPCore.RegisteredProject
  {
    throw ProvisioningFixtureError.unused
  }
  func resolve(_ project: ComputerMCPCore.RegisteredProject) throws -> ResolvedProjectAccess {
    throw ProjectBookmarkError.bookmarkResolutionFailed(projectID: project.id)
  }
  func create(at url: URL) throws -> any PluginArchiveStagingDirectory {
    throw ProvisioningFixtureError.unused
  }
  func recover(_ identity: PluginDirectoryIdentity) throws -> any PluginArchiveStagingDirectory {
    throw ProvisioningFixtureError.unused
  }
  func identity(url: URL, status: stat, descriptor: Int32) throws -> PluginDirectoryIdentity {
    throw ProvisioningFixtureError.unused
  }
  func matches(_ identity: PluginDirectoryIdentity, status: stat, descriptor: Int32) throws -> Bool
  {
    throw ProvisioningFixtureError.unused
  }
  func renameExclusively(
    from source: String, in sourceDirectory: Int32, to destination: String,
    in destinationDirectory: Int32
  ) throws { throw ProvisioningFixtureError.unused }
  func makeProviders(
    configuration: GatewayConfiguration, commandRunner: any CommandRunning,
    processManager: any ProcessManaging, shellManager: any ShellManaging,
    mcpClient: any DownstreamMCPClient, hostContext: MCPHostContext
  ) -> GatewayToolRegistry {
    .init(providers: { [] }, downstreamPolicy: { _, _ in throw ProvisioningFixtureError.unused })
  }
  func state() -> LaunchAtLoginState { .unavailable }
  func setEnabled(_ enabled: Bool) throws { throw ProvisioningFixtureError.unused }
}

private final class ProvisioningControlFixture {
  let provision: ProvisioningFixture
  let database: GatewayDatabase
  let secrets = ProvisioningSecrets()
  let service: AppControlPlaneService

  init() throws {
    let provision = try ProvisioningFixture()
    self.provision = provision
    let directories = provision.directories
    let database = try GatewayDatabase(path: directories.database.path)
    self.database = database
    _ = database.permissionStore(counter: TestAuthorizationEpochCounter())
    let manifest = GatewayConfiguration()
    try Data(manifest.exportedTOML().utf8).write(to: directories.manifest)
    let platform = PlatformServices(
      launcher: testExecutionLauncher(), projectGrants: ProvisioningUnusedPlatform(),
      pluginDirectories: ProvisioningUnusedPlatform(), applications: TestApplicationBundleLocator(),
      toolProviders: ProvisioningUnusedPlatform(), managementToolNames: [],
      executableSearchDirectories: [], gitExecutable: "git",
      fileChanges: { _ in ProvisioningMonitor() }, permissionPolicyReader: TestManagedPolicyReader()
    )
    try database.bootstrapPermissionProfiles(
      GatewayProfileID.builtIns.map { manifest.profileGrant(for: $0) },
      declarations: manifest.profiles.map(\.grant))
    let runtime = try database.permissionRuntime(platform: platform)
    let owner = try GatewayPermissionOwner(
      context: .init(
        caller: .localApp, profileID: .localAdmin, trustedPrincipalID: "fixture-owner"),
      validate: {})
    let permissions = PermissionControlService(service: runtime.service, owner: { owner })
    let loader = GatewayManifestConfigurationLoader(
      database: database, applications: TestApplicationBundleLocator())
    let store = try AtomicManifestStore(
      manifestURL: directories.manifest, database: database, loader: loader)
    service = AppControlPlaneService(
      directories: directories, database: database, permissionControl: permissions,
      manifestStore: store, defaultManifest: try manifest.exportedTOML(), secretStore: secrets,
      openAITunnelSupervisor: OpenAITunnelSupervisor(
        launcher: testExecutionLauncher(), secretStore: secrets, executableSearchDirectories: [],
        proxyResolver: FixedOpenAITunnelHTTPProxyResolver()),
      launchAtLoginController: ProvisioningUnusedPlatform(),
      computerUsePermissionReader: FixedComputerUsePermissionReader(), platform: platform)
  }

  func existing(id: String, hostname: String, port: Int, metrics: Int) async throws
    -> CloudflareOnboardingResult
  {
    try await service.saveCloudflareTunnelConfiguration(
      .init(
        id: id, tunnelName: "existing-tunnel", publicHostname: hostname,
        gatewayProfile: .cloudflareObserve, localPort: port, metricsPort: metrics,
        tunnelToken: "existing-tunnel-token"))
  }

  func remove() { provision.remove() }
}

@Suite struct CloudflareProvisioningControlPlaneTests {
  #if os(macOS)
    @Test func provisionsAndSavesCredentialsAfterReadOnlyValidation() async throws {
      let fixture = try ProvisioningControlFixture()
      defer { fixture.remove() }
      let session = fixture.provision.session()
      try await fixture.provision.ready(session)
      let preview = try await fixture.provision.preview(session)
      let beforeManifest = try Data(contentsOf: fixture.provision.directories.manifest)
      let beforeSecrets = await fixture.secrets.snapshot()
      let beforeCommands = await fixture.provision.server.history().count
      try await fixture.service.validateCloudflareSetup(preview, customPath: nil)
      #expect(try Data(contentsOf: fixture.provision.directories.manifest) == beforeManifest)
      #expect(await fixture.secrets.snapshot() == beforeSecrets)
      #expect(await fixture.provision.server.history().count == beforeCommands)
      let result = try await fixture.service.provisionCloudflareTunnel(
        session: session, confirmed: preview, customPath: nil)
      #expect(result.profile.oauthClientAllowlist == OAuthServerConfiguration.guidedClients)
      #expect(result.profile.tunnelName == preview.tunnelName)
      #expect(result.profile.publicHostname == preview.hostname)
      #expect(result.profile.localPort == preview.localPort)
      #expect(try await fixture.service.cloudflareTunnelConfigurations() == [result.profile])
      let token = try #require(result.generatedAccessToken)
      #expect(!token.isEmpty && token != fixtureToken)
      let secrets = await fixture.secrets.snapshot()
      #expect(secrets[result.profile.tunnelTokenReference.account] == fixtureToken)
      #expect(secrets[result.profile.accessTokenReference.account] == token)
      let manifest = String(
        decoding: try Data(contentsOf: fixture.provision.directories.manifest), as: UTF8.self)
      #expect(!manifest.contains(fixtureToken) && !manifest.contains(token))
    }

    @Test func conflictingIngressAfterCreationStopsAndCanRecover() async throws {
      let fixture = try ProvisioningControlFixture()
      defer { fixture.remove() }
      let conflicting =
        #"{"ingress":[{"hostname":"other.example.com","service":"http://127.0.0.1:9999"},{"service":"http_status:404"}]}"#
      await fixture.provision.server.setIngressAfterCreate(conflicting)
      let first = fixture.provision.session()
      try await fixture.provision.ready(first)
      let preview = try await fixture.provision.preview(first)
      await #expect(throws: CloudflareProvisioningError.conflict) { () async throws -> Void in
        _ = try await fixture.service.provisionCloudflareTunnel(
          session: first, confirmed: preview, customPath: nil)
      }
      let commands = await fixture.provision.server.history()
      let created = try #require(
        commands.firstIndex { $0.arguments.starts(with: ["/fixture/cf", "tunnels", "create"]) })
      let afterCreate = commands.dropFirst(created + 1)
      #expect(
        afterCreate.contains {
          $0.arguments.starts(with: ["/fixture/cf", "tunnels", "config", "get"])
        })
      #expect(
        !afterCreate.contains {
          $0.arguments.starts(with: ["/fixture/cf", "tunnels", "config", "update"])
            || $0.arguments.starts(with: ["/fixture/cf", "dns", "records", "create"])
            || $0.arguments.starts(with: ["/fixture/cf", "tunnels", "token", "get"])
        })
      #expect(await fixture.provision.server.currentIngress() == conflicting)
      #expect(try await fixture.service.cloudflareTunnelConfigurations().isEmpty)
      #expect(await fixture.secrets.snapshot().isEmpty)
      let receipt = try #require(await first.recovery)
      #expect(receipt.tunnelID == tunnelID && receipt.tunnelName == preview.tunnelName)
      #expect(receipt.dnsRecordID == nil)
      _ = await first.close()

      let second = fixture.provision.session()
      try await fixture.provision.ready(second)
      await #expect(throws: CloudflareProvisioningError.conflict) { () async throws -> Void in
        _ = try await fixture.provision.preview(second)
      }
      #expect(await second.recovery == receipt)
      await fixture.provision.server.setIngress(nil)
      let resumed = try await fixture.provision.preview(second)
      #expect(resumed.isResume && resumed.tunnelID == tunnelID && resumed.willConfigureIngress)
      let beforeResume = await fixture.provision.server.history().count
      let result = try await fixture.service.provisionCloudflareTunnel(
        session: second, confirmed: resumed, customPath: nil)
      #expect(result.profile.tunnelName == preview.tunnelName)
      #expect(try await fixture.service.cloudflareTunnelConfigurations() == [result.profile])
      let token = try #require(result.generatedAccessToken)
      let secrets = await fixture.secrets.snapshot()
      #expect(secrets[result.profile.tunnelTokenReference.account] == fixtureToken)
      #expect(secrets[result.profile.accessTokenReference.account] == token)
      let later = await fixture.provision.server.history().dropFirst(beforeResume)
      #expect(!later.contains { $0.arguments.starts(with: ["/fixture/cf", "tunnels", "create"]) })
      #expect(await second.recovery == nil)
    }

    @Test func matchingIngressAfterCreationIsPreserved() async throws {
      let fixture = try ProvisioningControlFixture()
      defer { fixture.remove() }
      let matching =
        #"{"ingress":[{"hostname":"mcp.example.com","service":"http://127.0.0.1:8080"},{"service":"http_status:404"}]}"#
      await fixture.provision.server.setIngressAfterCreate(matching)
      let session = fixture.provision.session()
      try await fixture.provision.ready(session)
      let preview = try await fixture.provision.preview(session)
      let result = try await fixture.service.provisionCloudflareTunnel(
        session: session, confirmed: preview, customPath: nil)
      let commands = await fixture.provision.server.history()
      let created = try #require(
        commands.firstIndex { $0.arguments.starts(with: ["/fixture/cf", "tunnels", "create"]) })
      let afterCreate = commands.dropFirst(created + 1)
      #expect(
        afterCreate.contains {
          $0.arguments.starts(with: ["/fixture/cf", "tunnels", "config", "get"])
        })
      #expect(
        !afterCreate.contains {
          $0.arguments.starts(with: ["/fixture/cf", "tunnels", "config", "update"])
        })
      let dnsIndex = try #require(
        commands.firstIndex {
          $0.arguments.starts(with: ["/fixture/cf", "dns", "records", "create"])
        })
      #expect(
        commands[(created + 1)..<dnsIndex].contains {
          $0.arguments.starts(with: ["/fixture/cf", "tunnels", "config", "get"])
        })
      #expect(await fixture.provision.server.currentIngress() == matching)
      #expect(result.profile.tunnelName == preview.tunnelName)
      #expect(try await fixture.service.cloudflareTunnelConfigurations() == [result.profile])
      let token = try #require(result.generatedAccessToken)
      let secrets = await fixture.secrets.snapshot()
      #expect(secrets[result.profile.tunnelTokenReference.account] == fixtureToken)
      #expect(secrets[result.profile.accessTokenReference.account] == token)
    }

    @Test(arguments: ["profile-id", "hostname", "origin-port", "metrics-port"])
    func rejectsConflictingLocalConfigurationWithoutChangingIt(conflict: String) async throws {
      let fixture = try ProvisioningControlFixture()
      defer { fixture.remove() }
      let session = fixture.provision.session()
      try await fixture.provision.ready(session)
      let preview = try await fixture.provision.preview(session)
      let existing = try await fixture.existing(
        id: conflict == "profile-id" ? preview.tunnelName : "existing",
        hostname: conflict == "hostname" ? preview.hostname : "other.example.com",
        port: conflict == "origin-port" ? preview.localPort : 9090,
        metrics: conflict == "metrics-port" ? preview.localPort : 9091)
      let secrets = await fixture.secrets.snapshot()
      let manifest = try Data(contentsOf: fixture.provision.directories.manifest)
      let commandCount = await fixture.provision.server.history().count
      await #expect(throws: CloudflareProvisioningError.conflict) { () async throws -> Void in
        try await fixture.service.validateCloudflareSetup(preview, customPath: nil)
      }
      await #expect(throws: CloudflareProvisioningError.conflict) { () async throws -> Void in
        _ = try await fixture.service.provisionCloudflareTunnel(
          session: session, confirmed: preview, customPath: nil)
      }
      #expect(try await fixture.service.cloudflareTunnelConfigurations() == [existing.profile])
      #expect(await fixture.secrets.snapshot() == secrets)
      #expect(try Data(contentsOf: fixture.provision.directories.manifest) == manifest)
      #expect(await fixture.provision.server.history().count == commandCount)
      _ = await session.close()
    }

  #endif

  @Test(arguments: ["tunnel-token", "access-token"])
  func refusesExistingUnclaimedCredential(kind: String) async throws {
    let fixture = try ProvisioningControlFixture()
    defer { fixture.remove() }
    let session = fixture.provision.session()
    try await fixture.provision.ready(session)
    let preview = try await fixture.provision.preview(session)
    let reference = try SecretReference(account: "cloudflare.\(preview.tunnelName).\(kind)")
    try await fixture.secrets.setAsynchronously("existing-secret", for: reference)
    let secrets = await fixture.secrets.snapshot()
    let manifest = try Data(contentsOf: fixture.provision.directories.manifest)
    let commandCount = await fixture.provision.server.history().count
    await #expect(throws: CloudflareProvisioningError.conflict) { () async throws -> Void in
      try await fixture.service.validateCloudflareSetup(preview, customPath: nil)
    }
    await #expect(throws: CloudflareProvisioningError.conflict) { () async throws -> Void in
      _ = try await fixture.service.provisionCloudflareTunnel(
        session: session, confirmed: preview, customPath: nil)
    }
    #expect(try await fixture.service.cloudflareTunnelConfigurations().isEmpty)
    #expect(await fixture.secrets.snapshot() == secrets)
    #expect(try Data(contentsOf: fixture.provision.directories.manifest) == manifest)
    #expect(await fixture.provision.server.history().count == commandCount)
    _ = await session.close()
  }

  #if os(macOS)
    @Test func conflictAfterValidationIsRecheckedBeforeRemoteChanges() async throws {
      let fixture = try ProvisioningControlFixture()
      defer { fixture.remove() }
      let session = fixture.provision.session()
      try await fixture.provision.ready(session)
      let preview = try await fixture.provision.preview(session)
      try await fixture.service.validateCloudflareSetup(preview, customPath: nil)
      let existing = try await fixture.existing(
        id: "existing", hostname: preview.hostname, port: 9090, metrics: 9091)
      let secrets = await fixture.secrets.snapshot()
      let commandCount = await fixture.provision.server.history().count
      await #expect(throws: (any Error).self) { () async throws -> Void in
        _ = try await fixture.service.provisionCloudflareTunnel(
          session: session, confirmed: preview, customPath: nil)
      }
      #expect(try await fixture.service.cloudflareTunnelConfigurations() == [existing.profile])
      #expect(await fixture.secrets.snapshot() == secrets)
      #expect(await fixture.provision.server.history().count == commandCount)
      _ = await session.close()
    }

    @Test(arguments: ["hostname", "profile-id"])
    func conflictAtSaveDoesNotOverwriteExistingProfile(conflict: String) async throws {
      let fixture = try ProvisioningControlFixture()
      defer { fixture.remove() }
      let session = fixture.provision.session()
      try await fixture.provision.ready(session)
      let preview = try await fixture.provision.preview(session)
      let service = fixture.service
      await fixture.provision.server.setOnToken {
        _ = try await service.saveCloudflareTunnelConfiguration(
          .init(
            id: conflict == "profile-id" ? preview.tunnelName : "concurrent",
            tunnelName: "existing-tunnel",
            publicHostname: conflict == "hostname" ? preview.hostname : "other.example.com",
            gatewayProfile: .cloudflareObserve, localPort: 9090, metricsPort: 9091,
            tunnelToken: "existing-tunnel-token"))
      }
      await #expect(throws: CloudflareProvisioningError.conflict) { () async throws -> Void in
        _ = try await service.provisionCloudflareTunnel(
          session: session, confirmed: preview, customPath: nil)
      }
      let profiles = try await service.cloudflareTunnelConfigurations()
      let existing = try #require(profiles.first)
      #expect(profiles.count == 1)
      #expect(existing.id == (conflict == "profile-id" ? preview.tunnelName : "concurrent"))
      #expect(
        existing.publicHostname == (conflict == "hostname" ? preview.hostname : "other.example.com")
      )
      #expect(existing.localPort == 9090)
      let secrets = await fixture.secrets.snapshot()
      #expect(secrets[existing.tunnelTokenReference.account] == "existing-tunnel-token")
      #expect(!secrets.values.contains(fixtureToken))
      #expect(await session.recovery?.dnsRecordID == recordID)
      _ = await session.close()
    }

    @Test func partialCredentialFailureRollsBackAndCanResume() async throws {
      let fixture = try ProvisioningControlFixture()
      defer { fixture.remove() }
      let first = fixture.provision.session()
      try await fixture.provision.ready(first)
      let preview = try await fixture.provision.preview(first)
      await fixture.secrets.failNextAccessWrite()
      await #expect(throws: (any Error).self) { () async throws -> Void in
        _ = try await fixture.service.provisionCloudflareTunnel(
          session: first, confirmed: preview, customPath: nil)
      }
      #expect(try await fixture.service.cloudflareTunnelConfigurations().isEmpty)
      #expect(await fixture.secrets.snapshot().isEmpty)
      let recovery = try #require(await first.recovery)
      #expect(recovery.tunnelID == tunnelID && recovery.dnsRecordID == recordID)
      _ = await first.close()
      let resumedSession = fixture.provision.session()
      try await fixture.provision.ready(resumedSession)
      let resumed = try await fixture.provision.preview(resumedSession)
      #expect(resumed.isResume)
      let before = await fixture.provision.server.history().count
      let result = try await fixture.service.provisionCloudflareTunnel(
        session: resumedSession, confirmed: resumed, customPath: nil)
      #expect(try await fixture.service.cloudflareTunnelConfigurations() == [result.profile])
      let secrets = await fixture.secrets.snapshot()
      #expect(secrets[result.profile.tunnelTokenReference.account] == fixtureToken)
      #expect(secrets[result.profile.accessTokenReference.account] == result.generatedAccessToken)
      let commands = Array(await fixture.provision.server.history().dropFirst(before))
      #expect(
        !commands.contains {
          $0.arguments.starts(with: ["/fixture/cf", "tunnels", "create"])
            || $0.arguments.starts(with: ["/fixture/cf", "dns", "records", "create"])
        })
    }
  #endif

  #if os(Linux)
    @Test func rejectedManifestSavePreservesConfigurationAndCredentials() async throws {
      let fixture = try ProvisioningControlFixture()
      defer { fixture.remove() }
      let manifest = try Data(contentsOf: fixture.provision.directories.manifest)
      let state = try fixture.database.configurationState()
      let secrets = await fixture.secrets.snapshot()
      await #expect(
        throws: AtomicManifestStoreError.posix(
          operation: "publish manifest recovery record", code: ENOSYS)
      ) {
        _ = try await fixture.existing(
          id: "rejected", hostname: "gateway.example.com", port: 8080, metrics: 9090)
      }
      #expect(try Data(contentsOf: fixture.provision.directories.manifest) == manifest)
      #expect(try fixture.database.configurationState() == state)
      #expect(try await fixture.service.cloudflareTunnelConfigurations().isEmpty)
      #expect(await fixture.secrets.snapshot() == secrets)
    }
  #endif

}

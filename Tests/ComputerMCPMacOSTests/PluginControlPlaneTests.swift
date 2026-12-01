import ComputerMCPCatalogHTTPTestSupport
import ComputerMCPMacOS
import ComputerMCPPermissions
import ComputerMCPSandbox
import ComputerMCPTestSupport
import ComputerMCPTransport
import ComputerMCPTunnels
import CryptoKit
import Foundation
import MCP
import Testing

@testable import ComputerMCPConfiguration
@testable import ComputerMCPControlPlane
@testable import ComputerMCPCore
@testable import ComputerMCPGateway
@testable import ComputerMCPPlatform
@testable import ComputerMCPPlatformDarwin
@testable import ComputerMCPPlugins
@testable import ComputerMCPProcess

#if os(macOS)
  import ComputerMCPDarwinTestSupport
#endif

@Suite(.nativeIntegration, .timeLimit(.minutes(1)))
struct PluginControlPlaneTests {
  @Test
  func h12RunningGatewayPublishesPackageApproval() async throws {
    let files = try PluginStoreFixture()
    defer { files.cleanup() }
    let package = try files.makePackage(
      directory: "simple",
      text: PluginManifestFixture.header + """
        [[skills]]
        id = 'guidance'
        path = 'skills'
        """)
    let fixture = try PluginControlFixture(
      bundled: .init(packages: [], issues: []), cliExecutable: URL(fileURLWithPath: "/usr/bin/true")
    )
    defer { fixture.remove() }
    var configuration = try await fixture.host.activeConfiguration()
    configuration.profiles = [
      .init(
        id: .chatGPTObserve,
        permissions: fixturePermissions([
          .skills: .granted(.access), .plugin("test-package"): .granted(.use),
        ]), allowedCallers: [.localCLI])
    ]
    _ = try await fixture.host.activateManifest(
      configuration.exportedTOML(), expectedDigest: fixture.host.configurationDigest())
    _ = try await fixture.gateway.changePlugins(.registerDevelopment(package), expectedRevision: 0)
    try await fixture.gateway.start(profile: .chatGPTObserve)
    let transport = GatewaySocketTransport(
      configuration: .init(socketURL: fixture.directories.gatewaySocket, clientIdentity: .localCLI))
    let client = Client(name: "privacy-package-review", version: "1")
    do {
      _ = try await client.connect(transport: transport)
      _ = try await client.listTools()
      let before = try await fixture.host.privacyPermissionInventory()
      let review = try #require(before.providers.first { $0.identity == .package("test-package") })
      #expect(review.availability == .needsApproval)
      let operations = AppControlPlaneOperations(
        controlPlane: fixture.host, gatewayService: fixture.gateway)
      try await operations.saveProviderPermissions(
        reviewed: review, permissions: .newPrincipal, fullAccess: false, sandboxSettings: .init(),
        editingApproval: false)
      let after = try await fixture.host.privacyPermissionInventory()
      let approved = try #require(after.providers.first { $0.identity == review.identity })
      #expect(approved.availability == .active)
      #expect(approved.effectiveMode == .sandbox)
      #expect(approved.approval?.enabled == true)
      #expect(
        try await fixture.host.pluginSnapshot().state.settings["test-package"]?.enabled == true)
      let request: RequestContext<MCP.CallTool.Result> = try await client.callTool(
        name: "skills.read",
        arguments: [
          "root_id": .string("plugin-12-test-package-guidance"), "name": .string("example"),
        ])
      let result = try await request.value
      #expect(result.isError != true, "\(result)")
      #expect(
        result.structuredContent?.objectValue?["result"]?.objectValue?["content"]?.stringValue?
          .contains("Read safely.") == true)
      await client.disconnect()
      await fixture.gateway.stop()
    } catch {
      await client.disconnect()
      await fixture.gateway.stop()
      throw error
    }
  }

  @Test
  func h12InventoryCombinesClientsPackagesAndSavedUnavailableServers() async throws {
    let files = try PluginStoreFixture()
    defer { files.cleanup() }
    let fixture = try PluginControlFixture(
      bundled: .init(packages: [], issues: []), cliExecutable: URL(fileURLWithPath: "/usr/bin/true")
    )
    defer { fixture.remove() }
    var config = try await fixture.host.activeConfiguration()
    config.mcp.servers.append(
      .init(id: "retired-server", transport: .stdio, command: "/usr/bin/true"))
    config.mcp.servers.append(
      .init(id: "current-server", transport: .stdio, command: "/usr/bin/true"))
    _ = try await fixture.host.activateManifest(
      config.exportedTOML(), expectedDigest: fixture.host.configurationDigest())
    let initial = try await fixture.host.privacyPermissionInventory()
    let retired = try #require(
      initial.providers.first { $0.identity == .localServer("retired-server") })
    var saved = Permissions()
    try saved.set(.granted(.access), for: .screen)
    _ = try await fixture.host.saveProviderPermissions(
      reviewed: retired, permissions: saved, fullAccess: false, sandboxSettings: .init())
    config.mcp.servers.removeAll { $0.id == "retired-server" }
    _ = try await fixture.host.activateManifest(
      config.exportedTOML(), expectedDigest: fixture.host.configurationDigest())
    _ = try await fixture.gateway.changePlugins(
      .registerDevelopment(files.packageRoot), expectedRevision: 0)

    let inventory = try await fixture.host.privacyPermissionInventory()
    #expect(inventory.permissions.profiles.contains { $0.id == .localAdmin })
    #expect(
      Set(inventory.providers.map(\.identity)) == [
        .package("test-package"), .localServer("current-server"), .localServer("retired-server"),
      ])
    let unavailable = try #require(inventory.providers.first { $0.identity == retired.identity })
    #expect(unavailable.availability == .unavailable)
    #expect(unavailable.approval?.permissions.state(for: .screen) == .granted(.access))
    #expect(unavailable.effectiveMode == nil)
    #expect(
      inventory.providers.first { $0.identity == .localServer("current-server") }?.availability
        == .needsApproval)
    #expect(
      inventory.providers.first { $0.identity == .package("test-package") }?.availability
        == .needsApproval)
  }

  @Test
  func h12PackageReviewRejectsChangedDeclarationsAndProjectsUnavailableSource() async throws {
    let files = try PluginStoreFixture()
    defer { files.cleanup() }
    let package = files.packageRoot
    let fixture = try PluginControlFixture(
      bundled: .init(packages: [], issues: []), cliExecutable: URL(fileURLWithPath: "/usr/bin/true")
    )
    defer { fixture.remove() }
    _ = try await fixture.gateway.changePlugins(.registerDevelopment(package), expectedRevision: 0)
    let operations = AppControlPlaneOperations(
      controlPlane: fixture.host, gatewayService: fixture.gateway)
    let initial = try await fixture.host.privacyPermissionInventory()
    let review = try #require(initial.providers.first { $0.identity == .package("test-package") })
    #expect(review.availability == .needsApproval)
    #expect(review.declarationDigest != nil)

    let changed = PluginStoreFixture.manifest.replacingOccurrences(
      of: "1.2.3", with: "1.2.4")
    try changed.write(
      to: package.appendingPathComponent(PluginManifest.filename), atomically: true,
      encoding: .utf8)
    await #expect(throws: GatewayPermissionError.revisionConflict) {
      try await operations.saveProviderPermissions(
        reviewed: review, permissions: .init(), fullAccess: false, sandboxSettings: .init(),
        editingApproval: false)
    }
    try FileManager.default.removeItem(at: package)
    let current = try await fixture.host.privacyPermissionInventory()
    let unavailable = try #require(current.providers.first { $0.identity == review.identity })
    #expect(unavailable.availability == .unavailable)
    #expect(unavailable.approval == nil)
  }

  @Test
  func h13ApprovalRejectsChangedSourceAndRequiresExplicitFullAccess() async throws {
    let files = try PluginStoreFixture()
    defer { files.cleanup() }
    let manifest =
      PluginStoreFixture.manifest + """

        [sandbox]
        full_access = true
        purpose = 'Run the selected fixture outside the sandbox'
        """
    let package = try files.makePackage(directory: "full-access", text: manifest)
    let fixture = try PluginControlFixture(
      bundled: .init(packages: [], issues: []), cliExecutable: URL(fileURLWithPath: "/usr/bin/true")
    )
    defer { fixture.remove() }
    let operations = AppControlPlaneOperations(
      controlPlane: fixture.host, gatewayService: fixture.gateway)
    _ = try await operations.changePlugins(.registerDevelopment(package), expectedRevision: 0)
    let enable = PluginHostChange.enabled(pluginID: "test-package", true)
    let review = try #require(
      try await fixture.host.reviewPluginEnablement(enable, expectedRevision: 1))
    #expect(review.requestedMode == .fullAccess(.standing))
    #expect(!review.allowsModeSelection)
    await #expect(throws: GatewayPermissionError.invalidBinding) {
      try await operations.changePlugins(
        enable, expectedRevision: 1, approval: .init(review: review, selection: .init()))
    }
    #expect(try fixture.database.pluginStoreSnapshot().revision == 1)
    #expect(try await fixture.host.privacyPermissionInventory().permissions.providers.isEmpty)

    let selectedManifest = package.appendingPathComponent(PluginManifest.filename)
    let edited = manifest.replacingOccurrences(of: "selected fixture", with: "updated fixture")
    try edited.write(to: selectedManifest, atomically: true, encoding: .utf8)
    let accepted = ProviderEnablementSelection(fullAccess: true)
    await #expect(throws: GatewayPermissionError.revisionConflict) {
      try await operations.changePlugins(
        enable, expectedRevision: 1, approval: .init(review: review, selection: accepted))
    }
    #expect(try fixture.database.pluginStoreSnapshot().settings["test-package"]?.enabled == false)

    _ = try await operations.changePlugins(.registerDevelopment(package), expectedRevision: 1)
    let updated = try #require(
      try await fixture.host.reviewPluginEnablement(enable, expectedRevision: 2))
    #expect(updated.provider.sourceDigest != review.provider.sourceDigest)
    let result = try await operations.changePlugins(
      enable, expectedRevision: 2, approval: .init(review: updated, selection: accepted))
    #expect(result.state.settings["test-package"]?.enabled == true)
    let provider = try #require(try await fixture.host.privacyPermissionInventory().providers.first)
    #expect(provider.sourceDigest == updated.provider.sourceDigest)
    #expect(provider.effectiveMode == .fullAccess(.standing))
  }

  @Test
  func h12PackageApprovalPublishesWithTheRunningGatewayAndRollsBackCompositionFailure() async throws
  {
    let files = try PluginStoreFixture()
    defer { files.cleanup() }
    let package = try files.makePackage(
      directory: "activation",
      text: PluginManifestFixture.header + """

        [[mcp]]
        id = 'fixture'
        transport = 'stdio'
        executable = { platform_paths = { macos = 'helper' } }
        """)
    let helper = package.appendingPathComponent("helper")
    try "#!/bin/sh\nexit 0\n".write(to: helper, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: helper.path)
    let fixture = try PluginControlFixture(
      bundled: .init(packages: [], issues: []), cliExecutable: URL(fileURLWithPath: "/usr/bin/true")
    )
    defer { fixture.remove() }
    let operations = AppControlPlaneOperations(
      controlPlane: fixture.host, gatewayService: fixture.gateway)

    var configuration = try await fixture.host.activeConfiguration()
    configuration.mcp.servers.append(
      .init(id: "shared-fixture", transport: .stdio, command: "/usr/bin/true"))
    _ = try await operations.activateManifest(
      configuration.exportedTOML(), expectedDigest: fixture.host.configurationDigest())
    _ = try await operations.changePlugins(.registerDevelopment(package), expectedRevision: 0)
    let prepared = try await operations.changePlugins(
      .settings(
        pluginID: "test-package",
        .init(
          enabled: false, mcp: ["fixture": .init(registrationID: "shared-fixture")])),
      expectedRevision: 1)

    try await fixture.gateway.start()
    do {
      let client = try await GatewayClientSession.connectSocket(
        socketURL: fixture.directories.gatewaySocket)
      do {
        _ = try await client.listTools()
        let rejected = try await fixture.host.privacyPermissionInventory()
        let review = try #require(
          rejected.providers.first { $0.identity == .package("test-package") })
        await #expect(throws: ConfigurationError.self) {
          try await operations.saveProviderPermissions(
            reviewed: review, permissions: .init(), fullAccess: false, sandboxSettings: .init(),
            editingApproval: false)
        }
        #expect(try fixture.database.pluginStoreSnapshot() == prepared.state)
        #expect(try await fixture.host.permissionRequests().providers.isEmpty)
        #expect(
          try await fixture.host.permissionRequests().revision == rejected.permissions.revision)

        configuration.mcp.servers.removeAll { $0.id == "shared-fixture" }
        _ = try await operations.activateManifest(
          configuration.exportedTOML(), expectedDigest: fixture.host.configurationDigest())
        let inventory = try await fixture.host.privacyPermissionInventory()
        let current = try #require(inventory.providers.first { $0.identity == review.identity })
        try await operations.saveProviderPermissions(
          reviewed: current, permissions: .init(), fullAccess: false, sandboxSettings: .init(),
          editingApproval: false)
        let active = try await fixture.host.privacyPermissionInventory()
        #expect(active.providers.first { $0.identity == review.identity }?.availability == .active)
        #expect(
          try await fixture.host.pluginSnapshot().contributions.contains {
            $0.pluginID == "test-package"
          })
        #expect(await fixture.gateway.snapshot().state == .running)
        _ = try await client.listTools()
      } catch {
        await client.disconnect()
        throw error
      }
      await client.disconnect()
    } catch {
      await fixture.gateway.stop()
      throw error
    }
    await fixture.gateway.stop()
  }

  @Test(arguments: ["", "plugin_api = 0", "plugin_api = '1'"])
  func malformedGitHubManifestDiagnosticSurvivesControlClientAndCLI(declaration: String)
    async throws
  {
    let artifact = pluginArtifactFixture()
    let http = ReleaseHTTPFake()
    await http.setManifest(
      releaseManifestFixture.replacingOccurrences(of: "plugin_api = 1", with: declaration))
    let fixture = try PluginControlFixture(
      worker: "/usr/bin/true", releases: GitHubPluginReleases(http: http),
      bundled: .init(packages: [], issues: []))
    defer { fixture.remove() }
    let invalid = PluginManifestError.invalid("plugin_api must be a positive integer.")
    await #expect(throws: invalid) {
      try await fixture.gateway.changePlugins(.installRelease(artifact), expectedRevision: 0)
    }
    let selection = fixture.root.appendingPathComponent("selection.json")
    try CanonicalJSONCoding.encoder().encode(artifact).write(to: selection)
    try await fixture.socket.start()
    do {
      let client = AppControlPlaneServiceClient(socketURL: fixture.directories.controlSocket)
      await #expect {
        try await client.call(
          "plugin.install_release",
          arguments: .object([
            "artifact": try ControlToolResponse.encodedPayload(artifact),
            "expected_revision": .integer(0),
          ]))
      } throws: { error in
        let failure = error as? ControlSocketCallError
        return failure?.code == "plugin.invalid_manifest"
          && failure?.message == invalid.errorDescription && failure?.refusal == nil
      }
      let result = try await fixture.cli([
        "install-release", selection.path, "--expected-revision", "0",
      ])
      #expect(result.exitCode == 1)
      let error = try JSONDecoder().decode(JSONValue.self, from: Data(result.stdout.utf8))
        .objectValue?["error"]?.objectValue
      #expect(error?["code"] == .string("plugin.invalid_manifest"))
      #expect(error?["message"] == invalid.errorDescription.map(JSONValue.string))
      #expect(error?["refusal"] == nil)
      let events = try fixture.database.auditEvents(limit: 10)
        .filter { $0.capabilityID == "plugin.install_release" }
      #expect(events.count == 2)
      #expect(
        events.allSatisfy { $0.errorCode == "plugin.invalid_manifest" && $0.errorDetails == nil })
      #expect(try fixture.database.pluginStoreSnapshot() == PluginStoreSnapshot())
      #expect(try fixture.database.pluginOwnedDirectories().isEmpty)
      #expect(await http.assetPages.isEmpty)
    } catch {
      await fixture.socket.stop()
      throw error
    }
    await fixture.socket.stop()
  }

  @Test
  func refusalSurvivesControlClientCLIAndPersistedAuditRecords() async throws {
    let files = try PluginStoreFixture()
    defer { files.cleanup() }
    let text = PluginStoreFixture.manifest.replacingOccurrences(
      of: "plugin_api = 1", with: "plugin_api = 2\nfuture = true")
    let root = try files.makePackage(directory: "future", text: text)
    let fixture = try PluginControlFixture(bundled: .init(packages: [], issues: []))
    defer { fixture.remove() }
    let refusal = try #require(
      PluginAPIVersions.supported.refusal(
        pluginID: "test-package", version: PluginVersion("1.2.3"), declared: 2))
    await #expect(throws: refusal) {
      try await fixture.gateway.changePlugins(.registerDevelopment(root), expectedRevision: 0)
    }
    try await fixture.socket.start()
    do {
      let client = AppControlPlaneServiceClient(socketURL: fixture.directories.controlSocket)
      await #expect {
        try await client.call(
          "plugin.register",
          arguments: .object([
            "path": .string(root.path), "expected_revision": .integer(0),
          ]))
      } throws: { error in
        let failure = error as? ControlSocketCallError
        return failure?.code == refusal.code && failure?.message == refusal.message
          && failure?.refusal == refusal
      }
      let result = try await fixture.cli(["register", root.path, "--expected-revision", "0"])
      #expect(result.exitCode == 1)
      let error = try JSONDecoder().decode(JSONValue.self, from: Data(result.stdout.utf8))
        .objectValue?["error"]?.objectValue
      #expect(error?["code"] == .string(refusal.code))
      #expect(error?["message"] == .string(refusal.message))
      let encodedRefusal = try ControlToolResponse.encodedPayload(refusal)
      #expect(error?["refusal"] == encodedRefusal)
      let events = try fixture.database.auditEvents(limit: 10)
        .filter { $0.capabilityID == "plugin.register" }
      #expect(events.count == 2)
      #expect(events.allSatisfy { $0.errorCode == refusal.code && $0.decision == .failed })
      for event in events { #expect(event.errorDetails == encodedRefusal) }
      #expect(try fixture.database.pluginStoreSnapshot() == PluginStoreSnapshot())
    } catch {
      await fixture.socket.stop()
      throw error
    }
    await fixture.socket.stop()
  }

  @Test(arguments: ["minimum", "maximum", "platform"])
  func selectedSourceValidationCarriesCompatibilityRefusals(fault: String) async throws {
    let files = try PluginStoreFixture()
    defer { files.cleanup() }
    let otherArchitecture = PluginHost.architecture == "arm64" ? "x86_64" : "arm64"
    let constraint =
      fault == "minimum"
      ? "minimum_host = '99.0.0'"
      : fault == "maximum" ? "maximum_host = '0.0.1'" : "architectures = ['\(otherArchitecture)']"
    let text = PluginStoreFixture.manifest.replacingOccurrences(
      of: "[[dependencies]]", with: "[compatibility]\n\(constraint)\n[[dependencies]]")
    let root = try files.makePackage(directory: "constrained", text: text)
    let fixture = try PluginControlFixture(bundled: .init(packages: [], issues: []))
    defer { fixture.remove() }
    _ = try await fixture.gateway.changePlugins(.registerDevelopment(root), expectedRevision: 0)
    let refusal = try #require(
      PluginManifest.parse(text).refusal(
        host: PluginVersion(ComputerMCPCLI.version), architecture: PluginHost.architecture))
    await #expect(throws: refusal) {
      try await fixture.gateway.changePlugins(
        .enabled(pluginID: "test-package", true), expectedRevision: 1)
    }
    #expect(try fixture.database.pluginStoreSnapshot().revision == 1)
  }

  @Test
  func doctorChecksDisabledPackagesThroughOwnerCLIWithoutChangingHostState() async throws {
    let files = try PluginStoreFixture()
    defer { files.cleanup() }
    let root = try files.makePackage(directory: "Plugins/base", text: PluginStoreFixture.manifest)
    let bundled = BundledPlugins.load(directory: root.deletingLastPathComponent())
    let fixture = try PluginControlFixture(bundled: bundled)
    defer { fixture.remove() }
    try await fixture.socket.start()
    do {
      let missing = try await fixture.cli(["doctor", "test-package"])
      #expect(missing.exitCode == 1, "\(missing.stdout)\n\(missing.stderr)")
      let failed = try CanonicalJSONCoding.decoder().decode(
        PluginDoctorReport.self, from: Data(missing.stdout.utf8))
      #expect(failed.status == .failed && !failed.enabled && failed.revision == 0)
      #expect(failed.checks.filter { $0.dependencyID == "vendor" }.count == 2)
      #expect(failed.dependencies.first?.resolutionSource == "unresolved")
      #expect(try fixture.database.pluginStoreSnapshot() == PluginStoreSnapshot())

      let configured = try await fixture.gateway.changePlugins(
        .settings(
          pluginID: "test-package",
          .init(enabled: false, dependencyExecutables: ["vendor": "/usr/bin/printf"])),
        expectedRevision: 0)
      let checked = try await fixture.cli(["doctor", "test-package"])
      #expect(checked.exitCode == 0, "\(checked.stdout)\n\(checked.stderr)")
      let report = try CanonicalJSONCoding.decoder().decode(
        PluginDoctorReport.self, from: Data(checked.stdout.utf8))
      #expect(report.status == .passed && !report.enabled && report.revision == 1)
      #expect(report.scope == "configuration_and_files")
      #expect(report.notChecked.contains("connection"))
      #expect(report.dependencies.first?.executable == "/usr/bin/printf")
      #expect(report.checks.compactMap(\.enabled).allSatisfy { !$0 })

      let unknown = try await fixture.cli(["doctor", "unknown"])
      #expect(unknown.exitCode == 1)
      let error = try JSONDecoder().decode(JSONValue.self, from: Data(unknown.stdout.utf8))
      #expect(error.objectValue?["error"]?.objectValue?["code"] != nil)
      let state = try fixture.database.pluginStoreSnapshot()
      #expect(state == configured.state && state.installations.isEmpty)
      #expect(try fixture.database.pluginOwnedDirectories().isEmpty)
      #expect(try await fixture.host.pluginSnapshot().contributions.isEmpty)
      let events = try fixture.database.auditEvents(limit: 20)
      #expect(
        events.contains {
          $0.capabilityID == "plugin.doctor" && $0.caller == .localCLI && $0.decision == .allowed
        })
    } catch {
      await fixture.socket.stop()
      throw error
    }
    await fixture.socket.stop()
  }

  @Test
  func bundledInventoryAndHostGrantsShareTheRealOwnerCLIWithoutInstallationRecords() async throws {
    let files = try PluginStoreFixture()
    defer { files.cleanup() }
    let root = try files.makePackage(directory: "Plugins/base", text: PluginStoreFixture.manifest)
    _ = try files.makePackage(
      directory: "Plugins/other",
      text: PluginStoreFixture.manifest.replacingOccurrences(of: "test-package", with: "other"))
    let manifestURL = root.appendingPathComponent(PluginManifest.filename)
    let original = try Data(contentsOf: manifestURL)
    let bundled = BundledPlugins.load(directory: root.deletingLastPathComponent())
    let fixture = try PluginControlFixture(bundled: bundled)
    defer { fixture.remove() }
    try await fixture.socket.start()
    do {
      let listed = try await fixture.cli(["list"])
      #expect(listed.exitCode == 0, "\(listed.stdout)\n\(listed.stderr)")
      let inventory = try CanonicalJSONCoding.decoder().decode(
        PluginHostSnapshot.self, from: Data(listed.stdout.utf8))
      #expect(inventory.bundled.map(\.manifest.id) == ["other", "test-package"])
      #expect(inventory.state == PluginStoreSnapshot())
      #expect(inventory.settings(for: "test-package").mcp["native"] == PluginMCPSettings())
      let shown = try await fixture.cli(["show", "test-package"])
      #expect(shown.exitCode == 0, "\(shown.stdout)\n\(shown.stderr)")
      let detail = try CanonicalJSONCoding.decoder().decode(
        PluginHostSnapshot.self, from: Data(shown.stdout.utf8))
      #expect(detail.bundled.map(\.manifest.id) == ["test-package"])
      #expect(Set(detail.effectiveSettings.keys) == ["test-package"])
      #expect(try fixture.database.pluginStoreSnapshot() == PluginStoreSnapshot())
      var configuration = GatewayConfiguration(projectDirectory: fixture.root)
      configuration.knownPluginMCPServerIDs = ["plugin-12-test-package-native"]
      configuration.profiles = [
        .init(
          id: .chatGPTOperate,
          permissions: fixturePermissions([
            .mcpServer("plugin-12-test-package-native"): .granted(.all)
          ]))
      ]
      #expect(
        try await fixture.host.parseManifest(configuration.exportedTOML()).profiles.count == 1)
      let loader = GatewayManifestConfigurationLoader(
        database: fixture.database, bundledPlugins: bundled,
        applications: MacOSPlatform.services(launcher: testExecutionLauncher()).applications)
      let manifest = fixture.root.appendingPathComponent("bundled-profile.toml")
      try configuration.exportedTOML().write(to: manifest, atomically: true, encoding: .utf8)
      #expect(try loader.load(path: manifest.path).profiles.count == 1)
      let blocked = try await fixture.cli(["enable", "test-package", "--expected-revision", "0"])
      #expect(blocked.exitCode == 1)
      #expect(blocked.stdout.contains("provider.approval_required"))
      let change = PluginHostChange.enabled(pluginID: "test-package", true)
      let review = try #require(
        try await fixture.host.reviewPluginEnablement(change, expectedRevision: 0))
      let active = try await fixture.gateway.changePlugins(
        change, expectedRevision: 0, approval: .init(review: review, selection: .init()))
      #expect(active.state.revision == 1 && active.state.installations.isEmpty)
      #expect(active.settings(for: "test-package").enabled)
      #expect(active.settings(for: "test-package").mcp["native"]?.allowedTools == [])
      #expect(active.diagnostics.filter { $0.code == .dependencyUnavailable }.count == 2)
      #expect(
        active.contributions.count == 1 && active.contributions.first?.source.kind == .bundled)
      var settings = active.settings(for: "test-package")
      settings.dependencyExecutables = ["vendor": "/usr/bin/printf"]
      let configured = try await fixture.gateway.changePlugins(
        .settings(pluginID: "test-package", settings), expectedRevision: 1)
      #expect(configured.contributions.count == 3 && configured.diagnostics.isEmpty)
      #expect(configured.state.installations.isEmpty)
      let disabled = try await fixture.cli(["disable", "test-package", "--expected-revision", "2"])
      #expect(disabled.exitCode == 0)
      let final = try await fixture.host.pluginSnapshot()
      #expect(final.state.revision == 3 && final.contributions.isEmpty)
      #expect(
        final.state.settings["test-package"]?.dependencyExecutables
          == settings.dependencyExecutables)
      #expect(final.bundled.count == 2 && final.state.installations.isEmpty)
      #expect(try fixture.database.pluginOwnedDirectories().isEmpty)
      #expect(try Data(contentsOf: manifestURL) == original)
      #expect(
        try fixturePermissionDatabase(path: fixture.directories.database.path).pluginStoreSnapshot()
          == final.state)
    } catch {
      await fixture.socket.stop()
      throw error
    }
    await fixture.socket.stop()
  }

  @Test
  func cancellingHostDownloadJoinsAndReleasesItsMutationReservation() async throws {
    let manifest = PreparationFixture.manifest.replacingOccurrences(
      of: "architectures = ['arm64']", with: "architectures = ['arm64', 'x86_64']")
    let archive = try await PreparationFixture.make(
      launcher: testExecutionLauncher(),
      directoryFactory: MacOSPlatform.services(launcher: testExecutionLauncher()).pluginDirectories,
      manifest: manifest, format: "zip")
    defer { archive.files.remove() }
    let bytes = try Data(contentsOf: archive.archive)
    let server = try await CatalogHTTPFixture.start(script: pluginDownloadHTTPFixture(bytes: bytes))
    defer { server.stop() }
    let http = ReleaseHTTPFake(manifest: manifest, artifactBytes: bytes)
    let artifact = pluginArtifactFixture(bytes: bytes, assetID: 20, manifest: manifest)
    await http.setAssets([releaseAssetFixture(id: 20, artifact: artifact)], page: 1)
    let fixture = try PluginControlFixture(
      worker: archive.preparation.workerExecutable.path, releases: GitHubPluginReleases(http: http),
      download: GitHubPluginDownload(origin: server.origin))
    defer { fixture.remove() }
    let task = Task {
      try await fixture.gateway.changePlugins(.installRelease(artifact), expectedRevision: 0)
    }
    do {
      let ready = try await GitHubCatalogHTTPClient(origin: server.origin).fetch(
        path: "/wait", query: [:], accept: "application/json", maxBytes: 128)
      #expect(try ready.decode(JSONValue.self) == .bool(true))
      #expect(try fixture.database.pluginOwnedDirectories().count == 1)
      await #expect(throws: PluginHostError.changeInProgress) {
        try await fixture.gateway.changePlugins(.recover, expectedRevision: 0)
      }
      task.cancel()
      await #expect(throws: CancellationError.self) { try await task.value }
    } catch {
      task.cancel()
      _ = try? await task.value
      throw error
    }
    #expect(try fixture.database.pluginStoreSnapshot().revision == 0)
    #expect(try fixture.database.pluginOwnedDirectories().isEmpty)
    let recovered = try await fixture.gateway.changePlugins(.recover, expectedRevision: 0)
    #expect(recovered.issues.isEmpty && recovered.state.installations.isEmpty)
  }

  @Test
  func releaseSelectionDownloadAndFailureThroughRealCLIAndOwnerSocket() async throws {
    let manifest = PreparationFixture.manifest.replacingOccurrences(
      of: "architectures = ['arm64']", with: "architectures = ['arm64', 'x86_64']")
    let archive = try await PreparationFixture.make(
      launcher: testExecutionLauncher(),
      directoryFactory: MacOSPlatform.services(launcher: testExecutionLauncher()).pluginDirectories,
      manifest: manifest, format: "zip")
    defer { archive.files.remove() }
    let bytes = try Data(contentsOf: archive.archive)
    let server = try await CatalogHTTPFixture.start(script: pluginDownloadHTTPFixture(bytes: bytes))
    defer { server.stop() }
    let http = ReleaseHTTPFake(manifest: manifest, artifactBytes: bytes, tag: "v1.2.3")
    let fixture = try PluginControlFixture(
      worker: archive.preparation.workerExecutable.path, releases: GitHubPluginReleases(http: http),
      download: GitHubPluginDownload(origin: server.origin))
    defer { fixture.remove() }
    let selected = pluginArtifactFixture(bytes: bytes, manifest: manifest)
    let catalogData = try staticCatalogData { root in
      let declaration = selected.declaration
      var release = root["releases"]!.arrayValue![0].objectValue!
      release["repository"] = .string(declaration.repository)
      release["repository_id"] = .integer(declaration.repositoryID)
      release["release_id"] = .integer(selected.releaseID)
      release["tag"] = .string("v1.2.3")
      release["commit"] = .string(declaration.revision)
      release["manifest_blob_sha"] = .string(declaration.manifestBlobSHA)
      release["manifest_sha256"] = .string(declaration.manifestSHA256)
      release["plugin_id"] = .string(declaration.pluginID)
      release["name"] = .string(declaration.name)
      release["version"] = .string(declaration.version.description)
      release["summary"] = declaration.summary.map(JSONValue.string) ?? .null
      release["contributions"] = .object([
        "mcp": .array(declaration.mcp.map(JSONValue.string)),
        "cli": .array(declaration.cli.map(JSONValue.string)),
        "skills": .array(declaration.skills.map(JSONValue.string)),
      ])
      release["compatibility"] = .object([
        "plugin_api": .integer(1),
        "platforms": .array([.string("macos")]),
        "architectures": .array([.string("arm64"), .string("x86_64")]),
        "minimum_host": .string("0.1.0"), "maximum_host": .null,
      ])
      release["dependencies"] = .array([])
      release["assets"] = .array([
        .object([
          "id": .integer(selected.assetID), "name": .string(selected.name),
          "size": .integer(selected.size), "sha256": .string(selected.sha256),
          "compatibility": .object([
            "platforms": .array([.string("macos")]),
            "architectures": .array([.string("arm64"), .string("x86_64")]),
          ]),
          "url": .string(
            "https://github.com/computer-mcp/combined/releases/download/v1.2.3/combined.zip"),
        ])
      ])
      root["releases"] = .array([.object(release)])
    }
    try await StaticPluginCatalogCache(
      url: fixture.directories.applicationSupport.appendingPathComponent(
        "Cache/PluginCatalog/index.json")
    ).write(.init(body: catalogData, validators: .init(), validatedAt: .now))
    try await fixture.socket.start()
    do {
      let listing = try await fixture.cli([
        "artifacts", "computer-mcp/combined", "--repository-id", "7",
      ])
      #expect(listing.exitCode == 0, "\(listing.stdout)\n\(listing.stderr)")
      let catalog = try CanonicalJSONCoding.decoder().decode(
        GitHubPluginReleaseArtifacts.self, from: Data(listing.stdout.utf8))
      let artifact = try #require(catalog.artifacts.first)
      #expect(catalog.tag == "v1.2.3" && catalog.page == 1)
      #expect(await http.paths.isEmpty)
      #expect(try fixture.database.pluginStoreSnapshot().revision == 0)
      #expect(try fixture.database.pluginOwnedDirectories().isEmpty)
      let selection = fixture.root.appendingPathComponent("selection.json")
      try CanonicalJSONCoding.encoder().encode(artifact).write(to: selection)
      let args = ["install-release", "selection.json", "--expected-revision", "0"]
      let installed = try await fixture.cli(args)
      #expect(installed.exitCode == 0, "\(installed.stdout)\n\(installed.stderr)")
      let snapshot = try CanonicalJSONCoding.decoder().decode(
        PluginHostSnapshot.self, from: Data(installed.stdout.utf8))
      let record = try #require(snapshot.state.installations.first)
      #expect(snapshot.state.revision == 1)
      #expect(record.source.githubRelease == artifact)
      #expect(record.source.artifactSHA256 == archive.digest)
      #expect(snapshot.state.settings["combined"]?.enabled == false)
      #expect(snapshot.state.settings["combined"]?.mcp.count == 1)
      #expect(snapshot.state.settings["combined"]?.cli.count == 1)
      #expect(snapshot.state.settings["combined"]?.skills.count == 1)
      #expect(snapshot.issues.isEmpty)
      #expect(await http.assetPages == ["1", "1"])
      #expect(
        !FileManager.default.fileExists(
          atPath: record.source.root.appendingPathComponent("executed").path))

      let stale = try await fixture.cli(args)
      #expect(stale.exitCode != 0)
      #expect(
        try JSONDecoder().decode(JSONValue.self, from: Data(stale.stdout.utf8))
          .objectValue?["error"]?.objectValue?["code"] == .string("plugin.stale_revision"))
      await http.setAssets([], page: 1)
      let changed = try await fixture.cli([
        "install-release", "selection.json", "--expected-revision", "1",
      ])
      #expect(changed.exitCode != 0)
      #expect(
        try JSONDecoder().decode(JSONValue.self, from: Data(changed.stdout.utf8))
          .objectValue?["error"]?.objectValue?["code"]
          == .string("plugin.catalog.invalid_provenance"))
      #expect(try fixture.database.pluginStoreSnapshot() == snapshot.state)
      try Data("[]".utf8).write(to: selection)
      let malformed = try await fixture.cli(args)
      #expect(malformed.exitCode != 0)
      #expect(
        try JSONDecoder().decode(JSONValue.self, from: Data(malformed.stdout.utf8))
          .objectValue?["error"]?.objectValue?["code"] == .string("plugin.selection.invalid"))
      let removed = try await fixture.cli(["uninstall", record.id, "--expected-revision", "1"])
      #expect(removed.exitCode == 0)
      #expect(try fixture.database.pluginOwnedDirectories().isEmpty)
      #expect(FileManager.default.fileExists(atPath: archive.archive.path))
      let events = try fixture.database.auditEvents(limit: 50)
      for action in ["plugin.artifacts", "plugin.install_release"] {
        #expect(
          events.contains {
            $0.capabilityID == action && $0.decision == .allowed && $0.caller == .localCLI
          })
      }
      #expect(events.contains { $0.errorCode == "plugin.catalog.invalid_provenance" })
      await fixture.socket.stop()
    } catch {
      await fixture.socket.stop()
      throw error
    }
  }

  @Test
  func archiveLifecycleThroughRealCLIAndOwnerSocket() async throws {
    let archive = try await PreparationFixture.make(
      launcher: testExecutionLauncher(),
      directoryFactory: MacOSPlatform.services(launcher: testExecutionLauncher()).pluginDirectories,
      manifest: PreparationFixture.manifest.replacingOccurrences(
        of: "architectures = ['arm64']", with: "architectures = ['arm64', 'x86_64']"))
    defer { archive.files.remove() }
    let fixture = try PluginControlFixture(worker: archive.preparation.workerExecutable.path)
    defer { fixture.remove() }
    try await fixture.socket.start()
    do {
      let args = [
        "install", archive.archive.path, "--id", "combined", "--version", "1.2.3",
        "--sha256", archive.digest, "--expected-revision", "0",
      ]
      let installed = try await fixture.cli(args)
      #expect(installed.exitCode == 0, "\(installed.stderr)\n\(installed.stdout)")
      let snapshot = try CanonicalJSONCoding.decoder().decode(
        PluginHostSnapshot.self, from: Data(installed.stdout.utf8))
      #expect(snapshot.state.revision == 1)
      #expect(snapshot.state.settings["combined"]?.enabled == false)
      #expect(snapshot.issues.isEmpty && snapshot.recoveryError == nil)
      let record = try #require(snapshot.state.installations.first)
      #expect(record.source.kind == .artifact && record.source.artifactSHA256 == archive.digest)
      #expect(record.source.root.path.hasPrefix(fixture.directories.plugins.path + "/"))
      #expect(
        !FileManager.default.fileExists(
          atPath: record.source.root.appendingPathComponent("executed").path))

      let stale = try await fixture.cli(args)
      #expect(stale.exitCode != 0)
      let failure = try JSONDecoder().decode(JSONValue.self, from: Data(stale.stdout.utf8))
      #expect(
        failure.objectValue?["error"]?.objectValue?["code"] == .string("plugin.stale_revision"))
      #expect(try fixture.database.pluginStoreSnapshot() == snapshot.state)

      let update = try await PreparationFixture.make(
        launcher: testExecutionLauncher(),
        directoryFactory: MacOSPlatform.services(launcher: testExecutionLauncher())
          .pluginDirectories,
        manifest: PreparationFixture.manifest
          .replacingOccurrences(
            of: "architectures = ['arm64']", with: "architectures = ['arm64', 'x86_64']"
          )
          .replacingOccurrences(of: "version = '1.2.3'", with: "version = '1.2.4'"))
      defer { update.files.remove() }
      let updated = try await fixture.cli([
        "install", update.archive.path, "--id", "combined", "--version", "1.2.4",
        "--sha256", update.digest, "--expected-revision", "1",
      ])
      #expect(updated.exitCode == 0, "\(updated.stdout)")
      let updatedState = try fixture.database.pluginStoreSnapshot()
      #expect(updatedState.revision == 2 && updatedState.installations.count == 2)
      #expect(updatedState.settings == snapshot.state.settings)
      let newID = try #require(updatedState.selectedInstallations["combined"])
      #expect(newID != record.id)
      let rollback = try await fixture.cli([
        "select", "combined", "--installation-id", record.id, "--expected-revision", "2",
      ])
      #expect(rollback.exitCode == 0)
      #expect(
        try fixture.database.pluginStoreSnapshot().selectedInstallations["combined"] == record.id)
      let recovery = try await fixture.cli(["recover", "--expected-revision", "3"])
      #expect(recovery.exitCode == 0)
      #expect(try fixture.database.pluginStoreSnapshot().revision == 3)
      let removedUpdate = try await fixture.cli(["uninstall", newID, "--expected-revision", "3"])
      #expect(removedUpdate.exitCode == 0)
      #expect(
        try fixture.database.pluginStoreSnapshot().selectedInstallations["combined"] == record.id)
      let removed = try await fixture.cli(["uninstall", record.id, "--expected-revision", "4"])
      #expect(removed.exitCode == 0, "\(removed.stdout)")
      let final = try CanonicalJSONCoding.decoder().decode(
        PluginHostSnapshot.self, from: Data(removed.stdout.utf8))
      #expect(final.state.revision == 5 && final.state.installations.isEmpty)
      #expect(final.state.settings == snapshot.state.settings)
      #expect(!FileManager.default.fileExists(atPath: record.source.root.path))
      #expect(FileManager.default.fileExists(atPath: archive.archive.path))
      #expect(try fixture.database.pluginOwnedDirectories().isEmpty)
      let events = try fixture.database.auditEvents(limit: 50)
      for action in ["plugin.install", "plugin.uninstall", "plugin.recover"] {
        #expect(
          events.contains {
            $0.capabilityID == action && $0.decision == .allowed && $0.caller == .localCLI
          })
        #expect(AppControlCapabilityCatalog.all.first { $0.id == action }?.readOnly == false)
      }
      #expect(events.contains { $0.errorCode == "plugin.stale_revision" })
      await fixture.socket.stop()
    } catch {
      await fixture.socket.stop()
      throw error
    }
  }

  @Test
  func hostDoesNotResolveArchiveWorkerFromPATH() async throws {
    let fixture = try PluginControlFixture(worker: "computer-mcp")
    defer { fixture.remove() }
    await #expect(throws: PluginHostError.workerUnavailable) {
      try await fixture.gateway.changePlugins(
        .installArchive(
          archive: fixture.root.appendingPathComponent("unused.tar"),
          sha256: String(repeating: "0", count: 64), pluginID: "combined",
          version: PluginVersion("1.2.3")),
        expectedRevision: 0)
    }
    #expect(try fixture.database.pluginStoreSnapshot().revision == 0)
    #expect(!FileManager.default.fileExists(atPath: fixture.directories.plugins.path))
  }

  @Test
  func committedUninstallWarningsSurviveListAndShow() async throws {
    let archive = try await PreparationFixture.make(
      launcher: testExecutionLauncher(),
      directoryFactory: MacOSPlatform.services(launcher: testExecutionLauncher()).pluginDirectories,
      manifest: PreparationFixture.manifest.replacingOccurrences(
        of: "architectures = ['arm64']", with: "architectures = ['arm64', 'x86_64']"))
    defer { archive.files.remove() }
    let fixture = try PluginControlFixture(worker: archive.preparation.workerExecutable.path)
    defer { fixture.remove() }
    let installed = try await fixture.gateway.changePlugins(
      .installArchive(
        archive: archive.archive, sha256: archive.digest, pluginID: "combined",
        version: PluginVersion("1.2.3")),
      expectedRevision: 0)
    let record = try #require(installed.state.installations.first)
    let container = record.source.root.deletingLastPathComponent()
    try FileManager.default.moveItem(at: container, to: fixture.root.appendingPathComponent("held"))
    try FileManager.default.createDirectory(
      at: container, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    try Data("preserve".utf8).write(to: container.appendingPathComponent("keep"))
    let removed = try await fixture.gateway.changePlugins(
      .uninstallArtifact(installationID: record.id), expectedRevision: 1)
    #expect(removed.state.revision == 2 && removed.state.installations.isEmpty)
    #expect(removed.issues.map(\.pluginID) == ["combined"])
    #expect(try await fixture.host.pluginSnapshot().issues == removed.issues)
    #expect(
      try String(contentsOf: container.appendingPathComponent("keep"), encoding: .utf8)
        == "preserve")
    #expect(try fixture.database.pluginOwnedDirectories().count == 1)
    try await fixture.socket.start()
    do {
      let result = try await AppControlPlaneServiceClient(
        socketURL: fixture.directories.controlSocket
      ).call(
        "plugin.show", arguments: .object(["id": .string("combined")]))
      #expect(result.objectValue?["issues"]?.arrayValue?.count == 1)
      #expect(result.objectValue?["state"]?.objectValue?["revision"] == .number(2))
      await fixture.socket.stop()
    } catch {
      await fixture.socket.stop()
      throw error
    }
  }

  @Test
  func startupRecoveryAndManualRetryPreserveReplacedDirectories() async throws {
    let fixture = try PluginControlFixture()
    defer { fixture.remove() }
    let identity: PluginDirectoryIdentity
    let replacement: URL
    do {
      let storage = try PluginInstallationStorage(
        at: fixture.directories.plugins,
        directoryFactory: MacOSPlatform.services(launcher: testExecutionLauncher())
          .pluginDirectories)
      defer { storage.finishTransaction() }
      identity = try storage.createInstallation()
      try fixture.database.recordPluginDirectory(
        .init(
          installationID: identity.url.lastPathComponent, pluginID: "combined", identity: identity))
      replacement = identity.url
      try FileManager.default.moveItem(
        at: identity.url, to: fixture.root.appendingPathComponent("held"))
      try FileManager.default.createDirectory(
        at: replacement, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
      try Data("user-owned".utf8).write(to: replacement.appendingPathComponent("keep"))
    }
    try await fixture.host.recoverPluginsAtStartup()
    let first = try await fixture.host.pluginSnapshot()
    #expect(first.issues.map(\.pluginID) == ["combined"])
    #expect(first.recoveryError == nil)
    #expect(
      try String(contentsOf: replacement.appendingPathComponent("keep"), encoding: .utf8)
        == "user-owned")
    #expect(try fixture.database.pluginOwnedDirectories().count == 1)

    try FileManager.default.moveItem(
      at: replacement, to: fixture.root.appendingPathComponent("preserved"))
    try FileManager.default.moveItem(
      at: fixture.root.appendingPathComponent("held"), to: identity.url)
    let recovered = try await fixture.gateway.changePlugins(.recover, expectedRevision: 0)
    #expect(recovered.issues.isEmpty && recovered.recoveryError == nil)
    #expect(recovered.state.revision == 0)
    #expect(try fixture.database.pluginOwnedDirectories().isEmpty)
    #expect(
      FileManager.default.fileExists(
        atPath: fixture.root.appendingPathComponent("preserved/keep").path))
    #expect(!FileManager.default.fileExists(atPath: identity.url.path))
  }

  @Test
  func busyStartupReportsFailureAndExplicitRecoveryClearsIt() async throws {
    let fixture = try PluginControlFixture()
    defer { fixture.remove() }
    do {
      let storage = try PluginInstallationStorage(
        at: fixture.directories.plugins,
        directoryFactory: MacOSPlatform.services(launcher: testExecutionLauncher())
          .pluginDirectories)
      defer { storage.finishTransaction() }
      try await fixture.host.recoverPluginsAtStartup()
      #expect(
        try await fixture.host.pluginSnapshot().recoveryError
          == PluginStoreError.installationBusy.errorDescription)
      await #expect(throws: PluginStoreError.installationBusy) {
        try await fixture.gateway.changePlugins(.recover, expectedRevision: 0)
      }
    }
    let recovered = try await fixture.gateway.changePlugins(.recover, expectedRevision: 0)
    #expect(recovered.recoveryError == nil && recovered.state.revision == 0)
  }

  @Test
  func connectedGatewayPreservesAdmissionAcrossRecoveryAndInvalidRemoval() async throws {
    let fixture = try PluginControlFixture()
    defer { fixture.remove() }
    try await fixture.gateway.start(profile: .chatGPTObserve)
    let transport = GatewaySocketTransport(
      configuration: .init(socketURL: fixture.directories.gatewaySocket, clientIdentity: .localCLI))
    let client = Client(name: "artifact-protection", version: "1")
    do {
      _ = try await client.connect(transport: transport)
      await #expect(throws: PluginStoreError.unknownInstallation("unselected")) {
        try await fixture.gateway.changePlugins(
          .uninstallArtifact(installationID: "unselected"), expectedRevision: 0)
      }
      _ = try await fixture.gateway.changePlugins(.recover, expectedRevision: 0)
      _ = try await client.listTools()
      #expect(try fixture.database.pluginStoreSnapshot().revision == 0)
      await client.disconnect()
      await fixture.gateway.stop()
    } catch {
      await client.disconnect()
      await fixture.gateway.stop()
      throw error
    }
  }
}

struct PluginControlFixture: Sendable {
  let root: URL
  let directories: AppControlPlaneServiceDirectories
  let database: GatewayDatabase
  let host: AppControlPlaneService
  let gateway: AppGatewayService
  let socket: ControlSocketService
  let cliExecutable: URL

  init(
    worker: String = "computer-mcp", releases: GitHubPluginReleases = GitHubPluginReleases(),
    download: GitHubPluginDownload = GitHubPluginDownload(),
    bundled: BundledPlugins = .current,
    cliExecutable: URL? = nil,
    executionLauncher: (@Sendable (URL) throws -> ExecutionLauncher)? = nil,
    permissionPolicyReader: (any ManagedPolicyReading)? = nil
  ) throws {
    self.cliExecutable = try cliExecutable ?? nativeGatewayTestExecutable()
    root = URL(fileURLWithPath: "/private/tmp/cm-pc-\(UUID().uuidString.prefix(8))")
    directories = AppControlPlaneServiceDirectories(
      applicationSupport: root.appendingPathComponent("support"),
      logs: root.appendingPathComponent("logs"))
    try directories.prepare()
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
    database = try fixturePermissionDatabase(path: directories.database.path)
    let launcher = try executionLauncher?(root) ?? testExecutionLauncher()
    var platform = MacOSPlatform.services(launcher: launcher)
    platform.permissionPolicyReader = permissionPolicyReader ?? TestManagedPolicyReader()
    let permissionControl = try fixturePermissionControl(database: database, platform: platform)
    let manifestStore = try AtomicManifestStore(
      manifestURL: directories.manifest, database: database,
      loader: GatewayManifestConfigurationLoader(
        database: database, bundledPlugins: bundled,
        applications: platform.applications))
    _ = try manifestStore.activate(
      manifest: GatewayConfiguration(projectDirectory: root).exportedTOML())
    let secrets = try KeychainSecretStore(adapter: MemoryKeychainAdapter())
    host = AppControlPlaneService(
      directories: directories, database: database,
      permissionControl: permissionControl,
      manifestStore: manifestStore,
      defaultManifest: DefaultGatewayConfiguration.manifest,
      secretStore: secrets,
      openAITunnelSupervisor: OpenAITunnelSupervisor(
        launcher: testExecutionLauncher(),
        secretStore: secrets,
        executableSearchDirectories: MacOSPlatform.services(launcher: testExecutionLauncher())
          .executableSearchDirectories,
        proxyResolver: FixedOpenAITunnelHTTPProxyResolver()
      ),
      gatewayExecutablePath: worker,
      launchAtLoginController: SMAppServiceLaunchAtLoginController(),
      computerUsePermissionReader: FixedComputerUsePermissionReader(),
      platform: platform,
      pluginReleases: releases,
      pluginDownload: download,
      bundledPlugins: bundled)
    gateway = AppGatewayService.live(controlPlane: host, directories: directories)
    socket = ControlSocketService(
      controlPlane: host, gatewayService: gateway, socketURL: directories.controlSocket)
  }

  func cli(_ arguments: [String]) async throws -> CommandResult {
    let executable = cliExecutable
    return try await BlockingOperationExecutor(label: "plugin-cli-test").perform {
      let environment = ["PATH": "/usr/bin:/bin", "HOME": root.path, "TMPDIR": root.path]
      let administration = ExecutionAdministration(
        mode: .fullAccess, environment: try ExecutionEnvironment(fullAccessVariables: environment))
      return try ExecutionAdministration.$current.withValue(administration) {
        try ProcessCommandRunner(launcher: testExecutionLauncher(), environment: environment).run(
          executable: executable.path,
          arguments: ["plugins"] + arguments + [
            "--control-socket", directories.controlSocket.path,
          ],
          workingDirectory: root, environment: environment, timeoutMilliseconds: 30_000,
          maxOutputBytes: 1_048_576)
      }
    }
  }

  func remove() { try? FileManager.default.removeItem(at: root) }
}

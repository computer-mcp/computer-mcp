import ComputerMCPDownstream
import ComputerMCPMacOS
import ComputerMCPPermissions
import ComputerMCPTestSupport
import ComputerMCPToolKit
import ComputerMCPToolsCLI
import Foundation
import Testing

@testable import ComputerMCPConfiguration
@testable import ComputerMCPCore
@testable import ComputerMCPGateway
@testable import ComputerMCPPlugins
@testable import ComputerMCPProcess

#if os(macOS)
  import ComputerMCPDarwinTestSupport
#endif

struct PluginResolverTests {
  @Test(
    .nativeIntegration, arguments: ["#!/usr/bin/env python3\n", "#!/usr/bin/env -S python3 -e\n"])
  func declaredInterpreterBindingsDriveMCPAndCLIWithoutChangingPath(header: String) async throws {
    try await withOwnerFixture(
      text: Self.scriptManifest, script: header + "printf '%s\\n' \"$@\"\n"
    ) { fixture in
      let interpreter = fixture.root.appendingPathComponent("Runtime with spaces")
      try FileManager.default.copyItem(at: URL(fileURLWithPath: "/bin/sh"), to: interpreter)
      var settings = fixture.settings
      settings.cli["commands"]?.allowAnyArgs = true
      settings.mcp["native"]?.args = ["", "a b", "参数", "--"]
      settings.dependencyExecutables["vendor"] = interpreter.path
      let state = PluginStoreSnapshot(settings: [fixture.package.manifest.id: settings])
      let environment = ["PATH": "/usr/bin:/bin"]
      let resolution = try PluginStore.resolve(
        snapshot: state, bundled: [fixture.package], hostVersion: PluginVersion("1.0.29"),
        architecture: "arm64", environment: environment,
        applications: MacOSPlatform.services(launcher: testExecutionLauncher()).applications)
      let plugin = try #require(resolution.plugins.first)
      #expect(plugin.diagnostics.isEmpty)
      let server = try #require(plugin.mcpServers.first)
      let script = fixture.root.appendingPathComponent("adapter").path
      let flags = header.contains("-S") ? ["-e"] : []
      #expect(server.command == interpreter.path)
      #expect(server.args == flags + [script, "", "a b", "参数", "--"])
      let result = try fixture.withOwnerLaunch {
        try ProcessCommandRunner(
          launcher: fixture.ownerLauncher, environment: environment
        ).run(
          executable: try #require(server.command), arguments: server.args,
          workingDirectory: fixture.root, environment: server.env, timeoutMilliseconds: 2_000,
          maxOutputBytes: 1_024)
      }
      #expect(result.exitCode == 0 && result.stdout == "\na b\n参数\n--\n")

      let report = try PluginDoctorReport.inspect(
        pluginID: fixture.package.manifest.id, state: state,
        bundled: .init(packages: [fixture.package], issues: []),
        hostVersion: PluginVersion("1.0.29"), architecture: "arm64", environment: environment,
        applications: MacOSPlatform.services(launcher: testExecutionLauncher()).applications)
      #expect(report.status == .passed)
      let inspection = try #require(
        report.checks.first { $0.id == "mcp:native:executable" }?.inspection)
      #expect(inspection.path == script)
      #expect(inspection.interpreters.last?.path == server.command)
      #expect(inspection.interpreters.last?.source == "host_binding")
      let registration = try #require(plugin.cliCommands.first)
      #expect(registration.executable == script)
      let commands = RegisteredCommands(
        configuration: .init(cli: .init(commands: [registration]), projectDirectory: fixture.root),
        commandRunner: ProcessCommandRunner(
          launcher: fixture.ownerLauncher, environment: environment), environment: environment)
      do {
        let result = try fixture.withOwnerLaunch {
          try commands.runRegisteredCLI(
            command: registration, args: ["cli argument", ""], timeout: 2_000,
            requireArbitraryArgs: true)
        }
        #expect(result.exitCode == 0 && result.stdout == "cli argument\n\n")
        await commands.execution.shutdown()
      } catch {
        await commands.execution.shutdown()
        throw error
      }
      #expect(state.settings[fixture.package.manifest.id] == settings)
      #expect(fixture.package.manifest.mcp[0].args == ["mcp"])
    }
  }

  @Test
  func brokenScriptBindingCannotUseAnAmbientInterpreter() throws {
    let fixture = try CompositionFixture(
      text: Self.scriptManifest, script: "#!/usr/bin/env python3\n")
    defer { fixture.cleanup() }
    let missing = fixture.root.appendingPathComponent("missing-python")
    let plugin = try fixture.resolve(bindings: ["vendor": missing])
    #expect(plugin.mcpServers.isEmpty && plugin.cliCommands.isEmpty)
    #expect(plugin.skillRoots.count == 1)
    #expect(plugin.diagnostics.count == 2)
    #expect(
      plugin.diagnostics.allSatisfy {
        $0.executable?.status == .interpreterUnavailable
          && $0.executable?.interpreters.last?.path == missing.path
          && $0.executable?.interpreters.last?.status == .missing
      })
  }

  @Test
  func fixedShebangPathsDoNotReceiveCommandNameBindings() throws {
    let fixture = try CompositionFixture(
      text: Self.scriptManifest, script: "#!/bin/sh\n")
    defer { fixture.cleanup() }
    let plugin = try fixture.resolve(bindings: ["vendor": URL(fileURLWithPath: "/bin/echo")])
    #expect(
      plugin.mcpServers.first?.command
        == fixture.root.appendingPathComponent("adapter").path)
    #expect(plugin.mcpServers.first?.args == ["mcp"])
  }

  private static let scriptManifest = PluginManifestFixture.combined
    .replacingOccurrences(of: "commands = ['vendor-cli']", with: "commands = ['python3']")
    .replacingOccurrences(
      of: "executable = { dependency = 'vendor' }", with: "executable = { path = 'adapter' }"
    )
    .replacingOccurrences(
      of: "tree = { kind = 'introspection', args = ['schema', '--json'] }\n", with: "")

  @Test
  func hostSettingsKeepTheirPortableFormatInsideCanonicalReports() throws {
    let settings = PluginSettings(
      enabled: true,
      mcp: [
        "native_tools": .init(
          registrationID: "native_registration", exposure: .reexport, prefix: "",
          allowedTools: ["inspect_with_underscores"],
          toolRisks: ["inspect_with_underscores": .readOnly],
          args: ["", "--", "参数"], hostServices: true),
        "http_tools": .init(
          allowAnyTool: true,
          authentication: .init(
            endpoint: "http://127.0.0.1:1/mcp", keychainAccount: "fixture-credential")),
      ],
      cli: ["format_swift": .init(registrationID: "format_registration", allowAnyArgs: true)],
      skills: ["skill_guidance": .init(registrationID: "guidance_registration")],
      dependencyExecutables: ["native_vendor": "/usr/bin/printf"])
    let data = try CanonicalJSONCoding.encoder().encode(["sample_plugin": settings])
    let report = try JSONDecoder().decode(JSONValue.self, from: data)
    let document = try #require(report.objectValue?["sample_plugin"])
    #expect(document == (try JSONValue.encoded(settings)))
    #expect(
      document.objectValue?["dependencyExecutables"]?.objectValue?["native_vendor"]
        == .string("/usr/bin/printf"))
    let native = try #require(
      document.objectValue?["mcp"]?.objectValue?["native_tools"]?.objectValue)
    #expect(native["registrationID"] == .string("native_registration"))
    #expect(native["hostServices"] == .bool(true))
    #expect(native["allowedTools"] == .array([.string("inspect_with_underscores")]))
    #expect(
      document.objectValue?["mcp"]?.objectValue?["http_tools"]?.objectValue?["authentication"]?
        .objectValue?["keychain_account"] == .string("fixture-credential"))
    let restored = try JSONDecoder().decode(
      PluginSettings.self, from: JSONEncoder().encode(document))
    #expect(restored == settings)
  }

  @Test
  func httpContributionRejectsProcessArguments() throws {
    let fixture = try CompositionFixture(
      text: PluginManifestFixture.header + """

        [[mcp]]
        id = 'native'
        transport = 'http'
        url = 'http://127.0.0.1:1/mcp'
        """)
    defer { fixture.cleanup() }
    var settings = fixture.settings
    settings.mcp["native"]?.args = []
    #expect(throws: ConfigurationError.self) { try fixture.resolve(settings: settings) }
  }

  @Test(arguments: [PluginSourceKind.bundled, .artifact, .development])
  func hostArgumentsOverrideDefaultsWithoutChangingPackageOrGrants(kind: PluginSourceKind) throws {
    let fixture = try CompositionFixture()
    defer { fixture.cleanup() }
    var settings = fixture.settings
    let values = ["--codex-executable", "/tmp/My Codex/执行", "", "a\nb", "--", "-1"]
    settings.mcp["native"]?.args = values
    let decoded = try JSONDecoder().decode(
      PluginSettings.self, from: JSONEncoder().encode(settings))
    let resolved = try fixture.resolve(kind: kind, settings: decoded)
    #expect(resolved.mcpServers[0].args == values)
    #expect(!resolved.mcpServers[0].allowAnyTool)
    #expect(fixture.package.manifest.mcp[0].args == ["mcp"])
    settings.mcp["native"]?.args = []
    #expect(try fixture.resolve(settings: settings).mcpServers[0].args == [])
    settings.mcp["native"]?.args = nil
    #expect(try fixture.resolve(settings: settings).mcpServers[0].args == ["mcp"])
  }

  @Test(arguments: [
    ["nul\0argument"], Array(repeating: "", count: 1_025), [String(repeating: "x", count: 262_145)],
  ])
  func invalidHostArgumentsAreRejected(args: [String]) {
    #expect(throws: ConfigurationError.self) {
      try PluginSettings(mcp: ["native": .init(args: args)]).validate()
    }
  }

  @Test
  func sparseHostSettingsDecodeWithSafeDefaultsAndRejectUnknownFields() throws {
    let settings = try JSONDecoder().decode(
      PluginSettings.self, from: Data(#"{"mcp":{"native":{"allowedTools":["inspect"]}}}"#.utf8))
    #expect(!settings.enabled)
    #expect(settings.mcp["native"]?.allowedTools == ["inspect"])
    #expect(settings.mcp["native"]?.allowAnyTool == false)
    #expect(throws: PluginManifestError.self) {
      try JSONDecoder().decode(
        PluginSettings.self, from: Data(#"{"mcp":{"native":{"allow_any_tool":true}}}"#.utf8))
    }
    #expect(throws: ConfigurationError.self) {
      try JSONDecoder().decode(
        PluginSettings.self, from: Data(#"{"dependencyExecutables":{"vendor":"../vendor"}}"#.utf8))
    }
  }
  @Test(arguments: [PluginSourceKind.bundled, .artifact, .development])
  func allSourcesResolveThroughIdenticalDescriptorsWithoutGrantingAccess(kind: PluginSourceKind)
    throws
  {
    let fixture = try CompositionFixture()
    defer { fixture.cleanup() }
    let resolved = try fixture.resolve(kind: kind)
    #expect(resolved.mcpServers.count == 1)
    #expect(resolved.cliCommands.count == 1)
    #expect(resolved.skillRoots.count == 1)
    #expect(!resolved.mcpServers[0].allowAnyTool)
    #expect(resolved.mcpServers[0].allowedTools.isEmpty)
    #expect(!resolved.cliCommands[0].allowAnyArgs)
    #expect(resolved.origins.count == 3)
    #expect(resolved.origins.values.allSatisfy { $0.source.kind == kind })
    #expect(resolved.diagnostics.isEmpty)
    let direct = MCPServerConfig(
      id: "native", transport: .stdio, command: "/usr/bin/printf", args: ["mcp"], prefix: "native")
    #expect(resolved.mcpServers[0] == direct)
  }

  @Test(arguments: [PluginSourceKind.bundled, .artifact, .development])
  func explicitEmptyPrefixPreservesNativeNamesWithoutChangingTheDefault(kind: PluginSourceKind)
    throws
  {
    let fixture = try CompositionFixture()
    defer { fixture.cleanup() }
    var settings = fixture.settings
    settings.mcp["native"]?.exposure = .reexport
    settings.mcp["native"]?.prefix = ""
    let decoded = try JSONDecoder().decode(
      PluginSettings.self, from: JSONEncoder().encode(settings))
    #expect(try fixture.resolve(kind: kind, settings: decoded).mcpServers[0].prefix == "")
    settings.mcp["native"]?.prefix = nil
    #expect(try fixture.resolve(kind: kind, settings: settings).mcpServers[0].prefix == "native")
    #expect(fixture.package.manifest.mcp[0].prefix == nil)
  }

  @Test
  func disabledPackageDoesNotAddRegistrationsOrProbeItsDependencies() throws {
    let fixture = try CompositionFixture()
    defer { fixture.cleanup() }
    let resolved = try fixture.resolve(settings: PluginSettings(enabled: false), bindings: [:])
    #expect(
      resolved.mcpServers.isEmpty && resolved.cliCommands.isEmpty && resolved.skillRoots.isEmpty)
    #expect(resolved.origins.isEmpty && resolved.diagnostics.isEmpty)
  }

  @Test
  func missingExecutableIsDiagnosedPerComponentAndDoesNotSuppressSkills() throws {
    let fixture = try CompositionFixture()
    defer { fixture.cleanup() }
    let resolved = try fixture.resolve(bindings: [:])
    #expect(resolved.mcpServers.isEmpty && resolved.cliCommands.isEmpty)
    #expect(resolved.skillRoots.count == 1)
    #expect(resolved.diagnostics.count == 2)
    #expect(
      resolved.diagnostics.allSatisfy {
        $0.code == .dependencyUnavailable && $0.dependencyID == "vendor"
      })
    #expect(
      resolved.diagnostics.allSatisfy { $0.instructions == "Install the vendor CLI separately." })
  }

  @Test
  func unavailableBoundInterpreterDoesNotFallbackOrSuppressSkills() throws {
    let fixture = try CompositionFixture()
    defer { fixture.cleanup() }
    let script = fixture.root.appendingPathComponent("broken")
    try "#!/usr/bin/env missing-runtime\n".write(to: script, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
    var settings = fixture.settings
    settings.dependencyExecutables = ["vendor": script.path]
    let state = PluginStoreSnapshot(settings: [fixture.package.manifest.id: settings])
    let resolution = try PluginStore.resolve(
      snapshot: state, bundled: [fixture.package], hostVersion: PluginVersion("1.0.29"),
      architecture: "arm64", searchDirectories: [URL(fileURLWithPath: "/usr/bin")],
      environment: ["PATH": fixture.root.path],
      applications: MacOSPlatform.services(launcher: testExecutionLauncher()).applications)
    let plugin = try #require(resolution.plugins.first)
    #expect(plugin.mcpServers.isEmpty && plugin.cliCommands.isEmpty)
    #expect(plugin.skillRoots.count == 1)
    #expect(plugin.diagnostics.count == 2)
    #expect(
      plugin.diagnostics.allSatisfy {
        $0.code == .dependencyUnavailable && $0.executable?.path == script.path
          && $0.executable?.status == .interpreterUnavailable
      })
    #expect(
      state.settings[fixture.package.manifest.id]?.dependencyExecutables["vendor"] == script.path)
  }

  @Test
  func unverifiedInterpreterIsReportedWithoutRejectingTheRegistration() throws {
    let fixture = try CompositionFixture()
    defer { fixture.cleanup() }
    let script = fixture.root.appendingPathComponent("custom")
    try "#!/usr/bin/env -i sh\n".write(to: script, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
    let plugin = try fixture.resolve(bindings: ["vendor": script])
    #expect(plugin.mcpServers.count == 1 && plugin.cliCommands.count == 1)
    #expect(plugin.diagnostics.count == 2)
    #expect(plugin.diagnostics.allSatisfy { $0.code == .executableUnverified })
  }

  @Test
  func registrationIDsDoNotAliasWhenPackageIDsContainSeparators() throws {
    let first = try CompositionFixture(
      text:
        "id = 'a-b'\nname = 'First'\nversion = '1.0.0'\nplugin_api = 1\n[[skills]]\nid = 'c'\npath = 'skills'"
    )
    defer { first.cleanup() }
    let second = try CompositionFixture(
      text:
        "id = 'a'\nname = 'Second'\nversion = '1.0.0'\nplugin_api = 1\n[[skills]]\nid = 'b-c'\npath = 'skills'"
    )
    defer { second.cleanup() }
    let settings = PluginSettings(enabled: true)
    let a = try first.resolve(settings: settings)
    let b = try second.resolve(settings: settings)
    #expect(a.skillRoots[0].id != b.skillRoots[0].id)
    let composed = try GatewayPluginComposition(
      configuration: GatewayConfiguration(), plugins: [a, b])
    #expect(composed.origins.count == 2)
  }

  @Test
  func sourceExportAndUserRegistrationsSurviveCompositionAndWithdrawal() throws {
    let fixture = try CompositionFixture()
    defer { fixture.cleanup() }
    let source = GatewayConfiguration(
      cli: .init(commands: [.init(id: "personal", executable: "/bin/echo")]),
      skills: .init(enabled: true, roots: [.init(id: "personal", path: fixture.root.path)]))
    let before = try source.exportedTOML()
    let selected = try GatewayPluginComposition(configuration: source, plugins: [fixture.resolve()])
    #expect(selected.runtimeConfiguration.cli.commands.count == 2)
    #expect(selected.runtimeConfiguration.skills.roots.count == 2)
    #expect(selected.runtimeConfiguration.mcp.servers.count == 1)
    #expect(try selected.sourceConfiguration.exportedTOML() == before)
    let withdrawn = try GatewayPluginComposition(
      configuration: selected.sourceConfiguration, plugins: [])
    #expect(withdrawn.runtimeConfiguration == source)
    #expect(withdrawn.origins.isEmpty)
    #expect(
      FileManager.default.fileExists(
        atPath: fixture.root.appendingPathComponent("skills/example/SKILL.md").path))
    #expect(FileManager.default.isExecutableFile(atPath: "/usr/bin/printf"))
  }

  @Test
  func duplicateSourcesManualIDsAndExposurePrefixesFailClosed() throws {
    let fixture = try CompositionFixture()
    defer { fixture.cleanup() }
    let plugin = try fixture.resolve()
    #expect(throws: ConfigurationError.self) {
      try GatewayPluginComposition(
        configuration: GatewayConfiguration(), plugins: [plugin, plugin])
    }
    let source = GatewayConfiguration(
      mcp: .init(servers: [.init(id: "native", transport: .stdio, command: "/bin/cat")]))
    #expect(throws: ConfigurationError.self) {
      try GatewayPluginComposition(configuration: source, plugins: [plugin])
    }
    var settings = fixture.settings
    settings.mcp["native"] = .init(
      registrationID: "other", exposure: .reexport, prefix: "shared", allowAnyTool: true)
    let duplicatePrefix = try fixture.resolve(settings: settings)
    let exporting = GatewayConfiguration(
      mcp: .init(servers: [
        .init(
          id: "manual", transport: .stdio, command: "/bin/cat", exposure: .reexport,
          prefix: "shared")
      ]))
    #expect(throws: ConfigurationError.self) {
      try GatewayPluginComposition(configuration: exporting, plugins: [duplicatePrefix])
    }
  }

  @Test
  func hostSelectionsAreValidatedAndUnusedOverridesSurviveAnUpgrade() throws {
    let fixture = try CompositionFixture()
    defer { fixture.cleanup() }
    var settings = fixture.settings
    settings.mcp["native"] = .init(
      registrationID: "native", allowAnyTool: true, allowedTools: ["inspect"])
    #expect(throws: ConfigurationError.self) {
      try GatewayPluginComposition(
        configuration: GatewayConfiguration(), plugins: [fixture.resolve(settings: settings)])
    }
    settings.mcp["native"] = .init(registrationID: "native", allowedTools: ["inspect"])
    settings.mcp["previous-component"] = .init(allowAnyTool: true)
    let encoded = try JSONEncoder().encode(settings)
    let decoded = try JSONDecoder().decode(PluginSettings.self, from: encoded)
    #expect(decoded == settings)
    let plugin = try fixture.resolve(settings: decoded)
    #expect(plugin.mcpServers[0].allowedTools == ["inspect"])
    #expect(plugin.mcpServers.count == 1)
    #expect(settings.mcp["previous-component"]?.allowAnyTool == true)
  }

  @Test(.nativeIntegration)
  func explicitRawCLIUsesExistingArgvRunnerAndStructuredSourcesCannotBypassConstraints()
    async throws
  {
    try await withOwnerFixture { fixture in
      var settings = fixture.settings
      settings.cli["commands"] = .init(registrationID: "commands", allowAnyArgs: true)
      let plugin = try fixture.resolve(settings: settings)
      let composition = try GatewayPluginComposition(
        configuration: GatewayConfiguration(projectDirectory: fixture.root), plugins: [plugin])
      let provider = CLIToolProvider(
        environment: ToolEnvironment(
          launcher: fixture.ownerLauncher, configuration: composition.runtimeConfiguration))
      let output = try await BlockingOperationExecutor(label: "test.plugin-raw-cli").perform {
        try fixture.withOwnerLaunch {
          try provider.callTool(
            .init(
              name: "cli.exec",
              arguments: .object([
                "id": .string("commands"),
                "argv": .array([.string("%s"), .string("空 格;$(no-execution)")]),
              ]), context: .empty))
        }
      }
      let payload = try #require(output.objectValue?["structuredContent"]?.objectValue?["result"])
      #expect(payload.objectValue?["stdout"] == .string("空 格;$(no-execution)"))
      #expect(payload.objectValue?["exit_code"] == .number(0))
      #expect(output.objectValue?["isError"] == .bool(false))
      let structured = try CompositionFixture(text: PluginManifestFixture.combined)
      defer { structured.cleanup() }
      #expect(throws: ConfigurationError.self) { try structured.resolve(settings: settings) }
    }
  }

  @Test(arguments: [false, true])
  func pluginToolsUseTheSameProfileSelectionAndGenericCallPolicy(all: Bool) async throws {
    let fixture = try CompositionFixture(
      text: PluginManifestFixture.combined.replacingOccurrences(
        of: "transport = 'stdio'\nexecutable = { dependency = 'vendor' }\nargs = ['mcp']",
        with: "transport = 'http'\nurl = 'https://plugin.example.test/mcp'"
      ).replacingOccurrences(
        of: "tree = { kind = 'introspection', args = ['schema', '--json'] }\n", with: ""))
    defer { fixture.cleanup() }
    var settings = fixture.settings
    settings.mcp["native"] = .init(
      registrationID: "native", exposure: .reexport,
      prefix: "package", allowAnyTool: all, allowedTools: all ? [] : ["inspect"],
      toolRisks: ["inspect": .readOnly])
    let plugin = try fixture.resolve(settings: settings)
    #expect(plugin.mcpServers.first?.transport == .http)
    let configuration = GatewayConfiguration(
      runtime: .init(caller: .secureTunnel, profileID: .chatGPTOperate),
      profiles: [
        .init(
          id: .chatGPTOperate,
          permissions: fixturePermissions([
            .plugin(fixture.package.manifest.id): .granted(.use),
            .project("fixture"): .granted(.write),
          ]),
          allowedCallers: [.secureTunnel])
      ],
      mcp: .init(servers: [
        .init(id: "private", transport: .stdio, command: "/bin/cat", allowAnyTool: true)
      ]))
    let database = try fixturePermissionDatabase(
      path: fixture.root.appendingPathComponent("host.db").path)
    let project = RegisteredProject(
      id: "fixture", displayName: "Fixture", rootPath: fixture.root.path)
    try database.saveProject(project)
    try database.saveProfile(configuration.profiles[0].grant)
    var platform = fixtureHostedPlatform()
    platform.permissionPolicyReader = TestManagedPolicyReader()
    let client = CompositionCatalogClient()
    let runtime = try GatewayRuntime(
      configuration: configuration,
      context: .init(
        caller: .secureTunnel, profileID: .chatGPTOperate, projectID: project.id,
        trustedPrincipalID: "plugin-resolver-fixture"),
      database: database, registeredProjects: [project], platform: platform,
      mcpClient: client, plugins: [plugin])
    try fixtureApprovePlugin(
      fixture.package, database: database, runtime: runtime.permissionRuntime,
      permissions: .newPrincipal)
    do {
      let listed = try await runtime.listToolsAsync(context: .empty)
      let tools = listed.map(\.name)
      #expect(client.discoveryCount == 0 && client.callCount == 0)
      let inspect = try #require(listed.first { $0.name == "package.inspect" })
      #expect(inspect.inputSchema.objectValue?["type"] == .string("object"))
      #expect(
        inspect.inputSchema.objectValue?["properties"]?.objectValue?["input"]
          == .object(["type": .string("string")]))
      #expect(tools.contains("package.inspect"))
      #expect(tools.contains("package.future") == all)
      _ = try await runtime.callToolAsync(
        name: "package.inspect", arguments: .object([:]), context: .empty)
      #expect(client.discoveryCount == 1)
      #expect(client.callCount == 1)
      _ = try await runtime.callToolAsync(
        name: "mcp.tools.call",
        arguments: .object([
          "server": .string("native"), "tool": .string("inspect"), "arguments": .object([:]),
        ]), context: .empty)
      #expect(client.discoveryCount == 2)
      #expect(client.callCount == 2)
      await #expect(throws: (any Error).self) {
        try await runtime.callToolAsync(
          name: "mcp.tools.call",
          arguments: .object([
            "server": .string("private"), "tool": .string("inspect"), "arguments": .object([:]),
          ]), context: .empty)
      }
      #expect(client.discoveryCount == 2)
      #expect(client.callCount == 2)
      var grant = try #require(try database.profiles().first { $0.id == .chatGPTOperate })
      let revision = grant.authorizationRevision
      try grant.permissions.set(.notGranted, for: .plugin(fixture.package.manifest.id))
      try database.saveProfile(grant, expectedRevision: revision)
      let requestable = try await runtime.listToolsAsync(context: .empty).map(\.name)
      #expect(requestable.contains("package.inspect"))
      #expect(requestable.contains("package.future") == all)
      #expect(client.discoveryCount == 2)
      #expect(client.callCount == 2)
      do {
        _ = try await runtime.callToolAsync(
          name: "package.inspect", arguments: .object([:]), context: .empty)
        Issue.record("An ungranted Plugin dispatched a downstream call")
      } catch let error as GatewayPermissionCallError {
        guard case .required(let requests, _, _) = error else { throw error }
        #expect(
          requests.contains {
            guard case .permission(let content) = $0.content else { return false }
            return content.requirement.permission == .plugin(fixture.package.manifest.id)
          })
      }
      #expect(client.discoveryCount == 2)
      #expect(client.callCount == 2)
      #expect(runtime.pluginOrigins.count == 3)
      #expect(runtime.pluginDiagnostics.isEmpty)
      await runtime.shutdown()
    } catch {
      await runtime.shutdown()
      throw error
    }
  }

  private func withOwnerFixture(
    text: String? = nil, script: String? = nil,
    _ operation: (CompositionFixture) async throws -> Void
  ) async throws {
    let fixture = try CompositionFixture(text: text, script: script)
    do {
      try await operation(fixture)
    } catch {
      try await fixture.finishOwnedLaunches()
      fixture.cleanup()
      throw error
    }
    try await fixture.finishOwnedLaunches()
    fixture.cleanup()
  }

  @Test
  func incompatibleHostDoesNotActivateAnyContribution() throws {
    let fixture = try CompositionFixture(
      text: PluginManifestFixture.header + """
        [compatibility]
        minimum_host = '99.0.0'
        [[skills]]
        id = 'guidance'
        path = 'skills'
        """)
    defer { fixture.cleanup() }
    let resolved = try fixture.resolve()
    #expect(resolved.origins.isEmpty)
    #expect(resolved.diagnostics.map(\.code) == [.hostUpdateRequired])
  }
}

private final class CompositionCatalogClient: DownstreamMCPClient, @unchecked Sendable {
  private let lock = NSLock()
  private var discoveries = 0
  private var calls = 0
  var discoveryCount: Int { lock.withLock { discoveries } }
  var callCount: Int { lock.withLock { calls } }

  private static var tools: [MCPTool] {
    ["inspect", "future"].map {
      MCPTool(
        name: $0, description: $0,
        inputSchema: .object([
          "type": .string("object"),
          "properties": .object(["input": .object(["type": .string("string")])]),
        ]))
    }
  }

  func cachedTools(server: MCPServerConfig, context: InvocationContext) -> [MCPTool]? {
    Self.tools
  }

  func makeScopedClient(
    workingDirectory: URL, environment: [String: String], hostContext: (any MCPHostEnvironment)?
  )
    -> any DownstreamMCPClient
  { self }

  func listTools(server: MCPServerConfig, context: InvocationContext) throws -> [MCPTool] {
    lock.withLock { discoveries += 1 }
    return Self.tools
  }
  func callTool(
    server: MCPServerConfig, name: String, arguments: JSONValue, context: InvocationContext
  ) throws -> JSONValue {
    lock.withLock { calls += 1 }
    return .object([
      "content": .array([
        .object(["type": .string("text"), "text": .string("\(server.id):\(name)")])
      ])
    ])
  }
  func listResources(server: MCPServerConfig, cursor: String?, context: InvocationContext) throws
    -> JSONValue
  { .null }
  func listResourceTemplates(server: MCPServerConfig, cursor: String?, context: InvocationContext)
    throws -> JSONValue
  { .null }
  func readResource(server: MCPServerConfig, uri: String, context: InvocationContext) throws
    -> JSONValue
  { .null }
  func listPrompts(server: MCPServerConfig, cursor: String?, context: InvocationContext) throws
    -> JSONValue
  { .null }
  func getPrompt(
    server: MCPServerConfig, name: String, arguments: [String: String]?, context: InvocationContext
  ) throws
    -> JSONValue
  { .null }
}

private struct CompositionFixture: Sendable {
  let root: URL
  private let observations = ExecutionObservations()
  var ownerLauncher: ExecutionLauncher { testExecutionLauncher(observations: observations) }
  let package: PluginPackage
  let settings = PluginSettings(
    enabled: true,
    mcp: ["native": .init(registrationID: "native")],
    cli: ["commands": .init(registrationID: "commands")],
    skills: ["guidance": .init(registrationID: "guidance")])

  init(text: String? = nil, script: String? = nil) throws {
    root = FileManager.default.temporaryDirectory.appendingPathComponent(
      "plugin-composition-\(UUID().uuidString)")
    try FileManager.default.createDirectory(
      at: root.appendingPathComponent("skills/example"), withIntermediateDirectories: true)
    let content =
      text
      ?? PluginManifestFixture.combined.replacingOccurrences(
        of: "tree = { kind = 'introspection', args = ['schema', '--json'] }\n", with: "")
    try content.write(
      to: root.appendingPathComponent(PluginManifest.filename), atomically: true, encoding: .utf8)
    if let script {
      let executable = root.appendingPathComponent("adapter")
      try script.write(to: executable, atomically: true, encoding: .utf8)
      try FileManager.default.setAttributes(
        [.posixPermissions: 0o700], ofItemAtPath: executable.path)
    }
    try "---\nname: example\ndescription: Example guidance.\n---\nRead without executing scripts.\n"
      .write(
        to: root.appendingPathComponent("skills/example/SKILL.md"), atomically: true,
        encoding: .utf8)
    package = try PluginPackage.load(at: root)
  }

  func resolve(
    kind: PluginSourceKind = .development, settings: PluginSettings? = nil,
    bindings: [String: URL] = ["vendor": URL(fileURLWithPath: "/usr/bin/printf")]
  ) throws -> ResolvedPlugin {
    try PluginResolver.resolve(
      package: package, source: .init(kind: kind, root: package.root),
      settings: settings ?? self.settings, dependencyExecutables: bindings,
      hostVersion: PluginVersion("1.0.29"), architecture: "arm64")
  }

  func withOwnerLaunch<Result>(_ operation: () throws -> Result) throws -> Result {
    let home = root.appendingPathComponent("owner-home", isDirectory: true)
    try FileManager.default.createDirectory(
      at: home, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let administration = try ExecutionAdministration(
      mode: .fullAccess,
      environment: .init(fullAccessVariables: [
        "PATH": "/usr/bin:/bin", "HOME": home.path, "TMPDIR": home.path + "/",
        "TMP": home.path, "TEMP": home.path,
      ]))
    return try ExecutionAdministration.$current.withValue(administration, operation: operation)
  }

  func finishOwnedLaunches() async throws {
    var firstError: (any Error)?
    for ownership in observations.ownerships {
      do {
        _ = try await ownership.cancel()
        let members = try await ownership.members()
        try #require(members.isEmpty)
      } catch {
        firstError = firstError ?? error
      }
    }
    if let firstError { throw firstError }
  }

  func cleanup() { try? FileManager.default.removeItem(at: root) }
}

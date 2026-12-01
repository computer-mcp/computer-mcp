import ComputerMCPConfiguration
import ComputerMCPControlPlane
import ComputerMCPCore
import ComputerMCPGateway
import ComputerMCPMacOSTestSupport
import ComputerMCPPermissions
import ComputerMCPPlatformDarwin
import ComputerMCPPlugins
import ComputerMCPProcess
import ComputerMCPTransport
import Darwin
import Foundation

private struct SmokeRequest: Decodable {
  let archive: String
  let sha256: String
  let pluginID: String
  let version: String
  let call: Call
  var dependencyExecutables: [String: String]?
  var projectFiles: [String: String]?

  struct Call: Decodable {
    enum Kind: String, Decodable { case mcp, cli }
    let kind: Kind
    let component: String
    let tool: String
    var arguments: [String: JSONValue]?
  }
}

private struct SmokeFailure: LocalizedError {
  let message: String
  init(_ message: String) { self.message = message }
  var errorDescription: String? { message }
}

@main
private enum PluginSmoke {
  static func main() async {
    do {
      let args = CommandLine.arguments
      guard args.count == 3 else {
        throw SmokeFailure("Usage: computer-mcp-plugin-smoke HOST_REVISION REQUEST.json")
      }
      guard let executable = Bundle.main.executableURL else {
        throw SmokeFailure("Cannot locate the Host fixture executable.")
      }
      let siblings = executable.resolvingSymlinksInPath().deletingLastPathComponent()
      let revision = try String(
        contentsOf: siblings.appendingPathComponent("host-revision"),
        encoding: .utf8
      ).trimmingCharacters(in: .newlines)
      guard args[1].wholeMatch(of: /[0-9a-f]{40}/) != nil, revision == args[1] else {
        throw SmokeFailure("Host fixture revision does not match the requested full Git SHA.")
      }
      let request = try JSONDecoder().decode(
        SmokeRequest.self,
        from: Data(contentsOf: URL(fileURLWithPath: args[2])))
      let result = try await run(request, siblings: siblings)
      try FileHandle.standardOutput.write(contentsOf: CanonicalJSONCoding.encoder().encode(result))
      try FileHandle.standardOutput.write(contentsOf: Data("\n".utf8))
      if !succeeded(result, kind: request.call.kind) { exit(EXIT_FAILURE) }
    } catch {
      let message = (error as? any LocalizedError)?.errorDescription ?? String(describing: error)
      FileHandle.standardError.write(Data("plugin smoke: \(message)\n".utf8))
      exit(EXIT_FAILURE)
    }
  }

  private static func run(_ request: SmokeRequest, siblings: URL) async throws -> JSONValue {
    let bindings = request.dependencyExecutables ?? [:]
    guard request.archive.hasPrefix("/"),
      bindings.values.allSatisfy({
        $0.hasPrefix("/") && FileManager.default.isExecutableFile(atPath: $0)
      })
    else { throw SmokeFailure("Provide an absolute archive path and executable fixture bindings.") }

    let cli = siblings.appendingPathComponent("computer-mcp")
    let bootstrap = siblings.appendingPathComponent("computer-mcp-execution-bootstrap")
    guard [cli, bootstrap].allSatisfy({ FileManager.default.isExecutableFile(atPath: $0.path) })
    else {
      throw SmokeFailure("The matching Host CLI and execution bootstrap must be beside the runner.")
    }

    let fixture = try PluginControlFixture(
      worker: cli.path, bundled: .init(packages: [], issues: []), cliExecutable: cli,
      cliLauncher: ExecutionLauncher(
        platform: DarwinExecutionPlatform(bootstrapExecutable: bootstrap)),
      isolatedDiscovery: true)
    defer { fixture.remove() }
    // These are process-global because production dependency resolution consults PATH.
    for key in ProcessInfo.processInfo.environment.keys { unsetenv(key) }
    setenv("PATH", "/usr/bin:/bin", 1)
    setenv("HOME", fixture.root.path, 1)
    setenv("TMPDIR", fixture.root.path, 1)

    do {
      try await fixture.socket.start()
      let install = try await fixture.cli([
        "install", request.archive, "--sha256", request.sha256, "--id", request.pluginID,
        "--version", request.version, "--expected-revision", "0",
      ])
      await fixture.socket.stop()
      guard install.exitCode == 0, !install.timedOut, !install.stdoutTruncated else {
        throw SmokeFailure(
          "plugins install failed (exit \(String(describing: install.exitCode))): \(install.stderr)\(install.stdout)"
        )
      }
      let snapshot = try CanonicalJSONCoding.decoder().decode(
        PluginHostSnapshot.self, from: Data(install.stdout.utf8))
      let result = try await invoke(
        request, bindings: bindings, installed: snapshot, fixture: fixture)
      await fixture.gateway.stop()
      return result
    } catch {
      await fixture.socket.stop()
      await fixture.gateway.stop()
      throw error
    }
  }

  private static func invoke(
    _ request: SmokeRequest, bindings: [String: String], installed: PluginHostSnapshot,
    fixture: PluginControlFixture
  ) async throws -> JSONValue {
    guard let record = installed.state.installations.first,
      record.source.kind == .artifact, record.pluginID == request.pluginID,
      record.source.artifactSHA256 == request.sha256
    else { throw SmokeFailure("Installation did not select the requested archive.") }
    let manifest = try PluginPackage.load(at: record.source.root).manifest
    let component = request.call.component
    let tool = request.call.tool
    let declarations = manifest.permissions ?? []
    let projectAccess = declarations.first { $0.id == .project }?.access
    let registration = PluginResolver.registrationID(
      pluginID: manifest.id, componentID: component, override: nil)
    var settings = PluginSettings(enabled: true, dependencyExecutables: bindings)
    for entry in manifest.mcp { settings.mcp[entry.id] = .init(enabled: false) }
    for entry in manifest.cli { settings.cli[entry.id] = .init(enabled: false) }
    for entry in manifest.skills { settings.skills[entry.id] = .init(enabled: false) }

    let executable: PluginExecutable?
    switch request.call.kind {
    case .mcp:
      guard let entry = manifest.mcp.first(where: { $0.id == component }), entry.transport == .stdio
      else {
        throw SmokeFailure("The archive does not declare the requested stdio MCP contribution.")
      }
      executable = entry.executable
      if let vendor = entry.vendorExecution, bindings[vendor.dependency] == nil {
        throw SmokeFailure("Provide a fixture executable for dependency '\(vendor.dependency)'.")
      }
      settings.mcp[component] = .init(
        allowedTools: [tool],
        toolRisks: projectAccess == .write ? [:] : [tool: .readOnly],
        hostServices: entry.hostServiceContract != nil)
    case .cli:
      guard let entry = manifest.cli.first(where: { $0.id == component }), entry.tree != nil
      else {
        throw SmokeFailure("The archive does not declare the requested CLI tree contribution.")
      }
      executable = entry.executable
      settings.cli[component] = .init()
    }
    if let dependency = executable?.dependency, bindings[dependency] == nil {
      throw SmokeFailure("Provide a fixture executable for dependency '\(dependency)'.")
    }

    let project = try await prepareProject(
      access: projectAccess, files: request.projectFiles ?? [:], fixture: fixture)
    var provider = Permissions()
    if let project, let projectAccess {
      try provider.set(
        .granted(projectAccess == .write ? .write : .read), for: .project(project.id))
    }
    var caller = provider
    if request.call.kind == .mcp, executable?.dependency != nil {
      // A fixture peer can model these gateway decisions without any system TCC consent.
      for (id, permission): (PluginPermissionDeclaration.ID, Permission) in [
        (.screen, .screen), (.desktopControl, .desktopControl),
      ] where declarations.contains(where: { $0.id == id }) {
        try provider.set(.granted(.access), for: permission)
        try caller.set(.granted(.access), for: permission)
      }
    }

    let change = PluginHostChange.settings(pluginID: manifest.id, settings)
    let revision = installed.state.revision
    guard
      let review = try await fixture.host.reviewPluginEnablement(change, expectedRevision: revision)
    else { throw SmokeFailure("The installed contribution did not produce an enablement review.") }
    let active = try await fixture.gateway.changePlugins(
      change, expectedRevision: revision,
      approval: .init(review: review, selection: .init(permissions: provider)))
    guard
      active.contributions.contains(where: {
        $0.pluginID == manifest.id && $0.componentID == component && $0.source == record.source
      })
    else {
      throw SmokeFailure(
        "The selected installed contribution did not resolve: \(active.diagnostics)")
    }

    try caller.set(.granted(.use), for: .plugin(manifest.id))
    if request.call.kind == .mcp { try caller.set(.granted(.all), for: .mcpServer(registration)) }
    var configuration = try await fixture.host.activeConfiguration()
    configuration.runtime.defaultProjectID = project?.id
    if projectAccess == .write { configuration.builtin.enabled = ["git.worktree_add"] }
    configuration.profiles = [
      .init(id: .chatGPTOperate, permissions: caller, allowedCallers: [.localMCP])
    ]
    let owner = AppControlPlaneOperations(
      controlPlane: fixture.host, gatewayService: fixture.gateway)
    _ = try await owner.activateManifest(
      configuration.exportedTOML(), expectedDigest: fixture.host.configurationDigest())
    try await fixture.gateway.start(profile: .chatGPTOperate)

    let client = try await GatewayClientSession.connectSocket(
      socketURL: fixture.directories.gatewaySocket)
    do {
      var arguments = request.call.arguments ?? [:]
      var worktreeID: JSONValue?
      if projectAccess == .write {
        let worktree = try await client.call(
          toolName: "git.worktree_add", arguments: .object(["name": .string("smoke")]))
        guard worktree.result.objectValue?["isError"]?.boolValue != true,
          let id = payload(worktree.result)?["project_id"]?.stringValue
        else { throw SmokeFailure("Cannot create a scoped worktree: \(worktree.result)") }
        worktreeID = .string(id)
      }
      let result: GatewayCallReport
      switch request.call.kind {
      case .mcp:
        let catalog = try await client.call(
          toolName: "mcp.tools.list", arguments: .object(["server": .string(registration)]))
        if catalog.result.objectValue?["isError"]?.boolValue == true {
          result = catalog
        } else {
          var call: [String: JSONValue] = [
            "server": .string(registration), "tool": .string(tool), "arguments": .object(arguments),
          ]
          call["project_id"] = worktreeID
          result = try await client.call(toolName: "mcp.tools.call", arguments: .object(call))
        }
      case .cli:
        let advertised = try await client.listTools().first {
          let cli = $0.meta?.objectValue?["cli"]?.objectValue
          return cli?["registration"]?.stringValue == registration
            && (cli?["command"]?.stringValue == tool || $0.name == tool)
        }
        guard let advertised else {
          throw SmokeFailure("The gateway did not advertise CLI command '\(tool)'.")
        }
        arguments["project_id"] = worktreeID
        result = try await client.call(toolName: advertised.name, arguments: .object(arguments))
      }
      await client.disconnect()
      return result.result
    } catch {
      await client.disconnect()
      throw error
    }
  }

  private static func prepareProject(
    access: PluginPermissionDeclaration.Access?, files: [String: String],
    fixture: PluginControlFixture
  ) async throws -> ComputerMCPCore.RegisteredProject? {
    guard let access else {
      guard files.isEmpty else {
        throw SmokeFailure("Project files require a declared project permission.")
      }
      return nil
    }
    let root = fixture.root.appendingPathComponent("project", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    for (name, contents) in files {
      guard !name.isEmpty, name != ".", name != "..", name != ".git", !name.contains("/"),
        !name.contains("\0")
      else { throw SmokeFailure("Fixture project files require single-component file names.") }
      try contents.write(to: root.appendingPathComponent(name), atomically: true, encoding: .utf8)
    }
    if access == .write {
      for arguments in [
        ["init", "--quiet", "--initial-branch=main", "--template="], ["add", "--all"],
        [
          "-c", "user.name=Smoke Fixture", "-c", "user.email=smoke@example.invalid",
          "-c", "commit.gpgsign=false", "commit", "--quiet", "--allow-empty", "-m", "Fixture",
        ],
      ] {
        let result = try await fixture.localCommand(
          "/usr/bin/git", arguments, workingDirectory: root)
        guard result.exitCode == 0, !result.timedOut else {
          throw SmokeFailure("Cannot initialize the fixture project: \(result.stderr)")
        }
      }
    }
    return try await fixture.host.registerProject(at: root)
  }

  private static func payload(_ response: JSONValue) -> [String: JSONValue]? {
    response.objectValue?["structuredContent"]?.objectValue?["result"]?.objectValue
  }

  private static func succeeded(_ response: JSONValue, kind: SmokeRequest.Call.Kind) -> Bool {
    guard response.objectValue?["isError"]?.boolValue != true,
      let result = payload(response)
    else { return false }
    switch kind {
    case .mcp: return result["isError"]?.boolValue != true
    case .cli: return result["exit_code"] == .integer(0) && result["timed_out"]?.boolValue != true
    }
  }
}

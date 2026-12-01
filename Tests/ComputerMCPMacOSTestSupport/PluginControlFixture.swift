import ComputerMCPConfiguration
import ComputerMCPControlPlane
import ComputerMCPCore
import ComputerMCPFixtureSupport
import ComputerMCPGateway
import ComputerMCPMacOS
import ComputerMCPPersistence
import ComputerMCPPlatform
import ComputerMCPPlatformDarwin
import ComputerMCPPlugins
import ComputerMCPProcess
import ComputerMCPSandbox
import ComputerMCPTunnels
import Foundation

package struct PluginControlFixture: Sendable {
  package let root: URL
  package let directories: AppControlPlaneServiceDirectories
  package let database: GatewayDatabase
  package let host: AppControlPlaneService
  package let gateway: AppGatewayService
  package let socket: ControlSocketService
  package let cliExecutable: URL
  private let cliLauncher: ExecutionLauncher

  package init(
    worker: String = "computer-mcp", releases: GitHubPluginReleases = GitHubPluginReleases(),
    download: GitHubPluginDownload = GitHubPluginDownload(),
    bundled: BundledPlugins = .current,
    cliExecutable: URL, cliLauncher: ExecutionLauncher,
    executionLauncher: (@Sendable (URL) throws -> ExecutionLauncher)? = nil,
    permissionPolicyReader: (any ManagedPolicyReading)? = nil,
    isolatedDiscovery: Bool = false
  ) throws {
    self.cliExecutable = cliExecutable
    let root = URL(fileURLWithPath: "/private/tmp/cm-pc-\(UUID().uuidString.prefix(8))")
    self.root = root
    directories = AppControlPlaneServiceDirectories(
      applicationSupport: root.appendingPathComponent("support"),
      logs: root.appendingPathComponent("logs"))
    try FileManager.default.createDirectory(
      at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    var ready = false
    defer { if !ready { try? FileManager.default.removeItem(at: root) } }
    try directories.prepare()
    database = try fixturePermissionDatabase(path: directories.database.path)
    let launcher = try executionLauncher?(root) ?? cliLauncher
    var platform = MacOSPlatform.services(launcher: launcher)
    if isolatedDiscovery {
      platform = PlatformServices(
        launcher: launcher, projectGrants: platform.projectGrants,
        pluginDirectories: platform.pluginDirectories, applications: TestApplicationBundleLocator(),
        toolProviders: platform.toolProviders, managementToolNames: platform.managementToolNames,
        executableSearchDirectories: ["/usr/bin", "/bin"], gitExecutable: platform.gitExecutable,
        fileChanges: platform.fileChanges, executionProxy: platform.executionProxy,
        hostDataPaths: directories.hostDataPaths)
    }
    platform.permissionPolicyReader = permissionPolicyReader ?? TestManagedPolicyReader()
    let permissionControl = try fixturePermissionControl(database: database, platform: platform)
    let manifestStore = try AtomicManifestStore(
      manifestURL: directories.manifest, database: database,
      loader: GatewayManifestConfigurationLoader(
        database: database, bundledPlugins: bundled,
        applications: platform.applications))
    _ = try manifestStore.activate(
      manifest: GatewayConfiguration(projectDirectory: root).exportedTOML())
    let secrets = try KeychainSecretStore(
      service: "com.showxu.computer-mcp.tests",
      accessGroup: "TESTTEAMID.com.showxu.computer-mcp.tests", adapter: MemoryKeychainAdapter())
    host = AppControlPlaneService(
      directories: directories, database: database,
      permissionControl: permissionControl,
      manifestStore: manifestStore,
      defaultManifest: DefaultGatewayConfiguration.manifest,
      secretStore: secrets,
      openAITunnelSupervisor: OpenAITunnelSupervisor(
        launcher: cliLauncher,
        secretStore: secrets,
        executableSearchDirectories: platform.executableSearchDirectories,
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
    self.cliLauncher = cliLauncher
    ready = true
  }

  package func cli(_ arguments: [String]) async throws -> CommandResult {
    try await localCommand(
      cliExecutable.path,
      ["plugins"] + arguments + ["--control-socket", directories.controlSocket.path],
      workingDirectory: root)
  }

  package func localCommand(
    _ executable: String, _ arguments: [String], workingDirectory: URL
  ) async throws -> CommandResult {
    try await BlockingOperationExecutor(label: "plugin-control-fixture").perform {
      let environment = ["PATH": "/usr/bin:/bin", "HOME": root.path, "TMPDIR": root.path]
      let administration = ExecutionAdministration(
        mode: .fullAccess, environment: try ExecutionEnvironment(fullAccessVariables: environment))
      return try ExecutionAdministration.$current.withValue(administration) {
        try ProcessCommandRunner(launcher: cliLauncher, environment: environment).run(
          executable: executable, arguments: arguments,
          workingDirectory: workingDirectory, environment: environment, timeoutMilliseconds: 30_000,
          maxOutputBytes: 1_048_576)
      }
    }
  }

  package func remove() { try? FileManager.default.removeItem(at: root) }
}

package func fixturePermissionDatabase(path: String) throws -> GatewayDatabase {
  let database = try GatewayDatabase(connection: GatewayDatabaseFixture.open(path: path))
  _ = database.permissionStore(counter: TestAuthorizationEpochCounter.shared(forDatabasePath: path))
  return database
}

package func fixturePermissionControl(
  database: GatewayDatabase, configuration: GatewayConfiguration = .init(),
  platform: PlatformServices
) throws -> PermissionControlService {
  let ids = Set(GatewayProfileID.builtIns + configuration.profiles.map { $0.grant.id })
  try database.bootstrapPermissionProfiles(ids.map { configuration.profileGrant(for: $0) })
  let runtime = try database.permissionRuntime(platform: platform)
  let owner = try GatewayPermissionOwner(
    context: .init(
      caller: .localApp, profileID: .localAdmin,
      trustedPrincipalID: "fixture-owner"), validate: {})
  return PermissionControlService(service: runtime.service, owner: { owner })
}

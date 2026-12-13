import ComputerMCPMacOS
import ComputerMCPPermissions
import ComputerMCPProcess
import ComputerMCPTestSupport
import ComputerMCPTunnels
import Darwin
import Foundation
import Testing

@testable import ComputerMCPConfiguration
@testable import ComputerMCPControlPlane
@testable import ComputerMCPCore
@testable import ComputerMCPGateway
@testable import ComputerMCPPlatform
@testable import ComputerMCPPlatformDarwin

#if os(macOS)
  import ComputerMCPDarwinTestSupport
#endif

@Suite(.nativeIntegration, .serialized)
final class CloudflareTunnelTests {
  @Test func configurationSavesPreserveOmittedOAuthSettingsAndPublishExplicitChanges() async throws
  {
    let fixture = try CloudflareControlPlaneFixture()
    defer { fixture.cleanup() }
    let profile = CloudflareTunnelConfiguration(
      id: "oauth", tunnelName: "named", publicHostname: "gateway.example",
      oauthEnabled: true, oauthClientAllowlist: ["client.example"],
      tunnelTokenReference: try SecretReference(account: "cloudflare.oauth.tunnel-token"),
      accessTokenReference: try SecretReference(account: "cloudflare.oauth.access-token"))
    _ = try await fixture.controlPlane.saveCloudflareTunnelConfiguration(
      profile, tunnelToken: "fixture-tunnel-token")
    let operations = AppControlPlaneOperations(
      controlPlane: fixture.controlPlane, gatewayService: fixture.gatewayService)
    let input = CloudflareTunnelConfigurationInput(
      id: "oauth", tunnelName: "named", publicHostname: "gateway.example",
      gatewayProfile: .cloudflareObserve)
    let saved = try await operations.saveCloudflareTunnelConfiguration(input)
    #expect(saved.profile.oauthEnabled)
    #expect(saved.profile.oauthClientAllowlist == ["client.example"])
    var update = input
    update.oauthEnabled = false
    update.oauthClientAllowlist = ["second.example"]
    _ = try await operations.saveCloudflareTunnelConfiguration(update)
    let current = try await fixture.controlPlane.activeConfiguration().transports.cloudflare.first
    #expect(current?.oauthEnabled == false)
    #expect(current?.oauthClientAllowlist == ["second.example"])
    let toml = try await fixture.controlPlane.activeConfiguration().exportedTOML()
    #expect(toml.contains("oauth_enabled = false"))
    #expect(toml.contains("oauth_client_allowlist"))
  }

  @Test
  func truncatedVersionCannotAuthorizeTunnelStartup() async throws {
    let fixture = try CloudflareControlPlaneFixture()
    defer { fixture.cleanup() }
    let root = fixture.temporaryDirectory.url
    let executable = root.appendingPathComponent("truncated-cloudflared")
    try Data(
      """
      #!/usr/bin/python3
      import sys
      if sys.argv[1] == "version":
          print("cloudflared version 2026.8.0" + " " * 20000)
      else:
          raise RuntimeError("A truncated probe must not launch the tunnel")
      """.utf8
    ).write(to: executable)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
    let ports = try availableLoopbackPorts(count: 2)
    let profile = CloudflareTunnelConfiguration(
      id: "truncated", tunnelName: "truncated", publicHostname: "mcp.example.com",
      localPort: ports[0], metricsPort: ports[1], cloudflaredPath: executable.path,
      tunnelTokenReference: try SecretReference(account: "cloudflare.truncated.tunnel-token"),
      accessTokenReference: try SecretReference(account: "cloudflare.truncated.access-token"))
    _ = try await fixture.controlPlane.saveCloudflareTunnelConfiguration(
      profile, tunnelToken: "fixture-token")
    let doctor = try await fixture.controlPlane.doctorCloudflareTunnel(profileID: profile.id)
    #expect(!doctor.passed)
    #expect(doctor.version == nil)
    await #expect(throws: CloudflareTunnelError.unsupportedCloudflaredVersion(nil)) {
      _ = try await fixture.controlPlane.startCloudflareTunnel(
        profileID: profile.id, gatewayService: fixture.gatewayService)
    }
    #expect(await fixture.controlPlane.cloudflareTunnelStatuses().first?.state == .stopped)
    #expect(try await fixture.controlPlane.desiredCloudflareProfileIDs().isEmpty)
    #expect(
      !FileManager.default.fileExists(
        atPath: fixture.directories.runtime.appendingPathComponent("cloudflare-truncated-token")
          .path))
  }

  @Test(arguments: [0, 1, 2])
  func pendingOriginPreparationRejectsReplacementAndJoinsStopOrConfigurationChange(stop: Int)
    async throws
  {
    let gate = CloudflareProjectResolutionGate()
    defer { gate.release() }
    let fixture = try CloudflareControlPlaneFixture(projectBookmarks: gate)
    defer { fixture.cleanup() }
    let controlPlane = fixture.controlPlane
    let gatewayService = fixture.gatewayService
    let root = fixture.temporaryDirectory.url
    let ports = try availableLoopbackPorts(count: 2)
    let profile = CloudflareTunnelConfiguration(
      id: "pending", tunnelName: "pending", publicHostname: "mcp.example.com",
      localPort: ports[0], metricsPort: ports[1],
      cloudflaredPath: try fixture.makeFakeCloudflared().path,
      tunnelTokenReference: try SecretReference(account: "cloudflare.pending.tunnel-token"),
      accessTokenReference: try SecretReference(account: "cloudflare.pending.access-token"))
    _ = try await controlPlane.saveCloudflareTunnelConfiguration(
      profile, tunnelToken: "fixture-token")
    let script = root.appendingPathComponent("unadmitted-mcp.py")
    try Data(Self.unadmittedMCPScript.utf8).write(to: script)
    var configuration = try await controlPlane.activeConfiguration()
    configuration.mcp.servers = [
      .init(
        id: "fixture", transport: .stdio, command: "/usr/bin/python3",
        args: [script.path, root.path], exposure: .reexport, prefix: "fixture", allowAnyTool: true,
        startupTimeoutMs: 5000, requestTimeoutMs: 5000, toolRisks: ["inspect": .readOnly])
    ]
    configuration.profiles.removeAll { $0.id == .cloudflareObserve }
    configuration.profiles.append(
      .init(
        id: .cloudflareObserve,
        permissions: fixturePermissions([
          .project("fixture"): .granted(.read), .mcpServer("fixture"): .granted(.all),
        ]), allowedCallers: [.cloudflareTunnel]))
    _ = try await controlPlane.activateManifest(
      configuration.exportedTOML(), expectedDigest: try? await controlPlane.configurationDigest())
    try fixture.database.saveProject(
      RegisteredProject(id: "fixture", displayName: "Fixture", rootPath: root.path))
    gate.arm()
    let pending = Task {
      try await controlPlane.startCloudflareTunnel(
        profileID: profile.id, gatewayService: gatewayService)
    }
    do {
      let deadline = ContinuousClock.now.advanced(by: .seconds(5))
      while !gate.entered, ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(10))
      }
      try #require(gate.entered)
      #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("pid").path))
      #expect(await controlPlane.cloudflareTunnelStatuses().first?.state == .starting)
      await #expect(throws: CloudflareTunnelError.alreadyRunning(profile.id)) {
        _ = try await controlPlane.startCloudflareTunnel(
          profileID: profile.id, gatewayService: fixture.gatewayService)
      }
      if stop == 2 {
        #expect(await gatewayService.snapshot().state == .stopped)
        let stopping = Task { await gatewayService.stop() }
        while await controlPlane.cloudflareTunnelStatuses().first?.state != .stopping,
          ContinuousClock.now < deadline
        {
          await Task.yield()
        }
        #expect(await controlPlane.cloudflareTunnelStatuses().first?.state == .stopping)
        gate.release()
        await stopping.value
      } else if stop == 1 {
        let first = Task { try await controlPlane.stopCloudflareTunnel(profileID: profile.id) }
        let second = Task { try await controlPlane.stopCloudflareTunnel(profileID: profile.id) }
        while await controlPlane.cloudflareTunnelStatuses().first?.state != .stopping,
          ContinuousClock.now < deadline
        {
          await Task.yield()
        }
        #expect(await controlPlane.cloudflareTunnelStatuses().first?.state == .stopping)
        gate.release()
        #expect(try await first.value.state == .stopped)
        #expect(try await second.value.state == .stopped)
      } else {
        configuration.server.name = "changed-during-origin-start"
        _ = try await controlPlane.activateManifest(
          configuration.exportedTOML(),
          expectedDigest: try? await controlPlane.configurationDigest()
        )
        gate.release()
      }
      switch await pending.result {
      case .success: Issue.record("Obsolete origin startup must not launch cloudflared")
      case .failure(let error):
        if stop != 0 {
          #expect(error is CancellationError)
        } else {
          #expect(error as? AppControlPlaneServiceError == .gatewayInputsChanged)
        }
      }
      #expect(await controlPlane.cloudflareTunnelStatuses().first?.state == .stopped)
      #expect(try await controlPlane.desiredCloudflareProfileIDs().isEmpty)
      #expect(
        !FileManager.default.fileExists(
          atPath: fixture.directories.runtime.appendingPathComponent("cloudflare-pending-token")
            .path))
      #expect(
        !FileManager.default.fileExists(
          atPath: fixture.directories.logs.appendingPathComponent("cloudflare-pending.stdout.log")
            .path))
      #expect(gate.opened > 0 && gate.opened == gate.closed)
      #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("pid").path))
    } catch {
      pending.cancel()
      gate.release()
      _ = await pending.result
      _ = try? await controlPlane.stopCloudflareTunnel(profileID: profile.id)
      throw error
    }
  }

  private static let unadmittedMCPScript = #"""
    import os, pathlib, sys
    root = pathlib.Path(sys.argv[1])
    (root / "pid").write_text(str(os.getpid()))
    raise RuntimeError("This registration has no execution admission")
    """#

  @Test
  func testProfileRequiresNamedRemoteTunnelBoundaries() throws {
    let token = try SecretReference(account: "cloudflare.primary.tunnel-token")
    let accessToken = try SecretReference(account: "cloudflare.primary.access-token")
    let valid = CloudflareTunnelConfiguration(
      id: "primary",
      tunnelName: "computer-mcp-primary",
      publicHostname: "mcp.example.com",
      tunnelTokenReference: token,
      accessTokenReference: accessToken
    )

    try valid.validate()
    #expect(valid.mcpURL?.absoluteString == "https://mcp.example.com/mcp")

    var localAdmin = valid
    localAdmin.gatewayProfile = .localAdmin
    expectThrows(try localAdmin.validate()) { error in
      #expect(
        error.localizedDescription.contains("local-admin cannot be remotely exposed")
      )
    }

    var invalidHostname = valid
    invalidHostname.publicHostname = "https://trycloudflare.example/path"
    expectThrows(try invalidHostname.validate())

    var invalidID = valid
    invalidID.id = "../primary"
    expectThrows(try invalidID.validate()) { error in
      #expect(error.localizedDescription.contains("transports.cloudflare.id"))
    }

    var conflictingPorts = valid
    conflictingPorts.metricsPort = conflictingPorts.localPort
    expectThrows(try conflictingPorts.validate())
  }

  @Test(.timeLimit(.minutes(1)), arguments: [false, true])
  func testNamedTunnelLifecycleUsesKeychainSecretsAndEphemeralTokenFile(stopGateway: Bool)
    async throws
  {
    let fixture = try CloudflareControlPlaneFixture()
    defer { fixture.cleanup() }
    let project = try await fixture.controlPlane.registerProject(
      at: fixture.temporaryDirectory.url, displayName: "Fixture")
    let permissionReview = try await fixture.controlPlane.permissionRequests()
    let profileReview = try #require(
      permissionReview.profiles.first { $0.id == .cloudflareObserve })
    _ = try await fixture.controlPlane.setProjectAccess(
      .read, projectID: project.id, profileID: .cloudflareObserve,
      expectedProfileRevision: profileReview.authorizationRevision,
      expectedPermissionRevision: permissionReview.revision)
    let ports = try availableLoopbackPorts(count: 2)
    let executable = try fixture.makeFakeCloudflared()
    let tokenReference = try SecretReference(account: "cloudflare.primary.tunnel-token")
    let accessTokenReference = try SecretReference(account: "cloudflare.primary.access-token")
    let profile = CloudflareTunnelConfiguration(
      id: "primary",
      tunnelName: "computer-mcp-primary",
      publicHostname: "mcp.example.com",
      gatewayProfile: .cloudflareObserve,
      localPort: ports[0],
      metricsPort: ports[1],
      cloudflaredPath: executable.path,
      tunnelTokenReference: tokenReference,
      accessTokenReference: accessTokenReference
    )

    let onboarding = try await fixture.controlPlane.saveCloudflareTunnelConfiguration(
      profile,
      tunnelToken: "named-tunnel-secret"
    )
    let generatedAccessToken = try #require(onboarding.generatedAccessToken)
    #expect(generatedAccessToken.count >= 32)
    let credentialState = try await fixture.controlPlane.cloudflareCredentialState(for: profile)
    #expect(credentialState.tunnelTokenPresent)
    #expect(credentialState.accessTokenPresent)

    let activeConfiguration = try await fixture.controlPlane.activeConfiguration()
    #expect(activeConfiguration.transports.cloudflare.map(\.id) == [profile.id])
    let exportedManifest = try activeConfiguration.exportedTOML()
    #expect(exportedManifest.contains("[[transports.cloudflare]]"))
    #expect(!exportedManifest.contains("named-tunnel-secret"))
    #expect(!exportedManifest.contains(generatedAccessToken))

    let doctor = try await fixture.controlPlane.doctorCloudflareTunnel(profileID: profile.id)
    #expect(doctor.passed)
    #expect(doctor.namedTunnelOnly)
    #expect(doctor.version == "cloudflared version 2026.8.0")
    #expect(doctor.tokenFileSupported == true)

    var started = false
    do {
      try await fixture.gatewayService.start()
      let status = try await fixture.controlPlane.startCloudflareTunnel(
        profileID: profile.id, gatewayService: fixture.gatewayService)
      started = true
      #expect(status.state == .running)
      #expect(status.originURL == "http://127.0.0.1:\(ports[0])/mcp")
      #expect(status.metricsURL == "http://127.0.0.1:\(ports[1])/metrics")
      #expect((try await fixture.controlPlane.desiredCloudflareProfileIDs()) == [profile.id])
      let client = try await GatewayClientSession.connectHTTP(
        endpoint: try #require(URL(string: "http://127.0.0.1:\(ports[0])/mcp")),
        accessToken: generatedAccessToken)
      let operations = AppControlPlaneOperations(
        controlPlane: fixture.controlPlane, gatewayService: fixture.gatewayService)
      let scope = try #require(await operations.controlSessions().first)
      #expect(scope.caller == .cloudflareTunnel)
      #expect(scope.profileID == .cloudflareObserve)
      #expect(try await client.listToolNames().contains("project.list"))
      let observed = try await client.call(toolName: "project.list", arguments: .object([:]))
      #expect(observed.result.objectValue?["isError"]?.boolValue != true, "\(observed.result)")
      let verified = try await fixture.controlPlane.readinessSnapshot(
        journey: .cloudflare,
        gateway: fixture.gatewayService.snapshot(), cliInstallation: nil)
      #expect(verified.status == .verified)
      try await operations.endControlSession(id: scope.id, expectedRevision: scope.revision)
      #expect(try await client.listToolNames().isEmpty)

      let replacement = try await fixture.controlPlane.saveCloudflareTunnelConfiguration(
        profile,
        tunnelToken: nil, regenerateAccessToken: true)
      let unverified = try await fixture.controlPlane.readinessSnapshot(
        journey: .cloudflare,
        gateway: fixture.gatewayService.snapshot(), cliInstallation: nil)
      #expect(unverified.status == .ready)
      #expect(unverified.verifiedRequest == nil)
      await #expect(throws: (any Error).self) { try await client.listToolNames() }
      let renewedClient = try await GatewayClientSession.connectHTTP(
        endpoint: try #require(URL(string: "http://127.0.0.1:\(ports[0])/mcp")),
        accessToken: replacement.generatedAccessToken)
      _ = try await renewedClient.call(toolName: "project.list", arguments: .object([:]))
      let reverified = try await fixture.controlPlane.readinessSnapshot(
        journey: .cloudflare,
        gateway: fixture.gatewayService.snapshot(), cliInstallation: nil)
      #expect(reverified.status == .verified)
      await renewedClient.disconnect()

      let tokenFile = fixture.directories.runtime.appendingPathComponent(
        "cloudflare-primary-token"
      )
      let tokenAttributes = try FileManager.default.attributesOfItem(atPath: tokenFile.path)
      #expect((tokenAttributes[.posixPermissions] as? NSNumber)?.intValue == 0o600)
      #expect(try String(contentsOf: tokenFile, encoding: .utf8) == "named-tunnel-secret\n")

      let invocation = try await waitForCloudflaredInvocation(
        controlPlane: fixture.controlPlane,
        profileID: profile.id
      )
      #expect(invocation.contains("--no-autoupdate"))
      #expect(invocation.contains("--metrics"))
      #expect(invocation.contains("run"))
      #expect(invocation.contains("--token-file"))
      #expect(!invocation.contains("--url"))
      #expect(!invocation.contains("trycloudflare"))
      #expect(!invocation.contains("named-tunnel-secret"))

      if stopGateway {
        await fixture.gatewayService.stop()
      } else {
        _ = try await fixture.controlPlane.stopCloudflareTunnel(profileID: profile.id)
      }
      let stopped = try #require(await fixture.controlPlane.cloudflareTunnelStatuses().first)
      started = false
      #expect(stopped.state == .stopped)
      #expect(await operations.controlSessions().isEmpty)
      await client.disconnect()
      await fixture.gatewayService.stop()
      #expect(!FileManager.default.fileExists(atPath: tokenFile.path))
      #expect((try await fixture.controlPlane.desiredCloudflareProfileIDs()).isEmpty)
      let lifecycleEvents = try fixture.database.auditEvents().filter {
        $0.capabilityID.hasPrefix("tunnel.cloudflare.")
      }
      #expect(
        Set(lifecycleEvents.map(\.capabilityID)) == [
          "tunnel.cloudflare.start", "tunnel.cloudflare.stop",
        ])
      #expect(lifecycleEvents.allSatisfy { $0.transport == "control_socket" })
    } catch {
      if started {
        _ = try? await fixture.controlPlane.stopCloudflareTunnel(profileID: profile.id)
      }
      await fixture.gatewayService.stop()
      throw error
    }
  }

  @Test(.timeLimit(.minutes(1)))
  func gatewayStopJoinsNamedTunnelWhenSocketWasNeverStarted() async throws {
    let fixture = try CloudflareControlPlaneFixture()
    defer { fixture.cleanup() }
    let ports = try availableLoopbackPorts(count: 2)
    let profile = CloudflareTunnelConfiguration(
      id: "socket-stopped", tunnelName: "socket-stopped", publicHostname: "mcp.example.com",
      localPort: ports[0], metricsPort: ports[1],
      cloudflaredPath: try fixture.makePIDCloudflared().path,
      tunnelTokenReference: try SecretReference(account: "cloudflare.socket-stopped.tunnel-token"),
      accessTokenReference: try SecretReference(account: "cloudflare.socket-stopped.access-token"))
    _ = try await fixture.controlPlane.saveCloudflareTunnelConfiguration(
      profile, tunnelToken: "fixture-token")
    let tokenFile = fixture.directories.runtime.appendingPathComponent(
      "cloudflare-socket-stopped-token")
    do {
      #expect(await fixture.gatewayService.snapshot().state == .stopped)
      let running = try await fixture.controlPlane.startCloudflareTunnel(
        profileID: profile.id, gatewayService: fixture.gatewayService)
      #expect(running.state == .running)
      let pidFile = fixture.temporaryDirectory.url.appendingPathComponent("cloudflared.pid")
      let deadline = ContinuousClock.now.advanced(by: .seconds(5))
      while !FileManager.default.fileExists(atPath: pidFile.path), ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(10))
      }
      let pid = try #require(
        Int32(
          String(contentsOf: pidFile, encoding: .utf8).trimmingCharacters(
            in: .whitespacesAndNewlines)))
      #expect(kill(pid, 0) == 0)
      #expect(FileManager.default.fileExists(atPath: tokenFile.path))
      #expect(throws: (any Error).self) { try OccupiedLoopbackPort(port: ports[0]) }
      await fixture.gatewayService.stop()
      #expect(await fixture.controlPlane.cloudflareTunnelStatuses().first?.state == .stopped)
      #expect(kill(pid, 0) == -1 && errno == ESRCH)
      #expect(!FileManager.default.fileExists(atPath: tokenFile.path))
      #expect(try await fixture.controlPlane.desiredCloudflareProfileIDs().isEmpty)
      let released = try OccupiedLoopbackPort(port: ports[0])
      #expect(released.port == ports[0])
    } catch {
      _ = try? await fixture.controlPlane.stopCloudflareTunnel(profileID: profile.id)
      await fixture.gatewayService.stop()
      throw error
    }
  }

  @Test(.timeLimit(.minutes(1)))
  func namedProbeAndLaunchUsePrivateConfigurationAndMinimalEnvironment() async throws {
    let capture = CloudflareLaunchCapture()
    let observations = ExecutionObservations { command in
      if command.executable.value.hasSuffix("fake-cloudflared") {
        capture.record(
          arguments: command.arguments, directory: command.directory.value,
          environment: command.environment)
      }
    }
    let fixture = try CloudflareControlPlaneFixture(observations: observations)
    defer { fixture.cleanup() }
    let ports = try availableLoopbackPorts(count: 2)
    let profile = CloudflareTunnelConfiguration(
      id: "isolated", tunnelName: "isolated", publicHostname: "mcp.example.com",
      localPort: ports[0], metricsPort: ports[1],
      cloudflaredPath: try fixture.makeFakeCloudflared().path,
      tunnelTokenReference: try SecretReference(account: "cloudflare.isolated.tunnel-token"),
      accessTokenReference: try SecretReference(account: "cloudflare.isolated.access-token"))
    _ = try await fixture.controlPlane.saveCloudflareTunnelConfiguration(
      profile, tunnelToken: "fixture-token")
    let ambientHome = fixture.temporaryDirectory.url.appendingPathComponent("ambient-home")
    let ambientConfig = ambientHome.appendingPathComponent(".cloudflared/config.yml")
    try FileManager.default.createDirectory(
      at: ambientConfig.deletingLastPathComponent(), withIntermediateDirectories: true)
    try "tunnel: conflicting-fixture\n".write(to: ambientConfig, atomically: true, encoding: .utf8)
    do {
      _ = try await HostCommandEnvironment.$current.withValue([
        "HOME": ambientHome.path, "TUNNEL_TOKEN": "synthetic-sentinel",
        "CLOUDFLARE_API_TOKEN": "synthetic-sentinel",
      ]) {
        try await fixture.controlPlane.startCloudflareTunnel(
          profileID: profile.id, gatewayService: fixture.gatewayService)
      }
      let calls = capture.calls
      let probe = try #require(calls.first { $0.arguments == ["version"] })
      let launch = try #require(calls.first { $0.arguments.contains("run") })
      for call in [probe, launch] {
        #expect(call.keys.isSubset(of: ["HOME", "XDG_CONFIG_HOME", "TMPDIR", "PATH"]))
        let home = try #require(call.home)
        #expect(home.hasPrefix("/"))
        #expect(call.directory.hasPrefix("/"))
        #expect(home != NSHomeDirectory())
        #expect(home != ambientHome.path)
        #expect(call.directory != ambientHome.path)
        #expect(call.directory != FileManager.default.currentDirectoryPath)
        if let xdg = call.xdg { #expect(xdg != ambientHome.path) }
        if let temporary = call.temporary { #expect(temporary.hasPrefix("/")) }
      }
      let configIndex = try #require(launch.arguments.firstIndex(of: "--config"))
      let configPath = try #require(launch.arguments.dropFirst(configIndex + 1).first)
      #expect(configPath != ambientConfig.path)
      #expect(
        try String(contentsOfFile: configPath, encoding: .utf8).trimmingCharacters(
          in: .whitespacesAndNewlines) == "{}")
      _ = try await fixture.controlPlane.stopCloudflareTunnel(profileID: profile.id)
    } catch {
      _ = try? await fixture.controlPlane.stopCloudflareTunnel(profileID: profile.id)
      await fixture.gatewayService.stop()
      throw error
    }
  }

  @Test
  func testOpenAIAndCloudflareTunnelsRunAndStopIndependently() async throws {
    let fixture = try CloudflareControlPlaneFixture()
    defer { fixture.cleanup() }
    let ports = try availableLoopbackPorts(count: 2)
    let cloudflareProfile = CloudflareTunnelConfiguration(
      id: "cloudflare-primary",
      tunnelName: "computer-mcp-primary",
      publicHostname: "mcp.example.com",
      gatewayProfile: .cloudflareObserve,
      localPort: ports[0],
      metricsPort: ports[1],
      cloudflaredPath: try fixture.makeFakeCloudflared().path,
      tunnelTokenReference: try SecretReference(
        account: "cloudflare.cloudflare-primary.tunnel-token"
      ),
      accessTokenReference: try SecretReference(
        account: "cloudflare.cloudflare-primary.access-token"
      )
    )
    let openAIProfile = OpenAITunnelConfiguration(
      id: "openai-primary",
      tunnelClientProfile: "computer-mcp",
      tunnelID: "tunnel_validation",
      gatewayProfile: .chatGPTObserve,
      manifestPath: fixture.directories.manifest.path,
      gatewayExecutablePath: "/tmp/computer-mcp",
      gatewaySocketPath: fixture.directories.gatewaySocket.path
    )

    _ = try await fixture.controlPlane.saveCloudflareTunnelConfiguration(
      cloudflareProfile,
      tunnelToken: "named-tunnel-secret"
    )
    try await fixture.controlPlane.saveOpenAITunnelConfiguration(openAIProfile)

    var openAIStarted = false
    var cloudflareStarted = false
    do {
      let openAIStatus = try await fixture.controlPlane.startOpenAITunnel(
        profileID: openAIProfile.id
      )
      openAIStarted = true
      let cloudflareStatus = try await fixture.controlPlane.startCloudflareTunnel(
        profileID: cloudflareProfile.id, gatewayService: fixture.gatewayService
      )
      cloudflareStarted = true
      #expect(openAIStatus.state == .running)
      #expect(cloudflareStatus.state == .running)

      var snapshot = try await fixture.controlPlane.snapshot()
      #expect(snapshot.openAITunnelStatuses.first?.state == .running)
      #expect(snapshot.cloudflareStatuses.first?.state == .running)
      #expect(
        try await fixture.controlPlane.desiredOpenAITunnelConfigurationIDs()
          == [openAIProfile.id]
      )
      #expect(
        try await fixture.controlPlane.desiredCloudflareProfileIDs()
          == [cloudflareProfile.id]
      )

      _ = try await fixture.controlPlane.stopCloudflareTunnel(profileID: cloudflareProfile.id)
      cloudflareStarted = false
      snapshot = try await fixture.controlPlane.snapshot()
      #expect(snapshot.openAITunnelStatuses.first?.state == .running)
      #expect(snapshot.cloudflareStatuses.first?.state == .stopped)
      #expect(
        try await fixture.controlPlane.desiredOpenAITunnelConfigurationIDs()
          == [openAIProfile.id]
      )
      #expect((try await fixture.controlPlane.desiredCloudflareProfileIDs()).isEmpty)

      _ = try await fixture.controlPlane.stopOpenAITunnel(profileID: openAIProfile.id)
      openAIStarted = false
      snapshot = try await fixture.controlPlane.snapshot()
      #expect(snapshot.openAITunnelStatuses.first?.state == .stopped)
      #expect(snapshot.cloudflareStatuses.first?.state == .stopped)
    } catch {
      if cloudflareStarted {
        _ = try? await fixture.controlPlane.stopCloudflareTunnel(
          profileID: cloudflareProfile.id
        )
      }
      if openAIStarted {
        _ = try? await fixture.controlPlane.stopOpenAITunnel(profileID: openAIProfile.id)
      }
      throw error
    }
  }

  @Test
  func testFailedOriginStartRemovesTheTemporaryTokenAndPreservesDesiredState() async throws {
    let fixture = try CloudflareControlPlaneFixture()
    defer { fixture.cleanup() }
    let occupiedOrigin = try OccupiedLoopbackPort()
    let metricsPort = try #require(availableLoopbackPorts(count: 1).first)
    let profile = CloudflareTunnelConfiguration(
      id: "origin-conflict",
      tunnelName: "computer-mcp-origin-conflict",
      publicHostname: "mcp.example.com",
      gatewayProfile: .cloudflareObserve,
      localPort: occupiedOrigin.port,
      metricsPort: metricsPort,
      cloudflaredPath: try fixture.makeFakeCloudflared().path,
      tunnelTokenReference: try SecretReference(
        account: "cloudflare.origin-conflict.tunnel-token"
      ),
      accessTokenReference: try SecretReference(
        account: "cloudflare.origin-conflict.access-token"
      )
    )
    _ = try await fixture.controlPlane.saveCloudflareTunnelConfiguration(
      profile,
      tunnelToken: "named-tunnel-secret"
    )
    let tokenFile = fixture.directories.runtime.appendingPathComponent(
      "cloudflare-origin-conflict-token"
    )

    await expectThrowsAsync(
      try await fixture.controlPlane.startCloudflareTunnel(
        profileID: profile.id, gatewayService: fixture.gatewayService)
    )

    #expect(!FileManager.default.fileExists(atPath: tokenFile.path))
    #expect((try await fixture.controlPlane.desiredCloudflareProfileIDs()).isEmpty)
    #expect(await fixture.controlPlane.cloudflareTunnelStatuses().first?.state == .stopped)
  }

  @Test
  func testEarlyCloudflaredExitRollsBackTheOriginAndTemporaryToken() async throws {
    let fixture = try CloudflareControlPlaneFixture()
    defer { fixture.cleanup() }
    let ports = try availableLoopbackPorts(count: 2)
    let profile = CloudflareTunnelConfiguration(
      id: "early-exit",
      tunnelName: "computer-mcp-early-exit",
      publicHostname: "mcp.example.com",
      gatewayProfile: .cloudflareObserve,
      localPort: ports[0],
      metricsPort: ports[1],
      cloudflaredPath: try fixture.makeExitingFakeCloudflared().path,
      tunnelTokenReference: try SecretReference(
        account: "cloudflare.early-exit.tunnel-token"
      ),
      accessTokenReference: try SecretReference(
        account: "cloudflare.early-exit.access-token"
      )
    )
    _ = try await fixture.controlPlane.saveCloudflareTunnelConfiguration(
      profile,
      tunnelToken: "named-tunnel-secret"
    )
    let tokenFile = fixture.directories.runtime.appendingPathComponent(
      "cloudflare-early-exit-token"
    )

    await expectThrowsAsync(
      try await fixture.controlPlane.startCloudflareTunnel(
        profileID: profile.id, gatewayService: fixture.gatewayService)
    ) { error in
      #expect(error.localizedDescription.contains("exited during startup"))
    }

    #expect(!FileManager.default.fileExists(atPath: tokenFile.path))
    #expect((try await fixture.controlPlane.desiredCloudflareProfileIDs()).isEmpty)
    #expect(await fixture.controlPlane.cloudflareTunnelStatuses().first?.state == .stopped)
  }

  @Test
  func testUnexpectedCloudflaredExitReleasesRuntimeResourcesAndRecordsFailure() async throws {
    let fixture = try CloudflareControlPlaneFixture()
    defer { fixture.cleanup() }
    let ports = try availableLoopbackPorts(count: 2)
    let profile = CloudflareTunnelConfiguration(
      id: "unexpected-exit",
      tunnelName: "computer-mcp-unexpected-exit",
      publicHostname: "mcp.example.com",
      gatewayProfile: .cloudflareObserve,
      localPort: ports[0],
      metricsPort: ports[1],
      cloudflaredPath: try fixture.makeDelayedExitingFakeCloudflared().path,
      tunnelTokenReference: try SecretReference(
        account: "cloudflare.unexpected-exit.tunnel-token"
      ),
      accessTokenReference: try SecretReference(
        account: "cloudflare.unexpected-exit.access-token"
      )
    )
    _ = try await fixture.controlPlane.saveCloudflareTunnelConfiguration(
      profile,
      tunnelToken: "named-tunnel-secret"
    )
    let tokenFile = fixture.directories.runtime.appendingPathComponent(
      "cloudflare-unexpected-exit-token"
    )

    let started = try await fixture.controlPlane.startCloudflareTunnel(
      profileID: profile.id, gatewayService: fixture.gatewayService)
    #expect(started.state == .running)
    for _ in 0..<100 {
      if await fixture.controlPlane.cloudflareTunnelStatuses().first?.state == .failed {
        break
      }
      try await Task.sleep(for: .milliseconds(100))
    }

    let failed = try #require(await fixture.controlPlane.cloudflareTunnelStatuses().first)
    #expect(failed.state == .failed)
    #expect(failed.processID == nil)
    #expect(!FileManager.default.fileExists(atPath: tokenFile.path))
    #expect((try await fixture.controlPlane.desiredCloudflareProfileIDs()) == [profile.id])
    let releasedOrigin = try OccupiedLoopbackPort(port: profile.localPort)
    #expect(releasedOrigin.port == profile.localPort)
    let exitEvent = try #require(
      fixture.database.auditEvents().first {
        $0.capabilityID == "tunnel.cloudflare.exit"
      }
    )
    #expect(exitEvent.decision == .failed)
    #expect(exitEvent.errorCode == "tunnel.cloudflare.process_exited")

    _ = try await fixture.controlPlane.stopCloudflareTunnel(profileID: profile.id)
    #expect((try await fixture.controlPlane.desiredCloudflareProfileIDs()).isEmpty)
  }

  @Test
  func testTokenFileRequiresSupportedCloudflaredVersion() async throws {
    let fixture = try CloudflareControlPlaneFixture()
    defer { fixture.cleanup() }
    let ports = try availableLoopbackPorts(count: 2)
    let profile = CloudflareTunnelConfiguration(
      id: "old-cloudflared",
      tunnelName: "computer-mcp-old-cloudflared",
      publicHostname: "mcp.example.com",
      gatewayProfile: .cloudflareObserve,
      localPort: ports[0],
      metricsPort: ports[1],
      cloudflaredPath: try fixture.makeOldFakeCloudflared().path,
      tunnelTokenReference: try SecretReference(
        account: "cloudflare.old-cloudflared.tunnel-token"
      ),
      accessTokenReference: try SecretReference(
        account: "cloudflare.old-cloudflared.access-token"
      )
    )
    _ = try await fixture.controlPlane.saveCloudflareTunnelConfiguration(
      profile,
      tunnelToken: "named-tunnel-secret"
    )

    let doctor = try await fixture.controlPlane.doctorCloudflareTunnel(profileID: profile.id)
    #expect(!doctor.passed)
    #expect(doctor.tokenFileSupported == false)
    #expect(doctor.diagnostics.contains { $0.contains("2025.4.0") })
    await expectThrowsAsync(
      try await fixture.controlPlane.startCloudflareTunnel(
        profileID: profile.id, gatewayService: fixture.gatewayService)
    ) { error in
      #expect(error.localizedDescription.contains("2025.4.0"))
    }
    #expect((try await fixture.controlPlane.desiredCloudflareProfileIDs()).isEmpty)
  }

  @Test
  func testOnboardingValidatesCallerBeforeWritingKeychainSecrets() async throws {
    let fixture = try CloudflareControlPlaneFixture()
    defer { fixture.cleanup() }
    let ports = try availableLoopbackPorts(count: 2)
    let profile = CloudflareTunnelConfiguration(
      id: "wrong-caller",
      tunnelName: "computer-mcp-wrong-caller",
      publicHostname: "mcp.example.com",
      gatewayProfile: .chatGPTObserve,
      localPort: ports[0],
      metricsPort: ports[1],
      cloudflaredPath: try fixture.makeFakeCloudflared().path,
      tunnelTokenReference: try SecretReference(
        account: "cloudflare.wrong-caller.tunnel-token"
      ),
      accessTokenReference: try SecretReference(
        account: "cloudflare.wrong-caller.access-token"
      )
    )

    await expectThrowsAsync(
      try await fixture.controlPlane.saveCloudflareTunnelConfiguration(
        profile,
        tunnelToken: "named-tunnel-secret"
      )
    ) { error in
      #expect(error.localizedDescription.contains("does not allow cloudflare-tunnel"))
    }

    let credentials = try await fixture.controlPlane.cloudflareCredentialState(for: profile)
    #expect(!credentials.tunnelTokenPresent)
    #expect(!credentials.accessTokenPresent)
    #expect(try await fixture.controlPlane.cloudflareTunnelConfigurations().isEmpty)
  }

  @Test
  func testNewCloudflareProfileRequiresATunnelToken() async throws {
    let fixture = try CloudflareControlPlaneFixture()
    defer { fixture.cleanup() }
    let ports = try availableLoopbackPorts(count: 2)
    let profile = CloudflareTunnelConfiguration(
      id: "missing-token",
      tunnelName: "computer-mcp-missing-token",
      publicHostname: "mcp.example.com",
      gatewayProfile: .cloudflareObserve,
      localPort: ports[0],
      metricsPort: ports[1],
      cloudflaredPath: try fixture.makeFakeCloudflared().path,
      tunnelTokenReference: try SecretReference(
        account: "cloudflare.missing-token.tunnel-token"
      ),
      accessTokenReference: try SecretReference(
        account: "cloudflare.missing-token.access-token"
      )
    )

    await expectThrowsAsync(
      try await fixture.controlPlane.saveCloudflareTunnelConfiguration(
        profile,
        tunnelToken: nil
      )
    ) { error in
      #expect(error.localizedDescription.contains("named tunnel token is missing"))
    }
    #expect(try await fixture.controlPlane.cloudflareTunnelConfigurations().isEmpty)
  }

  private func waitForCloudflaredInvocation(
    controlPlane: AppControlPlaneService,
    profileID: String
  ) async throws -> String {
    for _ in 0..<40 {
      let logs = try await controlPlane.cloudflareTunnelLogs(profileID: profileID)
      if logs.stdout.contains("--token-file") { return logs.stdout }
      try await Task.sleep(for: .milliseconds(50))
    }
    Issue.record("Fake cloudflared invocation was not recorded.")
    return ""
  }
}

private final class OccupiedLoopbackPort {
  let descriptor: Int32
  let port: Int

  init(port requestedPort: Int = 0) throws {
    let descriptor = socket(AF_INET, SOCK_STREAM, 0)
    guard descriptor >= 0 else { throw POSIXError(.EIO) }
    var address = sockaddr_in()
    address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    address.sin_family = sa_family_t(AF_INET)
    address.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
    address.sin_port = UInt16(requestedPort).bigEndian
    let bindResult = withUnsafePointer(to: &address) { pointer in
      pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
      }
    }
    guard bindResult == 0, listen(descriptor, 1) == 0 else {
      close(descriptor)
      throw POSIXError(.EADDRINUSE)
    }
    var length = socklen_t(MemoryLayout<sockaddr_in>.size)
    let nameResult = withUnsafeMutablePointer(to: &address) { pointer in
      pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        getsockname(descriptor, $0, &length)
      }
    }
    guard nameResult == 0 else {
      close(descriptor)
      throw POSIXError(.EIO)
    }
    self.descriptor = descriptor
    self.port = Int(UInt16(bigEndian: address.sin_port))
  }

  deinit {
    close(descriptor)
  }
}

private final class CloudflareLaunchCapture: @unchecked Sendable {
  struct Call: Sendable {
    let arguments: [String]
    let directory: String
    let keys: Set<String>
    let home: String?
    let xdg: String?
    let temporary: String?
  }
  private let lock = NSLock()
  private var values: [Call] = []
  var calls: [Call] { lock.withLock { values } }
  func record(arguments: [String], directory: String, environment: [String: String]) {
    let call = Call(
      arguments: arguments, directory: directory, keys: Set(environment.keys),
      home: environment["HOME"], xdg: environment["XDG_CONFIG_HOME"],
      temporary: environment["TMPDIR"])
    lock.withLock { values.append(call) }
  }
}

private final class CloudflareProjectResolutionGate: ProjectBookmarkServicing, @unchecked Sendable {
  private let base = ProjectBookmarkService()
  private let condition = NSCondition()
  private var armed = false
  private var isEntered = false
  private var isReleased = false
  private var openedCount = 0
  private var closedCount = 0

  var entered: Bool { condition.withLock { isEntered } }
  var opened: Int { condition.withLock { openedCount } }
  var closed: Int { condition.withLock { closedCount } }
  func arm() { condition.withLock { armed = true } }
  func release() {
    condition.withLock {
      isReleased = true
      condition.broadcast()
    }
  }
  func registerFolder(at url: URL, displayName: String?) throws -> ComputerMCPCore.RegisteredProject
  {
    try base.registerFolder(at: url, displayName: displayName)
  }
  func resolve(_ project: ComputerMCPCore.RegisteredProject) throws -> ResolvedProjectAccess {
    condition.lock()
    if armed && !isEntered {
      isEntered = true
      while !isReleased { condition.wait() }
    }
    condition.unlock()
    let access = try base.resolve(project)
    condition.withLock { openedCount += 1 }
    return try ResolvedProjectAccess(
      project: access.project, rootURL: access.rootURL,
      bookmarkWasRefreshed: access.bookmarkWasRefreshed,
      stopAccessing: {
        access.close()
        self.condition.withLock { self.closedCount += 1 }
      })
  }
}

private final class CloudflareControlPlaneFixture {
  let temporaryDirectory: ScopedTemporaryDirectory
  let directories: AppControlPlaneServiceDirectories
  let database: GatewayDatabase
  let controlPlane: AppControlPlaneService
  let gatewayService: AppGatewayService

  init(
    projectBookmarks: (any ProjectBookmarkServicing)? = nil,
    observations: ExecutionObservations? = nil
  ) throws {
    temporaryDirectory = try ScopedTemporaryDirectory()
    directories = AppControlPlaneServiceDirectories(
      applicationSupport: temporaryDirectory.url.appendingPathComponent("Application Support"),
      logs: temporaryDirectory.url.appendingPathComponent("Logs")
    )
    try directories.prepare()
    database = try fixturePermissionDatabase(path: directories.database.path)
    let native = MacOSPlatform.services(launcher: testExecutionLauncher(observations: observations))
    let platform = PlatformServices(
      launcher: native.launcher, projectGrants: projectBookmarks ?? native.projectGrants,
      pluginDirectories: native.pluginDirectories, applications: native.applications,
      toolProviders: native.toolProviders, managementToolNames: native.managementToolNames,
      executableSearchDirectories: native.executableSearchDirectories,
      gitExecutable: native.gitExecutable, fileChanges: native.fileChanges,
      permissionPolicyReader: TestManagedPolicyReader(), executionProxy: native.executionProxy,
      hostDataPaths: native.hostDataPaths)
    let permissionControl = try fixturePermissionControl(database: database, platform: platform)
    let manifestStore = try AtomicManifestStore(
      manifestURL: directories.manifest,
      database: database,
      loader: GatewayManifestConfigurationLoader(
        database: database,
        applications: platform.applications))
    _ = try manifestStore.activate(manifest: DefaultGatewayConfiguration.manifest)
    let secretStore = try KeychainSecretStore(
      service: "com.showxu.computer-mcp.cloudflare-tests",
      adapter: MemoryCloudflareKeychainAdapter()
    )
    let openAITunnelSupervisor = OpenAITunnelSupervisor(
      launcher: testExecutionLauncher(),
      secretStore: secretStore,
      executableSearchDirectories: MacOSPlatform.services(launcher: testExecutionLauncher())
        .executableSearchDirectories,
      resolver: FixedOpenAITunnelClientResolver(),
      planBuilder: FixedOpenAITunnelPlanBuilder(),
      proxyResolver: FixedOpenAITunnelHTTPProxyResolver(),
      commandRunner: OpenAITunnelCommandRunner(),
      processManager: TestOpenAITunnelProcessManager()
    )
    controlPlane = AppControlPlaneService(
      directories: directories,
      database: database,
      permissionControl: permissionControl,
      manifestStore: manifestStore,
      defaultManifest: DefaultGatewayConfiguration.manifest,
      secretStore: secretStore,
      openAITunnelSupervisor: openAITunnelSupervisor,
      launchAtLoginController: SMAppServiceLaunchAtLoginController(),
      computerUsePermissionReader: FixedComputerUsePermissionReader(),
      platform: platform
    )
    gatewayService = AppGatewayService(
      controlPlane: controlPlane,
      socketConfiguration: .init(socketURL: temporaryDirectory.url.appendingPathComponent("g.sock"))
    )
  }

  func makeFakeCloudflared() throws -> URL {
    let executable = temporaryDirectory.url.appendingPathComponent("fake-cloudflared")
    try """
    #!/bin/sh
    if [ "$1" = "version" ]; then
      echo "cloudflared version 2026.8.0"
      exit 0
    fi
    printf '%s\n' "$@"
    trap 'exit 0' TERM INT
    while :; do sleep 1; done
    """.write(to: executable, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes(
      [.posixPermissions: NSNumber(value: Int16(0o700))],
      ofItemAtPath: executable.path
    )
    return executable
  }

  func makePIDCloudflared() throws -> URL {
    let executable = temporaryDirectory.url.appendingPathComponent("pid-cloudflared")
    let pidFile = temporaryDirectory.url.appendingPathComponent("cloudflared.pid")
    try """
    #!/bin/sh
    if [ "$1" = "version" ]; then
      echo "cloudflared version 2026.8.0"
      exit 0
    fi
    printf '%s' "$$" > "\(pidFile.path)"
    trap 'exit 0' TERM INT
    while :; do sleep 1; done
    """.write(to: executable, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
    return executable
  }

  func makeExitingFakeCloudflared() throws -> URL {
    let executable = temporaryDirectory.url.appendingPathComponent("exiting-cloudflared")
    try """
    #!/bin/sh
    if [ "$1" = "version" ]; then
      echo "cloudflared version 2026.8.0"
      exit 0
    fi
    exit 23
    """.write(to: executable, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes(
      [.posixPermissions: NSNumber(value: Int16(0o700))],
      ofItemAtPath: executable.path
    )
    return executable
  }

  func makeDelayedExitingFakeCloudflared() throws -> URL {
    let executable = temporaryDirectory.url.appendingPathComponent("delayed-exit-cloudflared")
    try """
    #!/bin/sh
    if [ "$1" = "version" ]; then
      echo "cloudflared version 2026.8.0"
      exit 0
    fi
    sleep 1
    exit 24
    """.write(to: executable, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes(
      [.posixPermissions: NSNumber(value: Int16(0o700))],
      ofItemAtPath: executable.path
    )
    return executable
  }

  func makeOldFakeCloudflared() throws -> URL {
    let executable = temporaryDirectory.url.appendingPathComponent("old-cloudflared")
    try """
    #!/bin/sh
    if [ "$1" = "version" ]; then
      echo "cloudflared version 2025.3.1"
      exit 0
    fi
    exit 0
    """.write(to: executable, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes(
      [.posixPermissions: NSNumber(value: Int16(0o700))],
      ofItemAtPath: executable.path
    )
    return executable
  }

  func cleanup() {
    try? FileManager.default.removeItem(at: temporaryDirectory.url)
  }
}

private final class MemoryCloudflareKeychainAdapter: KeychainAdapter, @unchecked Sendable {
  private let lock = NSLock()
  private var values: [String: Data] = [:]

  func set(service: String, account: String, data: Data) {
    lock.withLock { values["\(service):\(account)"] = data }
  }

  func get(service: String, account: String) -> Data? {
    lock.withLock { values["\(service):\(account)"] }
  }

  func delete(service: String, account: String) {
    _ = lock.withLock { values.removeValue(forKey: "\(service):\(account)") }
  }
}

private func availableLoopbackPorts(count: Int) throws -> [Int] {
  var descriptors: [Int32] = []
  defer {
    for descriptor in descriptors { close(descriptor) }
  }
  var ports: [Int] = []
  for _ in 0..<count {
    let descriptor = socket(AF_INET, SOCK_STREAM, 0)
    guard descriptor >= 0 else { throw POSIXError(.EIO) }
    descriptors.append(descriptor)
    var address = sockaddr_in()
    address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    address.sin_family = sa_family_t(AF_INET)
    address.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
    let bindResult = withUnsafePointer(to: &address) { pointer in
      pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
      }
    }
    guard bindResult == 0 else { throw POSIXError(.EADDRINUSE) }
    var length = socklen_t(MemoryLayout<sockaddr_in>.size)
    let nameResult = withUnsafeMutablePointer(to: &address) { pointer in
      pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        getsockname(descriptor, $0, &length)
      }
    }
    guard nameResult == 0 else { throw POSIXError(.EIO) }
    ports.append(Int(UInt16(bigEndian: address.sin_port)))
  }
  return ports
}

import ComputerMCPAuthorization
import ComputerMCPConfiguration
import ComputerMCPCore
import ComputerMCPGateway
import ComputerMCPPlatform
import ComputerMCPProcess
import ComputerMCPTunnels
import Crypto
import Foundation

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

#if canImport(Darwin)
  import Darwin
#elseif canImport(Glibc)
  import Glibc
#elseif canImport(Musl)
  import Musl
#endif

extension CloudflareTunnelConfiguration {
  var originURLString: String { "http://127.0.0.1:\(localPort)/mcp" }

  /// OAuth policy is read from the active manifest on each request. These settings are bound at launch.
  func matchesLaunch(_ launch: CloudflareTunnelTransportConfig) -> Bool {
    id == launch.id && tunnelName == launch.tunnelName && publicHostname == launch.publicHostname
      && gatewayProfile == launch.gatewayProfile && localPort == launch.localPort
      && metricsPort == launch.metricsPort && cloudflaredPath == launch.cloudflaredPath
  }

  /// SHA-256 of the saved transport's compact JSON with sorted keys and unescaped slashes.
  package var configurationDigest: String {
    get throws {
      let encoder = JSONEncoder()
      encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
      let data = try encoder.encode(transportConfiguration)
      return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
  }
}

extension CloudflareTunnelStatus {
  package func requiresRestart(for profile: CloudflareTunnelConfiguration) -> Bool {
    guard state == .running else { return false }
    guard let launchConfiguration else { return true }
    return !profile.matchesLaunch(launchConfiguration)
  }
}

extension AppControlPlaneService {
  package func makeCloudflareProvisioning(customPath: String?) async throws
    -> CloudflareProvisioning
  {
    _ = try await prepareCloudflared(customPath: customPath)
    let cli = try await prepareCloudflareCLI()
    try Task.checkCancellation()
    return CloudflareProvisioning(
      node: cli.node, entry: cli.entry, directories: directories, platform: platform)
  }

  package func validateCloudflareSetup(
    _ preview: CloudflareProvisioningPreview, customPath: String?
  ) async throws {
    await beginCloudflareCredentialMutation(profileID: preview.tunnelName)
    defer { endCloudflareCredentialMutation(profileID: preview.tunnelName) }
    _ = try await cloudflareSetupCandidate(preview, customPath: customPath)
  }

  package func provisionCloudflareTunnel(
    session: CloudflareProvisioning, confirmed: CloudflareProvisioningPreview, customPath: String?
  ) async throws -> CloudflareOnboardingResult {
    try await validateCloudflareSetup(confirmed, customPath: customPath)
    return try await session.provision(confirmed) { _, token in
      try await self.insertCloudflareSetup(confirmed, customPath: customPath, tunnelToken: token)
    }
  }

  /// Both callers hold the mutation slot for the receipt's stable, per-setup name.
  private func cloudflareSetupCandidate(
    _ preview: CloudflareProvisioningPreview, customPath: String?
  ) async throws -> (
    profile: CloudflareTunnelConfiguration, configuration: GatewayConfiguration, digest: String
  ) {
    try Task.checkCancellation()
    let id = preview.tunnelName
    let base = try manifestStore.activeConfiguration()
    var ports: Set<Int> = []
    // A running tunnel may still use the ports from an earlier manifest revision.
    let existing =
      base.transports.cloudflare + cloudflareRuntimes.values.map(\.profile.transportConfiguration)
    for tunnel in existing {
      let host = tunnel.publicHostname.lowercased()
      guard tunnel.id.lowercased() != id, tunnel.tunnelName.lowercased() != id,
        (host.hasSuffix(".") ? String(host.dropLast()) : host) != preview.hostname
      else { throw CloudflareProvisioningError.conflict }
      ports.insert(tunnel.localPort)
      ports.insert(tunnel.metricsPort)
    }
    var profile = CloudflareTunnelConfiguration(
      id: id, tunnelName: id, publicHostname: preview.hostname, gatewayProfile: .cloudflareObserve,
      localPort: preview.localPort, cloudflaredPath: customPath, oauthEnabled: true,
      oauthClientAllowlist: OAuthServerConfiguration.guidedClients,
      tunnelTokenReference: try SecretReference(account: "cloudflare.\(id).tunnel-token"),
      accessTokenReference: try SecretReference(account: "cloudflare.\(id).access-token"))
    guard ports.insert(profile.localPort).inserted,
      let metrics = (profile.metricsPort...65_535).first(where: { !ports.contains($0) })
    else { throw CloudflareProvisioningError.conflict }
    profile.metricsPort = metrics
    try profile.validate()
    let proposed = configuration(savingCloudflareProfile: profile, in: base)
    try proposed.validate()
    guard try await !keychainContainsSecret(profile.accessTokenReference),
      try await !keychainContainsSecret(profile.tunnelTokenReference)
    else { throw CloudflareProvisioningError.conflict }
    try Task.checkCancellation()
    return (profile, proposed, try manifestStore.admittedDigest(for: base))
  }

  private func insertCloudflareSetup(
    _ preview: CloudflareProvisioningPreview, customPath: String?, tunnelToken: String
  ) async throws -> CloudflareOnboardingResult {
    await beginCloudflareCredentialMutation(profileID: preview.tunnelName)
    defer { endCloudflareCredentialMutation(profileID: preview.tunnelName) }
    let (profile, proposed, digest) = try await cloudflareSetupCandidate(
      preview, customPath: customPath)
    let accessToken = Self.secureRandomToken()
    var attempted: [(SecretReference, String)] = []
    do {
      for (reference, value) in [
        (profile.tunnelTokenReference, tunnelToken), (profile.accessTokenReference, accessToken),
      ] {
        guard try await !keychainContainsSecret(reference) else {
          throw CloudflareProvisioningError.conflict
        }
        try Task.checkCancellation()
        attempted.append((reference, value))
        try await setKeychainSecret(value, for: reference)
      }
      for (reference, value) in attempted {
        guard
          try await secretStore.valueAsynchronously(for: reference, authenticationUI: .fail)
            == value
        else { throw CloudflareProvisioningError.conflict }
      }
      await manifestStore.publicationLock.acquire()
      defer { manifestStore.publicationLock.release() }
      try Task.checkCancellation()
      try activateTransportConfiguration(proposed, expectedDigest: digest)
    } catch {
      // Join rollback even if dismissal cancelled the save. Skip values that no longer match.
      let restored = await Task { [attempted, secretStore] in
        var complete = true
        for (reference, value) in attempted.reversed() {
          do {
            if try await secretStore.valueAsynchronously(for: reference, authenticationUI: .fail)
              == value
            {
              try await secretStore.deleteAsynchronously(reference)
            }
          } catch {
            complete = false
          }
        }
        return complete
      }.value
      guard restored else { throw CloudflareProvisioningError.storage }
      throw error
    }
    cloudflareAccessCredential(profileID: profile.id, token: accessToken).replace(with: accessToken)
    return CloudflareOnboardingResult(profile: profile, generatedAccessToken: accessToken)
  }

  package func cloudflareTunnelConfigurations() throws -> [CloudflareTunnelConfiguration] {
    let configured = try manifestStore.activeConfiguration().transports.cloudflare
    return try configured.map { definition in
      let tunnelTokenReference =
        try SecretReference(account: "cloudflare.\(definition.id).tunnel-token")
      let accessTokenReference =
        try SecretReference(account: "cloudflare.\(definition.id).access-token")
      return CloudflareTunnelConfiguration(
        id: definition.id,
        tunnelName: definition.tunnelName,
        publicHostname: definition.publicHostname,
        gatewayProfile: definition.gatewayProfile,
        localPort: definition.localPort,
        metricsPort: definition.metricsPort,
        cloudflaredPath: definition.cloudflaredPath,
        oauthEnabled: definition.oauthEnabled,
        oauthClientAllowlist: definition.oauthClientAllowlist,
        tunnelTokenReference: tunnelTokenReference,
        accessTokenReference: accessTokenReference
      )
    }.sorted { $0.id < $1.id }
  }

  package func cloudflareCredentialState(
    for profile: CloudflareTunnelConfiguration
  ) async throws -> CloudflareCredentialState {
    CloudflareCredentialState(
      tunnelTokenPresent: try await keychainContainsSecret(profile.tunnelTokenReference),
      accessTokenPresent: try await keychainContainsSecret(profile.accessTokenReference)
    )
  }

  package func saveCloudflareTunnelConfiguration(
    _ input: CloudflareTunnelConfigurationInput
  ) async throws -> CloudflareOnboardingResult {
    await beginCloudflareCredentialMutation(profileID: input.id)
    defer { endCloudflareCredentialMutation(profileID: input.id) }
    try Task.checkCancellation()
    let existing = try cloudflareTunnelConfigurations().first { $0.id == input.id }
    if existing == nil && input.tunnelToken == nil {
      throw AppControlPlaneOperationError.missingCredential(label: "Named-tunnel token")
    }
    let profile = CloudflareTunnelConfiguration(
      id: input.id,
      tunnelName: input.tunnelName,
      publicHostname: input.publicHostname,
      gatewayProfile: input.gatewayProfile,
      localPort: input.localPort,
      metricsPort: input.metricsPort,
      cloudflaredPath: input.cloudflaredPath,
      oauthEnabled: input.oauthEnabled ?? existing?.oauthEnabled ?? false,
      oauthClientAllowlist: input.oauthClientAllowlist ?? existing?.oauthClientAllowlist ?? [
        "claude.ai", "claude.com",
      ],
      tunnelTokenReference: try SecretReference(account: "cloudflare.\(input.id).tunnel-token"),
      accessTokenReference: try SecretReference(account: "cloudflare.\(input.id).access-token")
    )
    return try await performCloudflareSave(
      profile, tunnelToken: input.tunnelToken, regenerateAccessToken: input.regenerateAccessToken,
      expectedTunnelDigest: input.expectedTunnelDigest)
  }

  package func saveCloudflareTunnelConfiguration(
    _ profile: CloudflareTunnelConfiguration,
    tunnelToken: String?,
    regenerateAccessToken: Bool = false,
    expectedTunnelDigest: String? = nil
  ) async throws -> CloudflareOnboardingResult {
    await beginCloudflareCredentialMutation(profileID: profile.id)
    defer { endCloudflareCredentialMutation(profileID: profile.id) }
    return try await performCloudflareSave(
      profile, tunnelToken: tunnelToken, regenerateAccessToken: regenerateAccessToken,
      expectedTunnelDigest: expectedTunnelDigest)
  }

  /// The caller owns this profile's mutation slot through publication and rollback.
  private func performCloudflareSave(
    _ profile: CloudflareTunnelConfiguration, tunnelToken: String?, regenerateAccessToken: Bool,
    expectedTunnelDigest: String?
  ) async throws -> CloudflareOnboardingResult {
    try Task.checkCancellation()
    try profile.validate()
    let base = try manifestStore.activeConfiguration()
    let digest = try manifestStore.admittedDigest(for: base)
    let configuration = configuration(savingCloudflareProfile: profile, in: base)
    try configuration.validate()

    let existingTunnelToken = try await keychainSecretValue(for: profile.tunnelTokenReference)
    let existingAccessToken = try await keychainSecretValue(for: profile.accessTokenReference)
    guard tunnelToken != nil || existingTunnelToken != nil else {
      throw CloudflareTunnelError.missingTunnelToken
    }
    let generatedAccessToken =
      regenerateAccessToken || existingAccessToken == nil
      ? Self.secureRandomToken() : nil
    do {
      if let tunnelToken {
        try await setKeychainSecret(tunnelToken, for: profile.tunnelTokenReference)
      }
      if let generatedAccessToken {
        try await setKeychainSecret(generatedAccessToken, for: profile.accessTokenReference)
        cloudflareAccessCredential(profileID: profile.id, token: generatedAccessToken)
          .replace(with: generatedAccessToken)
      }
      await manifestStore.publicationLock.acquire()
      defer { manifestStore.publicationLock.release() }
      try Task.checkCancellation()
      if let expectedTunnelDigest {
        let current = try cloudflareTunnelConfigurations().first { $0.id == profile.id }
        guard try current?.configurationDigest == expectedTunnelDigest else {
          throw CloudflareTunnelError.staleConfiguration(profile.id)
        }
      }
      try activateTransportConfiguration(configuration, expectedDigest: digest)
    } catch {
      await restoreCloudflareSecret(
        existingTunnelToken,
        reference: profile.tunnelTokenReference
      )
      await restoreCloudflareSecret(
        existingAccessToken,
        reference: profile.accessTokenReference
      )
      if generatedAccessToken != nil {
        cloudflareAccessCredentials[profile.id]?.replace(with: existingAccessToken)
      }
      throw error
    }
    return CloudflareOnboardingResult(
      profile: profile,
      generatedAccessToken: generatedAccessToken
    )
  }

  private func configuration(
    savingCloudflareProfile profile: CloudflareTunnelConfiguration, in base: GatewayConfiguration
  )
    -> GatewayConfiguration
  {
    var configuration = base
    configuration.transports.cloudflare.removeAll { $0.id == profile.id }
    configuration.transports.cloudflare.append(profile.transportConfiguration)
    configuration.transports.cloudflare.sort { $0.id < $1.id }
    return configuration
  }

  package func deleteCloudflareTunnelConfiguration(id: String) async throws {
    await beginCloudflareCredentialMutation(profileID: id)
    defer { endCloudflareCredentialMutation(profileID: id) }
    try Task.checkCancellation()
    let profile = try requireCloudflareProfile(id)
    var configuration = try manifestStore.activeConfiguration()
    let digest = try manifestStore.admittedDigest(for: configuration)
    _ = try await stopCloudflareTunnel(profileID: id)
    await manifestStore.publicationLock.acquire()
    defer { manifestStore.publicationLock.release() }
    try Task.checkCancellation()
    configuration.transports.cloudflare.removeAll { $0.id == id }
    try activateTransportConfiguration(configuration, expectedDigest: digest)
    cloudflareAccessCredentials.removeValue(forKey: id)?.replace(with: nil)
    try await deleteKeychainSecret(profile.tunnelTokenReference)
    try await deleteKeychainSecret(profile.accessTokenReference)
    cloudflareOAuthSessions.removeValue(forKey: id)
  }

  /// Caller holds the publication lock. Stop joins any registered start without acquiring its slot.
  func drainRemovedCloudflareTunnels(
    from current: GatewayConfiguration, to proposed: GatewayConfiguration
  ) async throws {
    let retained = Set(proposed.transports.cloudflare.map(\.id))
    for tunnel in current.transports.cloudflare where !retained.contains(tunnel.id) {
      _ = try await stopCloudflareTunnel(profileID: tunnel.id)
    }
  }

  package func cloudflareTunnelStatuses() -> [CloudflareTunnelStatus] {
    let profiles = (try? cloudflareTunnelConfigurations()) ?? []
    return profiles.map { profile in
      if let runtime = cloudflareRuntimes[profile.id] {
        // A manifest publication can change the next launch without replacing this listener.
        let profile = runtime.profile
        let running = runtime.process?.isRunning == true
        let exitedBeforeCleanupStarted = runtime.state == .running && !running
        return CloudflareTunnelStatus(
          launchConfiguration: profile.transportConfiguration,
          profileID: profile.id,
          state: exitedBeforeCleanupStarted ? .stopping : runtime.state,
          processID: running ? runtime.process?.processIdentifier : nil,
          originURL: profile.originURLString,
          publicURL: profile.mcpURL?.absoluteString,
          metricsURL: "http://127.0.0.1:\(profile.metricsPort)/metrics",
          startedAt: runtime.startedAt,
          lastError: runtime.lastError
        )
      }
      return CloudflareTunnelStatus(
        profileID: profile.id,
        state: cloudflareStopTasks[profile.id] != nil
          ? .stopping
          : cloudflareStartTasks[profile.id] != nil ? .starting : .stopped,
        processID: nil,
        originURL: profile.originURLString,
        publicURL: profile.mcpURL?.absoluteString,
        metricsURL: "http://127.0.0.1:\(profile.metricsPort)/metrics",
        startedAt: nil,
        lastError: nil
      )
    }.sorted { $0.profileID < $1.profileID }
  }

  package func doctorCloudflareTunnel(profileID: String) async throws
    -> CloudflareTunnelDoctorReport
  {
    let profile = try requireCloudflareProfile(profileID)
    let executable = await resolveCloudflared(profile.cloudflaredPath)
    let tunnelTokenPresent = try await keychainSecretValue(for: profile.tunnelTokenReference) != nil
    let accessTokenPresent = try await keychainSecretValue(for: profile.accessTokenReference) != nil
    let configuration = try manifestStore.activeConfiguration()
    let callerAllowed = configuration.profileGrant(for: profile.gatewayProfile)
      .allowedCallers.contains(.cloudflareTunnel)
    var diagnostics: [String] = []
    var version: String?
    var tokenFileSupported: Bool?
    if let executable {
      let result = try? await cloudflaredVersionResult(executable)
      try Task.checkCancellation()
      version = result?.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
      if result?.exitCode != 0 {
        diagnostics.append("cloudflared version failed")
      } else if let version {
        tokenFileSupported = Self.cloudflaredVersionSupportsTokenFile(version)
        if tokenFileSupported != true {
          diagnostics.append("cloudflared 2025.4.0 or newer is required for token-file")
        }
      } else {
        diagnostics.append("cloudflared version could not be determined")
      }
    } else {
      diagnostics.append("cloudflared executable unavailable")
    }
    if !tunnelTokenPresent { diagnostics.append("named tunnel token missing") }
    if !accessTokenPresent { diagnostics.append("Computer MCP Access Token missing") }
    if !callerAllowed { diagnostics.append("profile does not allow cloudflare-tunnel") }
    let running = cloudflareRuntimes[profileID]?.process?.isRunning == true
    let metricsPort = cloudflareRuntimes[profileID]?.profile.metricsPort ?? profile.metricsPort
    let metricsHealthy = running ? await Self.metricsHealthy(port: metricsPort) : nil
    if metricsHealthy == false {
      diagnostics.append("local cloudflared metrics endpoint unhealthy")
    }
    return CloudflareTunnelDoctorReport(
      profileID: profileID,
      passed: diagnostics.isEmpty,
      cloudflaredPath: executable,
      version: version,
      tokenFileSupported: tokenFileSupported,
      tunnelTokenPresent: tunnelTokenPresent,
      accessTokenPresent: accessTokenPresent,
      namedTunnelOnly: true,
      metricsHealthy: metricsHealthy,
      diagnostics: diagnostics
    )
  }

  package func startCloudflareTunnel(profileID: String, gatewayService: AppGatewayService)
    async throws -> CloudflareTunnelStatus
  {
    let task: Task<CloudflareTunnelStatus, Error>
    do {
      await beginCloudflareCredentialMutation(profileID: profileID)
      defer { endCloudflareCredentialMutation(profileID: profileID) }
      await manifestStore.publicationLock.acquire()
      defer { manifestStore.publicationLock.release() }
      try Task.checkCancellation()
      _ = try requireCloudflareProfile(profileID)
      guard cloudflareStartTasks[profileID] == nil, cloudflareStopTasks[profileID] == nil else {
        throw CloudflareTunnelError.alreadyRunning(profileID)
      }
      task = Task {
        try await self.performCloudflareStart(profileID: profileID, gatewayService: gatewayService)
      }
      // Registration and slot release share an actor turn so deletion can join this start.
      cloudflareStartTasks[profileID] = task
    }
    defer { cloudflareStartTasks.removeValue(forKey: profileID) }
    return try await withTaskCancellationHandler {
      try await task.value
    } onCancel: {
      task.cancel()
    }
  }

  private func performCloudflareStart(profileID: String, gatewayService: AppGatewayService)
    async throws -> CloudflareTunnelStatus
  {
    if let existingRuntime = cloudflareRuntimes[profileID] {
      if existingRuntime.process?.isRunning == true {
        throw CloudflareTunnelError.alreadyRunning(profileID)
      }
      cloudflareRuntimes.removeValue(forKey: profileID)
      await Self.releaseCloudflareRuntimeResources(existingRuntime, terminateProcess: true)
    }
    let profile = try requireCloudflareProfile(profileID)
    try Task.checkCancellation()
    let inputs = try gatewayInputs()
    let configuration = inputs.configuration
    let grant = configuration.profileGrant(for: profile.gatewayProfile)
    guard grant.allowedCallers.contains(.cloudflareTunnel) else {
      throw CloudflareTunnelError.profileCallerMismatch(profile.gatewayProfile.rawValue)
    }
    guard let tunnelToken = try await keychainSecretValue(for: profile.tunnelTokenReference) else {
      throw CloudflareTunnelError.missingTunnelToken
    }
    guard let accessToken = try await keychainSecretValue(for: profile.accessTokenReference) else {
      throw CloudflareTunnelError.missingAccessToken
    }
    let accessCredential = cloudflareAccessCredential(profileID: profileID, token: accessToken)
    try await cloudflareAccessTokenDidRead()
    guard let cloudflared = await resolveCloudflared(profile.cloudflaredPath) else {
      throw CloudflareTunnelError.cloudflaredUnavailable
    }
    let versionResult = try await cloudflaredVersionResult(cloudflared)
    let version =
      versionResult.exitCode == 0
      ? versionResult.stdout.trimmingCharacters(in: .whitespacesAndNewlines) : nil
    guard let version, Self.cloudflaredVersionSupportsTokenFile(version) else {
      throw CloudflareTunnelError.unsupportedCloudflaredVersion(version)
    }
    try requireCurrentGatewayInputs(inputs)
    let desiredBeforeStart = try desiredCloudflareProfileIDs().contains(profileID)

    let tokenFile = directories.runtime.appendingPathComponent(
      "cloudflare-\(Self.safeFileComponent(profile.id))-token"
    )
    var runtime = CloudflareRuntimeState(
      profile: profile,
      state: .starting,
      process: nil,
      origin: nil,
      tokenFile: tokenFile,
      stdoutHandle: nil,
      stderrHandle: nil,
      startedAt: nil,
      lastError: nil
    )
    do {
      try Data((tunnelToken + "\n").utf8).write(to: tokenFile, options: .atomic)
      try FileManager.default.setAttributes(
        [.posixPermissions: NSNumber(value: Int16(0o600))],
        ofItemAtPath: tokenFile.path
      )

      var httpConfiguration = configuration
      httpConfiguration.server.http = HTTPServerConfig(
        host: "127.0.0.1",
        port: profile.localPort,
        path: "/mcp",
        healthPath: "/health",
        publicBaseURL: profile.publicBaseURL?.absoluteString,
        accessTokenEnv: nil,
        allowedOrigins: profile.publicBaseURL.map { [$0.absoluteString] } ?? []
      )
      httpConfiguration.runtime = RuntimeBindingConfig(
        caller: .cloudflareTunnel,
        profileID: profile.gatewayProfile
      )
      try httpConfiguration.validate()
      let validation = try await prepareGateway(
        inputs: inputs, caller: .cloudflareTunnel, profileID: profile.gatewayProfile,
        trustedPrincipalID: nil, terminalSessions: GatewayTerminalSessions(), artifactStorage: nil)
      await validation.runtime.shutdown()
      try requireCurrentGatewayInputs(inputs)
      let sessions = try await gatewayService.makeHTTPSessions(
        profileID: profile.gatewayProfile,
        trace: .init(
          transport: "cloudflare_tunnel", tunnelInstanceID: profile.id,
          tunnelProfileID: profile.tunnelName))
      let origin = GatewayHTTPRuntime(
        configuration: httpConfiguration,
        source: .managed(sessions),
        host: "127.0.0.1",
        port: profile.localPort,
        publicBaseURL: profile.publicBaseURL?.absoluteString,
        accessCredential: accessCredential,
        oauth: GatewayOAuthHTTP(
          server: oauthServer(for: profile),
          sessions: cloudflareOAuthSessions[profile.id]!,
          currentConfiguration: { [manifestStore] in
            guard
              let current = try manifestStore.activeConfiguration().transports.cloudflare.first(
                where: { $0.id == profile.id }),
              current.oauthEnabled
            else { return nil }
            return OAuthServerConfiguration(
              tunnelID: current.id, tunnelName: current.tunnelName,
              hostname: current.publicHostname, clientAllowlist: current.oauthClientAllowlist)
          })
      )
      runtime.origin = origin
      try requireCurrentGatewayInputs(inputs)
      try await origin.startListening()
      try requireCurrentGatewayInputs(inputs)

      let stdoutURL = directories.logs.appendingPathComponent(
        "cloudflare-\(profile.id).stdout.log"
      )
      let stderrURL = directories.logs.appendingPathComponent(
        "cloudflare-\(profile.id).stderr.log"
      )
      FileManager.default.createFile(atPath: stdoutURL.path, contents: nil)
      FileManager.default.createFile(atPath: stderrURL.path, contents: nil)
      let stdout = try FileHandle(forWritingTo: stdoutURL)
      runtime.stdoutHandle = stdout
      let stderr = try FileHandle(forWritingTo: stderrURL)
      runtime.stderrHandle = stderr
      try stdout.seekToEnd()
      try stderr.seekToEnd()

      guard try PreparedExecutionContext.current() == nil else {
        throw CloudflareTunnelError.processLaunchFailed("Invalid Named Tunnel launch context.")
      }
      let context = try Self.makeNamedCloudflaredContext(in: directories.runtime)
      runtime.launchDirectory = context.directory
      let config = try context.writeEmptyConfig()
      let environment = context.environment
      let process = try await ExecutionAdministration.$current.withValue(
        .init(mode: .fullAccess, environment: try .init(fullAccessVariables: environment))
      ) {
        try await HostCommandEnvironment.$current.withValue(nil) {
          try await ManagedServiceProcess.start(
            launcher: platform.launcher, executable: cloudflared,
            arguments: [
              "tunnel", "--no-autoupdate", "--metrics", "127.0.0.1:\(profile.metricsPort)",
              "--config", config.path, "run", "--token-file", tokenFile.path,
            ], directory: context.directory, environment: environment,
            output: stdout.fileDescriptor, error: stderr.fileDescriptor
          ) { [weak self] terminatedProcess in
            let processID = terminatedProcess.processIdentifier
            let terminationStatus = terminatedProcess.terminationStatus
            Task {
              await self?.handleCloudflareProcessExit(
                profileID: profileID, processID: processID, terminationStatus: terminationStatus)
            }
          }
        }
      }
      runtime.process = process
      try await Task.sleep(for: .milliseconds(250))
      try requireCurrentGatewayInputs(inputs)
      guard process.isRunning else {
        throw CloudflareTunnelError.processLaunchFailed(
          "cloudflared exited during startup with status \(process.terminationStatus)"
        )
      }
      runtime.state = .running
      runtime.startedAt = Date()
      cloudflareRuntimes[profileID] = runtime
      try setCloudflareDesiredRunning(true, profileID: profileID)
      try recordCloudflareLifecycle(profile: profile, action: "start", decision: .allowed)
      return cloudflareTunnelStatuses().first { $0.profileID == profileID }!
    } catch {
      cloudflareRuntimes.removeValue(forKey: profileID)
      await Self.releaseCloudflareRuntimeResources(runtime, terminateProcess: true)
      try? setCloudflareDesiredRunning(desiredBeforeStart, profileID: profileID)
      throw error
    }
  }

  /// Called on the service actor without suspension after the secret read or write.
  private func cloudflareAccessCredential(profileID: String, token: String)
    -> HTTPAccessTokenCredential
  {
    if let existing = cloudflareAccessCredentials[profileID] { return existing }
    let credential = HTTPAccessTokenCredential(token: token)
    cloudflareAccessCredentials[profileID] = credential
    return credential
  }

  private func cloudflaredVersionResult(_ executable: String) async throws -> CommandResult {
    try Task.checkCancellation()
    let runtimeDirectory = directories.runtime
    let launcher = platform.launcher
    let result = try await providerProbeOperations.perform {
      guard try PreparedExecutionContext.current() == nil else {
        throw CloudflareTunnelError.processLaunchFailed("Invalid Named Tunnel launch context.")
      }
      let context = try Self.makeNamedCloudflaredContext(in: runtimeDirectory)
      defer { try? FileManager.default.removeItem(at: context.directory) }
      let environment = context.environment
      return try ExecutionAdministration.$current.withValue(
        .init(mode: .fullAccess, environment: try .init(fullAccessVariables: environment))
      ) {
        try ManagedCommandRunner(launcher: launcher).runIsolated(
          executable: executable, arguments: ["version"], workingDirectory: context.directory,
          environment: environment, timeoutMilliseconds: 5_000, maxOutputBytes: 16_384)
      }
    }
    try Task.checkCancellation()
    guard !result.timedOut, !result.stdoutTruncated, !result.stderrTruncated else {
      throw CloudflareTunnelError.unsupportedCloudflaredVersion(nil)
    }
    return result
  }

  private nonisolated static func makeNamedCloudflaredContext(in runtimeDirectory: URL) throws
    -> CloudflaredLaunchContext
  {
    let directory = runtimeDirectory.appendingPathComponent(
      "cloudflared-" + UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(
      at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    return CloudflaredLaunchContext(directory: directory)
  }

  package func stopCloudflareTunnel(profileID: String) async throws -> CloudflareTunnelStatus {
    if let task = cloudflareStopTasks[profileID] { return try await task.value }
    let starting = cloudflareStartTasks[profileID]
    let task = Task {
      starting?.cancel()
      _ = await starting?.result
      return try await self.performCloudflareStop(profileID: profileID)
    }
    cloudflareStopTasks[profileID] = task
    defer { cloudflareStopTasks.removeValue(forKey: profileID) }
    return try await task.value
  }

  private func performCloudflareStop(profileID: String) async throws -> CloudflareTunnelStatus {
    let profile = try requireCloudflareProfile(profileID)
    guard var runtime = cloudflareRuntimes[profileID] else {
      try setCloudflareDesiredRunning(false, profileID: profileID)
      var status = cloudflareTunnelStatuses().first { $0.profileID == profileID }!
      status.state = .stopped
      return status
    }
    runtime.state = .stopping
    cloudflareRuntimes[profileID] = runtime
    await Self.releaseCloudflareRuntimeResources(runtime, terminateProcess: true)
    cloudflareRuntimes.removeValue(forKey: profileID)
    try setCloudflareDesiredRunning(false, profileID: profileID)
    try recordCloudflareLifecycle(profile: profile, action: "stop", decision: .allowed)
    var status = cloudflareTunnelStatuses().first { $0.profileID == profileID }!
    status.state = .stopped
    return status
  }

  package func cloudflareTunnelLogs(profileID: String, maxBytes: Int = 65_536) throws
    -> CloudflareTunnelLogs
  {
    _ = try requireCloudflareProfile(profileID)
    let stdoutURL = directories.logs.appendingPathComponent("cloudflare-\(profileID).stdout.log")
    let stderrURL = directories.logs.appendingPathComponent("cloudflare-\(profileID).stderr.log")
    let stdout = Self.boundedLog(stdoutURL, maxBytes: maxBytes)
    let stderr = Self.boundedLog(stderrURL, maxBytes: maxBytes)
    return CloudflareTunnelLogs(
      profileID: profileID,
      stdout: stdout.text,
      stderr: stderr.text,
      truncated: stdout.truncated || stderr.truncated
    )
  }

  private func requireCloudflareProfile(_ id: String) throws -> CloudflareTunnelConfiguration {
    guard let profile = try cloudflareTunnelConfigurations().first(where: { $0.id == id }) else {
      throw CloudflareTunnelError.profileNotFound(id)
    }
    return profile
  }

  func beginCloudflareCredentialMutation(profileID: String) async {
    guard cloudflareCredentialMutationWaiters[profileID] != nil else {
      cloudflareCredentialMutationWaiters[profileID] = []
      return
    }
    await withCheckedContinuation {
      cloudflareCredentialMutationWaiters[profileID, default: []].append($0)
    }
  }

  func endCloudflareCredentialMutation(profileID: String) {
    if var waiters = cloudflareCredentialMutationWaiters[profileID], !waiters.isEmpty {
      let next = waiters.removeFirst()
      cloudflareCredentialMutationWaiters[profileID] = waiters
      next.resume()
    } else {
      cloudflareCredentialMutationWaiters.removeValue(forKey: profileID)
    }
  }

  private func restoreCloudflareSecret(
    _ value: String?,
    reference: SecretReference
  ) async {
    if let value {
      try? await setKeychainSecret(value, for: reference)
    } else {
      try? await deleteKeychainSecret(reference)
    }
  }

  private func setCloudflareDesiredRunning(_ running: Bool, profileID: String) throws {
    var identifiers = Set(try desiredCloudflareProfileIDs())
    if running { identifiers.insert(profileID) } else { identifiers.remove(profileID) }
    let data = try JSONEncoder().encode(identifiers.sorted())
    try database.saveRuntimeSetting(
      key: "desired-running-cloudflare-tunnels",
      value: String(decoding: data, as: UTF8.self)
    )
  }

  package func desiredCloudflareProfileIDs() throws -> [String] {
    guard let value = try database.runtimeSetting(key: "desired-running-cloudflare-tunnels")
    else { return [] }
    return try GatewayDatabase.decodeDesiredCloudflareProfileIDs(value)
  }

  private func recordCloudflareLifecycle(
    profile: CloudflareTunnelConfiguration,
    action: String,
    decision: AuditDecision,
    errorCode: String? = nil
  ) throws {
    try database.recordAudit(
      AuditEvent(
        requestID: UUID().uuidString,
        caller: .localApp,
        transport: "control_socket",
        tunnelInstanceID: profile.id,
        tunnelProfileID: profile.tunnelName,
        profileID: profile.gatewayProfile,
        capabilityID: "tunnel.cloudflare.\(action)",
        decision: decision,
        errorCode: errorCode
      )
    )
  }

  private func handleCloudflareProcessExit(
    profileID: String,
    processID: Int32,
    terminationStatus: Int32
  ) async {
    guard var runtime = cloudflareRuntimes[profileID],
      runtime.process?.processIdentifier == processID,
      runtime.state == .running
    else {
      return
    }
    // Keep the externally visible state transitional until sensitive files and
    // runtime resources have been released. Observers must not see `.failed`
    // before cleanup is complete.
    runtime.state = .stopping
    cloudflareRuntimes[profileID] = runtime
    await Self.releaseCloudflareRuntimeResources(runtime, terminateProcess: false)
    guard var current = cloudflareRuntimes[profileID],
      current.process?.processIdentifier == processID,
      current.state == .stopping
    else {
      return
    }
    current.process = nil
    current.origin = nil
    current.tokenFile = nil
    current.launchDirectory = nil
    current.stdoutHandle = nil
    current.stderrHandle = nil
    try? recordCloudflareLifecycle(
      profile: current.profile,
      action: "exit",
      decision: .failed,
      errorCode: "tunnel.cloudflare.process_exited"
    )
    current.state = .failed
    current.lastError = "cloudflared exited unexpectedly with status \(terminationStatus)"
    cloudflareRuntimes[profileID] = current
  }

  private static func secureRandomToken() -> String {
    var generator = SystemRandomNumberGenerator()
    let bytes = (0..<32).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
    return Data(bytes).base64EncodedString()
  }

  private static func safeFileComponent(_ value: String) -> String {
    value.map { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" ? $0 : "_" }
      .reduce(into: "") { $0.append($1) }
  }

  private static func cloudflaredVersionSupportsTokenFile(_ output: String) -> Bool {
    for token in output.split(whereSeparator: { !$0.isNumber && $0 != "." }) {
      let components = token.split(separator: ".", omittingEmptySubsequences: false)
      guard components.count >= 2,
        let year = Int(components[0]),
        let month = Int(components[1])
      else {
        continue
      }
      let patch = components.count > 2 ? Int(components[2]) ?? 0 : 0
      return (year, month, patch) >= (2025, 4, 0)
    }
    return false
  }

  private static func releaseCloudflareRuntimeResources(
    _ runtime: CloudflareRuntimeState,
    terminateProcess: Bool
  ) async {
    runtime.process?.terminationHandler = nil
    if terminateProcess { await runtime.process?.stop() }
    await runtime.origin?.stop()
    try? runtime.stdoutHandle?.close()
    try? runtime.stderrHandle?.close()
    if let tokenFile = runtime.tokenFile {
      try? FileManager.default.removeItem(at: tokenFile)
    }
    if let launchDirectory = runtime.launchDirectory {
      try? FileManager.default.removeItem(at: launchDirectory)
    }
  }

  private static func boundedLog(_ url: URL, maxBytes: Int) -> (text: String, truncated: Bool) {
    guard let data = try? Data(contentsOf: url) else { return ("", false) }
    let truncated = data.count > maxBytes
    let bounded = truncated ? data.suffix(maxBytes) : data[...]
    return (String(decoding: bounded, as: UTF8.self), truncated)
  }

  private static func metricsHealthy(port: Int) async -> Bool {
    guard let url = URL(string: "http://127.0.0.1:\(port)/metrics") else { return false }
    var request = URLRequest(url: url)
    request.timeoutInterval = 2
    do {
      let (_, response) = try await URLSession.shared.data(for: request)
      return (response as? HTTPURLResponse)?.statusCode == 200
    } catch {
      return false
    }
  }
}

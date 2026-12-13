import AppKit
import Combine
import ComputerMCPControlPlane
import ComputerMCPCore
import Foundation

enum LoadState<Value> {
  case idle
  case loading
  case loaded(Value)
  case failed(String)

  mutating func beginRefresh() {
    switch self {
    case .idle, .failed:
      self = .loading
    case .loading, .loaded:
      break
    }
  }

  mutating func failRefresh(with message: String) {
    guard case .loaded = self else {
      self = .failed(message)
      return
    }
  }
}

struct PresentedAppError: Identifiable {
  let id = UUID()
  let title: String
  let message: String
}

struct ProfileConfirmation: Identifiable {
  let profile: ProfileSummary
  let id = UUID()
}

enum RemoteTunnelTransportSelection: Hashable {
  case openAI
  case cloudflare
}

@MainActor
final class ComputerMCPAppModel: ObservableObject {
  static let profileActivationRefresh: Set<AppSection> = [
    .profiles, .projects, .home, .providers, .tunnels,
  ]

  @Published private(set) var currentSection: AppSection = .home
  @Published var selectedTunnelTransport: RemoteTunnelTransportSelection = .openAI {
    didSet {
      // Journey links preselect before entry. Only the picker changes the preference.
      if currentSection == .tunnels { lastManualTunnelTransport = selectedTunnelTransport }
    }
  }
  private var lastManualTunnelTransport: RemoteTunnelTransportSelection = .openAI
  private var previousSections: [AppSection] = []
  private var followingSections: [AppSection] = []

  /// Filtering the sidebar may deselect a row. Only a new destination changes the detail.
  var selectedSection: AppSection? {
    get { currentSection }
    set {
      guard let newValue, newValue != currentSection else { return }
      if newValue == .tunnels {
        switch currentSection {
        case .cloudflare: selectedTunnelTransport = .cloudflare
        case .chatgpt: selectedTunnelTransport = .openAI
        default: selectedTunnelTransport = lastManualTunnelTransport
        }
      }
      previousSections.append(currentSection)
      followingSections.removeAll()
      currentSection = newValue
    }
  }

  var canGoBack: Bool { !previousSections.isEmpty }
  var canGoForward: Bool { !followingSections.isEmpty }

  func goBack() {
    guard let section = previousSections.popLast() else { return }
    followingSections.append(currentSection)
    currentSection = section
  }

  func goForward() {
    guard let section = followingSections.popLast() else { return }
    previousSections.append(currentSection)
    currentSection = section
  }

  @Published var projectRecoveryPath: [ProjectSummary] = []
  @Published private(set) var isPresentingWelcome: Bool
  @Published var pendingProjectRemoval: ProjectSummary?
  @Published var pendingProfileConfirmation: ProfileConfirmation?
  @Published var auditQuery = ""
  @Published var useSystemProxy: Bool {
    didSet { networkPreferences?.useSystemProxy = useSystemProxy }
  }

  @Published private(set) var status: LoadState<AppStatusSnapshot> = .idle
  @Published private(set) var readiness: LoadState<[ProductReadinessSnapshot]> = .idle
  @Published private(set) var localMCPConnection: LoadState<LocalMCPConnectionSummary> = .idle
  @Published private(set) var projects: LoadState<[ProjectSummary]> = .idle
  @Published private(set) var profiles: LoadState<[ProfileSummary]> = .idle
  @Published private(set) var providers: LoadState<[ProviderSummary]> = .idle
  @Published private(set) var openAITunnels: LoadState<[OpenAITunnelSummary]> = .idle
  @Published private(set) var cloudflareTunnels: LoadState<[CloudflareTunnelSummary]> = .idle
  @Published private(set) var audit: LoadState<[AuditEntrySummary]> = .idle
  @Published private(set) var diagnostics: LoadState<DiagnosticsSnapshot> = .idle
  @Published private(set) var openAITunnelLogs: [String: LoadState<OpenAITunnelLogSnapshot>] = [:]
  @Published private(set) var cloudflareTunnelLogs:
    [String: LoadState<CloudflareTunnelLogSnapshot>] = [:]
  @Published private(set) var cliInstallationStatus: EmbeddedCLIInstallationStatus?
  @Published var generatedAccessToken: String?

  @Published private(set) var runningActions: Set<String> = []
  @Published var presentedError: PresentedAppError?
  @Published private(set) var exportedDiagnosticsURL: URL?

  private let controlPlane: any AppControlPlane
  let pluginManagement: PluginManagementModel
  let mcpRegistrations: MCPRegistrationModel
  let clientAccess: ClientAccessModel
  let privacySecurity: PrivacySecurityModel
  let worktreeRecovery: WorktreeRecoveryModel
  let localClients: LocalClientsModel
  let cloudflare: CloudflareSetupModel
  private let networkPreferences: AppNetworkPreferences?
  private let onboardingPreferences: any OnboardingPreferenceStoring
  private let permissionCoach = PermissionCoachWindowController()
  private var didStart = false
  private var maintenanceTask: Task<Void, Never>?
  private var permissionPollingTasks: [String: Task<Void, Never>] = [:]

  init(
    controlPlane: any AppControlPlane,
    cloudflarePreferences: UserDefaults? = nil,
    networkPreferences: AppNetworkPreferences? = nil,
    onboardingPreferences: any OnboardingPreferenceStoring = UserDefaultsOnboardingPreferences()
  ) {
    let privacyService = LivePrivacySecurityService(controlPlane: controlPlane)
    let clientAccess = ClientAccessModel(controlPlane: controlPlane)
    self.privacySecurity = PrivacySecurityModel(service: privacyService, clientAccess: clientAccess)
    self.worktreeRecovery = WorktreeRecoveryModel(service: controlPlane)
    self.controlPlane = controlPlane
    self.pluginManagement = PluginManagementModel(controlPlane: controlPlane)
    self.mcpRegistrations = MCPRegistrationModel(controlPlane: controlPlane)
    self.clientAccess = clientAccess
    self.localClients = LocalClientsModel(controlPlane: controlPlane)
    self.cloudflare = CloudflareSetupModel(
      service: controlPlane, preferences: cloudflarePreferences)
    self.networkPreferences = networkPreferences
    self.useSystemProxy = networkPreferences?.useSystemProxy ?? false
    self.onboardingPreferences = onboardingPreferences
    self.isPresentingWelcome =
      onboardingPreferences.completedVersion < UserDefaultsOnboardingPreferences.currentVersion
    cloudflare.onChange = { [weak self] in
      self?.refresh(.home)
      self?.refresh(.tunnels)
    }
    cloudflare.onNewCredential = { [weak self] token in self?.generatedAccessToken = token }
    privacyService.requestPermission = { [weak self] permission in
      self?.requestPermission(permission)
    }
  }

  func finishWelcome(selecting section: AppSection = .home) {
    onboardingPreferences.markCompleted(version: UserDefaultsOnboardingPreferences.currentVersion)
    selectedSection = section
    isPresentingWelcome = false
  }

  func showWelcome() {
    isPresentingWelcome = true
  }

  var currentServiceState: ServiceState? {
    guard case .loaded(let snapshot) = status else {
      return nil
    }
    return snapshot.serviceState
  }

  var menuBarSystemImage: String {
    switch currentServiceState {
    case .running: "server.rack"
    case .starting, .stopping: "arrow.triangle.2.circlepath"
    case .degraded: "exclamationmark.triangle"
    case .failed: "xmark.octagon"
    case .stopped, .none: "server.rack"
    }
  }

  var menuBarStatusText: String {
    switch status {
    case .idle: AppLocalization.string("Not loaded")
    case .loading: AppLocalization.string("Refreshing")
    case .loaded(let snapshot): snapshot.serviceState.label
    case .failed: AppLocalization.string("Unavailable")
    }
  }

  func start() {
    guard !didStart else {
      return
    }
    didStart = true
    maintenanceTask = Task { [weak self] in
      guard let self else {
        return
      }
      do {
        try await controlPlane.startApplication()
      } catch {
        presentedError = PresentedAppError(
          title: "Unable to start Computer MCP",
          message: AppLocalization.errorDescription(error)
        )
      }
      refreshAll()

      while !Task.isCancelled {
        try? await Task.sleep(for: .seconds(5))
        guard !Task.isCancelled else {
          return
        }
        await controlPlane.maintainApplication()
        refresh(.home)
        refresh(.tunnels)
        await clientAccess.reload()
        await privacySecurity.refresh()
      }
    }
  }

  func prepareForTermination() async {
    permissionCoach.dismiss()
    for task in permissionPollingTasks.values {
      task.cancel()
    }
    permissionPollingTasks.removeAll()
    let task = maintenanceTask
    maintenanceTask = nil
    task?.cancel()
    await task?.value
    await cloudflare.shutdown()
    await controlPlane.stopApplication()
  }

  func refreshAll() {
    // The overview already loads gateway details and the local bridge.
    for section in AppSection.allCases where section != .gatewayDetails && section != .localClients
    {
      refresh(section)
    }
  }

  func refreshCurrentSection() {
    refresh(currentSection)
    // Probes can launch client processes. After an unconfirmed exit, only an explicit
    // refresh may read their settings again.
    if currentSection.showsClientRegistrations {
      Task { await localClients.reload(explicit: true) }
    }
  }

  func refresh(_ section: AppSection) {
    switch section {
    case .home, .gatewayDetails, .localClients:
      Task {
        if currentSection == .home && cloudflare.quick != nil { await cloudflare.refresh() }
        await loadStatus()
        await loadReadiness()
        await loadLocalMCPConnection()
      }
    case .chatgpt, .cloudflare:
      Task {
        if section == .cloudflare && currentSection == .cloudflare { await cloudflare.refresh() }
        await loadReadiness()
        await loadProviders()
        await loadOpenAITunnels()
        await loadCloudflareTunnels()
      }
    case .general:
      break
    case .projects:
      Task { await loadProjects() }
    case .profiles:
      Task {
        await clientAccess.reload()
        await loadProfiles()
        await loadProjects()
      }
    case .providers:
      Task { await loadProviders() }
    case .plugins:
      Task { await pluginManagement.reload() }
    case .tunnels:
      Task {
        await loadOpenAITunnels()
        await loadCloudflareTunnels()
      }
    case .permissions:
      Task {
        await privacySecurity.refresh()
      }
    case .audit:
      Task { await loadAudit() }
    case .diagnostics:
      Task { await loadDiagnostics() }
    }
  }

  func isActionRunning(_ key: String) -> Bool {
    runningActions.contains(key)
  }

  func startGateway() {
    performAction(key: "gateway.start", title: "Unable to start gateway", refresh: [.home]) {
      try await self.controlPlane.startGateway()
    }
  }

  func stopGateway() {
    performAction(key: "gateway.stop", title: "Unable to stop gateway", refresh: [.home]) {
      try await self.controlPlane.stopGateway()
    }
  }

  func setLaunchAtLoginEnabled(_ enabled: Bool) {
    performAction(
      key: "launch-at-login",
      title: "Unable to update launch at login",
      refresh: [.home, .diagnostics]
    ) {
      try await self.controlPlane.setLaunchAtLoginEnabled(enabled)
    }
  }

  func addProject(at url: URL) {
    performAction(
      key: "project.add",
      title: "Unable to register project",
      refresh: [.projects, .home]
    ) {
      try await self.controlPlane.registerProject(at: url)
    }
  }

  func repairProject(id: String, at url: URL) {
    performAction(
      key: "project.repair.\(id)", title: "Unable to repair project",
      refresh: [.projects, .home, .profiles]
    ) {
      try await self.controlPlane.repairProject(id: id, at: url)
    }
  }

  func requestProjectRemoval(_ project: ProjectSummary) {
    pendingProjectRemoval = project
  }

  func removeProject(id: String) {
    performAction(
      key: "project.remove.\(id)",
      title: "Unable to remove project",
      refresh: [.projects, .home]
    ) {
      try await self.controlPlane.removeProject(id: id)
    }
  }

  func setProjectAccess(_ access: ProjectAccess, project: ProjectSummary) {
    performAction(
      key: "project.access.\(project.id)", title: "Unable to update project access",
      refresh: [.projects, .profiles, .home]
    ) {
      try await self.controlPlane.setProjectAccess(
        access, projectID: project.id, profileID: project.activeProfileID,
        expectedProfileRevision: project.profileRevision,
        expectedPermissionRevision: project.permissionRevision)
    }
  }

  func activateProfile(id: String) {
    performAction(
      key: "profile.activate.\(id)",
      title: "Unable to activate profile",
      refresh: Self.profileActivationRefresh
    ) {
      try await self.controlPlane.activateProfile(id: id)
    }
  }

  func requestProfileActivation(_ profile: ProfileSummary) {
    if profile.riskLevel == .low {
      activateProfile(id: profile.id)
    } else {
      pendingProfileConfirmation = ProfileConfirmation(profile: profile)
    }
  }

  func showPrivacySecurity(for profileID: GatewayProfileID) {
    privacySecurity.path = [.principal(profileID.rawValue)]
    selectedSection = .permissions
  }

  func startProvider(id: String) {
    performAction(
      key: "provider.start.\(id)",
      title: "Unable to start provider",
      refresh: [.providers, .home]
    ) {
      try await self.controlPlane.startProvider(id: id)
    }
  }

  func stopProvider(id: String) {
    performAction(
      key: "provider.stop.\(id)",
      title: "Unable to stop provider",
      refresh: [.providers, .home]
    ) {
      try await self.controlPlane.stopProvider(id: id)
    }
  }

  func doctorProvider(id: String) {
    performAction(
      key: "provider.doctor.\(id)",
      title: "Provider diagnostics failed",
      refresh: [.providers, .diagnostics]
    ) {
      try await self.controlPlane.doctorProvider(id: id)
    }
  }

  func startOpenAITunnel(id: String) {
    performAction(
      key: "tunnel.start.\(id)",
      title: "Unable to start tunnel",
      refresh: [.tunnels, .home, .chatgpt]
    ) {
      try await self.controlPlane.startOpenAITunnel(id: id)
    }
  }

  func stopOpenAITunnel(id: String) {
    performAction(
      key: "tunnel.stop.\(id)",
      title: "Unable to stop tunnel",
      refresh: [.tunnels, .home, .chatgpt]
    ) {
      try await self.controlPlane.stopOpenAITunnel(id: id)
    }
  }

  func reconnectOpenAITunnel(id: String) {
    performAction(
      key: "tunnel.reconnect.\(id)",
      title: "Unable to reconnect tunnel",
      refresh: [.tunnels, .home, .chatgpt]
    ) {
      try await self.controlPlane.reconnectOpenAITunnel(id: id)
    }
  }

  func loadOpenAITunnelLogs(id: String) {
    openAITunnelLogs[id] = .loading
    Task {
      do {
        openAITunnelLogs[id] = .loaded(try await controlPlane.fetchOpenAITunnelLogs(id: id))
      } catch {
        openAITunnelLogs[id] = .failed(AppLocalization.errorDescription(error))
      }
    }
  }

  func doctorOpenAITunnel(id: String) {
    performAction(
      key: "tunnel.doctor.\(id)",
      title: "OpenAI Tunnel diagnostics failed",
      refresh: [.tunnels, .diagnostics]
    ) {
      try await self.controlPlane.doctorOpenAITunnel(id: id)
    }
  }

  func provisionOpenAITunnel(id: String) {
    performAction(
      key: "tunnel.provision.\(id)",
      title: "Unable to provision tunnel",
      refresh: [.tunnels, .diagnostics]
    ) {
      try await self.controlPlane.provisionOpenAITunnel(id: id)
    }
  }

  func saveOpenAITunnelConfiguration(_ draft: OpenAITunnelConfigurationDraft) {
    performAction(
      key: "tunnel.save.\(draft.id)",
      title: "Unable to save tunnel",
      refresh: [.tunnels, .diagnostics]
    ) {
      try await self.controlPlane.saveOpenAITunnelConfiguration(draft)
    }
  }

  func deleteOpenAITunnel(id: String) {
    performAction(
      key: "tunnel.delete.\(id)",
      title: "Unable to delete tunnel",
      refresh: [.tunnels, .home, .chatgpt, .diagnostics]
    ) {
      try await self.controlPlane.deleteOpenAITunnel(id: id)
    }
  }

  func startCloudflareTunnel(id: String) {
    performAction(
      key: "cloudflare.start.\(id)",
      title: "Unable to start Cloudflare Tunnel",
      refresh: [.tunnels, .home, .cloudflare]
    ) {
      try await self.controlPlane.startCloudflareTunnel(id: id)
    }
  }

  func stopCloudflareTunnel(id: String) {
    performAction(
      key: "cloudflare.stop.\(id)",
      title: "Unable to stop Cloudflare Tunnel",
      refresh: [.tunnels, .home, .cloudflare]
    ) {
      try await self.controlPlane.stopCloudflareTunnel(id: id)
    }
  }

  func doctorCloudflareTunnel(id: String) {
    performAction(
      key: "cloudflare.doctor.\(id)",
      title: "Cloudflare Tunnel diagnostics failed",
      refresh: [.tunnels, .diagnostics]
    ) {
      try await self.controlPlane.doctorCloudflareTunnel(id: id)
    }
  }

  func loadCloudflareTunnelLogs(id: String) {
    cloudflareTunnelLogs[id] = .loading
    Task {
      do {
        cloudflareTunnelLogs[id] = .loaded(
          try await controlPlane.fetchCloudflareTunnelLogs(id: id)
        )
      } catch {
        cloudflareTunnelLogs[id] = .failed(AppLocalization.errorDescription(error))
      }
    }
  }

  func saveCloudflareTunnelConfiguration(_ draft: CloudflareTunnelConfigurationDraft) {
    performAction(
      key: "cloudflare.save.\(draft.id)",
      title: "Unable to save Cloudflare Tunnel",
      refresh: [.tunnels, .diagnostics]
    ) {
      self.generatedAccessToken = try await self.controlPlane
        .saveCloudflareTunnelConfiguration(draft)
    }
  }

  func deleteCloudflareTunnel(id: String) {
    performAction(
      key: "cloudflare.delete.\(id)",
      title: "Unable to delete Cloudflare Tunnel",
      refresh: [.tunnels, .home, .cloudflare, .diagnostics]
    ) {
      try await self.controlPlane.deleteCloudflareTunnel(id: id)
    }
  }

  func installCommandLineTool() {
    performAction(
      key: "cli.install",
      title: "Unable to install command line tool",
      refresh: [.home]
    ) {
      self.cliInstallationStatus = try await self.controlPlane.installCommandLineTool()
    }
  }

  /// Publishes against the manifest the editor opened; a newer manifest refuses the save.
  func saveManifest(_ content: String, expectedDigest: String) {
    performAction(
      key: "manifest.save",
      title: "Unable to activate manifest",
      refresh: [.diagnostics, .home, .profiles, .providers, .tunnels]
    ) {
      try await self.controlPlane.saveManifest(content, expectedDigest: expectedDigest)
    }
  }

  func rollbackManifest(to revisionID: String) {
    performAction(
      key: "manifest.rollback.\(revisionID)",
      title: "Unable to roll back manifest",
      refresh: [.diagnostics, .home, .profiles, .providers, .tunnels]
    ) {
      try await self.controlPlane.rollbackManifest(to: revisionID)
    }
  }

  func exportDiagnostics(to destination: URL) {
    performAction(
      key: "diagnostics.export",
      title: "Unable to export diagnostics",
      refresh: []
    ) {
      try await self.controlPlane.exportDiagnostics(to: destination)
      self.exportedDiagnosticsURL = destination
    }
  }

  func openPermissionSettings(_ permission: PermissionSummary) {
    guard let url = permission.settingsURL else {
      presentedError = PresentedAppError(
        title: "Settings link unavailable",
        message: "This permission does not provide a System Settings deep link."
      )
      return
    }
    guard NSWorkspace.shared.open(url) else {
      presentedError = PresentedAppError(
        title: "Unable to open System Settings",
        message: url.absoluteString
      )
      return
    }
  }

  func requestPermission(_ permission: PermissionSummary) {
    let actionKey = "permission.request.\(permission.id)"
    guard !runningActions.contains(actionKey) else {
      return
    }
    runningActions.insert(actionKey)
    permissionPollingTasks[permission.id]?.cancel()

    Task {
      defer {
        runningActions.remove(actionKey)
      }
      do {
        let outcome = try await controlPlane.requestPermission(id: permission.id)
        refresh(.permissions)
        guard outcome.state != .granted else {
          permissionCoach.dismiss()
          return
        }

        openPermissionSettings(permission)
        try? await Task.sleep(for: .milliseconds(700))
        permissionCoach.show(permission: permission)
        startPermissionPolling(permissionID: permission.id)
      } catch {
        presentedError = PresentedAppError(
          title: AppLocalization.formatted(
            "Unable to request %@",
            AppLocalization.string(permission.displayName)
          ),
          message: AppLocalization.errorDescription(error)
        )
      }
    }
  }

  func revealProject(_ project: ProjectSummary) {
    NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: project.path)
  }

  private func loadStatus() async {
    status.beginRefresh()
    do {
      status = .loaded(try await controlPlane.fetchStatus())
      cliInstallationStatus = try? await controlPlane.commandLineToolStatus()
    } catch {
      status.failRefresh(with: AppLocalization.errorDescription(error))
    }
  }

  private func loadReadiness() async {
    readiness.beginRefresh()
    do {
      readiness = .loaded(try await controlPlane.fetchReadiness())
    } catch {
      readiness.failRefresh(with: AppLocalization.errorDescription(error))
    }
  }

  private func loadLocalMCPConnection() async {
    localMCPConnection.beginRefresh()
    do {
      localMCPConnection = .loaded(try await controlPlane.localMCPConnection())
    } catch {
      localMCPConnection.failRefresh(with: AppLocalization.errorDescription(error))
    }
  }

  private func loadProjects() async {
    projects.beginRefresh()
    do {
      projects = .loaded(try await controlPlane.fetchProjects())
    } catch {
      projects.failRefresh(with: AppLocalization.errorDescription(error))
    }
  }

  private func loadProfiles() async {
    profiles.beginRefresh()
    do {
      profiles = .loaded(try await controlPlane.fetchProfiles())
    } catch {
      profiles.failRefresh(with: AppLocalization.errorDescription(error))
    }
  }

  private func loadProviders() async {
    providers.beginRefresh()
    do {
      providers = .loaded(try await controlPlane.fetchProviders())
    } catch {
      providers.failRefresh(with: AppLocalization.errorDescription(error))
    }
  }

  private func loadOpenAITunnels() async {
    openAITunnels.beginRefresh()
    do {
      openAITunnels = .loaded(try await controlPlane.fetchOpenAITunnels())
    } catch {
      openAITunnels.failRefresh(with: AppLocalization.errorDescription(error))
    }
  }

  private func loadCloudflareTunnels() async {
    cloudflareTunnels.beginRefresh()
    do {
      cloudflareTunnels = .loaded(try await controlPlane.fetchCloudflareTunnels())
    } catch {
      cloudflareTunnels.failRefresh(with: AppLocalization.errorDescription(error))
    }
  }

  private func startPermissionPolling(permissionID: String) {
    permissionPollingTasks[permissionID]?.cancel()
    permissionPollingTasks[permissionID] = Task { [weak self] in
      guard let self else {
        return
      }
      defer {
        permissionPollingTasks.removeValue(forKey: permissionID)
      }

      for _ in 0..<90 {
        guard !Task.isCancelled else {
          return
        }
        try? await Task.sleep(for: .seconds(1))
        guard !Task.isCancelled else {
          return
        }
        guard
          let permission = try? await controlPlane.fetchPermissions().first(
            where: { $0.id == permissionID }
          )
        else {
          continue
        }
        if permission.state == .granted {
          permissionCoach.dismiss()
          refresh(.permissions)
          return
        }
      }
    }
  }

  private func loadAudit() async {
    audit.beginRefresh()
    do {
      audit = .loaded(try await controlPlane.fetchAudit())
    } catch {
      audit.failRefresh(with: AppLocalization.errorDescription(error))
    }
  }

  private func loadDiagnostics() async {
    diagnostics.beginRefresh()
    do {
      diagnostics = .loaded(try await controlPlane.fetchDiagnostics())
    } catch {
      diagnostics.failRefresh(with: AppLocalization.errorDescription(error))
    }
  }

  private func performAction(
    key: String,
    title: String,
    refresh sections: Set<AppSection>,
    operation: @escaping @MainActor () async throws -> Void
  ) {
    guard !runningActions.contains(key) else {
      return
    }
    runningActions.insert(key)
    Task {
      defer {
        runningActions.remove(key)
      }
      do {
        try await operation()
        for section in sections {
          refresh(section)
        }
      } catch {
        presentedError = PresentedAppError(
          title: title, message: AppLocalization.errorDescription(error))
      }
    }
  }
}

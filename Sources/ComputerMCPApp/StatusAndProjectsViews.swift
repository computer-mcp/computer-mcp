import AppKit
import ComputerMCPControlPlane
import SwiftUI

struct HomeView: View {
  @EnvironmentObject private var model: ComputerMCPAppModel
  @Environment(\.locale) private var locale
  @ObservedObject var localClients: LocalClientsModel

  var body: some View {
    SettingsPage(refresh: model.refreshCurrentSection) {
      SettingsGroup {
        SettingsHero(title: "Computer MCP") {
          AppIdentityIcon()
        } detail: {
          gatewayStatus
        }
      }

      SettingsGroup {
        SettingsRow(
          "Gateway service", detail: "Let authorized clients use tools on this Mac.",
          icon: SettingsIcon(systemImage: "server.rack", color: .gray)
        ) {
          GatewayAction()
        }
        if case .loaded(let snapshot) = model.status {
          launchAtLogin(snapshot.launchAtLogin)
        } else if case .failed(let message) = model.status {
          LabeledContent {
            Button("Retry") { model.refresh(.home) }
          } label: {
            Text(verbatim: message).foregroundStyle(.secondary)
          }
        }
      }

      SettingsGroup("Connections") {
        SettingsLink(.localClients, detail: localClientNames, value: localClientSummary)
        SettingsLink(
          .chatgpt, detail: "OpenAI Secure MCP Tunnel", value: connectionStatus(.chatgpt))
        SettingsLink(
          .cloudflare, detail: "Claude, Gemini, and other remote clients",
          value: connectionStatus(.cloudflare))
      }

      SettingsGroup("Management") {
        SettingsLink(.profiles)
        SettingsLink(
          .gatewayDetails,
          value: AppLocalization.string("Version and runtime information", locale: locale)
        )
      }
    }
  }

  private var gatewayStatus: some View {
    HStack(spacing: 6) {
      Circle()
        .fill(model.currentServiceState?.color ?? .secondary)
        .frame(width: 7, height: 7)
        .accessibilityHidden(true)
      AppLocalization.verbatimText(
        AppLocalization.formatted(
          "Gateway %@", locale: locale,
          AppLocalization.string(model.menuBarStatusText, locale: locale))
      )
    }
    .font(.callout.weight(.medium))
    .accessibilityIdentifier("home.gateway.status")
  }

  private func launchAtLogin(_ state: LoginItemState) -> some View {
    SettingsRow("Launch at login", icon: SettingsIcon(systemImage: "power", color: .green)) {
      if state == .requiresApproval || state == .unavailable {
        AppLocalization.verbatimText(AppLocalization.string(state.label, locale: locale))
          .font(.callout)
          .foregroundStyle(state == .requiresApproval ? Color.orange : Color.secondary)
      }
      Toggle(
        "Launch at login",
        isOn: Binding(
          get: { state == .enabled },
          set: { model.setLaunchAtLoginEnabled($0) }
        )
      )
      .toggleStyle(.switch)
      .labelsHidden()
      .disabled(state == .unavailable || model.isActionRunning("launch-at-login"))
      .accessibilityIdentifier("home.launch-at-login")
    }
  }

  private var localClientNames: String {
    let names = RegistrationClient.allCases.map {
      AppLocalization.string($0.displayName, locale: locale)
    }
    return names.formatted(.list(type: .and).locale(locale))
  }

  private var localClientSummary: String {
    if !localClients.uncertainClients.isEmpty {
      return AppLocalization.string("Result unknown", locale: locale)
    }
    if localClients.loadError != nil {
      return AppLocalization.string("Unavailable", locale: locale)
    }
    let statuses = localClients.statuses
    if statuses.isEmpty || localClients.callInFlight {
      return AppLocalization.string("Checking…", locale: locale)
    }
    if statuses.contains(where: { $0.state == .unreadable || $0.state == .different }) {
      return AppLocalization.string("Needs attention", locale: locale)
    }
    let count = statuses.filter { $0.state == .registered }.count
    return count == 0
      ? AppLocalization.string("Not configured", locale: locale)
      : AppLocalization.formatted("%@ configured", locale: locale, String(count))
  }

  private func connectionStatus(_ journey: ProductJourney) -> String {
    if journey == .cloudflare,
      let quick = model.cloudflare.endpoints.first(where: { $0.temporary })
    {
      return AppLocalization.string(
        quick.verification == nil ? "Waiting for a tool call" : "Connected", locale: locale)
    }
    switch model.readiness {
    case .idle, .loading: return AppLocalization.string("Checking…", locale: locale)
    case .failed: return AppLocalization.string("Unavailable", locale: locale)
    case .loaded(let snapshots):
      guard let status = snapshots.first(where: { $0.journey == journey })?.status else {
        return AppLocalization.string("Unavailable", locale: locale)
      }
      return AppLocalization.string(
        status == .verified ? "Connected" : status.label, locale: locale)
    }
  }
}

struct GatewayAction: View {
  @EnvironmentObject private var model: ComputerMCPAppModel

  var body: some View {
    Group {
      if model.isActionRunning("gateway.start") || model.isActionRunning("gateway.stop")
        || model.currentServiceState == .starting || model.currentServiceState == .stopping
      {
        ProgressView().controlSize(.small).accessibilityLabel("Gateway state changing")
      } else {
        switch model.status {
        case .idle, .loading:
          ProgressView().controlSize(.small).accessibilityLabel("Loading gateway status")
        case .loaded(let snapshot)
        where snapshot.serviceState == .running || snapshot.serviceState == .degraded:
          Button("Stop", action: model.stopGateway)
            .accessibilityLabel("Stop Gateway")
        case .failed, .loaded:
          Button("Start", action: model.startGateway)
            .accessibilityLabel("Start Gateway")
        }
      }
    }
    .buttonStyle(.bordered)
    .buttonBorderShape(.capsule)
  }
}

struct GatewayDetailsView: View {
  @EnvironmentObject private var model: ComputerMCPAppModel

  var body: some View {
    SettingsPage(refresh: model.refreshCurrentSection) {
      switch model.status {
      case .idle, .loading:
        LoadingProjectView(title: "Loading gateway status")
      case .failed(let message):
        FailedProjectView(message: message) { model.refresh(.gatewayDetails) }
      case .loaded(let snapshot):
        gateway(snapshot)
        localDataPlane(snapshot)
      }
      CommandLineToolGroup()
      recommendation
      SettingsGroup {
        SettingsLink(.diagnostics, detail: "Runtime checks and redacted support bundle")
        Button {
          model.showWelcome()
        } label: {
          Label("Show Welcome", systemImage: "macwindow")
        }
      }
    }
  }

  private func gateway(_ snapshot: AppStatusSnapshot) -> some View {
    SettingsGroup("Gateway") {
      LabeledContent("State") {
        StateBadge(
          text: snapshot.serviceState.label,
          color: snapshot.serviceState.color,
          systemImage: snapshot.serviceState.systemImage
        )
      }
      LabeledContent("Version", value: snapshot.version)
      if let profile = snapshot.activeProfileName {
        LabeledContent("Active profile", value: AppLocalization.string(profile))
      }
      if let startedAt = snapshot.startedAt {
        LabeledContent("Started", value: DateFormatter.computerMCPDateTime.string(from: startedAt))
      }
      if let processIdentifier = snapshot.processIdentifier {
        LabeledContent("Process ID", value: String(processIdentifier))
      }
      if let lastError = snapshot.lastError {
        LabeledContent("Last error") {
          Text(verbatim: AppLocalization.errorDescription(lastError))
            .foregroundStyle(.red)
            .textSelection(.enabled)
        }
      }
    }
  }

  private func localDataPlane(_ snapshot: AppStatusSnapshot) -> some View {
    SettingsGroup("Local data plane") {
      LabeledContent("Projects", value: String(snapshot.activeProjectCount))
      LabeledContent(
        "Providers",
        value: AppLocalization.formatted(
          "%@ of %@ running",
          String(snapshot.runningProviderCount),
          String(snapshot.providerCount)
        )
      )
      LabeledContent("Tunnels", value: String(snapshot.runningTunnelCount))
      if let socketPath = snapshot.socketPath {
        LabeledContent("Socket") {
          Text(verbatim: socketPath)
            .font(.system(.callout, design: .monospaced))
            .textSelection(.enabled)
        }
      }
    }
  }

  private var recommendation: some View {
    SettingsGroup("Next step") {
      if let recommendation = nextRecommendation {
        SettingsRow(recommendation.title, detail: recommendation.detail) {
          Button(
            AppLocalization.string(recommendation.buttonLabel), action: recommendation.action)
        }
      } else {
        Label("All configured connections are healthy.", systemImage: "checkmark.seal.fill")
          .foregroundStyle(.green)
      }
    }
  }

  private var nextRecommendation: HomeRecommendation? {
    guard case .loaded(let snapshots) = model.readiness else {
      return HomeRecommendation(
        title: "Check connection health",
        detail: "Refresh the App, gateway, and configured transports.",
        buttonLabel: "Refresh",
        action: { model.refresh(.home) }
      )
    }

    if let local = snapshots.first(where: { $0.journey == .local }),
      local.status != .ready,
      local.status != .verified
    {
      if local.checks.contains(where: { $0.id == "gateway.running" && $0.status == .fail }) {
        return HomeRecommendation(
          title: "Start the gateway",
          detail: "The local MCP bridge and remote transports depend on the App-owned gateway.",
          buttonLabel: "Start",
          action: { model.startGateway() }
        )
      }
      if local.checks.contains(where: { $0.id == "local.cli" && $0.status == .fail }) {
        return HomeRecommendation(
          title: "Install the App-owned CLI",
          detail: "Install the signed embedded bridge before registering a local MCP client.",
          buttonLabel: "Install",
          action: { model.installCommandLineTool() }
        )
      }
      return HomeRecommendation(
        title: local.nextAction?.label ?? "Finish local MCP setup",
        detail: "Prepare the App-owned CLI bridge for local MCP clients.",
        buttonLabel: "Review",
        action: {
          model.selectedSection = .localClients
          model.refresh(.localClients)
        }
      )
    }

    if let remote = snapshots.first(where: {
      $0.journey != .local && $0.status != .verified && $0.status != .notConfigured
    }) {
      let target: AppSection = remote.journey == .chatgpt ? .chatgpt : .cloudflare
      return HomeRecommendation(
        title: remote.nextAction?.label ?? "Verify the remote connection",
        detail: AppLocalization.formatted(
          "Continue the %@ connection from its dedicated setup page.",
          target.title
        ),
        buttonLabel: "Continue",
        action: { model.selectedSection = target }
      )
    }

    if let remote = snapshots.first(where: { $0.journey != .local && $0.status == .notConfigured })
    {
      let isChatGPT = remote.journey == .chatgpt
      return HomeRecommendation(
        title: "Choose a remote connection when you need one",
        detail: "ChatGPT and Cloudflare each have a complete guided setup page.",
        buttonLabel: isChatGPT ? "Connect ChatGPT" : "Connect through Cloudflare",
        action: { model.selectedSection = isChatGPT ? .chatgpt : .cloudflare }
      )
    }
    return nil
  }
}

private struct HomeRecommendation {
  let title: String
  let detail: String
  let buttonLabel: String
  let action: () -> Void
}

struct CommandLineToolGroup: View {
  @EnvironmentObject private var model: ComputerMCPAppModel

  var body: some View {
    SettingsGroup("Command line tool") {
      if let cli = model.cliInstallationStatus {
        LabeledContent {
          Text(verbatim: cli.state.localizedLabel)
        } label: {
          Text(verbatim: (cli.destination as NSString).abbreviatingWithTildeInPath)
            .font(.system(.callout, design: .monospaced))
            .textSelection(.enabled)
        }
        if !cli.destinationDirectoryIsOnPath {
          Label(
            "Add ~/.local/bin to PATH to invoke computer-mcp by name.",
            systemImage: "exclamationmark.triangle"
          )
          .foregroundStyle(.orange)
        }
      }
      Button {
        model.installCommandLineTool()
      } label: {
        Label("Install Command Line Tool", systemImage: "terminal")
      }
      .disabled(model.isActionRunning("cli.install"))
    }
  }
}

struct ProjectsView: View {
  @EnvironmentObject private var model: ComputerMCPAppModel

  var body: some View {
    NavigationStack(path: $model.projectRecoveryPath) {
      projectsPage
        .navigationDestination(for: ProjectSummary.self) { project in
          WorktreeStorageView(model: model.worktreeRecovery, project: project)
            .task { await model.worktreeRecovery.refresh() }
        }
    }
    .onDisappear { model.projectRecoveryPath.removeAll() }
  }

  private var projectsPage: some View {
    SettingsPage(refresh: model.refreshCurrentSection) {
      SettingsGroup {
        SettingsRow(
          "Projects", detail: "Folder grants and persistent bookmark health",
          icon: SettingsIcon(.projects, size: 38)
        ) {
          Button {
            presentProjectPicker()
          } label: {
            Label("Add", systemImage: "plus")
          }
          .buttonStyle(.borderedProminent)
          .buttonBorderShape(.capsule)
          .accessibilityIdentifier("project.add")
          .disabled(model.isActionRunning("project.add"))
        }
      }

      switch model.projects {
      case .idle, .loading:
        LoadingProjectView(title: "Loading projects")
      case .failed(let message):
        FailedProjectView(message: message) { model.refresh(.projects) }
      case .loaded(let projects) where projects.isEmpty:
        EmptyProjectView(
          title: "No registered projects",
          detail: "Add a folder to create a persistent local project grant.",
          systemImage: "folder.badge.plus"
        )
      case .loaded(let projects):
        ForEach(projects) { project in
          ProjectRow(project: project) { presentProjectPicker(repairing: project) }
        }
      }
    }
    .alert(item: $model.pendingProjectRemoval) { project in
      Alert(
        title: AppLocalization.verbatimText(
          AppLocalization.formatted("Remove %@?", project.displayName)
        ),
        message: Text(
          "This removes the local project grant. It does not delete the folder or its contents."
        ),
        primaryButton: .destructive(Text("Remove")) {
          model.removeProject(id: project.id)
        },
        secondaryButton: .cancel()
      )
    }
  }

  private func presentProjectPicker(repairing project: ProjectSummary? = nil) {
    let panel = ProjectOpenPanelFactory.make(repairing: project)

    let completion: (NSApplication.ModalResponse) -> Void = { response in
      guard response == .OK, let url = panel.url else {
        return
      }
      Task { @MainActor in
        if let project {
          model.repairProject(id: project.id, at: url)
        } else {
          model.addProject(at: url)
        }
      }
    }

    if let window = NSApplication.shared.keyWindow ?? NSApplication.shared.mainWindow {
      panel.beginSheetModal(for: window, completionHandler: completion)
    } else {
      panel.begin(completionHandler: completion)
    }
  }
}

@MainActor
enum ProjectOpenPanelFactory {
  static func make(repairing project: ProjectSummary? = nil) -> NSOpenPanel {
    let panel = NSOpenPanel()
    if let project {
      panel.title = AppLocalization.string("Repair Project")
      panel.message = AppLocalization.formatted(
        "Choose the folder for %@. Existing project permissions will apply to this folder.",
        project.displayName)
      panel.prompt = AppLocalization.string("Use Folder")
      panel.directoryURL = URL(fileURLWithPath: project.path).deletingLastPathComponent()
    } else {
      panel.title = AppLocalization.string("Add Project")
      panel.message = AppLocalization.string(
        "Add a folder to create a persistent local project grant.")
      panel.prompt = AppLocalization.string("Add")
      panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser
    }
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.canCreateDirectories = true
    panel.allowsMultipleSelection = false
    panel.resolvesAliases = true
    return panel
  }
}

private struct ProjectRow: View {
  @EnvironmentObject private var model: ComputerMCPAppModel
  @Environment(\.locale) private var locale
  @Environment(\.localizationResources) private var resources

  let project: ProjectSummary
  let repair: () -> Void

  var body: some View {
    SettingsGroup {
      HStack(spacing: 10) {
        SettingsIcon(
          systemImage: project.effectiveAccess.isGranted ? "folder.fill" : "folder",
          color: project.effectiveAccess.isGranted ? .cyan : .gray, size: 30)
        VStack(alignment: .leading, spacing: 3) {
          HStack(spacing: 8) {
            NavigationLink(value: project) {
              HStack(spacing: 5) {
                Text(verbatim: project.displayName).fontWeight(.medium)
                Image(systemName: "chevron.forward")
                  .font(.caption)
                  .foregroundStyle(.secondary)
                  .accessibilityHidden(true)
              }
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("project.\(project.id).worktrees")
            .accessibilityHint(
              AppLocalization.string(
                "entry.projects.section_title", locale: locale, resources: resources))
            StateBadge(text: project.health.label, color: project.health.color)
          }
          Text(verbatim: project.path)
            .font(.system(.caption, design: .monospaced))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.middle)
            .help(project.path)
          if let lastResolvedAt = project.lastResolvedAt {
            AppLocalization.verbatimText(
              AppLocalization.formatted(
                "Resolved %@", locale: locale, bundle: resources,
                lastResolvedAt.formatted(
                  Date.RelativeFormatStyle(presentation: .named, locale: locale))
              )
            )
            .font(.caption)
            .foregroundStyle(.secondary)
          }
          if let detail = project.healthDetail {
            AppLocalization.verbatimText(detail)
              .font(.caption)
              .foregroundStyle(.secondary)
              .textSelection(.enabled)
          }
        }
        Spacer(minLength: 0)
        projectActions
      }
      access
    }
  }

  private var access: some View {
    let title = AppLocalization.formatted("Access for %@", project.activeProfileID)
    return HStack {
      VStack(alignment: .leading, spacing: 3) {
        Text(verbatim: title)
        AppLocalization.verbatimText(
          AppLocalization.formatted("Effective access: %@", project.effectiveAccess.localizedTitle)
        )
        .font(.callout).foregroundStyle(.secondary)
        AppLocalization.verbatimText(
          AppLocalization.formatted(
            "Profile revision: %@ · Permission revision: %@",
            String(project.profileRevision), String(project.permissionRevision))
        )
        .font(.caption).foregroundStyle(.secondary)
      }
      Spacer()
      Picker(
        title,
        selection: Binding(
          get: { project.access },
          set: { model.setProjectAccess($0, project: project) })
      ) {
        ForEach(ProjectAccess.allCases, id: \.self) { access in
          Text(verbatim: access.localizedTitle).tag(access)
        }
      }
      .labelsHidden()
      .fixedSize()
      .accessibilityIdentifier("project.\(project.id).access")
      .disabled(model.isActionRunning("project.access.\(project.id)"))
      .help(
        Text(
          "Ask uses the profile's default project rule. A wildcard rule still applies.",
          bundle: AppLocalization.resourceBundle))
    }
  }

  private var projectActions: some View {
    HStack(spacing: 10) {
      Button("Repair…", action: repair)
        .buttonStyle(.bordered)
        .disabled(model.isActionRunning("project.repair.\(project.id)"))
        .accessibilityIdentifier("project.\(project.id).repair")
        .accessibilityLabel("Repair \(project.displayName)")

      Button {
        model.revealProject(project)
      } label: {
        Image(systemName: "arrow.right.circle")
      }
      .buttonStyle(.borderless)
      .help("Show in Finder")
      .accessibilityLabel("Show \(project.displayName) in Finder")

      Button(role: .destructive) {
        model.requestProjectRemoval(project)
      } label: {
        Image(systemName: "trash")
      }
      .buttonStyle(.borderless)
      .disabled(model.isActionRunning("project.remove.\(project.id)"))
      .help("Remove project grant")
      .accessibilityLabel("Remove \(project.displayName)")
    }
  }
}

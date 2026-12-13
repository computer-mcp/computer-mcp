import ComputerMCPControlPlane
import SwiftUI

struct AppShellView: View {
  @EnvironmentObject private var model: ComputerMCPAppModel

  var body: some View {
    NavigationSplitView {
      SettingsSidebar()
        .navigationSplitViewColumnWidth(min: 190, ideal: 220, max: 260)
    } detail: {
      detail
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .controlBackgroundColor))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("page.\(model.currentSection.rawValue)")
        .navigationTitle(AppLocalization.text(model.currentSection.titleKey))
        .toolbar { SettingsToolbar(model: model, privacy: model.privacySecurity) }
    }
    // Both pages display the same registration snapshot. Switching between them should
    // not start a second round of client processes.
    .task(id: model.currentSection.showsClientRegistrations) {
      if model.currentSection.showsClientRegistrations, model.localClients.review == nil {
        await model.localClients.reload()
      }
    }
    .sheet(
      isPresented: Binding(
        get: { model.isPresentingWelcome },
        set: { if !$0 && model.isPresentingWelcome { model.finishWelcome() } }
      )
    ) {
      WelcomeView()
        .environmentObject(model)
    }
    .alert(item: $model.presentedError) { error in
      Alert(
        title: Text(verbatim: AppLocalization.string(error.title)),
        message: Text(verbatim: AppLocalization.errorDescription(error.message)),
        dismissButton: .default(Text("OK"))
      )
    }
  }

  @ViewBuilder
  private var detail: some View {
    switch model.currentSection {
    case .home:
      HomeView(localClients: model.localClients)
    case .gatewayDetails:
      GatewayDetailsView()
    case .localClients:
      LocalClientsView(model: model.localClients)
    case .chatgpt:
      JourneyView(journey: .chatgpt)
    case .cloudflare:
      JourneyView(journey: .cloudflare)
    case .general:
      GeneralSettingsView()
    case .projects:
      ProjectsView()
    case .profiles:
      ProfilesView()
    case .providers:
      ProvidersView()
    case .plugins:
      PluginsView(model: model.pluginManagement)
    case .tunnels:
      TunnelsView()
    case .permissions:
      PrivacySecurityView(model: model.privacySecurity, worktreeRecovery: model.worktreeRecovery)
    case .audit:
      AuditView()
    case .diagnostics:
      DiagnosticsView()
    }
  }
}

private struct SettingsSidebar: View {
  @EnvironmentObject private var model: ComputerMCPAppModel
  @Environment(\.locale) private var locale
  @State private var search = ""
  @FocusState private var searching: Bool

  private var results: [AppSection] {
    let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
    return AppSection.allCases.filter { section in
      if query.isEmpty {
        return section != .gatewayDetails || model.currentSection == .gatewayDetails
      }
      return section.matchesSearch(query, locale: locale)
    }
  }

  var body: some View {
    let matches = results
    List(selection: $model.selectedSection) {
      ForEach(AppSectionGroup.allCases) { group in
        let sections = matches.filter { $0.group == group }
        if !sections.isEmpty {
          Section {
            ForEach(sections) { section in
              HStack(spacing: 9) {
                SettingsIcon(section, size: 22)
                AppLocalization.text(section.titleKey)
                  .fontWeight(model.currentSection == section ? .semibold : .regular)
              }
              .frame(minHeight: 30)
              .tag(section)
              .accessibilityIdentifier("navigation.\(section.rawValue)")
            }
          }
        }
      }
    }
    .listStyle(.sidebar)
    .overlay {
      if matches.isEmpty { ContentUnavailableView.search }
    }
    .searchable(
      text: $search, placement: .sidebar,
      prompt: Text("Search", bundle: AppLocalization.resourceBundle)
    )
    .searchFocused($searching)
    .onSubmit(of: .search) {
      guard !search.isEmpty, let first = matches.first else { return }
      model.selectedSection = first
      clearSearch()
    }
    .onChange(of: model.currentSection) { _, _ in clearSearch() }
  }

  private func clearSearch() {
    search = ""
    searching = false
  }
}

extension AppSection {
  func matchesSearch(_ query: String, locale: Locale) -> Bool {
    ([titleKey] + searchTerms).contains { key in
      key.localizedStandardContains(query)
        || AppLocalization.string(key, locale: locale).localizedStandardContains(query)
    }
  }

  private var searchTerms: [String] {
    switch self {
    case .home: ["Home", "Gateway", "Launch at login", "Connections"]
    case .gatewayDetails:
      [
        "Version", "Process ID", "Socket", "Command line tool", "CLI", "Active profile",
        "Next step", "Last error", "Show Welcome",
      ]
    case .localClients:
      RegistrationClient.allCases.map(\.displayName) + ["stdio", "Other MCP clients"]
    case .chatgpt: ["OpenAI Secure MCP Tunnel"]
    case .cloudflare: ["cloudflared", "Claude, Gemini, and other remote clients"]
    case .general: ["Network", "Use system proxy", "OAuth client metadata"]
    case .projects: ["Add Project", "Repair Project", "entry.projects.section_title"]
    case .providers: ["Providers", "Manage MCP", "Computer Use"]
    case .plugins: ["Install archive", "Search official plugins"]
    case .profiles: ["Profiles", "Sign-in requests", "Connected clients", "Connection defaults"]
    case .permissions: PrivacyPermissionKind.allCases.map(\.title) + ["entry.privacy.row_title"]
    case .tunnels: ["Tunnels", "OpenAI", "Cloudflare"]
    case .audit: ["Audit", "Request ID", "Capability"]
    case .diagnostics: ["Configuration", "Gateway Manifest", "Export"]
    }
  }
}

private struct GeneralSettingsView: View {
  @EnvironmentObject private var model: ComputerMCPAppModel
  private let scope =
    "Only used to fetch Gemini, Claude, and Antigravity client details at sign-in over HTTPS (port 443). Custom hosts and nonstandard ports still connect directly."

  var body: some View {
    SettingsPage {
      SettingsGroup(
        "Network",
        footer:
          "Use a proxy you trust. It sees and resolves the hostname and controls access. This app can’t independently verify the final IP address."
      ) {
        SettingsRow(
          "Use system proxy", detail: scope,
          icon: SettingsIcon(systemImage: "network", color: .blue)
        ) {
          Toggle(isOn: $model.useSystemProxy) {
            AppLocalization.text("Use system proxy")
          }
          .toggleStyle(.switch)
          .labelsHidden()
          .accessibilityHint(AppLocalization.text(scope))
          .accessibilityIdentifier("general.use-system-proxy")
        }
      }
    }
  }
}

private struct SettingsToolbar: ToolbarContent {
  @ObservedObject var model: ComputerMCPAppModel
  @ObservedObject var privacy: PrivacySecurityModel

  /// Project recovery and privacy destinations have their own native stack and back button.
  private var inNavigationStack: Bool {
    (model.currentSection == .projects && !model.projectRecoveryPath.isEmpty)
      || (model.currentSection == .permissions && !privacy.path.isEmpty)
  }

  var body: some ToolbarContent {
    if !inNavigationStack {
      ToolbarItem(placement: .navigation) {
        ControlGroup {
          Button(action: model.goBack) {
            Label("Back", systemImage: "chevron.backward")
          }
          .help("Back")
          .keyboardShortcut("[")
          .disabled(!model.canGoBack)
          .accessibilityIdentifier("navigation.back")

          Button(action: model.goForward) {
            Label("Forward", systemImage: "chevron.forward")
          }
          .help("Forward")
          .keyboardShortcut("]")
          .disabled(!model.canGoForward)
          .accessibilityIdentifier("navigation.forward")
        }
        .controlGroupStyle(.navigation)
        .labelStyle(.iconOnly)
      }
      if model.currentSection == .permissions {
        ToolbarItem(placement: .primaryAction) {
          RefreshButton(action: model.refreshCurrentSection)
        }
      }
    }
  }
}

private struct WelcomeView: View {
  @EnvironmentObject private var model: ComputerMCPAppModel

  var body: some View {
    VStack(spacing: 0) {
      SettingsPage {
        SettingsGroup {
          SettingsHero(title: "Welcome to Computer MCP") {
            AppIdentityIcon()
          } detail: {
            Text(
              "Choose the connection you want to set up. You can return here at any time.",
              bundle: AppLocalization.resourceBundle
            )
          }
        }

        SettingsGroup {
          choice(
            .localClients, title: "Connect a local MCP client",
            detail:
              "Connect Codex, Claude Code or Claude Desktop, or copy the stdio command for another client."
          )
          choice(
            .chatgpt, title: "Connect ChatGPT",
            detail:
              "Configure OpenAI Secure MCP, start the gateway, and verify a real Connector request."
          )
          choice(
            .cloudflare, title: "Connect through Cloudflare",
            detail: "Use a temporary address or connect your own domain."
          )
        }
      }
      .overlay(alignment: .topTrailing) {
        Button {
          model.finishWelcome()
        } label: {
          Image(systemName: "xmark")
        }
        .buttonStyle(.borderless)
        .help("Close Welcome")
        .accessibilityLabel("Close Welcome")
        .keyboardShortcut(.cancelAction)
        .padding(24)
      }

      HStack {
        Text("Normal App use does not require a TOML file.", bundle: AppLocalization.resourceBundle)
          .font(.callout)
          .foregroundStyle(.secondary)
        Spacer()
        Button("Open Overview") {
          model.finishWelcome(selecting: .home)
        }
        .keyboardShortcut(.defaultAction)
      }
      .padding(.horizontal, 22)
      .padding(.vertical, 16)
    }
    .frame(width: 600, height: 480)
  }

  private func choice(_ section: AppSection, title: String, detail: String) -> some View {
    Button {
      model.finishWelcome(selecting: section)
    } label: {
      SettingsRow(title, detail: detail, icon: SettingsIcon(section, size: 30)) {
        Image(systemName: "chevron.forward")
          .font(.caption.weight(.semibold))
          .foregroundStyle(.tertiary)
          .accessibilityHidden(true)
      }
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("welcome.\(section.rawValue)")
    .accessibilityHint(
      AppLocalization.formatted("Opens the %@ setup page", AppLocalization.string(title))
    )
  }
}

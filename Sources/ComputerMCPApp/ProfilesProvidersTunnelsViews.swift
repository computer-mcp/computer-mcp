import AppKit
import ComputerMCPControlPlane
import ComputerMCPCore
import SwiftUI

struct ProfilesView: View {
  @EnvironmentObject private var model: ComputerMCPAppModel

  var body: some View {
    SettingsPage(refresh: { model.refresh(.profiles) }) {
      SettingsGroup {
        SettingsRow(
          "Client access", detail: "Choose what connected clients can do",
          icon: SettingsIcon(.profiles, size: 38)
        ) {}
      }

      ClientAccessView(model: model.clientAccess) { model.showPrivacySecurity(for: $0) }
      SettingsGroup { profileDefaults }
    }
    .alert(item: $model.pendingProfileConfirmation) { confirmation in
      Alert(
        title: AppLocalization.verbatimText(
          AppLocalization.formatted("Activate %@?", confirmation.profile.displayName)),
        message: Text(
          "New connections use this profile. Existing connections keep their current profile; active work is not stopped.",
          bundle: AppLocalization.resourceBundle),
        primaryButton: .destructive(Text("Activate")) {
          model.activateProfile(id: confirmation.profile.id)
        },
        secondaryButton: .cancel())
    }
  }

  @ViewBuilder
  private var profileDefaults: some View {
    DisclosureGroup {
      switch model.profiles {
      case .idle, .loading:
        LoadingProjectView(title: "Loading profiles")
      case .failed(let message):
        FailedProjectView(message: message) { model.refresh(.profiles) }
      case .loaded(let profiles):
        ForEach(profiles.filter(\.isEnabled)) { profile in
          profileRow(profile)
        }
      }
    } label: {
      Text("Connection defaults", bundle: AppLocalization.resourceBundle).font(.headline)
    }
  }

  private func profileRow(_ profile: ProfileSummary) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      HStack(spacing: 8) {
        Text(verbatim: AppLocalization.string(profile.displayName))
          .fontWeight(.medium)
        if profile.isActive {
          StateBadge(text: "Active", color: .green, systemImage: "checkmark.circle.fill")
        }
        Spacer(minLength: 0)
        Button {
          model.showPrivacySecurity(for: profile.permissions.id)
        } label: {
          Text("Permissions…", bundle: AppLocalization.resourceBundle)
        }
        .accessibilityIdentifier("profile.\(profile.id).permissions")
        if !profile.isActive {
          Button {
            model.requestProfileActivation(profile)
          } label: {
            Label("Activate", systemImage: "checkmark.circle")
          }
          .accessibilityIdentifier("profile.\(profile.id).activate")
          .disabled(
            !profile.isEnabled || model.isActionRunning("profile.activate.\(profile.id)")
          )
        }
      }
      Text(verbatim: AppLocalization.string(profile.summary))
        .font(.callout)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
      Label(
        AppLocalization.string(profile.permitsRemoteAccess ? "Tunnel eligible" : "Local only"),
        systemImage: profile.permitsRemoteAccess ? "network" : "lock.fill"
      )
      .font(.caption)
      .foregroundStyle(.secondary)
    }
    .padding(.vertical, 3)
  }
}

struct ProvidersView: View {
  @EnvironmentObject private var model: ComputerMCPAppModel
  @State private var showingMCPRegistrations = false

  var body: some View {
    SettingsPage(refresh: { model.refresh(.providers) }) {
      SettingsGroup {
        SettingsRow(
          "Providers", detail: "CLI, MCP, Computer Use, and external runtimes",
          icon: SettingsIcon(.providers, size: 38)
        ) {
          Button(AppLocalization.string("Manage MCP")) { showingMCPRegistrations = true }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
        }
      }

      switch model.providers {
      case .idle, .loading:
        LoadingProjectView(title: "Loading providers")
      case .failed(let message):
        FailedProjectView(message: message) {
          model.refresh(.providers)
        }
      case .loaded(let providers) where providers.isEmpty:
        EmptyProjectView(
          title: "No providers configured",
          detail: "Register providers in the active configuration before starting them.",
          systemImage: "shippingbox"
        )
      case .loaded(let providers):
        SettingsGroup {
          ForEach(providers) { provider in
            ProviderRow(provider: provider)
          }
        }
      }
    }
    .sheet(
      isPresented: $showingMCPRegistrations,
      onDismiss: { model.refresh(.providers) },
      content: {
        MCPRegistrationsView(model: model.mcpRegistrations) { pluginID in
          model.pluginManagement.selectedID = pluginID
          model.selectedSection = .plugins
        }
      }
    )
  }
}

private struct ProviderRow: View {
  @EnvironmentObject private var model: ComputerMCPAppModel
  let provider: ProviderSummary

  var body: some View {
    HStack(spacing: 11) {
      SettingsIcon(systemImage: providerIcon, color: .brown, size: 28)
      VStack(alignment: .leading, spacing: 3) {
        Text(verbatim: AppLocalization.string(provider.displayName))
          .fontWeight(.medium)
        Text(verbatim: providerDetail)
          .font(.caption)
          .foregroundStyle(.secondary)
        if let path = provider.executablePath {
          Text(verbatim: path)
            .font(.caption.monospaced())
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.middle)
            .help(path)
        }
        if let doctor = provider.lastDoctorMessage {
          Text(verbatim: AppLocalization.string(doctor))
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(2)
            .help(AppLocalization.string(doctor))
        }
        if let error = provider.lastError {
          ServiceErrorLabel(message: error)
        }
      }
      Spacer(minLength: 0)
      if provider.lifecycleManaged {
        ServiceControls(
          state: provider.state,
          startDisabled: provider.state == .starting || provider.state == .stopping
            || model.isActionRunning("provider.start.\(provider.id)"),
          stopDisabled: model.isActionRunning("provider.stop.\(provider.id)"),
          start: { model.startProvider(id: provider.id) },
          stop: { model.stopProvider(id: provider.id) }
        )
      } else {
        ServiceStateBadge(state: provider.state)
      }

      Button {
        model.doctorProvider(id: provider.id)
      } label: {
        Label("Run Diagnostics", systemImage: "stethoscope")
      }
      .labelStyle(.iconOnly)
      .help("Run Diagnostics")
      .disabled(model.isActionRunning("provider.doctor.\(provider.id)"))
    }
    .padding(.vertical, 3)
  }

  private var providerDetail: String {
    var parts = [AppLocalization.string(provider.kind.label)]
    if let version = provider.version {
      parts.append(AppLocalization.formatted("Version %@", version))
    }
    if let toolCount = provider.toolCount {
      parts.append(AppLocalization.formatted("%@ tools", String(toolCount)))
    }
    return parts.joined(separator: " · ")
  }

  private var providerIcon: String {
    switch provider.kind {
    case .builtin: "wrench.and.screwdriver"
    case .cli: "terminal"
    case .mcp: "point.3.connected.trianglepath.dotted"
    case .computerUse: "display"
    case .external: "shippingbox"
    }
  }
}

private struct ServiceStateBadge: View {
  let state: ServiceState

  var body: some View {
    StateBadge(text: state.label, color: state.color, systemImage: state.systemImage)
  }
}

private struct ServiceErrorLabel: View {
  let message: String

  var body: some View {
    Label(AppLocalization.errorDescription(message), systemImage: "exclamationmark.triangle")
      .font(.callout)
      .foregroundStyle(.red)
      .fixedSize(horizontal: false, vertical: true)
      .textSelection(.enabled)
  }
}

private struct ServiceControls: View {
  let state: ServiceState
  var startDisabled = false
  var stopDisabled = false
  let start: () -> Void
  let stop: () -> Void

  var body: some View {
    ServiceStateBadge(state: state)
    if state == .running || state == .degraded {
      Button(action: stop) {
        Label("Stop", systemImage: "stop.fill")
      }
      .disabled(stopDisabled)
    } else {
      Button(action: start) {
        Label("Start", systemImage: "play.fill")
      }
      .disabled(startDisabled)
    }
  }
}

struct TunnelsView: View {
  @EnvironmentObject private var model: ComputerMCPAppModel
  @State private var transport: RemoteTunnelTransportSelection = .openAI
  @State private var editor: OpenAITunnelEditorPresentation?
  @State private var pendingDeletion: OpenAITunnelSummary?
  @State private var logTunnel: OpenAITunnelSummary?
  @State private var cloudflareEditor: CloudflareEditorPresentation?
  @State private var pendingCloudflareDeletion: CloudflareTunnelSummary?
  @State private var cloudflareLogTunnel: CloudflareTunnelSummary?

  var body: some View {
    SettingsPage(refresh: { model.refresh(.tunnels) }) {
      SettingsGroup {
        SettingsRow(
          "Tunnels", detail: "Independent OpenAI Secure MCP and Cloudflare named tunnel lifecycles",
          icon: SettingsIcon(.tunnels, size: 38)
        ) {
          Button {
            if transport == .openAI { editor = .new } else { cloudflareEditor = .new }
          } label: {
            Label("Add", systemImage: "plus")
          }
          .buttonStyle(.borderedProminent)
          .buttonBorderShape(.capsule)
        }

        Picker("Transport", selection: $transport) {
          Text("OpenAI").tag(RemoteTunnelTransportSelection.openAI)
          Text("Cloudflare").tag(RemoteTunnelTransportSelection.cloudflare)
        }
        .pickerStyle(.segmented)
      }

      if transport == .openAI {
        openAIContent
      } else {
        cloudflareContent
      }
    }
    .sheet(item: $editor) { presentation in
      OpenAITunnelEditorView(presentation: presentation)
        .environmentObject(model)
    }
    .sheet(item: $logTunnel) { tunnel in
      OpenAITunnelLogsView(tunnel: tunnel)
        .environmentObject(model)
    }
    .sheet(item: $cloudflareEditor) { presentation in
      CloudflareTunnelEditorView(presentation: presentation)
        .environmentObject(model)
    }
    .sheet(item: $cloudflareLogTunnel) { tunnel in
      CloudflareTunnelLogsView(tunnel: tunnel)
        .environmentObject(model)
    }
    .sheet(
      isPresented: Binding(
        get: { model.generatedAccessToken != nil },
        set: { if !$0 { model.generatedAccessToken = nil } }
      )
    ) {
      GeneratedAccessTokenView(token: model.generatedAccessToken ?? "") {
        model.generatedAccessToken = nil
      }
    }
    .alert(item: $pendingDeletion) { tunnel in
      Alert(
        title: AppLocalization.verbatimText(
          AppLocalization.formatted("Delete %@?", tunnel.displayName)
        ),
        message: Text(
          "The local Tunnel profile and its Keychain API key will be removed. The OpenAI Tunnel registration is not deleted."
        ),
        primaryButton: .destructive(Text("Delete")) { model.deleteOpenAITunnel(id: tunnel.id) },
        secondaryButton: .cancel()
      )
    }
    .alert(item: $pendingCloudflareDeletion) { tunnel in
      Alert(
        title: AppLocalization.verbatimText(
          AppLocalization.formatted("Delete %@?", tunnel.tunnelName)
        ),
        message: Text(
          "The local named-tunnel profile and its Keychain secrets will be removed. The Cloudflare account tunnel remains user-owned."
        ),
        primaryButton: .destructive(Text("Delete")) {
          model.deleteCloudflareTunnel(id: tunnel.id)
        },
        secondaryButton: .cancel()
      )
    }
  }

  @ViewBuilder
  private var openAIContent: some View {
    switch model.openAITunnels {
    case .idle, .loading:
      LoadingProjectView(title: "Loading OpenAI tunnels")
    case .failed(let message):
      FailedProjectView(message: message) {
        model.refresh(.tunnels)
      }
    case .loaded(let tunnels) where tunnels.isEmpty:
      EmptyProjectView(
        title: "No tunnels configured",
        detail: "Add a Tunnel manifest and local Keychain credentials.",
        systemImage: "point.3.connected.trianglepath.dotted"
      )
    case .loaded(let tunnels):
      ForEach(tunnels) { tunnel in
        OpenAITunnelRow(
          tunnel: tunnel,
          onEdit: { editor = .edit(tunnel) },
          onDelete: { pendingDeletion = tunnel },
          onLogs: { logTunnel = tunnel }
        )
      }
    }
  }

  @ViewBuilder
  private var cloudflareContent: some View {
    switch model.cloudflareTunnels {
    case .idle, .loading:
      LoadingProjectView(title: "Loading Cloudflare tunnels")
    case .failed(let message):
      FailedProjectView(message: message) { model.refresh(.tunnels) }
    case .loaded(let tunnels) where tunnels.isEmpty:
      EmptyProjectView(
        title: "No named tunnels configured",
        detail:
          "Add the hostname and named-tunnel token. Computer MCP will create an access token for the protected loopback origin when requested.",
        systemImage: "cloud"
      )
    case .loaded(let tunnels):
      ForEach(tunnels) { tunnel in
        CloudflareTunnelRow(
          tunnel: tunnel,
          onEdit: { cloudflareEditor = .edit(tunnel) },
          onDelete: { pendingCloudflareDeletion = tunnel },
          onLogs: { cloudflareLogTunnel = tunnel }
        )
      }
    }
  }
}

private enum RemoteTunnelTransportSelection: Hashable {
  case openAI
  case cloudflare
}

private struct TunnelHeading: View {
  let icon: SettingsIcon
  let name: String
  let profileID: String
  let controls: ServiceControls

  var body: some View {
    HStack(spacing: 11) {
      icon
      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: name).fontWeight(.medium)
        Text(verbatim: profileID).font(.callout).foregroundStyle(.secondary)
      }
      Spacer(minLength: 0)
      controls
    }
  }
}

private struct TunnelActions<Extra: View>: View {
  let state: ServiceState
  let logsTitle: String
  var diagnosticsDisabled = false
  var logsDisabled = false
  var deletionPending = false
  let onDiagnose: () -> Void
  let onLogs: () -> Void
  let onEdit: () -> Void
  let onDelete: () -> Void
  @ViewBuilder let extra: Extra

  var body: some View {
    HStack(spacing: 8) {
      Button(action: onDiagnose) {
        Label("Run Diagnostics", systemImage: "stethoscope")
      }
      .disabled(diagnosticsDisabled)

      Spacer(minLength: 0)

      Group {
        extra
        Button(action: onLogs) {
          Label(AppLocalization.string(logsTitle), systemImage: "doc.text.magnifyingglass")
        }
        .help(AppLocalization.string(logsTitle))
        .disabled(logsDisabled)

        Button(action: onEdit) {
          Label("Edit Tunnel", systemImage: "pencil")
        }
        .help("Edit Tunnel")
        .disabled(state == .running || state == .starting)

        Button(role: .destructive, action: onDelete) {
          Label("Delete Tunnel", systemImage: "trash")
        }
        .help("Delete Tunnel")
        .disabled(state == .running || state == .starting || deletionPending)
      }
      .labelStyle(.iconOnly)
    }
  }
}

private struct CloudflareTunnelRow: View {
  @EnvironmentObject private var model: ComputerMCPAppModel
  let tunnel: CloudflareTunnelSummary
  let onEdit: () -> Void
  let onDelete: () -> Void
  let onLogs: () -> Void

  var body: some View {
    SettingsGroup {
      TunnelHeading(
        icon: SettingsIcon(.cloudflare, size: 30),
        name: tunnel.tunnelName, profileID: tunnel.profileID,
        controls: ServiceControls(
          state: tunnel.state,
          start: { model.startCloudflareTunnel(id: tunnel.id) },
          stop: { model.stopCloudflareTunnel(id: tunnel.id) }
        )
      )

      if tunnel.requiresRestart {
        Text("Restart the tunnel to use its new address.", bundle: AppLocalization.resourceBundle)
          .font(.callout)
          .foregroundStyle(.secondary)
      }
      VStack(alignment: .leading, spacing: 4) {
        Text(verbatim: "https://" + tunnel.publicHostname + "/mcp")
          .font(.callout.monospaced())
          .textSelection(.enabled)
        AppLocalization.verbatimText(
          AppLocalization.formatted(
            "Loopback origin 127.0.0.1:%@ · metrics 127.0.0.1:%@",
            String(tunnel.localPort),
            String(tunnel.metricsPort)
          )
        )
        .font(.caption)
        .foregroundStyle(.secondary)
        if let processIdentifier = tunnel.processIdentifier {
          AppLocalization.verbatimText(
            AppLocalization.formatted("cloudflared PID %@", String(processIdentifier))
          )
          .font(.caption)
          .foregroundStyle(.secondary)
        }
      }
      if let error = tunnel.lastError {
        ServiceErrorLabel(message: error)
      }

      TunnelActions(
        state: tunnel.state, logsTitle: "Show Cloudflare logs",
        onDiagnose: { model.doctorCloudflareTunnel(id: tunnel.id) },
        onLogs: onLogs, onEdit: onEdit, onDelete: onDelete
      ) {}
    }
  }
}

struct ManagementSheetHeader: View {
  let title: String
  var subtitle: String?
  let icon: SettingsIcon

  var body: some View {
    HStack(spacing: 11) {
      icon
      VStack(alignment: .leading, spacing: 3) {
        Text(verbatim: title)
          .font(.title3.weight(.semibold))
          .accessibilityAddTraits(.isHeader)
        if let subtitle {
          Text(verbatim: subtitle)
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

struct ManagementSheetActions<Content: View>: View {
  @ViewBuilder let content: Content

  var body: some View {
    Divider()
    HStack(spacing: 10) { content }
      .padding(16)
  }
}

private struct TunnelEditor<Fields: View>: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.locale) private var locale
  let section: AppSection
  let title: String
  let subtitle: String
  let isEditing: Bool
  let saveDisabled: Bool
  let save: () -> Void
  @ViewBuilder let fields: Fields

  var body: some View {
    VStack(spacing: 0) {
      ManagementSheetHeader(
        title: AppLocalization.string(title, locale: locale),
        subtitle: AppLocalization.string(subtitle, locale: locale),
        icon: SettingsIcon(section, size: 36)
      )
      .padding(16)
      Divider()
      SettingsPage { fields }
      ManagementSheetActions {
        Spacer()
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        Button {
          save()
          dismiss()
        } label: {
          AppLocalization.verbatimText(
            AppLocalization.string(isEditing ? "Save" : "Add", locale: locale))
        }
        .keyboardShortcut(.defaultAction)
        .disabled(saveDisabled)
      }
    }
  }
}

struct CloudflareEditorPresentation: Identifiable {
  let id = UUID()
  var draft: CloudflareTunnelConfigurationDraft
  var isEditing: Bool

  static var new: Self {
    Self(
      draft: CloudflareTunnelConfigurationDraft(
        id: "cloudflare",
        tunnelName: "",
        publicHostname: "",
        gatewayProfileID: GatewayProfileID.cloudflareObserve.rawValue,
        localPort: 8_765,
        metricsPort: 20_241,
        cloudflaredPath: nil,
        tunnelToken: nil,
        regenerateAccessToken: false
      ),
      isEditing: false
    )
  }

  static func edit(_ tunnel: CloudflareTunnelSummary) -> Self {
    Self(
      draft: CloudflareTunnelConfigurationDraft(
        id: tunnel.id,
        tunnelName: tunnel.tunnelName,
        publicHostname: tunnel.publicHostname,
        gatewayProfileID: tunnel.profileID,
        localPort: tunnel.localPort,
        metricsPort: tunnel.metricsPort,
        cloudflaredPath: tunnel.cloudflaredPath,
        tunnelToken: nil,
        regenerateAccessToken: false,
        oauthEnabled: tunnel.oauthEnabled,
        oauthClientAllowlist: tunnel.oauthClientAllowlist,
        expectedTunnelDigest: tunnel.configurationDigest
      ),
      isEditing: true
    )
  }
}

struct CloudflareTunnelEditorView: View {
  @EnvironmentObject private var model: ComputerMCPAppModel
  @State private var draft: CloudflareTunnelConfigurationDraft
  @State private var oauthClientHosts: String
  let isEditing: Bool

  init(presentation: CloudflareEditorPresentation) {
    _draft = State(initialValue: presentation.draft)
    _oauthClientHosts = State(
      initialValue: presentation.draft.oauthClientAllowlist.joined(separator: ", "))
    self.isEditing = presentation.isEditing
  }

  var body: some View {
    TunnelEditor(
      section: .cloudflare,
      title: isEditing ? "Edit Cloudflare Tunnel" : "Add Cloudflare Tunnel",
      subtitle:
        "Remotely managed named tunnels only. The App owns the access-token-protected loopback origin.",
      isEditing: isEditing, saveDisabled: saveDisabled,
      save: {
        var saved = draft
        saved.oauthClientAllowlist = Self.clientHosts(oauthClientHosts)
        model.saveCloudflareTunnelConfiguration(saved)
      }
    ) {
      SettingsGroup {
        TextField("Profile ID", text: $draft.id).disabled(isEditing)
        TextField("Named tunnel", text: $draft.tunnelName)
        TextField("Public hostname", text: $draft.publicHostname)
          .textContentType(.URL)
        Picker("Gateway profile", selection: $draft.gatewayProfileID) {
          Text("Cloudflare Observe").tag(GatewayProfileID.cloudflareObserve.rawValue)
          Text("Cloudflare Control").tag(GatewayProfileID.cloudflareOperate.rawValue)
        }
      }
      SettingsGroup(
        footer: "Cloudflare Access service tokens belong to consumers and are never stored here."
      ) {
        SecureField(
          AppLocalization.string(
            isEditing ? "Replace named-tunnel token" : "Named-tunnel token"
          ),
          text: Binding(
            get: { draft.tunnelToken ?? "" },
            set: { draft.tunnelToken = $0 }
          )
        )
        Toggle("Generate a new Computer MCP Access Token", isOn: $draft.regenerateAccessToken)
      }
      SettingsGroup(
        "Sign-in for clients such as claude.ai",
        footer:
          "Clients that cannot send a custom header, such as claude.ai, sign in with OAuth. You approve each new client in Client access by matching the code shown on its browser page. Separate client hosts with commas."
      ) {
        Toggle("Allow sign-in with OAuth", isOn: $draft.oauthEnabled)
          .accessibilityIdentifier("cloudflare.editor.oauth")
        TextField("Allowed client hosts", text: $oauthClientHosts)
          .disabled(!draft.oauthEnabled)
          .accessibilityIdentifier("cloudflare.editor.oauth-clients")
      }
      SettingsGroup {
        DisclosureGroup("Advanced") {
          LabeledContent("Origin port") {
            TextField("8765", value: $draft.localPort, format: .number).frame(width: 100)
          }
          LabeledContent("Metrics port") {
            TextField("20241", value: $draft.metricsPort, format: .number).frame(width: 100)
          }
          TextField(
            "cloudflared executable",
            text: Binding(
              get: { draft.cloudflaredPath ?? "" },
              set: { draft.cloudflaredPath = $0 }
            )
          )
        }
      }
    }
    .frame(minWidth: 480, idealWidth: 600, minHeight: 460, idealHeight: 700)
  }

  private var saveDisabled: Bool {
    draft.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      || draft.tunnelName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      || draft.publicHostname.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      || (!isEditing
        && (draft.tunnelToken ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      || (draft.oauthEnabled && Self.clientHosts(oauthClientHosts).isEmpty)
  }

  private static func clientHosts(_ text: String) -> [String] {
    var hosts: [String] = []
    for part in text.split(whereSeparator: { $0 == "," || $0.isWhitespace }) {
      let host = part.lowercased()
      if !hosts.contains(host) { hosts.append(host) }
    }
    return hosts
  }
}

private struct TunnelLogSheet<Snapshot, Content: View>: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.locale) private var locale
  let title: String
  let name: String
  let loadingTitle: String
  let logs: LoadState<Snapshot>
  let refresh: () -> Void
  @ViewBuilder let content: (Snapshot) -> Content

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        ManagementSheetHeader(
          title: AppLocalization.string(title, locale: locale), subtitle: name,
          icon: SettingsIcon(systemImage: "doc.text.magnifyingglass", color: .gray, size: 34)
        )
        Button(action: refresh) {
          Label("Refresh", systemImage: "arrow.clockwise")
        }
        Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
      }
      .padding(16)
      Divider()
      switch logs {
      case .idle, .loading:
        LoadingProjectView(title: loadingTitle)
      case .failed(let message):
        FailedProjectView(message: message, retry: refresh)
      case .loaded(let snapshot):
        VStack(alignment: .leading, spacing: 12) {
          content(snapshot)
        }
        .padding(16)
      }
    }
    .frame(minWidth: 480, idealWidth: 720, minHeight: 360, idealHeight: 560)
    .task { refresh() }
  }
}

private struct TunnelLogOutput: View {
  let stdout: String
  let stderr: String

  var body: some View {
    logSection("Standard output", stdout)
    logSection("Standard error", stderr)
  }

  private func logSection(_ title: String, _ text: String) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      AppLocalization.text(title)
        .font(.headline)
      ScrollView {
        Text(verbatim: text.isEmpty ? AppLocalization.string("No output.") : text)
          .font(.caption.monospaced())
          .textSelection(.enabled)
          .frame(maxWidth: .infinity, alignment: .topLeading)
          .padding(10)
      }
      .background(.background, in: RoundedRectangle(cornerRadius: 8))
      .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.separator) }
    }
    .frame(maxHeight: .infinity)
  }
}

private struct CloudflareTunnelLogsView: View {
  @EnvironmentObject private var model: ComputerMCPAppModel
  let tunnel: CloudflareTunnelSummary

  var body: some View {
    TunnelLogSheet(
      title: "Cloudflare Tunnel Logs", name: tunnel.tunnelName,
      loadingTitle: "Loading redacted Cloudflare logs",
      logs: model.cloudflareTunnelLogs[tunnel.id] ?? .idle,
      refresh: { model.loadCloudflareTunnelLogs(id: tunnel.id) },
      content: { logs in
        if logs.truncated { Label("Showing bounded log tails", systemImage: "scissors") }
        TunnelLogOutput(stdout: logs.stdout, stderr: logs.stderr)
      }
    )
  }
}

struct GeneratedAccessTokenView: View {
  let token: String
  let dismiss: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      ManagementSheetHeader(
        title: AppLocalization.string("Computer MCP Access Token created"),
        subtitle: AppLocalization.string(
          "Copy this once into the external consumer. Computer MCP stores it only in Keychain."),
        icon: SettingsIcon(systemImage: "key.fill", color: .orange, size: 36)
      )
      Text(verbatim: token)
        .font(.system(.body, design: .monospaced))
        .textSelection(.enabled)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background, in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.separator) }
      HStack {
        Spacer()
        Button("Copy") {
          NSPasteboard.general.clearContents()
          NSPasteboard.general.setString(token, forType: .string)
        }
        Button("Done", action: dismiss).keyboardShortcut(.defaultAction)
      }
    }
    .padding(20)
    .frame(width: 560)
  }
}

private struct OpenAITunnelRow: View {
  @EnvironmentObject private var model: ComputerMCPAppModel
  let tunnel: OpenAITunnelSummary
  let onEdit: () -> Void
  let onDelete: () -> Void
  let onLogs: () -> Void

  var body: some View {
    SettingsGroup {
      TunnelHeading(
        icon: SettingsIcon(.chatgpt, size: 30),
        name: tunnel.displayName, profileID: tunnel.profileID,
        controls: ServiceControls(
          state: tunnel.state,
          startDisabled: tunnel.state == .starting || tunnel.state == .stopping
            || model.isActionRunning("tunnel.start.\(tunnel.id)"),
          stopDisabled: model.isActionRunning("tunnel.stop.\(tunnel.id)"),
          start: { model.startOpenAITunnel(id: tunnel.id) },
          stop: { model.stopOpenAITunnel(id: tunnel.id) }
        )
      )

      if tunnel.tunnelIdentifier != nil || tunnel.endpoint != nil
        || tunnel.connectedAt != nil || tunnel.reconnectAttempt > 0
      {
        VStack(alignment: .leading, spacing: 4) {
          if let tunnelIdentifier = tunnel.tunnelIdentifier {
            Text(verbatim: tunnelIdentifier)
              .font(.callout.monospaced())
              .textSelection(.enabled)
          }
          if let endpoint = tunnel.endpoint {
            Text(verbatim: endpoint)
              .lineLimit(1)
              .truncationMode(.middle)
              .help(endpoint)
          }
          if let connectedAt = tunnel.connectedAt {
            AppLocalization.verbatimText(
              AppLocalization.formatted(
                "Connected %@", connectedAt.formatted(.relative(presentation: .named))
              )
            )
          }
          if tunnel.reconnectAttempt > 0 {
            AppLocalization.verbatimText(
              AppLocalization.formatted("Reconnect attempt %@", String(tunnel.reconnectAttempt))
            )
          }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
      }
      if let error = tunnel.lastError {
        ServiceErrorLabel(message: error)
      }

      TunnelActions(
        state: tunnel.state, logsTitle: "Show Tunnel logs",
        diagnosticsDisabled: model.isActionRunning("tunnel.doctor.\(tunnel.id)"),
        logsDisabled: tunnel.state == .stopped && tunnel.connectedAt == nil,
        deletionPending: model.isActionRunning("tunnel.delete.\(tunnel.id)"),
        onDiagnose: { model.doctorOpenAITunnel(id: tunnel.id) },
        onLogs: onLogs, onEdit: onEdit, onDelete: onDelete
      ) {
        Button {
          model.reconnectOpenAITunnel(id: tunnel.id)
        } label: {
          Label("Reconnect Tunnel", systemImage: "arrow.triangle.2.circlepath")
        }
        .help("Reconnect Tunnel")
        .disabled(
          tunnel.state == .starting
            || tunnel.state == .stopping
            || model.isActionRunning("tunnel.reconnect.\(tunnel.id)")
        )

        Button {
          model.provisionOpenAITunnel(id: tunnel.id)
        } label: {
          Label(
            "Provision or update the tunnel-client profile",
            systemImage: "arrow.down.to.line.compact")
        }
        .help("Provision or update the tunnel-client profile")
        .disabled(model.isActionRunning("tunnel.provision.\(tunnel.id)"))
      }
    }
  }
}

private struct OpenAITunnelLogsView: View {
  @EnvironmentObject private var model: ComputerMCPAppModel
  let tunnel: OpenAITunnelSummary

  var body: some View {
    TunnelLogSheet(
      title: "Tunnel Logs", name: tunnel.displayName,
      loadingTitle: "Loading redacted Tunnel logs",
      logs: model.openAITunnelLogs[tunnel.id] ?? .idle,
      refresh: { model.loadOpenAITunnelLogs(id: tunnel.id) },
      content: { snapshot in
        ServiceStateBadge(state: snapshot.state)
        TunnelLogOutput(stdout: snapshot.stdout, stderr: snapshot.stderr)
      }
    )
  }
}

struct OpenAITunnelEditorPresentation: Identifiable {
  let id = UUID()
  var draft: OpenAITunnelConfigurationDraft
  var isEditing: Bool

  static var new: OpenAITunnelEditorPresentation {
    OpenAITunnelEditorPresentation(
      draft: OpenAITunnelConfigurationDraft(
        id: "chatgpt",
        tunnelClientProfile: "computer-mcp",
        tunnelID: "",
        gatewayProfileID: GatewayProfileID.chatGPTObserve.rawValue,
        tunnelClientPath: nil,
        httpProxy: nil,
        apiKey: nil
      ),
      isEditing: false
    )
  }

  static func edit(_ tunnel: OpenAITunnelSummary) -> OpenAITunnelEditorPresentation {
    OpenAITunnelEditorPresentation(
      draft: OpenAITunnelConfigurationDraft(
        id: tunnel.id,
        tunnelClientProfile: tunnel.displayName,
        tunnelID: tunnel.tunnelIdentifier ?? "",
        gatewayProfileID: tunnel.profileID,
        tunnelClientPath: tunnel.tunnelClientPath,
        httpProxy: tunnel.httpProxy,
        apiKey: nil
      ),
      isEditing: true
    )
  }
}

struct OpenAITunnelEditorView: View {
  @EnvironmentObject private var model: ComputerMCPAppModel
  @State private var draft: OpenAITunnelConfigurationDraft
  private let isEditing: Bool

  init(presentation: OpenAITunnelEditorPresentation) {
    _draft = State(initialValue: presentation.draft)
    self.isEditing = presentation.isEditing
  }

  var body: some View {
    TunnelEditor(
      section: .chatgpt,
      title: isEditing ? "Edit Tunnel" : "Add Tunnel",
      subtitle:
        "The App owns the gateway process; tunnel-client connects through its local bridge.",
      isEditing: isEditing, saveDisabled: saveDisabled,
      save: { model.saveOpenAITunnelConfiguration(draft) }
    ) {
      SettingsGroup {
        TextField("Profile ID", text: $draft.id)
          .disabled(isEditing)
        TextField("Tunnel client profile", text: $draft.tunnelClientProfile)
        TextField("Tunnel ID", text: $draft.tunnelID)
          .textContentType(.none)

        Picker("Gateway profile", selection: $draft.gatewayProfileID) {
          Text("ChatGPT Observe")
            .tag(GatewayProfileID.chatGPTObserve.rawValue)
          Text("ChatGPT Control")
            .tag(GatewayProfileID.chatGPTOperate.rawValue)
        }
      }
      SettingsGroup(
        footer: isEditing ? "Leave the API key blank to keep the existing Keychain value." : nil
      ) {
        SecureField(
          AppLocalization.string(isEditing ? "Replace OpenAI API key" : "OpenAI API key"),
          text: Binding(
            get: { draft.apiKey ?? "" },
            set: { draft.apiKey = $0 }
          )
        )
      }
      SettingsGroup {
        DisclosureGroup("Advanced") {
          TextField(
            "tunnel-client executable",
            text: Binding(
              get: { draft.tunnelClientPath ?? "" },
              set: { draft.tunnelClientPath = $0 }
            )
          )
          Text("Leave blank to use the configured provider or PATH.")
            .font(.caption)
            .foregroundStyle(.secondary)
          TextField(
            "HTTP proxy",
            text: Binding(
              get: { draft.httpProxy ?? "" },
              set: { draft.httpProxy = $0 }
            )
          )
          Text(
            "Leave blank to follow the macOS HTTPS or HTTP proxy. Credentials are not allowed."
          )
          .font(.caption)
          .foregroundStyle(.secondary)
        }
      }
    }
    .frame(minWidth: 480, idealWidth: 560, minHeight: 420, idealHeight: 570)
  }

  private var saveDisabled: Bool {
    draft.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      || draft.tunnelClientProfile.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      || draft.tunnelID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      || (!isEditing
        && (draft.apiKey ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
  }
}

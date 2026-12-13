import ComputerMCPControlPlane
import SwiftUI

struct JourneyView: View {
  @EnvironmentObject private var model: ComputerMCPAppModel
  @Environment(\.locale) private var locale
  @State private var openAIEditor: OpenAITunnelEditorPresentation?
  @State private var cloudflareEditor: CloudflareEditorPresentation?
  @State private var showingVerification = false

  let journey: ProductJourney

  var body: some View {
    SettingsPage(refresh: { model.refresh(section) }) {
      if journey == .chatgpt {
        SettingsGroup {
          SettingsHero(title: "Connect ChatGPT") {
            SettingsIcon(.chatgpt, size: 52)
          } detail: {
            Text(
              "OpenAI Secure MCP setup, lifecycle, and real-request verification",
              bundle: AppLocalization.resourceBundle)
          }
        }
        SettingsGroup { readinessContent }
        chatGPTPrerequisites
        chatGPTConnections
        SettingsGroup("Verify with a real request") { chatGPTVerification }
        SettingsGroup("Need help?") { recovery }
      } else {
        CloudflareSetupView()
        manualSetup
        namedConnections
        SettingsGroup {
          DisclosureGroup {
            readinessContent
            namedVerification
            recovery
          } label: {
            Text("Named tunnel diagnostics", bundle: AppLocalization.resourceBundle)
          }
          SettingsLink(.tunnels)
        }
      }
    }
    .toolbar {
      if journey == .chatgpt {
        ToolbarItem(placement: .primaryAction) {
          Button {
            openAIEditor = .new
          } label: {
            Label("Add Connection", systemImage: "plus")
          }
          .help("Add Connection")
        }
      }
    }
    .sheet(item: $openAIEditor) { presentation in
      OpenAITunnelEditorView(presentation: presentation)
        .environmentObject(model)
    }
    .sheet(item: $cloudflareEditor) { presentation in
      CloudflareTunnelEditorView(presentation: presentation)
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
  }

  private var section: AppSection {
    journey == .chatgpt ? .chatgpt : .cloudflare
  }

  private var chatGPTPrerequisites: some View {
    SettingsGroup("Before you begin") {
      SettingsRow(
        "Confirm your ChatGPT plan supports Connectors",
        detail: "Account availability and organization policy are managed in ChatGPT.",
        icon: SettingsIcon(systemImage: "1.circle", color: .mint)
      ) {
        Link(
          destination: URL(
            string:
              "https://help.openai.com/en/articles/12584461-developer-mode-and-full-mcp-connectors-in-chatgpt"
          )!
        ) {
          Label("Open OpenAI MCP documentation", systemImage: "arrow.up.right.square")
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      SettingsRow(
        "Install OpenAI tunnel-client",
        detail: "Computer MCP detects the executable and version; it does not download it.",
        icon: SettingsIcon(systemImage: "2.circle", color: .mint)
      ) {
        Link(destination: URL(string: "https://github.com/openai/tunnel-client/releases/latest")!) {
          Label("Download tunnel-client", systemImage: "arrow.down.circle")
        }
      }
    }
  }

  private var chatGPTConnections: some View {
    SettingsGroup("OpenAI Secure MCP connection") {
      switch model.openAITunnels {
      case .idle, .loading:
        ProgressView().accessibilityLabel("Loading ChatGPT connections")
      case .failed(let message):
        retryRow(message)
      case .loaded(let tunnels) where tunnels.isEmpty:
        Text(
          "Add the tunnel ID, tunnel-client profile, gateway profile, and OpenAI API key. The API key is stored in Keychain.",
          bundle: AppLocalization.resourceBundle
        )
        .foregroundStyle(.secondary)
        Button("Add ChatGPT Connection") { openAIEditor = .new }
          .buttonStyle(.borderedProminent)
          .buttonBorderShape(.capsule)
      case .loaded(let tunnels):
        ForEach(tunnels) { tunnel in
          TunnelTaskRow(tunnel: chatGPTTunnel(tunnel))
        }
      }
    }
  }

  private func chatGPTTunnel(_ tunnel: OpenAITunnelSummary) -> JourneyTunnel {
    JourneyTunnel(
      id: tunnel.id, title: tunnel.displayName,
      detail: tunnel.tunnelIdentifier.map {
        AppLocalization.formatted("Tunnel %@ · %@", locale: locale, $0, tunnel.profileID)
      } ?? tunnel.profileID,
      state: tunnel.state,
      start: { model.startOpenAITunnel(id: tunnel.id) },
      stop: { model.stopOpenAITunnel(id: tunnel.id) },
      doctor: { model.doctorOpenAITunnel(id: tunnel.id) },
      edit: { openAIEditor = .edit(tunnel) }
    )
  }

  private var manualSetup: some View {
    SettingsGroup {
      DisclosureGroup {
        Text(
          "Add the hostname and named-tunnel token. Computer MCP will create an access token for the protected loopback origin when requested.",
          bundle: AppLocalization.resourceBundle
        )
        .foregroundStyle(.secondary)
        Button("Add Cloudflare Connection") { cloudflareEditor = .new }
        Link(
          destination: URL(
            string:
              "https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/downloads/"
          )!
        ) {
          Label("Open Cloudflare install documentation", systemImage: "arrow.up.right.square")
        }
      } label: {
        SettingsRow(
          "Manual setup",
          detail: "Use the token for an existing remotely managed Cloudflare tunnel."
        ) {}
      }
    }
  }

  @ViewBuilder
  private var namedConnections: some View {
    switch model.cloudflareTunnels {
    case .idle, .loading:
      SettingsGroup("Cloudflare named tunnel") {
        ProgressView().controlSize(.small).accessibilityLabel("Loading Cloudflare connections")
      }
    case .failed(let message):
      SettingsGroup("Cloudflare named tunnel") { retryRow(message) }
    case .loaded(let tunnels):
      if !tunnels.isEmpty {
        SettingsGroup("Cloudflare named tunnel") {
          ForEach(tunnels) { tunnel in
            TunnelTaskRow(tunnel: namedTunnel(tunnel))
          }
        }
      }
    }
  }

  private func namedTunnel(_ tunnel: CloudflareTunnelSummary) -> JourneyTunnel {
    JourneyTunnel(
      id: tunnel.id, title: tunnel.tunnelName,
      detail: "https://\(tunnel.publicHostname)/mcp · \(tunnel.profileID)",
      state: tunnel.state,
      start: { model.startCloudflareTunnel(id: tunnel.id) },
      stop: { model.stopCloudflareTunnel(id: tunnel.id) },
      doctor: { model.doctorCloudflareTunnel(id: tunnel.id) },
      edit: { cloudflareEditor = .edit(tunnel) }
    )
  }

  @ViewBuilder
  private var readinessContent: some View {
    switch model.readiness {
    case .idle, .loading:
      SettingsRow("Checking this connection") {
        ProgressView().controlSize(.small).accessibilityLabel("Checking connection readiness")
      }
    case .failed(let message):
      Text("Readiness check unavailable", bundle: AppLocalization.resourceBundle)
      retryRow(message)
    case .loaded(let snapshots):
      if let snapshot = snapshots.first(where: { $0.journey == journey }) {
        SettingsRow(
          journey == .chatgpt ? "Connection status" : "Cloudflare named tunnel",
          detail: statusExplanation(snapshot.status)
        ) {
          StateBadge(
            text: snapshot.status.label,
            color: snapshot.status.color,
            systemImage: snapshot.status.systemImage
          )
        }
        if let action = snapshot.nextAction {
          SettingsRow("Next step") {
            nextActionButton(action, snapshot: snapshot)
              .accessibilityIdentifier("journey.\(journey.rawValue).next")
          }
        }
        DisclosureGroup {
          ForEach(snapshot.checks) { check in
            ReadinessCheckRow(check: check)
          }
        } label: {
          Text("Checks", bundle: AppLocalization.resourceBundle)
        }
        if let request = snapshot.verifiedRequest {
          Label("Verified by a real successful request", systemImage: "checkmark.seal.fill")
            .foregroundStyle(.green)
          LabeledContent("Capability", value: request.capability)
          LabeledContent("Request ID") {
            Text(verbatim: request.requestID)
              .font(.caption.monospaced())
              .textSelection(.enabled)
          }
          LabeledContent(
            "Received",
            value: DateFormatter.computerMCPDateTime.string(from: request.timestamp)
          )
        }
      }
    }
  }

  private func retryRow(_ message: String) -> some View {
    HStack {
      AppLocalization.verbatimText(AppLocalization.string(message, locale: locale))
        .foregroundStyle(.secondary)
        .textSelection(.enabled)
      Spacer(minLength: 8)
      Button("Retry") { model.refresh(section) }
    }
  }

  @ViewBuilder
  private var chatGPTVerification: some View {
    Text(
      "After the gateway and tunnel are Ready, open ChatGPT, create or update the Connector with the tunnel endpoint, then invoke one Computer MCP tool in a new chat.",
      bundle: AppLocalization.resourceBundle
    )
    .foregroundStyle(.secondary)
    Link(destination: URL(string: "https://chatgpt.com")!) {
      Label("Open ChatGPT", systemImage: "arrow.up.right.square")
    }
    checkForRequest
  }

  private var namedVerification: some View {
    VStack(alignment: .leading, spacing: 5) {
      Text("Verify with a real request", bundle: AppLocalization.resourceBundle)
        .fontWeight(.medium)
      Text(
        "After the gateway and named tunnel are Ready, connect the intended public MCP consumer using the one-time Computer MCP Access Token, then invoke one tool.",
        bundle: AppLocalization.resourceBundle
      )
      .foregroundStyle(.secondary)
      Text(
        "The journey becomes Verified only when the audit event matches this tunnel, profile, caller identity, and current start time.",
        bundle: AppLocalization.resourceBundle
      )
      .font(.callout)
      .foregroundStyle(.secondary)
      checkForRequest
    }
  }

  private var checkForRequest: some View {
    Button("Check for Request") { model.refresh(section) }
  }

  @ViewBuilder
  private var recovery: some View {
    Text(
      "You can retry any step without recreating the connection. Secrets remain in Keychain and are never included in diagnostics.",
      bundle: AppLocalization.resourceBundle
    )
    .foregroundStyle(.secondary)
    HStack {
      Button("Retry All Checks") { model.refresh(section) }
      Spacer(minLength: 8)
      Button("Open Advanced Diagnostics") { model.selectedSection = .diagnostics }
    }
    .buttonStyle(.bordered)
  }

  private func statusExplanation(_ status: ProductReadinessStatus) -> String {
    switch status {
    case .notConfigured:
      journey == .chatgpt ? "Add a connection to begin." : "No named tunnels configured"
    case .blocked: "A required dependency or component is unavailable."
    case .needsAttention: "Complete the next required step."
    case .ready: "The transport is healthy. Send a real request to verify it."
    case .verified: "A matching successful request has been observed."
    }
  }

  @ViewBuilder
  private func nextActionButton(
    _ action: ProductReadinessNextAction, snapshot: ProductReadinessSnapshot
  ) -> some View {
    let label = AppLocalization.verbatimText(AppLocalization.string(action.label, locale: locale))
    switch action.kind {
    case .openURL:
      if let url = URL(string: action.redactedTarget) {
        Link(destination: url) { label }
      } else {
        label.foregroundStyle(.secondary)
      }
    case .openApp where action.redactedTarget == journey.rawValue:
      journeyAction(label, snapshot: snapshot)
    case .openApp, .runCommand:
      if let operation = appAction(for: action.redactedTarget) {
        Button(action: operation) { label }
      } else {
        label.foregroundStyle(.secondary)
      }
    }
  }

  @ViewBuilder
  private func journeyAction(_ label: Text, snapshot: ProductReadinessSnapshot) -> some View {
    if snapshot.status == .notConfigured {
      Button {
        if journey == .chatgpt {
          openAIEditor = .new
        } else {
          cloudflareEditor = .new
        }
      } label: {
        label
      }
    } else if snapshot.status == .ready {
      Button {
        showingVerification = true
      } label: {
        label
      }
      .popover(isPresented: $showingVerification) {
        VStack(alignment: .leading, spacing: 10) {
          if journey == .chatgpt {
            chatGPTVerification
          } else {
            namedVerification
          }
        }
        .padding()
        .frame(width: 360)
      }
    } else {
      let check = snapshot.checks.first { $0.required && $0.status == .fail }
      switch (journey, check?.id) {
      case (.chatgpt, "chatgpt.api_key"), (.cloudflare, "cloudflare.credentials"):
        tunnelAction(label, editing: true)
      case (.chatgpt, "chatgpt.tunnel_running"), (.cloudflare, "cloudflare.tunnel_running"):
        tunnelAction(label, editing: false)
      default:
        Button(action: manageTunnels) { label }
      }
    }
  }

  private var connections: [JourneyTunnel] {
    switch journey {
    case .chatgpt:
      guard case .loaded(let tunnels) = model.openAITunnels else { return [] }
      return tunnels.map { chatGPTTunnel($0) }
    case .cloudflare:
      guard case .loaded(let tunnels) = model.cloudflareTunnels else { return [] }
      return tunnels.map { namedTunnel($0) }
    case .local:
      return []
    }
  }

  @ViewBuilder
  private func tunnelAction(_ label: Text, editing: Bool) -> some View {
    let tunnels = connections
    if tunnels.isEmpty {
      Button(action: manageTunnels) { label }
    } else if tunnels.count == 1, let tunnel = tunnels.first, editing || tunnel.state != .stopped {
      Button(action: recommendation(for: tunnel, editing: editing).perform) { label }
    } else {
      // A journey can cover several profiles. Always confirm starts with the profile ID.
      Menu {
        ForEach(tunnels) { tunnel in
          let action = recommendation(for: tunnel, editing: editing)
          Button(action: action.perform) {
            let operation = AppLocalization.string(action.title, locale: locale)
            Text(verbatim: "\(operation) · \(tunnel.id) · \(tunnel.title)")
          }
          .accessibilityIdentifier("journey.\(journey.rawValue).next.\(tunnel.id)")
        }
      } label: {
        label
      }
    }
  }

  private func recommendation(for tunnel: JourneyTunnel, editing: Bool)
    -> (title: String, perform: () -> Void)
  {
    if editing {
      return tunnel.canEdit ? ("Edit", tunnel.edit) : ("Manage Tunnels", manageTunnels)
    }
    switch tunnel.state {
    case .stopped: return ("Start Tunnel", tunnel.start)
    case .failed: return ("Run Tunnel Diagnostics", tunnel.doctor)
    case .running, .starting, .stopping, .degraded:
      return ("Manage Tunnels", manageTunnels)
    }
  }

  private func manageTunnels() {
    model.selectedSection = .tunnels
  }

  private func appAction(for target: String) -> (() -> Void)? {
    switch target {
    case "gateway.start": return model.startGateway
    case "home" where model.currentServiceState != .running: return model.startGateway
    case "home", "computer-mcp": return { model.selectedSection = .home }
    case "diagnostics": return { model.selectedSection = .diagnostics }
    case "projects": return { model.selectedSection = .projects }
    case "tunnels": return manageTunnels
    default: return nil
    }
  }
}

private struct ReadinessCheckRow: View {
  @Environment(\.locale) private var locale
  let check: ProductReadinessCheck

  var body: some View {
    HStack(alignment: .top, spacing: 10) {
      Image(systemName: check.status.systemImage)
        .foregroundStyle(check.status.color)
        .accessibilityHidden(true)
        .frame(width: 20)
      VStack(alignment: .leading, spacing: 3) {
        HStack {
          AppLocalization.verbatimText(AppLocalization.string(check.summary, locale: locale))
            .fontWeight(.medium)
          if !check.required {
            Text("Optional", bundle: AppLocalization.resourceBundle)
              .font(.caption).foregroundStyle(.secondary)
          }
        }
        AppLocalization.verbatimText(AppLocalization.string(check.detail, locale: locale))
          .font(.callout)
          .foregroundStyle(.secondary)
      }
    }
    .fixedSize(horizontal: false, vertical: true)
    .accessibilityElement(children: .combine)
    .accessibilityValue(check.status.localizedLabel)
  }
}

private struct JourneyTunnel: Identifiable {
  let id: String
  let title: String
  let detail: String
  let state: ServiceState
  let start: () -> Void
  let stop: () -> Void
  let doctor: () -> Void
  let edit: () -> Void

  var canEdit: Bool { state != .running && state != .starting }
}

private struct TunnelTaskRow: View {
  let tunnel: JourneyTunnel

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        Text(verbatim: tunnel.title).fontWeight(.medium)
        Spacer(minLength: 8)
        StateBadge(
          text: tunnel.state.label, color: tunnel.state.color, systemImage: tunnel.state.systemImage
        )
        if tunnel.state == .running || tunnel.state == .degraded {
          Button("Stop", action: tunnel.stop)
        } else {
          Button("Start", action: tunnel.start)
            .disabled(tunnel.state == .starting || tunnel.state == .stopping)
        }
      }
      Text(verbatim: tunnel.detail)
        .font(.caption.monospaced())
        .foregroundStyle(.secondary)
        .textSelection(.enabled)
      HStack {
        Button("Run Diagnostics", action: tunnel.doctor)
        Button("Edit", action: tunnel.edit)
          .disabled(!tunnel.canEdit)
      }
      .controlSize(.small)
    }
    .buttonStyle(.bordered)
    .padding(.vertical, 3)
  }
}

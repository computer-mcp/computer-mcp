import ComputerMCPControlPlane
import SwiftUI

struct JourneyView: View {
  @EnvironmentObject private var model: ComputerMCPAppModel
  @Environment(\.locale) private var locale
  @State private var openAIEditor: OpenAITunnelEditorPresentation?
  @State private var cloudflareEditor: CloudflareEditorPresentation?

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
        SettingsGroup("Verify with a real request") {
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
          TunnelTaskRow(
            title: tunnel.displayName,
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
      }
    }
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
            TunnelTaskRow(
              title: tunnel.tunnelName,
              detail: "https://\(tunnel.publicHostname)/mcp · \(tunnel.profileID)",
              state: tunnel.state,
              start: { model.startCloudflareTunnel(id: tunnel.id) },
              stop: { model.stopCloudflareTunnel(id: tunnel.id) },
              doctor: { model.doctorCloudflareTunnel(id: tunnel.id) },
              edit: { cloudflareEditor = .edit(tunnel) }
            )
          }
        }
      }
    }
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
          SettingsRow("Next step") { nextActionButton(action, status: snapshot.status) }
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
    _ action: ProductReadinessNextAction, status: ProductReadinessStatus
  ) -> some View {
    let label = AppLocalization.verbatimText(AppLocalization.string(action.label, locale: locale))
    switch action.kind {
    case .openURL:
      if let url = URL(string: action.redactedTarget) {
        Link(destination: url) { label }
      } else {
        label.foregroundStyle(.secondary)
      }
    case .openApp where status == .notConfigured && action.redactedTarget == journey.rawValue:
      Button {
        if journey == .chatgpt {
          openAIEditor = .new
        } else {
          cloudflareEditor = .new
        }
      } label: {
        label
      }
    case .openApp, .runCommand:
      Button {
        perform(action)
      } label: {
        label
      }
    }
  }

  private func perform(_ action: ProductReadinessNextAction) {
    if action.redactedTarget == "gateway.start"
      || (action.redactedTarget == "home" && model.currentServiceState != .running)
    {
      model.startGateway()
    } else if action.redactedTarget == "home" {
      model.selectedSection = .home
    } else if action.redactedTarget == "diagnostics" {
      model.selectedSection = .diagnostics
    } else if action.redactedTarget.contains("tunnel") {
      model.selectedSection = section
    } else {
      model.refresh(section)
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

private struct TunnelTaskRow: View {
  let title: String
  let detail: String
  let state: ServiceState
  let start: () -> Void
  let stop: () -> Void
  let doctor: () -> Void
  let edit: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        Text(verbatim: title).fontWeight(.medium)
        Spacer(minLength: 8)
        StateBadge(text: state.label, color: state.color, systemImage: state.systemImage)
        if state == .running || state == .degraded {
          Button("Stop", action: stop)
        } else {
          Button("Start", action: start)
            .disabled(state == .starting || state == .stopping)
        }
      }
      Text(verbatim: detail)
        .font(.caption.monospaced())
        .foregroundStyle(.secondary)
        .textSelection(.enabled)
      HStack {
        Button("Run Diagnostics", action: doctor)
        Button("Edit", action: edit)
          .disabled(state == .running || state == .starting)
      }
      .controlSize(.small)
    }
    .buttonStyle(.bordered)
    .padding(.vertical, 3)
  }
}

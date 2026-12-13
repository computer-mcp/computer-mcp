import ComputerMCPControlPlane
import SwiftUI

struct CloudflareSetupView: View {
  @EnvironmentObject private var model: ComputerMCPAppModel

  var body: some View {
    CloudflareSetupGroups(setup: model.cloudflare)
  }
}

private struct CloudflareSetupGroups: View {
  @ObservedObject var setup: CloudflareSetupModel
  @Environment(\.locale) private var locale

  var body: some View {
    let endpoint = setup.domainActive ? nil : setup.selected
    SettingsGroup(
      footer: endpoint?.temporary == true
        ? "Stopping invalidates this address and its credentials. Update your client each time you restart."
        : nil
    ) {
      VStack {
        if setup.domainActive {
          SettingsRow(
            "Use your own domain", icon: SettingsIcon(systemImage: "globe", color: .orange)
          ) {
            if setup.canCancel { cancelButton }
          }
        } else if let endpoint {
          connectionHeader(endpoint)
        } else {
          SettingsHero(title: "Cloudflare") {
            SettingsIcon(.cloudflare, size: 52)
          } detail: {
            Text(
              "Connect Claude, Gemini, and other remote clients to this Mac.",
              bundle: AppLocalization.resourceBundle)
          }
        }
      }
      .task { await setup.watch() }

      if !setup.domainActive, setup.endpoints.count > 1 {
        Picker(
          "Connection",
          selection: Binding(get: { setup.selected?.id }, set: { setup.selectedID = $0 })
        ) {
          if endpoint == nil {
            Text("Choose a connection", bundle: AppLocalization.resourceBundle).tag(String?.none)
          }
          ForEach(setup.endpoints) { option in
            Text(verbatim: option.mcpURL.host ?? option.mcpURL.absoluteString)
              .tag(Optional(option.id))
          }
        }
        .accessibilityIdentifier("cloudflare.endpoint")
      }
      if let endpoint {
        CloudflareAddressRow(url: endpoint.mcpURL)
      }
      if setup.busy || setup.statusMessage != nil || (setup.canCancel && !setup.domainActive) {
        HStack {
          if setup.busy {
            ProgressView().controlSize(.small).accessibilityLabel("Working…")
          }
          if let status = setup.statusMessage {
            AppLocalization.verbatimText(AppLocalization.string(status, locale: locale))
              .fixedSize(horizontal: false, vertical: true)
          }
          Spacer()
          if setup.canCancel && !setup.domainActive { cancelButton }
        }
      }
      if setup.errorMessage != nil || setup.notice != nil {
        HStack {
          VStack(alignment: .leading, spacing: 4) {
            if let error = setup.errorMessage {
              CloudflareWarning(message: error)
            }
            if let notice = setup.notice {
              AppLocalization.verbatimText(AppLocalization.string(notice, locale: locale))
                .textSelection(.enabled)
            }
          }
          Spacer()
          Button("Close", action: setup.dismissMessage)
        }
      }
    }

    if setup.domainActive {
      CloudflareDomainView(setup: setup)
    } else {
      if let endpoint {
        CloudflareClientsView(setup: setup, endpoint: endpoint)
      }
      choices
    }
    if let receipt = setup.recovery, setup.preview == nil {
      CloudflareRecoveryView(receipt: receipt)
    }
    advanced
  }

  private var cancelButton: some View {
    Button("Cancel", action: setup.cancel)
      .accessibilityIdentifier("cloudflare.cancel")
  }

  private func connectionHeader(_ endpoint: CloudflareEndpoint) -> some View {
    HStack(spacing: 12) {
      SettingsIcon(.cloudflare, size: 46)
      VStack(alignment: .leading, spacing: 5) {
        AppLocalization.verbatimText(
          AppLocalization.string(
            endpoint.temporary ? "Temporary connection" : "Named tunnel", locale: locale)
        )
        .font(.title3.weight(.semibold))
        .accessibilityAddTraits(.isHeader)
        HStack(spacing: 6) {
          let unverifiedColor: Color = endpoint.credentialRejected ? .red : .orange
          Circle()
            .fill(endpoint.verification == nil ? unverifiedColor : .green)
            .frame(width: 7, height: 7)
            .accessibilityHidden(true)
          if let verification = endpoint.verification {
            AppLocalization.verbatimText(
              verification.clientHost.map {
                AppLocalization.formatted("Connected to %@", locale: locale, $0)
              } ?? AppLocalization.string("Connected", locale: locale))
          } else if endpoint.credentialRejected {
            Text(
              "Authentication failed. Reconnect or check the access token.",
              bundle: AppLocalization.resourceBundle)
          } else {
            Text(
              "Address ready. Waiting for a successful tool call.",
              bundle: AppLocalization.resourceBundle)
          }
        }
        .font(.callout.weight(.medium))
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier("cloudflare.connection.status")
      }
      Spacer(minLength: 0)
      if endpoint.temporary {
        Button("Stop", action: setup.stopQuick)
          .disabled(setup.busy)
          .accessibilityIdentifier("cloudflare.quick.stop")
      }
    }
    .padding(.vertical, 6)
  }

  private var choices: some View {
    let initial = setup.endpoints.isEmpty
    return SettingsGroup(
      initial ? "Choose a connection" : "More options",
      footer: initial
        ? "Both options use the same tools and permissions. Temporary connections don’t support live notifications."
        : nil
    ) {
      if setup.quick == nil {
        SettingsRow(
          "Quick start",
          detail: "No Cloudflare account or domain needed. The address expires when you stop.",
          icon: SettingsIcon(systemImage: "bolt.fill", color: .blue, size: 26)
        ) {
          Button("Start", action: setup.startQuick)
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .accessibilityIdentifier("cloudflare.quick.start")
        }
      }
      SettingsRow(
        "Use your own domain",
        detail: "Sign in with a browser or scan a code to set up a fixed address.",
        icon: SettingsIcon(systemImage: "globe", color: .orange, size: 26)
      ) {
        Button(action: setup.beginDomain) {
          Text("Sign in to Cloudflare…", bundle: AppLocalization.resourceBundle)
        }
        .accessibilityIdentifier("cloudflare.domain.begin")
      }
    }
    .disabled(setup.busy)
  }

  private var advanced: some View {
    SettingsGroup("Advanced") {
      DisclosureGroup {
        if let path = setup.customPath ?? setup.tool?.path {
          Text(verbatim: path)
            .font(.callout.monospaced())
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
        }
        HStack {
          Button("Choose path…", action: setup.selectExecutable)
            .accessibilityIdentifier("cloudflare.tool.choose")
          if setup.customPath != nil {
            Button("Reset path", action: setup.resetExecutable)
              .accessibilityIdentifier("cloudflare.tool.reset")
          }
        }
        if let tool = setup.tool, setup.customPath == nil, tool.source != .custom {
          toolActions(tool)
        }
      } label: {
        SettingsRow(
          "cloudflared",
          detail: "Installed on first use if needed. You can also choose a local executable."
        ) {
          VStack(alignment: .trailing, spacing: 2) {
            AppLocalization.verbatimText(AppLocalization.string(toolSource, locale: locale))
            if let installed = setup.tool?.installedVersion {
              Text(verbatim: installed).font(.caption.monospacedDigit())
            }
          }
          .foregroundStyle(.secondary)
          .fixedSize()
        }
      }
      .disabled(setup.busy || setup.domainActive)
      if let error = setup.tool?.error {
        CloudflareWarning(message: error)
      }
    }
  }

  private var toolSource: String {
    switch setup.tool?.source {
    case .custom: "Custom path"
    case .managed: "Managed by Computer MCP"
    case .system: "System installation"
    case .missing: "Not installed"
    case nil: "Checking…"
    }
  }

  @ViewBuilder
  private func toolActions(_ tool: CloudflaredToolStatus) -> some View {
    if tool.source == .missing || tool.updateAvailable {
      LabeledContent {
        Button(action: setup.installOrUpdate) {
          if tool.source == .managed {
            Text("Update", bundle: AppLocalization.resourceBundle)
          } else {
            Text("Install", bundle: AppLocalization.resourceBundle)
          }
        }
        .accessibilityIdentifier("cloudflare.tool.install")
      } label: {
        AppLocalization.verbatimText(
          AppLocalization.formatted(
            "App-managed version %@", locale: locale, tool.managedVersion))
      }
    }
    if tool.source == .managed && tool.canRollback {
      Button("Roll Back", action: setup.rollback)
        .accessibilityIdentifier("cloudflare.tool.rollback")
    }
  }
}

private struct CloudflareWarning: View {
  @Environment(\.locale) private var locale
  let message: String

  var body: some View {
    Label {
      AppLocalization.verbatimText(AppLocalization.string(message, locale: locale))
        .fixedSize(horizontal: false, vertical: true)
        .textSelection(.enabled)
    } icon: {
      Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
    }
  }
}

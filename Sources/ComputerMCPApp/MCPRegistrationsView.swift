import ComputerMCPConfiguration
import ComputerMCPControlPlane
import ComputerMCPProcess
import SwiftUI

struct MCPRegistrationsView: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.locale) private var locale
  @Environment(\.localizationResources) private var resources
  private var l: PrivacyText { PrivacyText(locale: locale, resources: resources) }
  @ObservedObject var model: MCPRegistrationModel
  let managePlugin: (String) -> Void
  @State private var editor: MCPRegistrationEditorPresentation?
  @State private var checking: MCPRegistrationEntry?
  @State private var credential: MCPRegistrationEntry?
  @State private var enablement: ProviderEnablementReview?

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 10) {
        ManagementSheetHeader(
          title: l("MCP Registrations"),
          icon: SettingsIcon(systemImage: "server.rack", color: .brown, size: 34)
        )
        if model.isBusy { ProgressView().controlSize(.small) }
        Button {
          editor = .new
        } label: {
          Label(l("Add MCP"), systemImage: "plus")
        }
        .disabled(model.isBusy || model.preview != nil)
        Button {
          Task { await model.reload() }
        } label: {
          Label(l("Refresh"), systemImage: "arrow.clockwise")
        }
        .labelStyle(.iconOnly)
        .help(l("Refresh"))
        Button(l("Done")) {
          model.cancelReview()
          dismiss()
        }
        .keyboardShortcut(.cancelAction)
        .disabled(model.isBusy)
      }
      .padding(16)
      Divider()
      if let message = model.errorMessage {
        Text(verbatim: message)
          .foregroundStyle(.red)
          .textSelection(.enabled)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(16)
      }

      if model.preview == nil || model.snapshot?.registrations.isEmpty == false {
        List(model.snapshot?.registrations ?? []) { entry in
          registrationRow(entry)
        }
        .listStyle(.inset)
        .disabled(model.isBusy || model.preview != nil)
        .overlay {
          if model.snapshot?.registrations.isEmpty == true, model.preview == nil,
            !model.isBusy, model.errorMessage == nil
          {
            ContentUnavailableView(l("No MCP registrations"), systemImage: "server.rack")
          }
        }
        if model.preview != nil { Divider() }
      }

      if let preview = model.preview {
        changePreview(preview)
        ManagementSheetActions {
          Spacer()
          Button(l("Cancel")) { model.cancelReview() }
          if let review = model.enablementReview {
            Button {
              enablement = review
            } label: {
              Text(verbatim: l("Review Permissions…"))
            }
            .keyboardShortcut(.defaultAction)
            .accessibilityIdentifier("mcp.preview.reviewEnablement")
          } else {
            Button(l("Apply")) { Task { await model.apply() } }
          }
        }
        .disabled(model.isBusy)
      }
    }
    .frame(minWidth: 540, idealWidth: 720, minHeight: 460, idealHeight: 620)
    .task {
      if model.preview == nil { await model.reload() }
    }
    .sheet(item: $editor) { presentation in
      MCPRegistrationEditor(presentation: presentation, model: model)
    }
    .sheet(item: $checking) { entry in
      MCPRegistrationDoctorView(registrationID: entry.id, model: model)
    }
    .sheet(item: $credential) { entry in
      MCPCredentialView(registrationID: entry.id, model: model)
    }
    .sheet(item: $enablement) { review in
      ProviderEnablementReviewView(review: review, isBusy: model.isBusy) { selection in
        await model.confirmEnablement(reviewID: review.id, selection: selection)
        enablement = nil
      } onDecline: {
        model.cancelReview()
        enablement = nil
      }
      .onDisappear {
        if model.enablementReview?.id == review.id { model.cancelReview() }
      }
    }
  }

  private func registrationRow(_ entry: MCPRegistrationEntry) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      HStack(spacing: 8) {
        Text(verbatim: entry.id)
          .fontWeight(.medium)
          .textSelection(.enabled)
        Text(verbatim: l(entry.server.enabled ? "Enabled" : "Disabled"))
          .font(.callout)
          .foregroundStyle(.secondary)
        Spacer(minLength: 0)
        if let origin = entry.origin {
          Button(l("Plugin settings")) {
            dismiss()
            managePlugin(origin.pluginID)
          }
        } else {
          Button(l("Edit")) {
            editor = .init(server: entry.server, isNew: false)
          }
          Button(l(entry.server.enabled ? "Disable" : "Enable")) {
            Task { _ = await model.review(.enabled(id: entry.id, !entry.server.enabled)) }
          }
          Button(l("Remove"), role: .destructive) {
            Task { _ = await model.review(.remove(id: entry.id)) }
          }
        }
      }
      Text(verbatim: entry.server.command ?? entry.server.url ?? "")
        .font(.callout.monospaced())
        .textSelection(.enabled)
      HStack(spacing: 8) {
        VStack(alignment: .leading, spacing: 2) {
          Text(
            verbatim: entry.origin.map { "\($0.pluginID) · \($0.version)" }
              ?? l("Manual registration"))
          Text(
            verbatim: l(
              entry.server.allowAnyTool ? "All current and future tools" : "Selected tools only"))
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        Spacer(minLength: 0)
        if entry.server.authentication != nil {
          Button(l("Manage credential")) { credential = entry }
        }
        Button(l("Check connection")) {
          model.clearConnectionReport()
          checking = entry
        }
      }
    }
    .buttonStyle(.bordered)
    .controlSize(.small)
    .padding(.vertical, 7)
  }

  private func changePreview(_ preview: MCPRegistrationChangePreview) -> some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 8) {
        Text(verbatim: l("Review MCP change")).font(.headline).accessibilityAddTraits(.isHeader)
        Text(verbatim: preview.id).font(.body.monospaced())
        if preview.transportWillRestart {
          Label(
            l("Applying this change reconnects the running gateway."),
            systemImage: "exclamationmark.triangle")
          Text(
            "Outstanding calls may have an unknown outcome. Reconnect and inspect before retrying.",
            bundle: AppLocalization.resourceBundle
          )
          .font(.caption)
        }
        if let after = preview.after {
          Text(
            verbatim: l(
              after.enabled ? "Registration will be enabled." : "Registration will be disabled."))
          let toolSummary =
            if after.allowAnyTool {
              l("All current and future tools")
            } else if after.allowedTools.isEmpty {
              l("No tools selected")
            } else {
              l.list(after.allowedTools)
            }
          Text(verbatim: toolSummary)
        } else {
          Text(
            "The registration will be removed. External dependencies are retained.",
            bundle: AppLocalization.resourceBundle)
        }
        Text(
          "Profile grants are unchanged. A registration cannot grant itself permissions.",
          bundle: AppLocalization.resourceBundle
        )
        .font(.caption).foregroundStyle(.secondary)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(16)
    }
    .frame(maxHeight: model.snapshot?.registrations.isEmpty == false ? 240 : .infinity)
  }
}

private struct MCPRegistrationEditorPresentation: Identifiable {
  let id = UUID()
  let server: MCPServerConfig
  let isNew: Bool
  static var new: Self {
    .init(server: .init(id: "", transport: .stdio, command: "", enabled: false), isNew: true)
  }
}

private struct MCPRegistrationEditor: View {
  @Environment(\.dismiss) private var dismiss
  @ObservedObject var model: MCPRegistrationModel
  @State private var draft: MCPRegistrationDraft
  @State private var errorMessage: String?
  let isNew: Bool

  init(presentation: MCPRegistrationEditorPresentation, model: MCPRegistrationModel) {
    self.model = model
    isNew = presentation.isNew
    _draft = State(initialValue: MCPRegistrationDraft(server: presentation.server))
  }

  var body: some View {
    VStack(spacing: 0) {
      ManagementSheetHeader(
        title: AppLocalization.string(isNew ? "Add MCP" : "Edit MCP"),
        icon: SettingsIcon(systemImage: "server.rack", color: .brown, size: 34)
      )
      .padding(16)
      Divider()
      SettingsPage {
        SettingsGroup {
          TextField(AppLocalization.string("Registration ID"), text: $draft.server.id).disabled(
            !isNew)
          Toggle(AppLocalization.string("Enabled"), isOn: $draft.server.enabled)
          Picker(AppLocalization.string("Transport"), selection: $draft.server.transport) {
            Text("Local process", bundle: AppLocalization.resourceBundle).tag(MCPTransport.stdio)
            Text("Streamable HTTP", bundle: AppLocalization.resourceBundle).tag(
              MCPTransport.streamableHTTP)
            if draft.server.transport == .http { Text(verbatim: "HTTP").tag(MCPTransport.http) }
            if draft.server.transport == .sse { Text(verbatim: "SSE").tag(MCPTransport.sse) }
          }
        }
        SettingsGroup {
          if draft.server.transport == .stdio {
            TextField(
              AppLocalization.string("Executable"),
              text: Binding(get: { draft.server.command ?? "" }, set: { draft.server.command = $0 })
            )
            codeEditor("Arguments (JSON array)", text: $draft.argumentsJSON)
            TextField(
              AppLocalization.string("Working directory"),
              text: Binding(get: { draft.server.cwd ?? "project" }, set: { draft.server.cwd = $0 }))
          } else {
            TextField(
              AppLocalization.string("Server URL"),
              text: Binding(get: { draft.server.url ?? "" }, set: { draft.server.url = $0 }))
            MCPHTTPAuthenticationFields(
              authentication: $draft.server.authentication,
              endpoint: draft.server.url ?? "", account: "mcp.\(draft.server.id)")
          }
        }
        SettingsGroup(
          footer: draft.server.allowAnyTool ? nil : "An empty selection exposes no tools."
        ) {
          Picker(AppLocalization.string("Tool exposure"), selection: $draft.server.exposure) {
            Text("Gateway calls", bundle: AppLocalization.resourceBundle).tag(MCPExposure.gateway)
            Text("Reexport tools", bundle: AppLocalization.resourceBundle).tag(MCPExposure.reexport)
          }
          .onChange(of: draft.server.exposure) { _, exposure in
            if exposure == .reexport && draft.server.prefix == nil {
              draft.server.prefix = draft.server.id
            }
          }
          if draft.server.exposure == .reexport {
            TextField(
              AppLocalization.string("Tool prefix"),
              text: Binding(get: { draft.server.prefix ?? "" }, set: { draft.server.prefix = $0 }))
            Text(
              "An empty prefix preserves original tool names. Conflicts are rejected.",
              bundle: AppLocalization.resourceBundle
            ).font(.caption).foregroundStyle(.secondary)
          }
          Toggle(
            AppLocalization.string("All current and future tools"), isOn: $draft.server.allowAnyTool
          )
          if !draft.server.allowAnyTool {
            codeEditor(
              "Allowed tool names, one per line", text: $draft.allowedToolsText, height: 70)
          }
        }
        SettingsGroup {
          DisclosureGroup(AppLocalization.string("Advanced")) {
            codeEditor("Environment (JSON object)", text: $draft.environmentJSON)
            codeEditor("Host risk classifications (JSON object)", text: $draft.riskJSON)
            Toggle(AppLocalization.string("Scoped host services"), isOn: $draft.server.hostServices)
              .disabled(draft.server.transport != .stdio)
            Text(
              "External dependencies are user-managed. Host services do not grant local administration.",
              bundle: AppLocalization.resourceBundle
            ).font(.caption).foregroundStyle(.secondary)
          }
        }
      }
      if let errorMessage = errorMessage ?? model.errorMessage {
        Text(verbatim: errorMessage)
          .foregroundStyle(.red)
          .textSelection(.enabled)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(16)
      }
      ManagementSheetActions {
        Spacer()
        Button(AppLocalization.string("Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
        Button(AppLocalization.string("Review")) {
          Task {
            do {
              let server = try draft.value()
              if await model.review(isNew ? .add(server) : .configure(server)) { dismiss() }
            } catch { errorMessage = AppLocalization.errorDescription(error) }
          }
        }.keyboardShortcut(.defaultAction)
      }
      .disabled(model.isBusy)
    }
    .frame(minWidth: 500, idealWidth: 640, minHeight: 460, idealHeight: 710)
  }

  private func codeEditor(_ title: String, text: Binding<String>, height: CGFloat = 55) -> some View
  {
    let label = AppLocalization.string(title)
    return VStack(alignment: .leading, spacing: 6) {
      Text(verbatim: label)
      TextEditor(text: text)
        .font(.body.monospaced())
        .frame(minHeight: height)
        .padding(5)
        .background(.background, in: RoundedRectangle(cornerRadius: 6))
        .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(.separator) }
        .accessibilityLabel(label)
    }
  }
}

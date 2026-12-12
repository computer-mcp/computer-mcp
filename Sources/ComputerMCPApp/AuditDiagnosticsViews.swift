import AppKit
import ComputerMCPConfiguration
import ComputerMCPControlPlane
import ComputerMCPCore
import ComputerMCPMacOS
import SwiftUI

struct AuditView: View {
  @EnvironmentObject private var model: ComputerMCPAppModel

  var body: some View {
    VStack(spacing: 0) {
      SettingsRow(
        "Audit", detail: "Redacted capability decisions and execution outcomes",
        icon: SettingsIcon(.audit, size: 38)
      ) {}
      .padding(.horizontal, 20)
      .padding(.vertical, 14)
      Divider()

      switch model.audit {
      case .idle, .loading:
        LoadingProjectView(title: "Loading audit log")
      case .failed(let message):
        FailedProjectView(message: message) {
          model.refresh(.audit)
        }
      case .loaded(let entries) where entries.isEmpty:
        EmptyProjectView(
          title: "No audit entries",
          detail: "Capability decisions will appear here after the gateway processes calls.",
          systemImage: "list.bullet.rectangle"
        )
      case .loaded(let entries):
        auditList(entries)
      }
    }
    .frame(maxWidth: 720)
    .toolbar {
      ToolbarItem(placement: .primaryAction) {
        RefreshButton { model.refresh(.audit) }
      }
    }
    .searchable(
      text: $model.auditQuery, placement: .toolbar,
      prompt: Text("Filter audit", bundle: AppLocalization.resourceBundle))
  }

  private func auditList(_ entries: [AuditEntrySummary]) -> some View {
    let filtered = entries.filter { entry in
      guard !model.auditQuery.isEmpty else {
        return true
      }
      return entry.caller.localizedCaseInsensitiveContains(model.auditQuery)
        || entry.capability.localizedCaseInsensitiveContains(model.auditQuery)
        || entry.requestID.localizedCaseInsensitiveContains(model.auditQuery)
        || entry.summary.localizedCaseInsensitiveContains(model.auditQuery)
        || (entry.projectName?.localizedCaseInsensitiveContains(model.auditQuery) ?? false)
    }

    return Group {
      if filtered.isEmpty {
        EmptyProjectView(
          title: "No matching audit entries",
          detail: "Change the filter to see other decisions.",
          systemImage: "line.3.horizontal.decrease.circle"
        )
      } else {
        List(filtered) { entry in
          AuditRow(entry: entry)
            .listRowSeparator(.visible, edges: .bottom)
        }
        .listStyle(.inset)
        .scrollContentBackground(.hidden)
      }
    }
  }
}

private struct AuditRow: View {
  let entry: AuditEntrySummary

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack(spacing: 8) {
        Text(verbatim: entry.capability)
          .font(.body.monospaced().weight(.medium))
          .fixedSize(horizontal: false, vertical: true)
        Text(verbatim: entry.caller)
          .font(.callout)
          .foregroundStyle(.secondary)
        Spacer(minLength: 0)
        StateBadge(text: entry.decision.label, color: entry.decision.color)
          .fixedSize()
      }
      let summary = AppLocalization.string(entry.summary)
      Text(verbatim: summary)
        .lineLimit(2)
        .help(Text(verbatim: summary))
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 12) {
          request
          execution
        }
        VStack(alignment: .leading, spacing: 3) {
          HStack(spacing: 12) { request }
          HStack(spacing: 12) { execution }
        }
      }
      .font(.caption)
      .foregroundStyle(.secondary)
    }
    .padding(.vertical, 6)
  }

  @ViewBuilder
  private var request: some View {
    Text(verbatim: DateFormatter.computerMCPDateTime.string(from: entry.timestamp))
    AppLocalization.verbatimText(
      AppLocalization.formatted("Request %@", String(entry.requestID.prefix(12)))
    )
    .textSelection(.enabled)
  }

  @ViewBuilder
  private var execution: some View {
    if let projectName = entry.projectName {
      Label(projectName, systemImage: "folder")
        .lineLimit(1)
        .truncationMode(.middle)
        .help(Text(verbatim: projectName))
    }
    if let outputByteCount = entry.outputByteCount {
      AppLocalization.verbatimText(AppLocalization.formatted("%@ B", String(outputByteCount)))
        .fixedSize()
    }
    if let inputDigest = entry.inputDigest {
      AppLocalization.verbatimText(
        AppLocalization.formatted("Input %@", String(inputDigest.prefix(12)))
      )
      .fixedSize()
      .textSelection(.enabled)
    }
  }
}

struct DiagnosticsView: View {
  @EnvironmentObject private var model: ComputerMCPAppModel
  @State private var manifestEditor: ManifestEditorPresentation?
  @State private var pendingRollback: ManifestRevisionSummary?

  var body: some View {
    SettingsPage(refresh: { model.refresh(.diagnostics) }) {
      SettingsGroup {
        SettingsRow(
          "Diagnostics", detail: "Runtime checks and redacted support bundle",
          icon: SettingsIcon(.diagnostics, size: 38)
        ) {
          Button(action: chooseExportDestination) {
            Label("Export", systemImage: "square.and.arrow.up")
          }
          .buttonStyle(.bordered)
          .buttonBorderShape(.capsule)
          .disabled(model.isActionRunning("diagnostics.export"))
        }
      }

      switch model.diagnostics {
      case .idle, .loading:
        LoadingProjectView(title: "Running diagnostics")
      case .failed(let message):
        FailedProjectView(message: message) {
          model.refresh(.diagnostics)
        }
      case .loaded(let snapshot):
        support(snapshot)
        checks(snapshot.items)
        configuration(snapshot.manifest)
      }
    }
    .sheet(item: $manifestEditor) { presentation in
      ManifestEditorView(presentation: presentation)
        .environmentObject(model)
    }
    .alert(item: $pendingRollback) { revision in
      Alert(
        title: Text("Roll back configuration?"),
        message: AppLocalization.verbatimText(
          AppLocalization.formatted(
            "Revision %@ will be validated and activated. Existing connections and running tasks will be preserved.",
            String(revision.digest.prefix(12))
          )
        ),
        primaryButton: .destructive(Text("Roll Back")) {
          model.rollbackManifest(to: revision.id)
        },
        secondaryButton: .cancel()
      )
    }
  }

  private func support(_ snapshot: DiagnosticsSnapshot) -> some View {
    SettingsGroup("Support") {
      LabeledContent(
        AppLocalization.string("Generated"),
        value: DateFormatter.computerMCPDateTime.string(from: snapshot.generatedAt)
      )
      LabeledContent(AppLocalization.string("Application support")) {
        pathText(snapshot.applicationSupportDirectory)
      }
      LabeledContent(AppLocalization.string("Logs")) {
        pathText(snapshot.logDirectory)
      }
      if let exportedURL = model.exportedDiagnosticsURL {
        LabeledContent(AppLocalization.string("Last export")) {
          Button {
            NSWorkspace.shared.activateFileViewerSelecting([exportedURL])
          } label: {
            Label(exportedURL.lastPathComponent, systemImage: "checkmark.circle.fill")
              .lineLimit(1)
              .truncationMode(.middle)
          }
          .buttonStyle(.link)
          .help(exportedURL.path)
        }
      }
    }
  }

  private func checks(_ items: [DiagnosticItem]) -> some View {
    SettingsGroup("Checks") {
      if items.isEmpty {
        Text("No diagnostic checks were returned.", bundle: AppLocalization.resourceBundle)
          .foregroundStyle(.secondary)
      }
      ForEach(items) { item in
        HStack(alignment: .firstTextBaseline, spacing: 10) {
          Image(systemName: item.level.systemImage)
            .foregroundStyle(item.level.color)
            .frame(width: 20)
          VStack(alignment: .leading, spacing: 3) {
            let title = Text(verbatim: AppLocalization.string(item.title))
            let value = Text(verbatim: AppLocalization.string(item.value))
              .foregroundStyle(item.level.color)
              .textSelection(.enabled)
            ViewThatFits(in: .horizontal) {
              HStack {
                title
                Spacer(minLength: 10)
                value
              }
              VStack(alignment: .leading, spacing: 3) {
                title
                value.fixedSize(horizontal: false, vertical: true)
              }
            }
            if let detail = item.detail {
              Text(verbatim: AppLocalization.string(detail))
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            }
          }
        }
      }
    }
  }

  private func configuration(_ manifest: ManifestSnapshot) -> some View {
    SettingsGroup("Configuration") {
      LabeledContent(AppLocalization.string("Manifest")) { pathText(manifest.path) }
      HStack {
        AppLocalization.verbatimText(
          AppLocalization.formatted("%@ retained revision(s)", String(manifest.revisions.count))
        )
        .foregroundStyle(.secondary)
        Spacer()
        Button {
          manifestEditor = ManifestEditorPresentation(
            content: manifest.content, baseDigest: manifest.digest)
        } label: {
          Label("Edit", systemImage: "pencil")
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier("manifest.edit")
        .disabled(model.isActionRunning("manifest.save"))
      }
      ForEach(manifest.revisions.prefix(10)) { revision in
        revisionRow(revision)
      }
    }
  }

  private func revisionRow(_ revision: ManifestRevisionSummary) -> some View {
    HStack(spacing: 10) {
      VStack(alignment: .leading, spacing: 3) {
        Text(verbatim: String(revision.digest.prefix(12)))
          .font(.body.monospaced())
        Text(verbatim: DateFormatter.computerMCPDateTime.string(from: revision.createdAt))
          .font(.callout)
          .foregroundStyle(.secondary)
        if let activationError = revision.activationError {
          Text(verbatim: activationError)
            .font(.callout)
            .foregroundStyle(.red)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
        }
      }
      Spacer(minLength: 8)
      if revision.isCurrent {
        StateBadge(text: "Current", color: .green, systemImage: "checkmark.circle.fill")
      } else if revision.activationError == nil {
        Button {
          pendingRollback = revision
        } label: {
          Label("Roll Back", systemImage: "arrow.uturn.backward")
        }
        .buttonStyle(.bordered)
        .help("Roll back to this revision")
        .disabled(model.isActionRunning("manifest.rollback.\(revision.id)"))
      }
    }
  }

  private func pathText(_ path: String) -> some View {
    Text(verbatim: path)
      .font(.callout.monospaced())
      .lineLimit(1)
      .truncationMode(.middle)
      .textSelection(.enabled)
      .help(path)
  }

  private func chooseExportDestination() {
    let panel = NSSavePanel()
    panel.title = AppLocalization.string("Export Diagnostics")
    panel.prompt = AppLocalization.string("Export")
    panel.nameFieldStringValue = "Computer-MCP-Diagnostics.zip"
    panel.canCreateDirectories = true

    panel.begin { response in
      guard response == .OK, let url = panel.url else {
        return
      }
      Task { @MainActor in
        model.exportDiagnostics(to: url)
      }
    }
  }
}

private struct ManifestEditorPresentation: Identifiable {
  let id = UUID()
  var content: String
  /// The manifest the editor opened, kept for the whole edit.
  let baseDigest: String
}

private struct ManifestEditorView: View {
  @Environment(\.dismiss) private var dismiss
  @EnvironmentObject private var model: ComputerMCPAppModel
  @State private var content: String
  private let baseDigest: String

  init(presentation: ManifestEditorPresentation) {
    _content = State(initialValue: presentation.content)
    baseDigest = presentation.baseDigest
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      SettingsRow(
        "Gateway Manifest", detail: "Changes are validated, versioned, and activated atomically.",
        icon: SettingsIcon(systemImage: "doc.text", color: .gray, size: 32)
      ) {}
      TextEditor(text: $content)
        .configurationEditorStyle()
        .accessibilityLabel(AppLocalization.string("Gateway Manifest"))

      HStack {
        Button {
          content = DefaultGatewayConfiguration.manifest
        } label: {
          Label("Load Built-in Defaults", systemImage: "arrow.counterclockwise")
        }
        .accessibilityIdentifier("manifest.load-built-in-defaults")
        .help("Replace the editor content with the built-in manifest")
        Spacer()
        Button(AppLocalization.string("Cancel")) {
          dismiss()
        }
        .keyboardShortcut(.cancelAction)
        Button(AppLocalization.string("Validate and Activate")) {
          model.saveManifest(content, expectedDigest: baseDigest)
          dismiss()
        }
        .accessibilityIdentifier("manifest.validate-and-activate")
        .keyboardShortcut(.defaultAction)
        .disabled(
          content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || model.isActionRunning("manifest.save")
        )
      }
    }
    .padding(20)
    .frame(minWidth: 540, idealWidth: 700, minHeight: 400, idealHeight: 560)
  }
}

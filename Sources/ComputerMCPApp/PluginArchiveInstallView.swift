import ComputerMCPControlPlane
import ComputerMCPPlugins
import SwiftUI
import UniformTypeIdentifiers

struct PluginArchiveInstallView: View {
  @ObservedObject var model: PluginManagementModel
  let revision: Int64
  @Environment(\.dismiss) private var dismiss
  @State private var archive: URL?
  @State private var installed: InstalledPlugin?
  @State private var importing = false
  @State private var pluginID = ""
  @State private var version = ""
  @State private var sha256 = ""

  var body: some View {
    if let installed {
      InstalledPluginActivationView(model: model, installed: installed)
    } else {
      archiveForm
    }
  }

  private var archiveForm: some View {
    PluginSheetLayout(title: "Install archive", error: model.errorMessage, refusal: model.refusal) {
      SettingsPage {
        SettingsGroup {
          HStack(spacing: 12) {
            Text(
              "Choose a ZIP, TAR or gzip package and enter its expected identity and SHA-256 from a trusted source.",
              bundle: AppLocalization.resourceBundle
            )
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button {
              importing = true
            } label: {
              Text("Choose archive", bundle: AppLocalization.resourceBundle)
            }
            .fixedSize()
          }
          if let archive {
            Text(verbatim: archive.path)
              .font(.callout.monospaced())
              .fixedSize(horizontal: false, vertical: true)
              .textSelection(.enabled)
          }
        }
        SettingsGroup {
          TextField(text: $pluginID) { Text("Plugin ID", bundle: AppLocalization.resourceBundle) }
          TextField(text: $version) { Text("Version", bundle: AppLocalization.resourceBundle) }
          TextField(text: $sha256) { Text("SHA-256", bundle: AppLocalization.resourceBundle) }
            .font(.system(.body, design: .monospaced))
        }
        SettingsGroup {
          Text(
            "A matching digest verifies the archive bytes, not an official publisher. New plugins start disabled. Updates keep host settings and earlier versions.",
            bundle: AppLocalization.resourceBundle
          )
          Text(
            "External dependencies are not installed. Use an earlier source in the plugin details to roll back.",
            bundle: AppLocalization.resourceBundle
          )
        }
        .font(.callout)
        .foregroundStyle(.secondary)
      }
      .disabled(model.isSaving)
    } actions: {
      HStack {
        if model.isSaving { ProgressView().controlSize(.small) }
        Spacer()
        Button {
          dismiss()
        } label: {
          Text("Cancel", bundle: AppLocalization.resourceBundle)
        }
        .keyboardShortcut(.cancelAction)
        Button {
          install()
        } label: {
          Text("Install", bundle: AppLocalization.resourceBundle)
        }
        .keyboardShortcut(.defaultAction)
        .disabled(archive == nil || pluginID.isEmpty || version.isEmpty || sha256.isEmpty)
      }
      .disabled(model.isSaving)
    }
    .frame(minWidth: 520, idealWidth: 620, minHeight: 440, idealHeight: 480)
    .interactiveDismissDisabled(model.isSaving)
    .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { result in
      switch result {
      case .success(let url): archive = url
      case .failure(let error): model.report(error)
      }
    }
  }

  private func install() {
    guard let archive else { return }
    do {
      let pluginID = pluginID
      let change = PluginHostChange.installArchive(
        archive: archive, sha256: sha256, pluginID: pluginID, version: try PluginVersion(version))
      Task {
        let accessing = archive.startAccessingSecurityScopedResource()
        defer { if accessing { archive.stopAccessingSecurityScopedResource() } }
        guard let result = await model.install(change, expectedRevision: revision) else { return }
        if result.requiresActivation { installed = result } else { dismiss() }
      }
    } catch { model.report(error) }
  }
}

struct InstalledPluginActivationView: View {
  @Environment(\.dismiss) private var dismiss
  @ObservedObject var model: PluginManagementModel
  let installed: InstalledPlugin
  @State private var enablement: ProviderEnablementReview?

  var body: some View {
    if let enablement {
      PluginEnablementReviewForm(model: model, review: enablement) { approved in
        self.enablement = nil
        if approved { dismiss() }
      }
    } else {
      VStack(alignment: .leading, spacing: 16) {
        HStack(spacing: 12) {
          SettingsIcon(systemImage: "checkmark", color: .green, size: 36)
          VStack(alignment: .leading, spacing: 3) {
            Text("Plugin installed", bundle: AppLocalization.resourceBundle)
              .font(.headline)
              .accessibilityAddTraits(.isHeader)
            Text(verbatim: installed.id).foregroundStyle(.secondary).textSelection(.enabled)
          }
        }
        if let error = model.errorMessage {
          PluginErrorMessage(message: error, refusal: model.refusal)
        }
        HStack {
          if model.isSaving { ProgressView().controlSize(.small) }
          Spacer()
          Button {
            dismiss()
          } label: {
            Text("Close", bundle: AppLocalization.resourceBundle)
          }
          .keyboardShortcut(.cancelAction)
          Button {
            Task {
              if await model.enableInstalled(installed) {
                dismiss()
              } else {
                enablement = model.enablementReview
              }
            }
          } label: {
            if installed.needsSourceReview {
              Text("Review changes…", bundle: AppLocalization.resourceBundle)
            } else {
              Text("Enable…", bundle: AppLocalization.resourceBundle)
            }
          }
          .keyboardShortcut(.defaultAction)
          .accessibilityIdentifier("plugin.install.enable")
        }
        .disabled(model.isSaving)
      }
      .padding(24)
      .frame(width: 460)
      .interactiveDismissDisabled(model.isSaving)
    }
  }
}

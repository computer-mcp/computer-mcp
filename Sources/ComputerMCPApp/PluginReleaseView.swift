import ComputerMCPControlPlane
import ComputerMCPPlugins
import SwiftUI

struct PluginReleaseView: View {
  @ObservedObject var management: PluginManagementModel
  let selection: PluginReleaseSelection
  @StateObject private var model: PluginReleaseModel
  @State private var selectedID: String?
  @State private var installed: InstalledPlugin?
  @Environment(\.dismiss) private var dismiss
  @Environment(\.locale) private var locale

  init(
    management: PluginManagementModel, selection: PluginReleaseSelection, model: PluginReleaseModel
  ) {
    self.management = management
    self.selection = selection
    _model = StateObject(wrappedValue: model)
  }

  var body: some View {
    if let installed {
      InstalledPluginActivationView(model: management, installed: installed)
    } else {
      releasePicker
    }
  }

  private var releasePicker: some View {
    PluginSheetLayout(
      title: "Choose release archive", error: management.errorMessage, refusal: management.refusal
    ) {
      releaseControls
      if let result = model.result {
        SettingsPage {
          releaseSummary(result)
          archives(result)
        }
        .id(result.tag)
        .id(result.page)
      } else {
        Spacer()
      }
      installationNotice
    } actions: {
      Spacer()
      Button {
        dismiss()
      } label: {
        Text("Close", bundle: AppLocalization.resourceBundle)
      }
      .keyboardShortcut(.cancelAction)
      .disabled(management.isSaving)
      Button {
        install()
      } label: {
        Text("Download and install", bundle: AppLocalization.resourceBundle)
      }
      .keyboardShortcut(.defaultAction)
      .disabled(selectedArtifact == nil || !model.canInstall || stale || management.isSaving)
    }
    .frame(minWidth: 560, idealWidth: 720, minHeight: 480, idealHeight: 680)
    .interactiveDismissDisabled(management.isSaving)
    .task { if model.result == nil { await model.search() } }
    .onDisappear { model.cancel() }
  }

  private var releaseControls: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(verbatim: selection.entry.repository)
        .foregroundStyle(.secondary)
        .textSelection(.enabled)
      HStack {
        Picker(selection: $model.tag) {
          Text("Latest compatible stable release", bundle: AppLocalization.resourceBundle).tag("")
          ForEach(model.result?.versions ?? [], id: \.tag) { version in
            Text(verbatim: version.tag).tag(version.tag)
          }
        } label: {
          Text("Release", bundle: AppLocalization.resourceBundle)
        }
        .onChange(of: model.tag) { _, _ in load() }
        Button {
          load()
        } label: {
          Text("Load release", bundle: AppLocalization.resourceBundle)
        }
      }.disabled(model.isLoading || management.isSaving)
      if model.isLoading {
        HStack {
          ProgressView().controlSize(.small)
          Text("Loading release archives", bundle: AppLocalization.resourceBundle)
          Spacer()
          Button {
            model.cancel()
          } label: {
            Text("Cancel", bundle: AppLocalization.resourceBundle)
          }
        }
      }
      if let error = model.errorMessage {
        PluginErrorMessage(message: error, refusal: model.refusal)
      }
    }
    .padding(.horizontal, 20)
    .padding(.top, 10)
  }

  private func releaseSummary(_ result: GitHubPluginReleaseArtifacts) -> some View {
    SettingsGroup {
      HStack {
        Text(
          verbatim:
            "\(result.declaration.pluginID) · \(result.declaration.version) · \(result.tag)")
        if result.prerelease {
          Text("Prerelease", bundle: AppLocalization.resourceBundle).foregroundStyle(.orange)
        }
      }
      if !result.issues.isEmpty {
        ForEach(Array(result.issues.enumerated()), id: \.offset) { _, issue in
          switch PluginReleaseIssuePresentation(issue, locale: locale) {
          case .refusal(let refusal):
            PluginRefusalNotice(refusal: refusal)
          case .message(let message):
            Label {
              Text(verbatim: message)
            } icon: {
              Image(systemName: "exclamationmark.triangle.fill")
                .symbolRenderingMode(.multicolor)
            }
          }
        }
      }
      if result.catalog?.stale == true {
        StalePluginCatalogNotice()
      }
      if let version = result.versions.first(where: { $0.tag == result.tag }),
        !version.dependencies.isEmpty
      {
        DisclosureGroup {
          ForEach(version.dependencies, id: \.id) { dependency in
            Text(verbatim: dependency.instructions).textSelection(.enabled)
          }
        } label: {
          Text("Prerequisites", bundle: AppLocalization.resourceBundle)
        }
      }
    }
  }

  private func archives(_ result: GitHubPluginReleaseArtifacts) -> some View {
    SettingsGroup {
      if result.artifacts.isEmpty {
        Text(
          "No installable archives on this release page.", bundle: AppLocalization.resourceBundle
        )
        .foregroundStyle(.secondary)
      } else {
        List(result.artifacts, selection: $selectedID) { artifact in
          VStack(alignment: .leading, spacing: 5) {
            HStack {
              Text(verbatim: artifact.name).fontWeight(.medium)
              Spacer(minLength: 0)
              AppLocalization.verbatimText(
                ByteCountFormatter.string(fromByteCount: artifact.size, countStyle: .file)
              )
              .foregroundStyle(.secondary)
              .fixedSize()
            }
            Text(verbatim: "SHA-256: \(artifact.sha256)")
              .font(.caption.monospaced())
              .fixedSize(horizontal: false, vertical: true)
              .textSelection(.enabled)
          }
          .padding(.vertical, 4)
          .tag(artifact.id)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 64)
        .frame(height: CGFloat(min(result.artifacts.count, 3)) * 64 + 8)
        .accessibilityLabel(Text("Choose release archive", bundle: AppLocalization.resourceBundle))
        .disabled(management.isSaving || !model.canInstall)
      }
      HStack {
        PluginPageButtons(page: result.page, nextPage: result.nextPage, navigate: page)
        Spacer()
        AppLocalization.verbatimText(
          AppLocalization.formatted("Asset page %@", locale: locale, String(result.page))
        )
        .foregroundStyle(.secondary)
      }
      .disabled(model.isLoading || management.isSaving)
      PluginSourceDetails(entry: result.declaration, releaseID: result.releaseID)
    }
  }

  private var installationNotice: some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(
        "Choose an archive for your Mac. The App checks compatibility and source again before installation. Publisher provenance is not a signature.",
        bundle: AppLocalization.resourceBundle
      )
      .font(.caption).foregroundStyle(.secondary)
      Text(
        "New plugins start disabled. Updates keep host settings and earlier versions. External dependencies are not installed.",
        bundle: AppLocalization.resourceBundle
      )
      .font(.caption).foregroundStyle(.secondary)
      if stale {
        Text(
          "Plugin settings changed. Close and reopen this window before installing.",
          bundle: AppLocalization.resourceBundle
        )
        .foregroundStyle(.orange)
      }
      if management.isSaving {
        HStack {
          ProgressView().controlSize(.small)
          if management.isCancelling {
            Text("Cancelling and checking the result…", bundle: AppLocalization.resourceBundle)
          } else {
            Text("Downloading, checking and installing…", bundle: AppLocalization.resourceBundle)
          }
          Button {
            management.cancelChange()
          } label: {
            Text("Cancel installation", bundle: AppLocalization.resourceBundle)
          }
          .disabled(management.isCancelling)
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, 20)
    .padding(.bottom, 12)
  }

  private var stale: Bool { management.snapshot?.state.revision != selection.revision }
  private var selectedArtifact: GitHubPluginArtifact? {
    model.result?.artifacts.first { $0.id == selectedID }
  }
  private func load() {
    selectedID = nil
    Task { await model.search() }
  }
  private func page(_ page: Int) {
    selectedID = nil
    Task { await model.page(page) }
  }
  private func install() {
    guard let artifact = selectedArtifact, model.canInstall, !stale else { return }
    Task {
      guard
        let result = await management.install(
          .installRelease(artifact), expectedRevision: selection.revision)
      else { return }
      if result.requiresActivation { installed = result } else { dismiss() }
    }
  }
}

/// How a release issue is shown: refusals name the side to update; other issues show their message.
enum PluginReleaseIssuePresentation: Equatable {
  case refusal(PluginCompatibilityRefusal)
  case message(String)

  init(_ issue: PluginCatalogIssue, locale: Locale) {
    if let refusal = issue.refusal {
      self = .refusal(refusal)
    } else if issue.code == "plugin.catalog.withdrawn" {
      self = .message(issue.message)
    } else {
      self = .message(
        AppLocalization.errorDescription(
          issue.message, preferredLocalizations: [locale.identifier]))
    }
  }
}

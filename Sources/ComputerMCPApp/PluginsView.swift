import ComputerMCPControlPlane
import ComputerMCPPlugins
import SwiftUI
import UniformTypeIdentifiers

struct PluginsView: View {
  @ObservedObject var model: PluginManagementModel
  @Environment(\.locale) private var locale
  @State private var importing = false
  @State private var importRevision: Int64 = 0
  @State private var sheet: PluginSheet?
  @State private var removal: PluginRemoval?

  var body: some View {
    SettingsPage(refresh: reload) {
      packageActions
      if let snapshot = model.snapshot {
        let ids = model.pluginIDs
        if ids.isEmpty {
          EmptyProjectView(
            title: "No plugins registered",
            detail: "Add a local package to review its contributions before enabling it.",
            systemImage: "puzzlepiece.extension")
        } else {
          pluginList(ids, snapshot: snapshot)
          if let id = model.selectedID {
            details(id: id, snapshot: snapshot)
              .disabled(model.isSaving)
          }
        }
      } else if model.isRefreshing {
        LoadingProjectView(title: "Loading plugins")
      } else {
        FailedProjectView(
          message: model.errorMessage ?? AppLocalization.string("Unavailable"), retry: reload
        )
        .textSelection(.enabled)
      }
    }
    .safeAreaInset(edge: .bottom, spacing: 0) {
      if let error = model.errorMessage, model.snapshot != nil || model.refusal != nil {
        VStack(spacing: 0) {
          Divider()
          PluginErrorMessage(message: error, refusal: model.refusal) { sheet = .search }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
        .background(.regularMaterial)
      }
    }
    .task { await model.reload() }
    .fileImporter(isPresented: $importing, allowedContentTypes: [.folder]) { result in
      switch result {
      case .success(let url):
        let revision = importRevision
        Task {
          let accessing = url.startAccessingSecurityScopedResource()
          defer { if accessing { url.stopAccessingSecurityScopedResource() } }
          await model.apply(.registerDevelopment(url), expectedRevision: revision)
        }
      case .failure(let error): model.report(error)
      }
    }
    .sheet(item: $sheet) { sheet in
      switch sheet {
      case .settings(let draft): PluginSettingsEditor(model: model, initial: draft)
      case .search: PluginCatalogView(management: model)
      case .install(let revision): PluginArchiveInstallView(model: model, revision: revision)
      case .doctor(let doctor): PluginDoctorView(model: doctor)
      case .enablement(let review):
        PluginEnablementReviewForm(model: model, review: review) { _ in self.sheet = nil }
      }
    }
    .alert(item: $removal) { pending in
      Alert(
        title: Text(
          LocalizedStringKey(
            pending.artifact ? "Uninstall this archive?" : "Remove local registration?"),
          bundle: AppLocalization.resourceBundle),
        message: Text(
          LocalizedStringKey(
            pending.artifact
              ? "Only this installation's owned files will be removed. Host settings, other versions and external dependencies will be kept."
              : "Package files and saved host settings will be kept."),
          bundle: AppLocalization.resourceBundle),
        primaryButton: .destructive(
          Text(
            LocalizedStringKey(pending.artifact ? "Uninstall" : "Remove registration"),
            bundle: AppLocalization.resourceBundle)
        ) {
          Task {
            await model.apply(
              pending.artifact
                ? .uninstallArtifact(installationID: pending.id)
                : .removeDevelopment(installationID: pending.id), expectedRevision: pending.revision
            )
          }
        }, secondaryButton: .cancel())
    }
  }

  private func reload() {
    Task { await model.reload() }
  }

  private var packageActions: some View {
    SettingsGroup {
      SettingsRow(
        "Plugins", detail: "Packages that contribute MCP, CLI, and skills",
        icon: SettingsIcon(.plugins, size: 38)
      ) {
        if model.isSaving { ProgressView().controlSize(.small) }
        Button {
          sheet = .search
        } label: {
          Label {
            Text("Search official plugins", bundle: AppLocalization.resourceBundle)
          } icon: {
            Image(systemName: "magnifyingglass")
          }
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .disabled(model.isSaving)
      }
      HStack {
        Button {
          importRevision = model.snapshot?.state.revision ?? 0
          importing = true
        } label: {
          Label {
            Text("Add local package", bundle: AppLocalization.resourceBundle)
          } icon: {
            Image(systemName: "plus")
          }
        }
        Button {
          sheet = .install(revision: model.snapshot?.state.revision ?? 0)
        } label: {
          Text("Install archive", bundle: AppLocalization.resourceBundle)
        }
        Spacer(minLength: 0)
        Button {
          let revision = model.snapshot?.state.revision ?? 0
          Task { await model.apply(.recover, expectedRevision: revision) }
        } label: {
          Text("Retry file recovery", bundle: AppLocalization.resourceBundle)
        }
      }
      .disabled(model.snapshot == nil || model.isSaving)
      if let error = model.snapshot?.recoveryError {
        Label {
          Text(verbatim: AppLocalization.string(error, locale: locale)).textSelection(.enabled)
        } icon: {
          Image(systemName: "exclamationmark.triangle.fill").symbolRenderingMode(.multicolor)
        }
      }
    }
  }

  private func pluginList(_ ids: [String], snapshot: PluginHostSnapshot) -> some View {
    SettingsGroup {
      List(ids, id: \.self, selection: $model.selectedID) { id in
        HStack(spacing: 8) {
          Text(verbatim: id).lineLimit(1).truncationMode(.middle).help(id)
          Spacer(minLength: 0)
          Group {
            if let refusal = Self.refusals(for: id, in: snapshot).first {
              PluginRefusalStatus(refusal: refusal)
            } else {
              statusLabel(id: id, snapshot: snapshot)
            }
          }
          .font(.callout)
          .foregroundStyle(.secondary)
          .layoutPriority(1)
        }
        .tag(id)
      }
      .listStyle(.plain)
      .scrollContentBackground(.hidden)
      .environment(\.defaultMinListRowHeight, 32)
      .frame(height: CGFloat(min(ids.count, 5)) * 32 + 8)
      .accessibilityLabel(Text("Plugins", bundle: AppLocalization.resourceBundle))
    }
  }

  @ViewBuilder
  private func statusLabel(id: String, snapshot: PluginHostSnapshot) -> some View {
    if snapshot.pendingSourceReviews.contains(id) {
      Text("Review required", bundle: AppLocalization.resourceBundle)
    } else if snapshot.settings(for: id).enabled {
      Text("Enabled", bundle: AppLocalization.resourceBundle)
    } else {
      Text("Disabled", bundle: AppLocalization.resourceBundle)
    }
  }

  private func changeEnabled(_ enabled: Bool, id: String, revision: Int64) {
    Task {
      await model.apply(.enabled(pluginID: id, enabled), expectedRevision: revision)
      if let review = model.enablementReview { sheet = .enablement(review) }
    }
  }

  @ViewBuilder
  private func details(id: String, snapshot: PluginHostSnapshot) -> some View {
    let enabled = snapshot.settings(for: id).enabled
    let needsSourceReview = snapshot.pendingSourceReviews.contains(id)
    let refusals = Self.refusals(for: id, in: snapshot)
    if !refusals.isEmpty {
      SettingsGroup {
        ForEach(Array(refusals.enumerated()), id: \.offset) { _, refusal in
          PluginRefusalNotice(refusal: refusal) { sheet = .search }
        }
      }
    }
    SettingsGroup {
      PluginValue("Plugin", id)
      LabeledContent {
        statusLabel(id: id, snapshot: snapshot)
      } label: {
        Text("Status", bundle: AppLocalization.resourceBundle)
      }
      HStack {
        Button {
          sheet = .settings(PluginSettingsDraft(id: id, snapshot: snapshot))
        } label: {
          Text("Edit settings", bundle: AppLocalization.resourceBundle)
        }
        Spacer(minLength: 0)
        if needsSourceReview {
          Button {
            changeEnabled(true, id: id, revision: snapshot.state.revision)
          } label: {
            Text("Review changes…", bundle: AppLocalization.resourceBundle)
          }
        }
        if enabled || !needsSourceReview {
          Button {
            changeEnabled(!enabled, id: id, revision: snapshot.state.revision)
          } label: {
            if enabled {
              Text("Disable", bundle: AppLocalization.resourceBundle)
            } else {
              Text("Enable", bundle: AppLocalization.resourceBundle)
            }
          }
        }
      }
      .disabled(
        snapshot.state.settings[id] == nil && !snapshot.bundled.contains { $0.manifest.id == id })
    }
    sources(id: id, snapshot: snapshot)
    diagnostics(id: id, snapshot: snapshot)
  }

  private func sources(id: String, snapshot: PluginHostSnapshot) -> some View {
    let selected = snapshot.state.selectedInstallations[id]
    let revision = snapshot.state.revision
    return SettingsGroup(
      "Sources", footer: "Without a matching bundled package, contributions remain unavailable."
    ) {
      ForEach(snapshot.bundled.filter { $0.manifest.id == id }, id: \.manifest.id) { package in
        sourceHeader(
          version: package.manifest.version, kind: .bundled, path: package.root.path,
          selected: selected == nil)
      }
      ForEach(snapshot.state.installations.filter { $0.pluginID == id }) { record in
        VStack(alignment: .leading, spacing: 8) {
          sourceHeader(
            version: record.version, kind: record.source.kind, path: record.source.root.path,
            selected: selected == record.id)
          if let repository = record.source.repository {
            PluginValue("Source repository", repository)
          }
          if let digest = record.source.artifactSHA256 {
            PluginValue("SHA-256", digest).font(.caption.monospaced())
          }
          if let release = record.source.githubRelease {
            PluginValue("Release tag", release.tag)
            PluginValue("Release ID", String(release.releaseID))
            PluginValue("Asset ID", String(release.assetID))
            PluginValue("Commit", release.declaration.revision).font(.caption.monospaced())
          }
          ViewThatFits(in: .horizontal) {
            HStack { sourceActions(record, selected: selected, revision: revision) }
            VStack(alignment: .leading) {
              sourceActions(record, selected: selected, revision: revision)
            }
          }
        }
      }
      Button {
        Task {
          await model.apply(
            .select(pluginID: id, installationID: nil), expectedRevision: revision)
        }
      } label: {
        Text("Use bundled fallback", bundle: AppLocalization.resourceBundle)
      }
    }
  }

  private func sourceHeader(
    version: PluginVersion, kind: PluginSourceKind, path: String, selected: Bool
  ) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack {
        Text(verbatim: version.description).fontWeight(.medium)
        Text(verbatim: kind.displayName(locale: locale)).foregroundStyle(.secondary)
        Spacer(minLength: 0)
        if selected {
          Label {
            Text("Selected", bundle: AppLocalization.resourceBundle)
          } icon: {
            Image(systemName: "checkmark")
          }
          .foregroundStyle(.tint)
        }
      }
      Text(verbatim: path)
        .font(.callout.monospaced())
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        .textSelection(.enabled)
    }
  }

  @ViewBuilder
  private func sourceActions(_ record: PluginInstallationRecord, selected: String?, revision: Int64)
    -> some View
  {
    Button {
      Task {
        await model.apply(
          .select(pluginID: record.pluginID, installationID: record.id), expectedRevision: revision)
      }
    } label: {
      Text("Use this source", bundle: AppLocalization.resourceBundle)
    }
    .disabled(selected == record.id)
    if record.source.kind == .development {
      Button {
        Task {
          await model.apply(.registerDevelopment(record.source.root), expectedRevision: revision)
        }
      } label: {
        Text("Refresh registration", bundle: AppLocalization.resourceBundle)
      }
      Button(role: .destructive) {
        removal = PluginRemoval(id: record.id, revision: revision, artifact: false)
      } label: {
        Text("Remove registration", bundle: AppLocalization.resourceBundle)
      }
    } else if record.source.kind == .artifact {
      Button(role: .destructive) {
        removal = PluginRemoval(id: record.id, revision: revision, artifact: true)
      } label: {
        Text("Uninstall", bundle: AppLocalization.resourceBundle)
      }
    }
  }

  private func diagnostics(id: String, snapshot: PluginHostSnapshot) -> some View {
    SettingsGroup(
      "Registration diagnostics",
      footer:
        "Resolved registrations do not confirm a working connection. Caller permissions still apply."
    ) {
      Button {
        sheet = .doctor(PluginDoctorModel(controlPlane: model.controlPlane, pluginID: id))
      } label: {
        Text("Check package", bundle: AppLocalization.resourceBundle)
      }
      ForEach(snapshot.issues.filter { $0.pluginID == id && $0.refusal == nil }, id: \.message) {
        issue in
        Text(verbatim: issue.message).textSelection(.enabled)
      }
      ForEach(
        Array(
          snapshot.diagnostics.filter { $0.pluginID == id && $0.refusal == nil }.enumerated()),
        id: \.offset
      ) { _, diagnostic in
        VStack(alignment: .leading, spacing: 4) {
          switch diagnostic.code {
          case .dependencyUnavailable:
            Text("Dependency unavailable", bundle: AppLocalization.resourceBundle)
          case .executableUnavailable:
            Text("Executable unavailable", bundle: AppLocalization.resourceBundle)
          case .executableUnverified:
            Text("Executable needs verification", bundle: AppLocalization.resourceBundle)
          case .hostUpdateRequired, .pluginUpdateRequired, .platformUnsupported:
            // Refusals are presented by the notice at the top of the details.
            EmptyView()
          }
          if let dependency = diagnostic.dependencyID { Text(verbatim: dependency) }
          if let inspection = diagnostic.executable {
            Text(inspection.message).textSelection(.enabled)
            Text(inspection.interpreters.last?.executable ?? inspection.executable)
              .font(.caption).textSelection(.enabled)
          }
          if let instructions = diagnostic.instructions {
            Text(verbatim: instructions).textSelection(.enabled)
          }
        }
      }
      ForEach(snapshot.contributions.filter { $0.pluginID == id }, id: \.componentID) {
        contribution in
        PluginValue("Resolved component", contribution.componentID)
      }
    }
  }
}

struct PluginValue: View {
  let label: String
  let value: String

  init(_ label: String, _ value: String) {
    self.label = label
    self.value = value
  }

  var body: some View {
    LabeledContent {
      Text(verbatim: value)
        .fixedSize(horizontal: false, vertical: true)
        .textSelection(.enabled)
    } label: {
      Text(LocalizedStringKey(label), bundle: AppLocalization.resourceBundle)
    }
  }
}

struct PluginSheetLayout<Content: View, Actions: View>: View {
  let title: String
  var error: String? = nil
  var refusal: PluginCompatibilityRefusal? = nil
  @ViewBuilder let content: Content
  @ViewBuilder let actions: Actions

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 10) {
        SettingsIcon(.plugins, size: 28)
        Text(LocalizedStringKey(title), bundle: AppLocalization.resourceBundle)
          .font(.title3.weight(.semibold))
          .accessibilityAddTraits(.isHeader)
        Spacer()
      }
      .padding(.horizontal, 20)
      .padding(.top, 16)
      content
      if let error {
        PluginErrorMessage(message: error, refusal: refusal)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.horizontal, 20)
          .padding(.vertical, 10)
      }
      Divider()
      HStack(spacing: 10) { actions }.padding(16)
    }
    .frame(maxWidth: 720)
  }
}

extension PluginsView {
  /// Distinct refusals across this plugin's sources, in the order the host reported them.
  fileprivate static func refusals(for id: String, in snapshot: PluginHostSnapshot)
    -> [PluginCompatibilityRefusal]
  {
    let reported =
      snapshot.issues.filter { $0.pluginID == id }.compactMap(\.refusal)
      + snapshot.diagnostics.filter { $0.pluginID == id }.compactMap(\.refusal)
    return reported.reduce(into: []) { distinct, refusal in
      if !distinct.contains(refusal) { distinct.append(refusal) }
    }
  }
}

private struct PluginRemoval: Identifiable {
  let id: String
  let revision: Int64
  let artifact: Bool
}

private enum PluginSheet: Identifiable {
  case settings(PluginSettingsDraft)
  case search
  case install(revision: Int64)
  case doctor(PluginDoctorModel)
  case enablement(ProviderEnablementReview)

  var id: String {
    switch self {
    case .settings(let draft): "settings-\(draft.id)"
    case .search: "search"
    case .install: "install"
    case .doctor(let doctor): "doctor-\(doctor.pluginID)"
    case .enablement(let review): review.id.uuidString
    }
  }
}

extension PluginSourceKind {
  fileprivate func displayName(locale: Locale) -> String {
    switch self {
    case .development: AppLocalization.string("Local development", locale: locale)
    case .bundled: AppLocalization.string("Bundled", locale: locale)
    case .artifact: AppLocalization.string("Installed archive", locale: locale)
    }
  }
}

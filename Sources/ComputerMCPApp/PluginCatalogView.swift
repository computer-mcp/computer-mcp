import ComputerMCPControlPlane
import ComputerMCPPlugins
import SwiftUI

struct PluginCatalogView: View {
  @ObservedObject var management: PluginManagementModel
  @ObservedObject var model: PluginCatalogModel
  @State private var release: PluginReleaseSelection?
  @Environment(\.dismiss) private var dismiss
  @Environment(\.locale) private var locale

  init(management: PluginManagementModel) {
    self.management = management
    model = management.catalog
  }

  var body: some View {
    PluginSheetLayout(title: "Official plugin search") {
      searchControls
      if let result = model.result {
        SettingsPage {
          catalogSummary(result)
          SettingsGroup {
            if result.entries.isEmpty {
              Text("No matching plugins.", bundle: AppLocalization.resourceBundle)
                .foregroundStyle(.secondary)
            }
            ForEach(result.entries) { entry in
              entryView(entry)
            }
          }
          if !result.issues.isEmpty {
            catalogIssues(result.issues)
          }
        }
        .id(result.page)
        VStack(alignment: .leading, spacing: 4) {
          Text(
            "Search, filters and pages use the cached catalog.",
            bundle: AppLocalization.resourceBundle)
          Text(
            "Official source identifies the publisher, not a verified artifact or signature. Discovery does not install packages or grant access.",
            bundle: AppLocalization.resourceBundle)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
      } else {
        Text(
          "Discovery does not install packages or grant access.",
          bundle: AppLocalization.resourceBundle
        )
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    } actions: {
      if let result = model.result {
        PluginPageButtons(page: result.page, nextPage: result.nextPage) { page in
          Task { await model.page(page) }
        }
        .disabled(model.isLoading)
        Button {
          Task { await model.refresh() }
        } label: {
          Text("Refresh catalog", bundle: AppLocalization.resourceBundle)
        }
        .disabled(model.isLoading)
      }
      Spacer()
      Button {
        dismiss()
      } label: {
        Text("Done", bundle: AppLocalization.resourceBundle)
      }
      .keyboardShortcut(.cancelAction)
    }
    .frame(minWidth: 560, idealWidth: 720, minHeight: 480, idealHeight: 680)
    .task { if model.result == nil { await model.search() } }
    .onDisappear { model.cancel() }
    .sheet(item: $release) { selection in
      PluginReleaseView(
        management: management, selection: selection,
        model: PluginReleaseModel(entry: selection.entry, controlPlane: management.controlPlane))
    }
  }

  private var searchControls: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(
        "Search published official plugins. Results are filtered for this Mac.",
        bundle: AppLocalization.resourceBundle
      )
      .foregroundStyle(.secondary)
      HStack {
        TextField(text: $model.query) {
          Text(
            "Search names, descriptions, or repositories", bundle: AppLocalization.resourceBundle)
        }
        .textFieldStyle(.roundedBorder).onSubmit { Task { await model.search() } }
        Picker(selection: $model.kind) {
          Text("All contributions", bundle: AppLocalization.resourceBundle).tag(
            IntegrationKind?.none)
          Text(verbatim: "MCP").tag(IntegrationKind?.some(.mcp))
          Text(verbatim: "CLI").tag(IntegrationKind?.some(.cli))
          Text("Skills", bundle: AppLocalization.resourceBundle).tag(IntegrationKind?.some(.skills))
        } label: {
          Text("Contribution", bundle: AppLocalization.resourceBundle)
        }
        .labelsHidden().fixedSize()
        Button {
          Task { await model.search() }
        } label: {
          Text("Search", bundle: AppLocalization.resourceBundle)
        }.disabled(model.isLoading)
      }
      if let error = model.errorMessage {
        PluginErrorMessage(message: error, refusal: model.refusal)
        if model.result != nil {
          Text(
            "Previous results are shown below; the latest request failed.",
            bundle: AppLocalization.resourceBundle
          )
          .foregroundStyle(.secondary)
          .textSelection(.enabled)
        }
      }
      if model.isLoading {
        HStack {
          ProgressView().controlSize(.small)
          Text("Searching official catalog", bundle: AppLocalization.resourceBundle)
          Spacer()
          Button {
            model.cancel()
          } label: {
            Text("Cancel search", bundle: AppLocalization.resourceBundle)
          }
        }
      }
    }
    .padding(.horizontal, 20)
    .padding(.top, 10)
  }

  private func catalogSummary(_ result: PluginCatalogSearchResult) -> some View {
    let pageLabel = AppLocalization.formatted(
      "Catalog page %@", locale: locale, String(result.page))
    let fetchedTime = result.fetchedAt.formatted(
      Date.FormatStyle(date: .omitted, time: .shortened).locale(locale))
    return SettingsGroup {
      VStack(alignment: .leading, spacing: 6) {
        HStack {
          Text(verbatim: pageLabel).fontWeight(.medium)
          Spacer()
          Group {
            if result.cached {
              Text("Cached", bundle: AppLocalization.resourceBundle)
            } else {
              Text("Loaded from official catalog", bundle: AppLocalization.resourceBundle)
            }
            Text(verbatim: fetchedTime)
          }
          .foregroundStyle(.secondary)
        }
        if let status = result.catalog {
          let publication = status.generatedAt.formatted(
            Date.FormatStyle(date: .abbreviated, time: .shortened).locale(locale))
          HStack {
            AppLocalization.verbatimText(
              AppLocalization.formatted(
                "Catalog generation %@", locale: locale, String(status.generation)))
            Spacer()
            AppLocalization.verbatimText(
              AppLocalization.formatted("Published %@", locale: locale, publication))
          }
          .font(.callout)
          .foregroundStyle(.secondary)
          if status.stale {
            StalePluginCatalogNotice()
          }
        }
        if !result.query.isEmpty {
          PluginValue("Results for", result.query)
        }
        if let kind = result.kind {
          PluginValue("Contribution", kind.rawValue)
        }
        if !result.issues.isEmpty {
          Label {
            Text(
              "Some catalog data is unavailable. Review the details below.",
              bundle: AppLocalization.resourceBundle)
          } icon: {
            Image(systemName: "exclamationmark.triangle.fill").symbolRenderingMode(.multicolor)
          }
        }
      }
    }
  }

  private func catalogIssues(_ issues: [PluginCatalogIssue]) -> some View {
    SettingsGroup {
      DisclosureGroup {
        ForEach(Array(issues.enumerated()), id: \.offset) { _, issue in
          VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: issue.repository).fontWeight(.medium)
            Text(verbatim: issueMessage(issue))
            Text(verbatim: issue.code).font(.caption).foregroundStyle(.secondary)
          }
          .textSelection(.enabled)
        }
      } label: {
        Text("Catalog issues", bundle: AppLocalization.resourceBundle)
      }
    }
  }

  private func entryView(_ entry: PluginCatalogEntry) -> some View {
    VStack(alignment: .leading, spacing: 7) {
      HStack {
        Text(verbatim: entry.name).fontWeight(.semibold)
        Text(verbatim: entry.version.description).foregroundStyle(.secondary)
        Spacer(minLength: 0)
        Button {
          if let revision = management.snapshot?.state.revision {
            release = PluginReleaseSelection(entry: entry, revision: revision)
          }
        } label: {
          Text("Choose release archive", bundle: AppLocalization.resourceBundle)
        }
        .fixedSize()
        .disabled(management.snapshot == nil || management.isSaving)
      }
      if let summary = entry.summary {
        Text(verbatim: summary).fixedSize(horizontal: false, vertical: true)
      }
      Link(destination: entry.repositoryURL) { Text(verbatim: entry.repository) }
      HStack(spacing: 16) {
        if !entry.mcp.isEmpty {
          Label {
            Text(verbatim: "MCP")
          } icon: {
            Image(systemName: "network")
          }
        }
        if !entry.cli.isEmpty {
          Label {
            Text(verbatim: "CLI")
          } icon: {
            Image(systemName: "terminal")
          }
        }
        if !entry.skills.isEmpty {
          Label {
            Text("Skills", bundle: AppLocalization.resourceBundle)
          } icon: {
            Image(systemName: "book")
          }
        }
      }.font(.caption)
      PluginSourceDetails(entry: entry)
    }
    .padding(.vertical, 4)
  }

  private func issueMessage(_ issue: PluginCatalogIssue) -> String {
    if let status = issue.httpStatus {
      return AppLocalization.formatted(
        "Plugin request failed with HTTP %@.", locale: locale, String(status))
    }
    return AppLocalization.errorDescription(
      issue.message, preferredLocalizations: [locale.identifier])
  }
}

struct StalePluginCatalogNotice: View {
  var body: some View {
    Label {
      Text(
        "Catalog could not be refreshed. Showing saved results.",
        bundle: AppLocalization.resourceBundle)
    } icon: {
      Image(systemName: "exclamationmark.triangle.fill").symbolRenderingMode(.multicolor)
    }
  }
}

struct PluginPageButtons: View {
  let page: Int
  let nextPage: Int?
  let navigate: (Int) -> Void

  var body: some View {
    HStack {
      Button {
        navigate(page - 1)
      } label: {
        Text("Previous page", bundle: AppLocalization.resourceBundle)
      }
      .disabled(page <= 1)
      Button {
        if let nextPage { navigate(nextPage) }
      } label: {
        Text("Next page", bundle: AppLocalization.resourceBundle)
      }
      .disabled(nextPage == nil)
    }
  }
}

struct PluginSourceDetails: View {
  let entry: PluginCatalogEntry
  var releaseID: Int64? = nil

  var body: some View {
    DisclosureGroup {
      if releaseID == nil { PluginValue("Plugin", entry.pluginID) }
      PluginValue("Repository ID", String(entry.repositoryID))
      if let releaseID {
        PluginValue("Release ID", String(releaseID))
      } else {
        PluginValue("Publisher ID", String(entry.publisherID))
      }
      PluginValue("Commit", entry.revision)
      PluginValue("Manifest SHA-256", entry.manifestSHA256)
      if releaseID == nil {
        Link(destination: entry.manifestURL) {
          Text("Open pinned declaration", bundle: AppLocalization.resourceBundle)
        }
      }
    } label: {
      Text("Source details", bundle: AppLocalization.resourceBundle)
    }
    .font(.callout)
    .textSelection(.enabled)
  }
}

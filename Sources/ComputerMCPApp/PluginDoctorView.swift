import ComputerMCPControlPlane
import ComputerMCPPlugins
import SwiftUI

struct PluginDoctorView: View {
  @ObservedObject var model: PluginDoctorModel
  @Environment(\.dismiss) private var dismiss
  @Environment(\.locale) private var locale
  @State private var checkRequest = 0

  var body: some View {
    PluginSheetLayout(title: "Check package", error: model.errorMessage, refusal: model.refusal) {
      SettingsPage {
        SettingsGroup(
          footer:
            "Checks include disabled contributions. Nothing is enabled, executed or installed."
        ) {
          PluginValue("Plugin", model.pluginID)
          if let report = model.report {
            LabeledContent {
              if report.enabled {
                Text("Enabled", bundle: AppLocalization.resourceBundle)
              } else {
                Text("Disabled", bundle: AppLocalization.resourceBundle)
              }
            } label: {
              Text("Status", bundle: AppLocalization.resourceBundle)
            }
            PluginValue("Revision", String(report.revision))
            PluginValue(
              "Checked at", DateFormatter.computerMCPDateTime.string(from: report.checkedAt))
            Label {
              if report.status == .failed {
                Text("Some package checks failed", bundle: AppLocalization.resourceBundle)
              } else {
                Text("Package checks finished", bundle: AppLocalization.resourceBundle)
              }
            } icon: {
              statusIcon(report.status)
            }
            Text(
              "File checks do not confirm a working integration.",
              bundle: AppLocalization.resourceBundle
            )
            .font(.callout).foregroundStyle(.secondary)
          }
        }
        if let report = model.report {
          if !report.dependencies.isEmpty {
            SettingsGroup("External executables") {
              ForEach(report.dependencies) { dependency in
                VStack(alignment: .leading, spacing: 5) {
                  PluginValue("Dependency ID", dependency.id)
                  Text(verbatim: bindingLabel(dependency.resolutionSource))
                    .foregroundStyle(.secondary)
                  if let executable = dependency.executable {
                    Text(verbatim: executable).font(.callout.monospaced()).textSelection(.enabled)
                  }
                  Text(verbatim: dependency.declaration.instructions).textSelection(.enabled)
                }
              }
            }
          }
          ForEach(report.checks) { check in
            checkGroup(check)
          }
          SettingsGroup("Not checked", footer: "File checks do not confirm a working integration.")
          {
            ForEach(report.notChecked, id: \.self) { item in
              Text(verbatim: uncheckedTitle(item))
            }
          }
        }
      }
    } actions: {
      if model.isChecking { ProgressView().controlSize(.small) }
      Button {
        checkRequest += 1
      } label: {
        Text("Check again", bundle: AppLocalization.resourceBundle)
      }
      .disabled(model.isChecking)
      Spacer()
      Button {
        dismiss()
      } label: {
        Text("Done", bundle: AppLocalization.resourceBundle)
      }
      .keyboardShortcut(.cancelAction)
    }
    .frame(minWidth: 520, idealWidth: 640, minHeight: 440, idealHeight: 620)
    .task(id: checkRequest) { await model.check() }
    .onDisappear { model.cancel() }
  }

  private func checkGroup(_ check: PluginDoctorCheck) -> some View {
    SettingsGroup {
      LabeledContent {
        Label {
          Text(verbatim: statusLabel(check.status))
        } icon: {
          statusIcon(check.status)
        }
      } label: {
        VStack(alignment: .leading, spacing: 2) {
          Text(verbatim: checkTitle(check.kind)).fontWeight(.medium)
          if let component = check.componentID {
            Text(verbatim: component).font(.callout).foregroundStyle(.secondary)
          }
        }
      }
      if let refusal = check.refusal {
        PluginRefusalNotice(refusal: refusal)
      } else {
        AppLocalization.verbatimText(AppLocalization.string(check.message, locale: locale))
          .textSelection(.enabled)
      }
      if let dependency = check.dependencyID {
        PluginValue("Dependency ID", dependency)
      }
      if let inspection = check.inspection {
        VStack(alignment: .leading, spacing: 4) {
          Text(verbatim: inspection.path ?? inspection.executable)
          ForEach(Array(inspection.interpreters.enumerated()), id: \.offset) { _, interpreter in
            Text(verbatim: interpreter.path ?? interpreter.executable).foregroundStyle(.secondary)
          }
        }
        .font(.callout.monospaced())
        .textSelection(.enabled)
      }
      if let directory = check.workingDirectory {
        PluginValue("Working directory", directory)
      }
    }
  }

  private func statusIcon(_ status: PluginCheckStatus) -> some View {
    Image(systemName: status == .passed ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
      .foregroundStyle(
        status == .passed ? Color.green : status == .failed ? Color.red : Color.orange
      )
      .accessibilityHidden(true)
  }

  private func statusLabel(_ status: PluginCheckStatus) -> String {
    switch status {
    case .passed: AppLocalization.string("Passed", locale: locale)
    case .failed: AppLocalization.string("Failed", locale: locale)
    case .unverified: AppLocalization.string("Not verified", locale: locale)
    }
  }

  private func checkTitle(_ kind: PluginDoctorCheck.Kind) -> String {
    switch kind {
    case .source: AppLocalization.string("Source", locale: locale)
    case .compatibility: AppLocalization.string("Host compatibility", locale: locale)
    case .executable: AppLocalization.string("Executable", locale: locale)
    case .resources: AppLocalization.string("Skills", locale: locale)
    }
  }

  private func uncheckedTitle(_ value: String) -> String {
    switch value {
    case "runtime_version": AppLocalization.string("Runtime version", locale: locale)
    case "binary_compatibility": AppLocalization.string("Binary compatibility", locale: locale)
    case "connection": AppLocalization.string("Connections", locale: locale)
    case "system_permissions": AppLocalization.string("System permissions", locale: locale)
    default: value
    }
  }

  private func bindingLabel(_ value: String) -> String {
    switch value {
    case "host_override": AppLocalization.string("Host binding", locale: locale)
    case "path": AppLocalization.string("Found in host PATH", locale: locale)
    case "application_bundle":
      AppLocalization.string("Found in installed application", locale: locale)
    case "unresolved": AppLocalization.string("Not resolved", locale: locale)
    default: value
    }
  }
}

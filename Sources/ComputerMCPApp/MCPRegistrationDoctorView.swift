import ComputerMCPControlPlane
import ComputerMCPDownstream
import SwiftUI

struct MCPRegistrationDoctorView: View {
  let registrationID: String
  @ObservedObject var model: MCPRegistrationModel
  @EnvironmentObject private var appModel: ComputerMCPAppModel
  @Environment(\.dismiss) private var dismiss
  @State private var projectID = ""
  @State private var pendingRecovery: MCPProcessReceiptStatus?
  @State private var showsRecovery = false

  var body: some View {
    VStack(spacing: 0) {
      ManagementSheetHeader(
        title: AppLocalization.string("Check connection"), subtitle: registrationID,
        icon: SettingsIcon(.diagnostics, size: 34)
      )
      .padding(16)
      Divider()
      SettingsPage {
        SettingsGroup(
          footer:
            "Checks this MCP’s configuration, credentials and process records. Connection and catalog checks are unavailable in this build."
        ) {
          if case .loaded(let projects) = appModel.projects, !projects.isEmpty {
            Picker(AppLocalization.string("Project"), selection: $projectID) {
              Text("Choose a project", bundle: AppLocalization.resourceBundle).tag("")
              ForEach(projects) { project in
                Text(verbatim: project.displayName).tag(project.id)
              }
            }
            .disabled(model.isBusy)
          } else {
            SettingsRow("Register a project before checking a connection.") {
              Button(AppLocalization.string("Refresh")) { appModel.refresh(.projects) }
            }
          }
        }
        if let report = model.doctorReport,
          report.registrationID == registrationID && report.projectID == projectID
        {
          reportDetails(report)
        }
        if model.processRecovered {
          Text(
            "Process record recovered. Check the connection again when ready; no process was started.",
            bundle: AppLocalization.resourceBundle)
        }
        if let error = model.errorMessage {
          Text(verbatim: error).foregroundStyle(.red).textSelection(.enabled)
        }
      }
      ManagementSheetActions {
        if model.isBusy { ProgressView().controlSize(.small) }
        Spacer()
        Button(AppLocalization.string("Done")) { dismiss() }.keyboardShortcut(.cancelAction)
          .disabled(model.isBusy)
        Button(AppLocalization.string("Check connection")) {
          Task { await model.checkConnection(id: registrationID, projectID: projectID) }
        }.disabled(projectID.isEmpty || model.isBusy)
      }
    }
    .frame(minWidth: 450, idealWidth: 560, minHeight: 320, idealHeight: 480)
    .task {
      model.clearConnectionReport()
      appModel.refresh(.projects)
    }
    .onChange(of: projectID) { _, _ in model.clearConnectionReport() }
    .interactiveDismissDisabled(model.isBusy)
    .alert(
      AppLocalization.string("Recover released record"), isPresented: $showsRecovery,
      presenting: pendingRecovery
    ) { receipt in
      Button(AppLocalization.string("Recover released record"), role: .destructive) {
        Task {
          await model.recoverProcess(id: registrationID, projectID: projectID, receipt: receipt)
        }
      }
      Button(AppLocalization.string("Cancel"), role: .cancel) {}
    } message: { receipt in
      Text(
        verbatim: receipt.id + "\n"
          + AppLocalization.string(
            "Only this reviewed record will be retired. No process or downstream action will be started."
          ))
    }
  }

  @ViewBuilder
  private func reportDetails(_ report: MCPRegistrationDoctorReport) -> some View {
    SettingsGroup(
      footer:
        "Not verified: tool execution, remote profile permissions, system permissions and persistent host services."
    ) {
      Text(verbatim: AppLocalization.string(report.message))
        .fixedSize(horizontal: false, vertical: true)
        .textSelection(.enabled)
      LabeledContent(AppLocalization.string("Checked at")) {
        Text(verbatim: DateFormatter.computerMCPDateTime.string(from: report.checkedAt))
      }
      if let version = report.serverVersion {
        LabeledContent(AppLocalization.string("Server version")) { Text(verbatim: version) }
      }
      if let code = report.errorCode {
        Text(verbatim: code).font(.caption.monospaced()).textSelection(.enabled)
      }
      if let inspection = report.executableInspection {
        LabeledContent(AppLocalization.string("Executable")) {
          Text(verbatim: inspection.path ?? inspection.executable)
            .font(.callout.monospaced())
            .textSelection(.enabled)
        }
      }
    }
    if let receipts = report.processReceipts, !receipts.isEmpty {
      SettingsGroup(
        footer:
          "Recovery requires released process locks and confirmed host authorization cleanup. Damaged or unconfirmed records remain blocked."
      ) {
        ForEach(receipts) { receipt in
          HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
              Text(verbatim: receipt.id).font(.caption.monospaced()).textSelection(.enabled)
              Text(verbatim: processStateLabel(receipt.state))
                .font(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if receipt.recoverable {
              Button(AppLocalization.string("Recover released record")) {
                pendingRecovery = receipt
                showsRecovery = true
              }.disabled(model.isBusy)
            }
          }
        }
      }
    }
  }

  private func processStateLabel(_ state: String) -> String {
    let key =
      switch state {
      case "running": "Host session is active"
      case "stopped": "Process has stopped"
      case "cleanup_pending": "Waiting for process cleanup"
      case "cleanup_failed": "Process cleanup needs recovery"
      case "host_cleanup_unconfirmed": "Host authorization cleanup is unconfirmed"
      default: "Process record is damaged"
      }
    return AppLocalization.string(key)
  }
}

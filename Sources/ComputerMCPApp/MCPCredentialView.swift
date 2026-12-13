import SwiftUI

struct MCPCredentialView: View {
  let registrationID: String
  @ObservedObject var model: MCPRegistrationModel
  @Environment(\.dismiss) private var dismiss
  @State private var token = ""

  var body: some View {
    VStack(spacing: 0) {
      ManagementSheetHeader(
        title: AppLocalization.string("Manage credential"), subtitle: registrationID,
        icon: SettingsIcon(systemImage: "key.fill", color: .orange, size: 34)
      )
      .padding(16)
      Divider()
      SettingsPage {
        if let status = model.credentialStatus, status.registrationID == registrationID {
          SettingsGroup {
            LabeledContent(AppLocalization.string("Credential endpoint")) {
              Text(verbatim: status.authentication.endpoint)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            }
            LabeledContent(AppLocalization.string("Keychain account")) {
              Text(verbatim: status.authentication.keychainAccount)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            }
          }
          SettingsGroup(
            footer:
              "The token is stored only in the host Keychain. New requests read the current value; changing it does not cancel already issued requests."
          ) {
            HStack {
              Text(
                verbatim: AppLocalization.string(
                  status.present ? "Credential is stored." : "Credential is missing."))
              Spacer()
              Button(AppLocalization.string("Remove credential"), role: .destructive) {
                token = ""
                Task { _ = await model.saveCredential(id: registrationID, token: nil) }
              }.disabled(!status.present)
            }
            HStack {
              SecureField(AppLocalization.string("Bearer token"), text: $token)
                .textFieldStyle(.roundedBorder)
              Button(AppLocalization.string("Save")) {
                let value = token
                token = ""
                Task { _ = await model.saveCredential(id: registrationID, token: value) }
              }.disabled(token.isEmpty)
            }
          }
        }
        if let error = model.errorMessage {
          Text(verbatim: error).foregroundStyle(.red).textSelection(.enabled)
        }
      }
      ManagementSheetActions {
        Button(AppLocalization.string("Refresh")) {
          Task { await model.loadCredential(id: registrationID) }
        }
        if model.isBusy { ProgressView().controlSize(.small) }
        Spacer()
        Button(AppLocalization.string("Done")) { dismiss() }.keyboardShortcut(.cancelAction)
      }
    }
    .frame(minWidth: 450, idealWidth: 540, minHeight: 340, idealHeight: 450)
    .disabled(model.isBusy)
    .interactiveDismissDisabled(model.isBusy)
    .task { await model.loadCredential(id: registrationID) }
    .onDisappear { token = "" }
  }
}

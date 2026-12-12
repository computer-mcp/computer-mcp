import ComputerMCPControlPlane
import SwiftUI

struct CloudflareDomainView: View {
  @ObservedObject var setup: CloudflareSetupModel
  @Environment(\.locale) private var locale

  var body: some View {
    if let preview = setup.preview {
      review(preview).disabled(setup.busy)
    } else if let code = setup.deviceCode {
      signIn(code)
    } else if !setup.accounts.isEmpty {
      domainFields.disabled(setup.busy)
    } else if !setup.busy && setup.errorMessage == nil {
      SettingsGroup {
        Text(
          "No Cloudflare accounts are available. Cancel and sign in with another account.",
          bundle: AppLocalization.resourceBundle)
      }
    }
  }

  private func signIn(_ code: CloudflareDeviceCode) -> some View {
    SettingsGroup {
      TimelineView(.explicit([.distantPast, code.expiresAt])) { context in
        if context.date >= code.expiresAt {
          Text(
            "Cloudflare device authorization failed or expired.",
            bundle: AppLocalization.resourceBundle)
        } else {
          HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
              Text(
                "Open Cloudflare or scan the code with your phone. Confirm this code before approving access.",
                bundle: AppLocalization.resourceBundle
              )
              .fixedSize(horizontal: false, vertical: true)
              Text(verbatim: code.userCode)
                .font(.title2.monospaced().weight(.semibold))
                .textSelection(.enabled)
                .privacySensitive()
                .accessibilityIdentifier("cloudflare.domain.code")
              AppLocalization.verbatimText(
                AppLocalization.formatted(
                  "Expires %@", locale: locale,
                  code.expiresAt.formatted(.dateTime.hour().minute().second().locale(locale)))
              )
              .font(.callout)
              .foregroundStyle(.secondary)
              Link(destination: code.verificationURL) {
                Label {
                  Text("Open Cloudflare", bundle: AppLocalization.resourceBundle)
                } icon: {
                  Image(systemName: "arrow.up.right")
                }
              }
              .buttonStyle(.borderedProminent)
              .accessibilityIdentifier("cloudflare.domain.open")
            }
            Spacer(minLength: 0)
            CloudflareQRCode(link: code.verificationURL).privacySensitive()
          }
          .padding(.vertical, 6)
        }
      }
    }
  }

  private var domainFields: some View {
    SettingsGroup {
      Picker(
        selection: Binding(
          get: { setup.accountID },
          set: { if let id = $0 { setup.chooseAccount(id) } })
      ) {
        if setup.accountID == nil {
          Text("Choose an account", bundle: AppLocalization.resourceBundle).tag(String?.none)
        }
        ForEach(setup.accounts) { account in
          Text(verbatim: account.name).tag(Optional(account.id))
        }
      } label: {
        Text("Account", bundle: AppLocalization.resourceBundle)
      }
      .accessibilityIdentifier("cloudflare.domain.account")
      if !setup.zones.isEmpty {
        Picker(
          selection: Binding(
            get: { setup.zoneID },
            set: { if let id = $0 { setup.chooseZone(id) } })
        ) {
          if setup.zoneID == nil {
            Text("Choose a domain", bundle: AppLocalization.resourceBundle).tag(String?.none)
          }
          ForEach(setup.zones) { zone in
            Text(verbatim: zone.name).tag(Optional(zone.id))
          }
        } label: {
          Text("Domain", bundle: AppLocalization.resourceBundle)
        }
        .accessibilityIdentifier("cloudflare.domain.zone")
      } else if let accountID = setup.accountID, !setup.busy {
        HStack {
          Text("No domains available for this account.", bundle: AppLocalization.resourceBundle)
            .foregroundStyle(.secondary)
          Spacer()
          Button("Retry") { setup.chooseAccount(accountID) }
        }
      }
      if let zone = setup.zones.first(where: { $0.id == setup.zoneID }) {
        LabeledContent {
          HStack(spacing: 0) {
            TextField(text: $setup.subdomain) {
              Text("Subdomain", bundle: AppLocalization.resourceBundle)
            }
            .labelsHidden()
            .autocorrectionDisabled()
            .multilineTextAlignment(.trailing)
            .accessibilityIdentifier("cloudflare.domain.subdomain")
            Text(verbatim: "." + zone.name)
              .foregroundStyle(.secondary)
          }
        } label: {
          Text("Subdomain", bundle: AppLocalization.resourceBundle)
        }
        TextField("Origin port", value: $setup.localPort, format: .number.grouping(.never))
          .accessibilityIdentifier("cloudflare.domain.port")
        HStack {
          Spacer()
          Button(action: setup.reviewDomain) {
            Text("Review changes…", bundle: AppLocalization.resourceBundle)
          }
          .buttonStyle(.borderedProminent)
          .disabled(setup.subdomain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
          .accessibilityIdentifier("cloudflare.domain.review")
        }
      }
    }
  }

  private func review(_ preview: CloudflareProvisioningPreview) -> some View {
    SettingsGroup(
      "Review Cloudflare changes",
      footer:
        "The proxied CNAME routes this hostname to the tunnel. Existing records won’t be overwritten. Canceling leaves any resources already created in Cloudflare."
    ) {
      DomainValue("Account", preview.account.name)
      DomainValue("Account ID", preview.account.id)
      DomainValue("Domain", preview.zone.name)
      RouteDetails(
        hostname: preview.hostname, tunnelName: preview.tunnelName, origin: preview.origin,
        tunnelID: preview.tunnelID, dnsRecordID: preview.dnsRecordID)
      HStack {
        Button("Edit", action: setup.editDomain)
          .accessibilityIdentifier("cloudflare.domain.edit")
        Spacer()
        Button(action: setup.confirmDomain) {
          if preview.isResume {
            Text("Resume Setup", bundle: AppLocalization.resourceBundle)
          } else {
            Text("Create Tunnel and DNS Record", bundle: AppLocalization.resourceBundle)
          }
        }
        .buttonStyle(.borderedProminent)
        .accessibilityIdentifier("cloudflare.domain.confirm")
      }
    }
  }
}

struct CloudflareRecoveryView: View {
  let receipt: CloudflareProvisioningReceipt

  var body: some View {
    SettingsGroup(
      "Unfinished Cloudflare setup",
      footer:
        "Check these resources in Cloudflare. To resume, review the same account, hostname, and port. Canceling won’t delete any remote resources."
    ) {
      DomainValue("Account ID", receipt.accountID)
      DomainValue("Zone ID", receipt.zoneID)
      RouteDetails(
        hostname: receipt.hostname, tunnelName: receipt.tunnelName, origin: receipt.origin,
        tunnelID: receipt.tunnelID, dnsRecordID: receipt.dnsRecordID)
    }
  }
}

private struct RouteDetails: View {
  @Environment(\.locale) private var locale
  let hostname: String
  let tunnelName: String
  let origin: String
  let tunnelID: String?
  let dnsRecordID: String?

  var body: some View {
    DomainValue("Public hostname", hostname)
    DomainValue("Named tunnel", tunnelName)
    if let tunnelID { DomainValue("Tunnel ID", tunnelID) }
    DomainValue("Local origin", origin)
    DomainValue(
      "Proxied CNAME",
      tunnelID.map { "\($0).cfargotunnel.com" }
        ?? AppLocalization.string("New tunnel", locale: locale))
    if let dnsRecordID { DomainValue("DNS record ID", dnsRecordID) }
  }
}

private struct DomainValue: View {
  @Environment(\.locale) private var locale
  let label: String
  let value: String

  init(_ label: String, _ value: String) {
    self.label = label
    self.value = value
  }

  var body: some View {
    LabeledContent {
      Text(verbatim: value)
        .textSelection(.enabled)
        .fixedSize(horizontal: false, vertical: true)
        .multilineTextAlignment(.trailing)
    } label: {
      AppLocalization.verbatimText(AppLocalization.string(label, locale: locale))
    }
  }
}

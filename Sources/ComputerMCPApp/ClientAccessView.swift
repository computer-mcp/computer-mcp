import ComputerMCPAuthorization
import ComputerMCPControlPlane
import ComputerMCPCore
import ComputerMCPGateway
import SwiftUI

struct ClientAccessView: View {
  @Environment(\.privacyText) private var l
  @ObservedObject var model: ClientAccessModel
  var showPermissions: ((GatewayProfileID) -> Void)? = nil

  var body: some View {
    Group {
      SettingsGroup {
        HStack {
          VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: model.statusText)
              .accessibilityIdentifier("client-access.status")
            if let snapshot = model.snapshot, snapshot.sessions.isEmpty, model.isAvailable {
              Text(verbatim: l("Clients appear here when they connect."))
                .font(.callout).foregroundStyle(.secondary)
            } else if model.snapshot == nil, model.isRefreshing {
              Text(verbatim: l("Checking client access…")).foregroundStyle(.secondary)
            }
          }
          Spacer(minLength: 8)
          if model.isRefreshing || model.isSaving { ProgressView().controlSize(.small) }
        }
        if let error = model.errorMessage {
          Text(verbatim: error).foregroundStyle(.red).textSelection(.enabled)
        }
      }
      .sheet(item: $model.pendingConsent) { draft in
        ClientConsentView(model: model, draftID: draft.id)
      }

      if let snapshot = model.snapshot {
        let requests = model.pendingOAuthRequests
        if !requests.isEmpty {
          SettingsGroup("Sign-in requests") {
            Text(
              verbatim: l(
                "Approve only if the code matches the one shown in the browser where you are signing in."
              )
            )
            .font(.callout)
            ForEach(requests) { request in
              OAuthRequestRow(model: model, request: request)
            }
          }
        }
        if !snapshot.sessions.isEmpty {
          SettingsGroup("Connected clients", footer: "Revoking access ends work that uses it.") {
            ForEach(snapshot.sessions) { session in
              sessionRow(session)
            }
          }
        }
        let grants = model.activeOAuthGrants
        if !grants.isEmpty {
          SettingsGroup(
            "Signed-in remote clients",
            footer:
              "Revoking ends a client's sign-in immediately. It must ask for your approval again to reconnect."
          ) {
            ForEach(grants) { grant in
              OAuthGrantRow(model: model, grant: grant)
            }
          }
        }
        let trusts = snapshot.trusts.filter(\.fullAccessAllowed)
        if !trusts.isEmpty {
          SettingsGroup(
            "Saved client approvals",
            footer:
              "New connections can restore Full Access only while the approved permissions remain unchanged. Revoke to require your approval again."
          ) {
            ForEach(trusts) { trust in
              LabeledContent {
                Button(l("Revoke"), role: .destructive) {
                  Task { await model.revoke(trust) }
                }
                .accessibilityIdentifier("client-access.trust.\(trust.id).revoke")
                .disabled(!model.isAvailable)
              } label: {
                AppLocalization.verbatimText(clientAccessIdentity(trust.principalID, using: l))
                Text(
                  verbatim: l(trust.caller.clientAccessLabel) + " · "
                    + l(trust.profileID.displayName))
              }
            }
          }
        }
      }
    }
    .disabled(model.isSaving)
  }

  private func sessionRow(_ session: GatewayControlSessionSnapshot) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .firstTextBaseline) {
        Text(verbatim: l(session.caller.clientAccessLabel)).fontWeight(.medium)
        AppLocalization.verbatimText(clientAccessIdentity(session.principalID, using: l))
          .foregroundStyle(.secondary)
        Spacer(minLength: 8)
        Text(verbatim: l(session.accessLabel))
          .font(.callout.weight(.medium))
          .foregroundStyle(session.ended ? Color.secondary : .primary)
      }
      HStack {
        Text(verbatim: l(session.profileID.displayName))
        AppLocalization.verbatimText(l.format("Connection %@", String(session.id.prefix(8))))
        if let consent = session.fullAccessConsent {
          Spacer(minLength: 8)
          Text(
            verbatim: l(
              consent.lifetime == .thisSession ? "This Session" : "Always Allow this Client"))
        }
      }
      .font(.callout)
      .foregroundStyle(.secondary)
      if !session.ended {
        if session.profile?.grant.allowedCallers.contains(session.caller) == false {
          Text(
            verbatim: l(
              "This connection type is not allowed by its profile. Review the connection permissions to allow it."
            )
          ).font(.callout).foregroundStyle(.secondary)
        }
        HStack {
          Button(l("Use sandbox")) {
            Task { await model.useSandbox(session) }
          }
          .disabled(!model.isAvailable || !session.hasAccess || session.fullAccessConsent == nil)
          Button(l("Allow Full access…")) {
            model.requestFullAccess(session)
          }
          .disabled(
            !model.isAvailable || !session.hasAccess || session.profile?.grant.fullAccess != true
              || !session.accessLimit.allowsFullAccess)
          if let showPermissions, session.profileID != .localAdmin {
            Button(l("Permissions…")) {
              showPermissions(session.profileID)
            }
            .disabled(!model.isAvailable)
          }
          Spacer(minLength: 0)
          Button(l("End access"), role: .destructive) {
            Task { await model.end(session) }
          }
          .accessibilityIdentifier("client-access.session.\(session.id).end")
          .disabled(!model.isAvailable)
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
      }
    }
    .padding(.vertical, 3)
  }
}

private struct OAuthRequestRow: View {
  @ObservedObject var model: ClientAccessModel
  let request: OAuthPendingAuthorization
  @Environment(\.privacyText) private var l

  var body: some View {
    TimelineView(.periodic(from: .now, by: 1)) { context in
      let expired = context.date >= request.expiresAt
      let selected = model.oauthProfile(for: request)
      VStack(alignment: .leading, spacing: 9) {
        HStack(alignment: .firstTextBaseline) {
          Text(verbatim: request.pairingCode)
            .font(.title2.monospaced().weight(.semibold))
            .foregroundStyle(expired ? .secondary : .primary)
            .textSelection(.enabled)
            .accessibilityIdentifier("client-access.oauth.\(request.id).code")
          Spacer()
          Text(verbatim: expired ? l("Expired") : expiration)
            .font(.callout).foregroundStyle(.secondary)
        }
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
          GridRow {
            Text(verbatim: l("Client")).foregroundStyle(.secondary)
            Text(verbatim: request.clientHost)
          }
          GridRow {
            Text(verbatim: l("Returns to")).foregroundStyle(.secondary)
            Text(verbatim: request.redirectHost)
          }
          GridRow {
            Text(verbatim: l("Connection")).foregroundStyle(.secondary)
            Text(verbatim: model.snapshot?.tunnelHosts[request.tunnelID] ?? request.tunnelID)
          }
        }
        .fixedSize(horizontal: false, vertical: true)
        VStack(alignment: .leading, spacing: 8) {
          if model.oauthProfileOptions.isEmpty {
            Text(
              verbatim: l(
                "No profile allows Cloudflare tunnel connections. Allow them in a profile to approve this request."
              )
            ).font(.callout).foregroundStyle(.secondary)
          } else {
            profilePicker(selected: selected)
          }
          HStack {
            if let selected {
              Text(verbatim: l(selected.fullAccess ? "Full access" : "Sandbox"))
                .font(.callout.weight(.medium))
                .foregroundStyle(selected.fullAccess ? Color.orange : .secondary)
            }
            Spacer(minLength: 8)
            Button(l("Deny"), role: .destructive) {
              Task { await model.deny(request) }
            }
            .accessibilityIdentifier("client-access.oauth.\(request.id).deny")
            Button(l("Approve")) {
              guard let selected else { return }
              Task { await model.approve(request, reviewed: selected) }
            }
            .accessibilityIdentifier("client-access.oauth.\(request.id).approve")
            .disabled(selected == nil)
          }
          .buttonStyle(.bordered)
        }
        .disabled(!model.isAvailable || model.isSaving || expired)
      }
      .padding(.vertical, 4)
    }
  }

  private var expiration: String {
    l.format(
      "Expires %@",
      request.expiresAt.formatted(Date.RelativeFormatStyle(presentation: .named, locale: l.locale)))
  }

  /// A new or changed profile requires an explicit selection.
  private func profilePicker(selected: ProfileGrant?) -> some View {
    Picker(
      selection: Binding<GatewayProfileID?>(
        get: { selected?.id },
        set: { if let id = $0 { model.chooseOAuthProfile(id, for: request) } }
      )
    ) {
      if selected == nil {
        Text(verbatim: l("Choose a profile")).tag(GatewayProfileID?.none)
      }
      ForEach(model.oauthProfileOptions, id: \.id) { profile in
        Text(verbatim: l(profile.id.displayName)).tag(GatewayProfileID?.some(profile.id))
      }
    } label: {
      Text(verbatim: l("Profile"))
    }
    .pickerStyle(.menu)
    .accessibilityIdentifier("client-access.oauth.\(request.id).profile")
  }
}

private struct OAuthGrantRow: View {
  @ObservedObject var model: ClientAccessModel
  let grant: OAuthGrant
  @Environment(\.privacyText) private var l

  var body: some View {
    HStack {
      VStack(alignment: .leading, spacing: 3) {
        Text(verbatim: URL(string: grant.clientID)?.host ?? grant.clientID).fontWeight(.medium)
        AppLocalization.verbatimText(
          l.format("Through %@", URL(string: grant.resource)?.host ?? grant.tunnelID))
        Text(verbatim: l(grant.profileID.displayName) + " · " + accessLevel)
        Text(verbatim: usage).font(.caption).foregroundStyle(.secondary)
      }
      .fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 8)
      Button(l("Revoke"), role: .destructive) {
        Task { await model.revoke(grant) }
      }
      .accessibilityIdentifier("client-access.oauth-grant.\(grant.id).revoke")
      .disabled(!model.isAvailable || model.isSaving)
    }
    .padding(.vertical, 3)
  }

  /// The grant acts with its profile's current permissions.
  private var accessLevel: String {
    guard let profile = model.oauthProfileOptions.first(where: { $0.id == grant.profileID })
    else { return l("Access unavailable") }
    return l(profile.fullAccess ? "Full access" : "Sandbox")
  }

  private var usage: String {
    let approved = l.format(
      "Approved %@",
      grant.createdAt.formatted(
        Date.FormatStyle(date: .abbreviated, time: .shortened).locale(l.locale)))
    guard let lastUsed = grant.lastUsedAt else { return approved }
    let used = l.format(
      "Last used %@",
      lastUsed.formatted(Date.RelativeFormatStyle(presentation: .named, locale: l.locale)))
    return approved + " · " + used
  }
}

struct ClientConsentView: View {
  @ObservedObject var model: ClientAccessModel
  let draftID: UUID
  @Environment(\.dismiss) private var dismiss
  @Environment(\.privacyText) private var l

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      if let draft = model.pendingConsent, draft.id == draftID {
        let identity = clientAccessIdentity(draft.session.principalID, using: l)
        ManagementSheetHeader(
          title: l("Allow Full Access?"),
          subtitle: l(draft.session.caller.clientAccessLabel) + " · " + identity,
          icon: SettingsIcon(.profiles, size: 36)
        )
        Text(
          verbatim: l(
            "This client can run commands and access files, processes, the network, and credentials available to your macOS user. A project does not limit this access. macOS privacy permissions still apply."
          ))
        Picker(
          selection: Binding(
            get: { model.pendingConsent?.lifetime ?? .thisSession },
            set: { if model.pendingConsent?.id == draftID { model.pendingConsent?.lifetime = $0 } }
          )
        ) {
          Text(verbatim: l("This Session"))
            .tag(GatewayFullAccessLifetime.thisSession)
          if draft.session.maximumConsentLifetime != .thisSession {
            Text(verbatim: l("Always Allow this Client"))
              .tag(GatewayFullAccessLifetime.alwaysAllowClient)
          }
        } label: {
          Text(verbatim: l("Allow for"))
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier("client-access.consent.lifetime")
        Text(
          verbatim: l(
            draft.session.maximumConsentLifetime == .thisSession
              ? "Full Access ends when this temporary session closes."
              : "Clients sharing the same connection credential share a trusted identity. Ending this session does not revoke an always-allowed client."
          )
        ).font(.callout).foregroundStyle(.secondary)
        if let error = model.errorMessage {
          Text(verbatim: error).foregroundStyle(.red).textSelection(.enabled)
        }
        if !model.consentIsCurrent {
          Text(
            verbatim: l("Client access changed. Close this window and review the connection again.")
          ).foregroundStyle(.secondary)
        }
        HStack {
          if model.isSaving { ProgressView().controlSize(.small) }
          Spacer()
          Button(l("Cancel")) {
            model.pendingConsent = nil
            dismiss()
          }
          .keyboardShortcut(.cancelAction)
          Button(l("Allow Full Access"), role: .destructive) {
            Task { if await model.approve() { dismiss() } }
          }
          .accessibilityIdentifier("client-access.consent.allow")
          .disabled(!model.isAvailable || !model.consentIsCurrent)
        }
      }
    }
    .padding(20)
    .frame(width: 480)
    .disabled(model.isSaving)
    .interactiveDismissDisabled(model.isSaving)
  }
}

struct ClientAccessMenuStatus: View {
  @ObservedObject var model: ClientAccessModel
  let open: () -> Void

  var body: some View {
    Button(action: open) {
      Text(verbatim: model.statusText)
    }
  }
}

struct ClientAccessMenuLabel: View {
  @ObservedObject var model: ClientAccessModel
  let serviceSystemImage: String

  var body: some View {
    if !model.pendingOAuthRequests.isEmpty {
      Label(model.statusText, systemImage: "person.badge.key")
    } else {
      Label(
        model.activeSessions.isEmpty ? "Computer MCP" : model.statusText,
        systemImage: model.activeSessions.isEmpty ? serviceSystemImage : "cursorarrow.rays")
    }
  }
}

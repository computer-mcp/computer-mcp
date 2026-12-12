import ComputerMCPAuthorization
import ComputerMCPControlPlane
import ComputerMCPCore
import ComputerMCPGateway
import SwiftUI

struct ClientAccessView: View {
  @ObservedObject var model: ClientAccessModel
  var showPermissions: ((GatewayProfileID) -> Void)? = nil

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        Text("Connected clients", bundle: AppLocalization.resourceBundle).font(.title3.bold())
        Spacer()
        if model.isRefreshing || model.isSaving { ProgressView().controlSize(.small) }
      }
      Text(verbatim: model.statusText).foregroundStyle(.secondary)
        .accessibilityIdentifier("client-access.status")
      if let error = model.errorMessage {
        Text(verbatim: error).foregroundStyle(.red).textSelection(.enabled)
      }
      if let snapshot = model.snapshot {
        if !model.pendingOAuthRequests.isEmpty {
          Text("Sign-in requests", bundle: AppLocalization.resourceBundle).font(.headline)
          Text(
            "Approve only if the code matches the one shown in the browser where you are signing in.",
            bundle: AppLocalization.resourceBundle
          ).font(.callout).foregroundStyle(.secondary)
          ForEach(model.pendingOAuthRequests) { request in
            OAuthRequestRow(model: model, request: request)
            Divider()
          }
        }
        if snapshot.sessions.isEmpty, model.isAvailable {
          Text("Clients appear here when they connect.", bundle: AppLocalization.resourceBundle)
            .foregroundStyle(.secondary)
        }
        ForEach(snapshot.sessions) { session in
          sessionRow(session)
          Divider()
        }
        if !snapshot.sessions.isEmpty {
          Text(
            "Revoking access ends work that uses it.",
            bundle: AppLocalization.resourceBundle
          ).font(.callout).foregroundStyle(.secondary)
        }
        if !model.activeOAuthGrants.isEmpty {
          Text("Signed-in remote clients", bundle: AppLocalization.resourceBundle)
            .font(.headline)
          Text(
            "Revoking ends a client's sign-in immediately. It must ask for your approval again to reconnect.",
            bundle: AppLocalization.resourceBundle
          ).font(.callout).foregroundStyle(.secondary)
          ForEach(model.activeOAuthGrants) { grant in
            OAuthGrantRow(model: model, grant: grant)
          }
        }
        let trusts = snapshot.trusts.filter(\.fullAccessAllowed)
        if !trusts.isEmpty {
          Text("Saved client approvals", bundle: AppLocalization.resourceBundle).font(.headline)
          Text(
            "New connections can restore Full Access only while the approved permissions remain unchanged. Revoke to require your approval again.",
            bundle: AppLocalization.resourceBundle
          ).font(.callout).foregroundStyle(.secondary)
          ForEach(trusts) { trust in
            HStack {
              VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: clientAccessIdentity(trust.principalID)).font(.headline)
                Text(verbatim: AppLocalization.string(trust.caller.clientAccessLabel))
                Text(verbatim: AppLocalization.string(trust.profileID.displayName))
                  .font(.caption).foregroundStyle(.secondary)
              }
              Spacer()
              Button(role: .destructive) {
                Task { await model.revoke(trust) }
              } label: {
                Text("Revoke", bundle: AppLocalization.resourceBundle)
              }
              .accessibilityIdentifier("client-access.trust.\(trust.id).revoke")
              .disabled(!model.isAvailable)
            }
          }
        }
      } else if model.isRefreshing {
        Text("Checking client access…", bundle: AppLocalization.resourceBundle)
      }
    }
    .disabled(model.isSaving)
    .sheet(item: $model.pendingConsent) { draft in
      ClientConsentView(model: model, draftID: draft.id)
    }
  }

  private func sessionRow(_ session: GatewayControlSessionSnapshot) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .firstTextBaseline) {
        Text(verbatim: AppLocalization.string(session.caller.clientAccessLabel)).font(.headline)
        Text(verbatim: clientAccessIdentity(session.principalID)).foregroundStyle(.secondary)
        Spacer()
        Text(verbatim: AppLocalization.string(accessLabel(session)))
          .font(.callout.weight(.medium))
          .foregroundStyle(session.ended ? Color.secondary : .primary)
      }
      HStack {
        Text(verbatim: AppLocalization.string(session.profileID.displayName))
        AppLocalization.verbatimText(
          AppLocalization.formatted("Connection %@", String(session.id.prefix(8))))
      }.font(.caption).foregroundStyle(.secondary)
      if let consent = session.fullAccessConsent {
        AppLocalization.verbatimText(
          AppLocalization.string(
            consent.lifetime == .thisSession ? "This Session" : "Always Allow this Client")
        ).font(.callout)
      }
      if !session.ended {
        if session.profile?.grant.allowedCallers.contains(session.caller) == false {
          Text(
            "This connection type is not allowed by its profile. Review the connection permissions to allow it.",
            bundle: AppLocalization.resourceBundle
          ).font(.callout).foregroundStyle(.secondary)
        }
        HStack {
          Button {
            Task { await model.useSandbox(session) }
          } label: {
            Text("Use sandbox", bundle: AppLocalization.resourceBundle)
          }.disabled(!model.isAvailable || !session.hasAccess || session.fullAccessConsent == nil)
          Button {
            model.requestFullAccess(session)
          } label: {
            Text("Allow Full access…", bundle: AppLocalization.resourceBundle)
          }.disabled(
            !model.isAvailable || !session.hasAccess || session.profile?.grant.fullAccess != true
              || !session.accessLimit.allowsFullAccess)
          if let showPermissions, session.profileID != .localAdmin {
            Button {
              showPermissions(session.profileID)
            } label: {
              Text("Permissions…", bundle: AppLocalization.resourceBundle)
            }.disabled(!model.isAvailable)
          }
          Spacer()
          Button(role: .destructive) {
            Task { await model.end(session) }
          } label: {
            Text("End access", bundle: AppLocalization.resourceBundle)
          }
          .accessibilityIdentifier("client-access.session.\(session.id).end")
          .disabled(!model.isAvailable)
        }
      }
    }
  }

  private func accessLabel(_ session: GatewayControlSessionSnapshot) -> String {
    if session.ended { return "Access ended" }
    return session.accessLabel
  }
}

private struct OAuthRequestRow: View {
  @ObservedObject var model: ClientAccessModel
  let request: OAuthPendingAuthorization
  @Environment(\.locale) private var locale

  var body: some View {
    TimelineView(.periodic(from: .now, by: 1)) { context in
      let expired = context.date >= request.expiresAt
      let selected = model.oauthProfile(for: request)
      VStack(alignment: .leading, spacing: 10) {
        HStack(alignment: .firstTextBaseline) {
          Text(verbatim: request.pairingCode)
            .font(.system(.title2, design: .monospaced).weight(.semibold))
            .foregroundStyle(expired ? .secondary : .primary)
            .textSelection(.enabled)
            .accessibilityIdentifier("client-access.oauth.\(request.id).code")
          Spacer()
          if expired {
            Text("Expired", bundle: AppLocalization.resourceBundle)
              .font(.caption).foregroundStyle(.secondary)
          } else {
            AppLocalization.verbatimText(
              AppLocalization.formatted(
                "Expires %@", locale: locale,
                request.expiresAt.formatted(
                  Date.RelativeFormatStyle(presentation: .named, locale: locale)))
            )
            .font(.caption).foregroundStyle(.secondary)
          }
        }
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
          GridRow {
            Text("Client", bundle: AppLocalization.resourceBundle).foregroundStyle(.secondary)
            Text(verbatim: request.clientHost)
          }
          GridRow {
            Text("Returns to", bundle: AppLocalization.resourceBundle)
              .foregroundStyle(.secondary)
            Text(verbatim: request.redirectHost)
          }
          GridRow {
            Text("Connection", bundle: AppLocalization.resourceBundle)
              .foregroundStyle(.secondary)
            Text(verbatim: model.snapshot?.tunnelHosts[request.tunnelID] ?? request.tunnelID)
          }
        }
        HStack {
          if model.oauthProfileOptions.isEmpty {
            Text(
              "No profile allows Cloudflare tunnel connections. Allow them in a profile to approve this request.",
              bundle: AppLocalization.resourceBundle
            ).font(.callout).foregroundStyle(.secondary)
          } else {
            profilePicker(selected: selected)
            if let selected {
              Text(
                verbatim: AppLocalization.string(selected.fullAccess ? "Full access" : "Sandbox")
              )
              .font(.callout)
              .foregroundStyle(!selected.fullAccess ? Color.secondary : Color.orange)
            }
          }
          Spacer()
          Button(role: .destructive) {
            Task { await model.deny(request) }
          } label: {
            Text("Deny", bundle: AppLocalization.resourceBundle)
          }
          .accessibilityIdentifier("client-access.oauth.\(request.id).deny")
          Button {
            guard let selected else { return }
            Task { await model.approve(request, reviewed: selected) }
          } label: {
            Text("Approve", bundle: AppLocalization.resourceBundle)
          }
          .accessibilityIdentifier("client-access.oauth.\(request.id).approve")
          .disabled(selected == nil)
        }
        .disabled(!model.isAvailable || model.isSaving || expired)
      }
    }
  }

  /// Groups profiles by access level; a missing choice shows a placeholder, never a default.
  private func profilePicker(selected: ProfileGrant?) -> some View {
    let options = model.oauthProfileOptions
    return Picker(
      selection: Binding<GatewayProfileID?>(
        get: { selected?.id },
        set: { if let id = $0 { model.chooseOAuthProfile(id, for: request) } }
      )
    ) {
      if selected == nil {
        Text("Choose a profile", bundle: AppLocalization.resourceBundle)
          .tag(GatewayProfileID?.none)
      }
      ForEach(options, id: \.id) { profile in
        Text(verbatim: AppLocalization.string(profile.id.displayName))
          .tag(GatewayProfileID?.some(profile.id))
      }
    } label: {
      Text("Profile", bundle: AppLocalization.resourceBundle)
    }
    .fixedSize()
    .accessibilityIdentifier("client-access.oauth.\(request.id).profile")
  }
}

private struct OAuthGrantRow: View {
  @ObservedObject var model: ClientAccessModel
  let grant: OAuthGrant
  @Environment(\.locale) private var locale

  var body: some View {
    HStack {
      VStack(alignment: .leading, spacing: 4) {
        Text(verbatim: URL(string: grant.clientID)?.host ?? grant.clientID).font(.headline)
        AppLocalization.verbatimText(
          AppLocalization.formatted(
            "Through %@", locale: locale, URL(string: grant.resource)?.host ?? grant.tunnelID))
        AppLocalization.verbatimText(
          [AppLocalization.string(grant.profileID.displayName), accessLevel]
            .joined(separator: " · "))
        AppLocalization.verbatimText(usage).font(.caption).foregroundStyle(.secondary)
      }
      Spacer()
      Button(role: .destructive) {
        Task { await model.revoke(grant) }
      } label: {
        Text("Revoke", bundle: AppLocalization.resourceBundle)
      }
      .accessibilityIdentifier("client-access.oauth-grant.\(grant.id).revoke")
      .disabled(!model.isAvailable || model.isSaving)
    }
  }

  /// The grant acts with its profile's current permissions.
  private var accessLevel: String {
    guard let profile = model.oauthProfileOptions.first(where: { $0.id == grant.profileID })
    else { return AppLocalization.string("Access unavailable") }
    return AppLocalization.string(profile.fullAccess ? "Full access" : "Sandbox")
  }

  private var usage: String {
    let approved = AppLocalization.formatted(
      "Approved %@", locale: locale,
      grant.createdAt.formatted(
        Date.FormatStyle(date: .abbreviated, time: .shortened).locale(locale)))
    guard let lastUsed = grant.lastUsedAt else { return approved }
    let used = AppLocalization.formatted(
      "Last used %@", locale: locale,
      lastUsed.formatted(Date.RelativeFormatStyle(presentation: .named, locale: locale)))
    return approved + " · " + used
  }
}

struct ClientConsentView: View {
  @ObservedObject var model: ClientAccessModel
  let draftID: UUID
  @Environment(\.dismiss) private var dismiss
  @Environment(\.locale) private var locale
  @Environment(\.localizationResources) private var resources
  private var l: PrivacyText { PrivacyText(locale: locale, resources: resources) }

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      if let draft = model.pendingConsent, draft.id == draftID {
        Text(verbatim: l("Allow Full Access?")).font(.title2.bold())
        Text(verbatim: l(draft.session.caller.clientAccessLabel))
          .font(.headline)
        let identity = clientAccessIdentity(draft.session.principalID, using: l)
        Text(verbatim: identity)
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
          Button {
            model.pendingConsent = nil
            dismiss()
          } label: {
            Text(verbatim: l("Cancel"))
          }.keyboardShortcut(.cancelAction)
          Spacer()
          if model.isSaving { ProgressView().controlSize(.small) }
          Button(role: .destructive) {
            Task { if await model.approve() { dismiss() } }
          } label: {
            Text(verbatim: l("Allow Full Access"))
          }
          .accessibilityIdentifier("client-access.consent.allow")
          .disabled(!model.isAvailable || !model.consentIsCurrent)
        }
      }
    }
    .padding(24).frame(width: 500)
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

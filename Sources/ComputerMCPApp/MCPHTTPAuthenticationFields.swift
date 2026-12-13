import ComputerMCPConfiguration
import ComputerMCPControlPlane
import SwiftUI

struct MCPHTTPAuthenticationFields: View {
  @Environment(\.locale) private var locale
  @Binding var authentication: MCPHTTPAuthentication?
  var endpoint = ""
  var account = ""

  var body: some View {
    Toggle(
      isOn: Binding(
        get: { authentication != nil },
        set: { authentication = $0 ? .init(endpoint: endpoint, keychainAccount: account) : nil })
    ) {
      Label {
        Text("HTTP bearer authentication", bundle: AppLocalization.resourceBundle)
      } icon: {
        Image(systemName: "lock.fill").foregroundStyle(.secondary)
      }
    }
    .toggleStyle(.switch)

    if authentication != nil {
      TextField(
        AppLocalization.string("Credential endpoint", locale: locale),
        text: Binding(
          get: { authentication?.endpoint ?? "" }, set: { authentication?.endpoint = $0 }))
      TextField(
        AppLocalization.string("Keychain account", locale: locale),
        text: Binding(
          get: { authentication?.keychainAccount ?? "" },
          set: { authentication?.keychainAccount = $0 }))
      Text(
        "HTTP only. Bind the exact server URL and save these settings, then use Manage credential to store the token. An endpoint change requires a new binding; redirects are rejected.",
        bundle: AppLocalization.resourceBundle
      )
      .font(.callout)
      .foregroundStyle(.secondary)
      .fixedSize(horizontal: false, vertical: true)
    }
  }
}

import AppKit
import ComputerMCPAuthorization
import ComputerMCPControlPlane
import CoreImage.CIFilterBuiltins
import SwiftUI

struct CloudflareAddressRow: View {
  let url: URL

  var body: some View {
    HStack(spacing: 12) {
      VStack(alignment: .leading, spacing: 2) {
        Text("MCP address", bundle: AppLocalization.resourceBundle)
        Text(verbatim: url.absoluteString)
          .font(.callout)
          .foregroundStyle(.secondary)
          .textSelection(.enabled)
          .fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 0)
      CopyAddressButton(url: url)
        .accessibilityIdentifier("cloudflare.endpoint.copy")
    }
  }
}

private struct CopyAddressButton: View {
  @Environment(\.openURL) private var openURL
  @State private var copied: Bool?
  let url: URL
  var destination: URL?

  var body: some View {
    Button {
      NSPasteboard.general.clearContents()
      copied = NSPasteboard.general.setString(url.absoluteString, forType: .string)
      if copied == true, let destination { openURL(destination) }
    } label: {
      if copied == true {
        Text("Copied", bundle: AppLocalization.resourceBundle)
      } else if copied == false {
        Text("Copy failed", bundle: AppLocalization.resourceBundle)
      } else if destination != nil {
        HStack(spacing: 4) {
          Text("Copy and Open", bundle: AppLocalization.resourceBundle)
          Image(systemName: "arrow.up.right").accessibilityHidden(true)
        }
      } else {
        Text("Copy URL", bundle: AppLocalization.resourceBundle)
      }
    }
    .onChange(of: url) { copied = nil }
    .task(id: copied) {
      guard copied != nil else { return }
      try? await Task.sleep(for: .seconds(2))
      if !Task.isCancelled { copied = nil }
    }
  }
}

struct CloudflareClientsView: View {
  private static let claudeHosts = Set(OAuthServerConfiguration.claudeClients)
  @Environment(\.locale) private var locale
  @ObservedObject var setup: CloudflareSetupModel
  let endpoint: CloudflareEndpoint
  @State private var showingClaudeQR = false

  var body: some View {
    let verified = endpoint.verification != nil
    SettingsGroup(verified ? "Clients" : "Choose a client") {
      if !Self.claudeHosts.isDisjoint(with: endpoint.oauthClients),
        let link = CloudflareClientLinks.claude(endpoint.mcpURL)
      {
        claude(link)
      }
      if endpoint.oauthClients.contains(OAuthServerConfiguration.geminiClient) {
        SettingsRow("Gemini", detail: geminiDetail) {
          CopyAddressButton(url: endpoint.mcpURL, destination: CloudflareClientLinks.gemini)
            .accessibilityIdentifier("cloudflare.gemini.open")
        }
      } else {
        signInHelp("Gemini", host: OAuthServerConfiguration.geminiClient)
      }
      if endpoint.oauthClients.contains(OAuthServerConfiguration.antigravityClient) {
        SettingsRow("Antigravity", detail: antigravityDetail) {
          Link(destination: CloudflareClientLinks.antigravityGuide) {
            Text("Setup Guide", bundle: AppLocalization.resourceBundle)
          }
          .accessibilityIdentifier("cloudflare.antigravity.guide")
        }
      } else {
        signInHelp("Antigravity", host: OAuthServerConfiguration.antigravityClient)
      }
      manualClients
    }
    .onChange(of: endpoint.id) { showingClaudeQR = false }
    SettingsGroup {
      SettingsLink(.profiles, detail: verified ? nil : nextStep)
      if verified { SettingsLink(.audit) }
    }
  }

  private func signInHelp(_ name: String, host: String) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      AppLocalization.text(name)
      AppLocalization.verbatimText(
        AppLocalization.formatted(
          "To sign in, edit this tunnel, turn on OAuth, and add %@ to Allowed client hosts.",
          locale: locale, host)
      )
      .font(.callout)
      .foregroundStyle(.secondary)
      .fixedSize(horizontal: false, vertical: true)
      .textSelection(.enabled)
    }
  }

  private var geminiDetail: String {
    if endpoint.verification?.clientHost == OAuthServerConfiguration.geminiClient {
      return "Gemini successfully used a tool on this Mac."
    }
    return
      "If available, add a custom app on the web and paste the URL. Requires a personal account in the US, age 18+, English, and activity history turned on."
  }

  private var antigravityDetail: String {
    if endpoint.verification?.clientHost == OAuthServerConfiguration.antigravityClient {
      return "Antigravity successfully used a tool on this Mac."
    }
    return "Add the MCP address in the local app, CLI, or IDE, then sign in with OAuth."
  }

  private var nextStep: String {
    if endpoint.oauthClients.isEmpty {
      return "Ask your client to run a tool on this Mac. A successful call confirms the connection."
    }
    return
      "When signing in, match the pairing code on this Mac and choose permissions. Then ask your client to run a tool."
  }

  private var claudeDetail: String {
    if let host = endpoint.verification?.clientHost, Self.claudeHosts.contains(host) {
      return "Claude successfully used a tool on this Mac."
    }
    return "Check the connector name and URL in Claude, then authorize access."
  }

  private func claude(_ link: URL) -> some View {
    let phoneLabel = Text("Show QR code for Claude", bundle: AppLocalization.resourceBundle)
    return SettingsRow("Claude", detail: claudeDetail) {
      Button {
        showingClaudeQR = true
      } label: {
        Image(systemName: "qrcode")
      }
      .accessibilityLabel(phoneLabel)
      .help(phoneLabel)
      .accessibilityIdentifier("cloudflare.claude.qr")
      .popover(isPresented: $showingClaudeQR) {
        VStack(spacing: 10) {
          Text(
            "Scan with your phone to add the connector in Claude.",
            bundle: AppLocalization.resourceBundle
          )
          .multilineTextAlignment(.center)
          .frame(width: 210)
          .fixedSize(horizontal: false, vertical: true)
          CloudflareQRCode(link: link)
        }
        .padding()
      }
      Link(destination: link) {
        Label {
          Text("Add to Claude", bundle: AppLocalization.resourceBundle)
        } icon: {
          Image(systemName: "arrow.up.right")
        }
      }
      .buttonStyle(.bordered)
      .accessibilityIdentifier("cloudflare.claude.open")
    }
  }

  private var manualClients: some View {
    DisclosureGroup {
      if endpoint.temporary {
        Text(
          "Add the MCP address as an HTTP server. Paste the secret value into the Authorization header. Anyone with this value can access the connection until it stops.",
          bundle: AppLocalization.resourceBundle)
        Button(action: setup.copyQuickAuthorization) {
          Text("Copy Secret Header Value", bundle: AppLocalization.resourceBundle)
        }
        .disabled(setup.busy || setup.quick?.id != endpoint.id)
        .accessibilityIdentifier("cloudflare.quick.copy-authorization")
      } else {
        Text(
          "Add the MCP address as an HTTP server. Set the Authorization header to Bearer followed by a space and your Computer MCP access token. To generate a replacement, edit the named tunnel below.",
          bundle: AppLocalization.resourceBundle)
      }
    } label: {
      SettingsRow("Other MCP clients", detail: "Use an Authorization header with an HTTP client.") {
      }
    }
  }
}

struct CloudflareQRCode: View {
  private static let context = CIContext()
  let link: URL

  var body: some View {
    if let image {
      Image(decorative: image, scale: 1)
        .interpolation(.none)
        .resizable()
        .frame(width: 156, height: 156)
        .padding(20)
        .background(.white, in: RoundedRectangle(cornerRadius: 10))
    } else {
      Text(
        "QR code unavailable. Open the link on this Mac.", bundle: AppLocalization.resourceBundle)
    }
  }

  private var image: CGImage? {
    let filter = CIFilter.qrCodeGenerator()
    filter.message = Data(link.absoluteString.utf8)
    guard let output = filter.outputImage else { return nil }
    return Self.context.createCGImage(output, from: output.extent)
  }
}

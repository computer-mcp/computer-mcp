import AppKit
import ComputerMCPControlPlane
import ComputerMCPCore
import SwiftUI

/// Native forms own the scrolling, section backgrounds, separators and control spacing.
struct SettingsPage<Content: View>: View {
  var refresh: (() -> Void)? = nil
  @ViewBuilder let content: Content

  var body: some View {
    Form { content }
      .formStyle(.grouped)
      .scrollContentBackground(.hidden)
      .frame(maxWidth: 720)
      .toolbar {
        if let refresh {
          ToolbarItem(placement: .primaryAction) {
            RefreshButton(action: refresh)
          }
        }
      }
  }
}

struct SettingsGroup<Content: View>: View {
  let title: String?
  let footer: String?
  let content: Content

  init(_ title: String? = nil, footer: String? = nil, @ViewBuilder content: () -> Content) {
    self.title = title
    self.footer = footer
    self.content = content()
  }

  var body: some View {
    Section {
      content
    } header: {
      if let title {
        Text(LocalizedStringKey(title), bundle: AppLocalization.resourceBundle)
          .font(.headline)
      }
    } footer: {
      if let footer {
        Text(LocalizedStringKey(footer), bundle: AppLocalization.resourceBundle)
          .font(.callout)
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }
}

struct SettingsIcon: View {
  let systemImage: String
  let color: Color
  let size: CGFloat

  init(systemImage: String, color: Color, size: CGFloat = 23) {
    self.systemImage = systemImage
    self.color = color
    self.size = size
  }

  init(_ section: AppSection, size: CGFloat = 23) {
    self.init(systemImage: section.systemImage, color: section.iconColor, size: size)
  }

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
    Image(systemName: systemImage)
      .symbolRenderingMode(.monochrome)
      .font(.system(size: size * 0.55, weight: .medium))
      .foregroundStyle(.white)
      .frame(width: size, height: size)
      .background(color.gradient, in: shape)
      .overlay { shape.strokeBorder(.white.opacity(0.18), lineWidth: 0.5) }
      .shadow(color: .black.opacity(0.16), radius: size * 0.055, y: size * 0.045)
      .accessibilityHidden(true)
  }
}

extension AppSection {
  fileprivate var iconColor: Color {
    switch self {
    case .home, .profiles, .permissions: .blue
    case .gatewayDetails, .localClients, .audit: .gray
    case .chatgpt: .mint
    case .cloudflare: .orange
    case .projects: .cyan
    case .providers: .brown
    case .plugins: .purple
    case .tunnels: .indigo
    case .diagnostics: .pink
    }
  }
}

struct SettingsHero<Icon: View, Detail: View>: View {
  let title: String
  @ViewBuilder let icon: Icon
  @ViewBuilder let detail: Detail

  var body: some View {
    VStack(spacing: 8) {
      icon
      Text(LocalizedStringKey(title), bundle: AppLocalization.resourceBundle)
        .font(.title2.weight(.bold))
        .accessibilityAddTraits(.isHeader)
      detail
        .foregroundStyle(.secondary)
    }
    .multilineTextAlignment(.center)
    .frame(maxWidth: .infinity, minHeight: 128)
    .padding(.vertical, 3)
  }
}

struct AppIdentityIcon: View {
  var body: some View {
    Image(nsImage: NSApplication.shared.applicationIconImage)
      .resizable()
      .scaledToFit()
      .frame(width: 68, height: 68)
      .accessibilityHidden(true)
  }
}

struct SettingsRow<Trailing: View>: View {
  let title: String
  let detail: String?
  let icon: SettingsIcon?
  let trailing: Trailing

  init(
    _ title: String,
    detail: String? = nil,
    icon: SettingsIcon? = nil,
    @ViewBuilder trailing: () -> Trailing
  ) {
    self.title = title
    self.detail = detail
    self.icon = icon
    self.trailing = trailing()
  }

  var body: some View {
    HStack(spacing: 11) {
      icon
      VStack(alignment: .leading, spacing: 2) {
        Text(LocalizedStringKey(title), bundle: AppLocalization.resourceBundle)
        if let detail {
          Text(LocalizedStringKey(detail), bundle: AppLocalization.resourceBundle)
            .font(.callout)
            .foregroundStyle(.secondary)
        }
      }
      .multilineTextAlignment(.leading)
      .fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 0)
      trailing
    }
    .frame(minHeight: detail == nil ? 25 : 37)
    .contentShape(Rectangle())
  }
}

struct SettingsLink: View {
  @EnvironmentObject private var model: ComputerMCPAppModel
  let section: AppSection
  let detail: String?
  let value: String?

  init(_ section: AppSection, detail: String? = nil, value: String? = nil) {
    self.section = section
    self.detail = detail
    self.value = value
  }

  var body: some View {
    Button {
      model.selectedSection = section
    } label: {
      SettingsRow(section.titleKey, detail: detail, icon: SettingsIcon(section)) {
        if let value {
          Text(verbatim: value)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.trailing)
        }
        Image(systemName: "chevron.forward")
          .font(.caption.weight(.semibold))
          .foregroundStyle(.tertiary)
          .accessibilityHidden(true)
      }
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("settings.open.\(section.rawValue)")
  }
}

struct ProjectHeader<Actions: View>: View {
  let title: String
  let subtitle: String
  let actions: Actions

  init(
    _ title: String,
    subtitle: String,
    @ViewBuilder actions: () -> Actions
  ) {
    self.title = title
    self.subtitle = subtitle
    self.actions = actions()
  }

  var body: some View {
    Text(LocalizedStringKey(subtitle), bundle: AppLocalization.resourceBundle)
      .foregroundStyle(.secondary)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, 20)
      .padding(.vertical, 12)
      .navigationTitle(Text(LocalizedStringKey(title), bundle: AppLocalization.resourceBundle))
      .toolbar {
        ToolbarItemGroup(placement: .primaryAction) {
          actions
            .controlSize(.regular)
        }
      }
  }
}

struct RefreshButton: View {
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Label("Refresh", systemImage: "arrow.clockwise")
    }
    .labelStyle(.iconOnly)
    .keyboardShortcut("r")
    .help("Refresh")
    .accessibilityIdentifier("navigation.refresh")
  }
}

struct LoadingProjectView: View {
  let title: String

  var body: some View {
    VStack(spacing: 10) {
      ProgressView()
        .controlSize(.regular)
      Text(verbatim: AppLocalization.string(title))
        .foregroundStyle(.secondary)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}

struct EmptyProjectView: View {
  let title: String
  let detail: String
  let systemImage: String

  var body: some View {
    ContentUnavailableView(
      AppLocalization.string(title),
      systemImage: systemImage,
      description: Text(verbatim: AppLocalization.string(detail))
    )
  }
}

struct FailedProjectView: View {
  let message: String
  let retry: () -> Void

  var body: some View {
    ContentUnavailableView {
      Label("Control plane unavailable", systemImage: "exclamationmark.triangle")
    } description: {
      Text(verbatim: AppLocalization.string(message))
    } actions: {
      Button("Retry", action: retry)
    }
  }
}

struct StateBadge: View {
  let text: String
  let color: Color
  var systemImage: String?

  var body: some View {
    HStack(spacing: 5) {
      if let systemImage {
        Image(systemName: systemImage)
      }
      Text(verbatim: AppLocalization.string(text))
    }
    .font(.caption.weight(.medium))
    .foregroundStyle(color)
    .padding(.horizontal, 8)
    .padding(.vertical, 3)
    .background(color.opacity(0.12))
    .clipShape(RoundedRectangle(cornerRadius: 6))
    .accessibilityElement(children: .combine)
  }
}

extension ServiceState {
  var color: Color {
    switch self {
    case .running: .green
    case .starting, .stopping: .blue
    case .degraded: .orange
    case .failed: .red
    case .stopped: .secondary
    }
  }

  var systemImage: String {
    switch self {
    case .running: "checkmark.circle.fill"
    case .starting, .stopping: "arrow.triangle.2.circlepath"
    case .degraded: "exclamationmark.triangle.fill"
    case .failed: "xmark.octagon.fill"
    case .stopped: "stop.circle"
    }
  }
}

extension ProjectHealth {
  var color: Color {
    switch self {
    case .available: .green
    case .bookmarkStale: .orange
    case .missing, .unavailable: .red
    }
  }
}

extension RiskLevel {
  var color: Color {
    switch self {
    case .low: .green
    case .elevated: .orange
    case .high: .red
    }
  }
}

extension ProductReadinessStatus {
  var label: String {
    let key =
      switch self {
      case .notConfigured: "Not configured"
      case .blocked: "Blocked"
      case .needsAttention: "Needs attention"
      case .ready: "Ready"
      case .verified: "Verified"
      }
    return AppLocalization.string(key)
  }

  var color: Color {
    switch self {
    case .notConfigured: .secondary
    case .blocked: .red
    case .needsAttention: .orange
    case .ready: .blue
    case .verified: .green
    }
  }

  var systemImage: String {
    switch self {
    case .notConfigured: "circle.dotted"
    case .blocked: "xmark.octagon.fill"
    case .needsAttention: "exclamationmark.triangle.fill"
    case .ready: "checkmark.circle"
    case .verified: "checkmark.seal.fill"
    }
  }
}

extension ProductReadinessCheckStatus {
  var localizedLabel: String {
    let key =
      switch self {
      case .pass: "Pass"
      case .warning: "Warning"
      case .fail: "Fail"
      case .notApplicable: "Not applicable"
      }
    return AppLocalization.string(key)
  }

  var color: Color {
    switch self {
    case .pass: .green
    case .warning: .orange
    case .fail: .red
    case .notApplicable: .secondary
    }
  }

  var systemImage: String {
    switch self {
    case .pass: "checkmark.circle.fill"
    case .warning: "exclamationmark.triangle.fill"
    case .fail: "xmark.octagon.fill"
    case .notApplicable: "minus.circle"
    }
  }
}

extension EmbeddedCLIInstallationState {
  var localizedLabel: String {
    let key =
      switch self {
      case .notInstalled: "Not installed"
      case .installed: "Installed"
      case .brokenLink: "Broken link"
      case .wrongTarget: "Wrong target"
      case .occupied: "Installation location occupied"
      }
    return AppLocalization.string(key)
  }
}

extension AuditDecision {
  var color: Color {
    switch self {
    case .allowed, .committed: .green
    case .denied, .failed: .red
    case .prepared: .blue
    }
  }
}

extension DiagnosticLevel {
  var color: Color {
    switch self {
    case .information: .secondary
    case .warning: .orange
    case .error: .red
    }
  }

  var systemImage: String {
    switch self {
    case .information: "info.circle"
    case .warning: "exclamationmark.triangle"
    case .error: "xmark.octagon"
    }
  }
}

extension DateFormatter {
  static let computerMCPDateTime: DateFormatter = {
    let formatter = DateFormatter()
    formatter.dateStyle = .medium
    formatter.timeStyle = .medium
    return formatter
  }()
}

import ComputerMCPControlPlane
import ComputerMCPCore
import ComputerMCPGateway
import ComputerMCPPermissions
import ComputerMCPPlatform
import ComputerMCPPlugins
import ComputerMCPProcess
import Foundation

enum AppSection: String, CaseIterable, Identifiable, Sendable {
  case home
  case gatewayDetails
  case localClients
  case chatgpt
  case cloudflare
  case general
  case projects
  case providers
  case plugins
  case profiles
  case permissions
  case tunnels
  case audit
  case diagnostics

  var id: Self { self }

  var showsClientRegistrations: Bool { self == .home || self == .localClients }

  var title: String { AppLocalization.string(titleKey) }

  var titleKey: String {
    switch self {
    case .home: "Overview"
    case .gatewayDetails: "Gateway Details"
    case .localClients: "Local Clients"
    case .chatgpt: "ChatGPT"
    case .cloudflare: "Cloudflare"
    case .general: "General"
    case .projects: "Projects"
    case .providers: "Tool Providers"
    case .plugins: "Plugins"
    case .profiles: "Client access"
    case .permissions: "Privacy & Security"
    case .tunnels: "Manage Tunnels"
    case .audit: "Audit Log"
    case .diagnostics: "Diagnostics"
    }
  }

  var systemImage: String {
    switch self {
    case .home: "macwindow"
    case .gatewayDetails: "info.circle.fill"
    case .localClients: "laptopcomputer"
    case .chatgpt: "bubble.left.and.bubble.right.fill"
    case .cloudflare: "cloud.fill"
    case .general: "gearshape.fill"
    case .projects: "folder.fill"
    case .providers: "shippingbox.fill"
    case .plugins: "puzzlepiece.extension.fill"
    case .profiles: "person.badge.key.fill"
    case .permissions: "hand.raised.fill"
    case .tunnels: "point.3.connected.trianglepath.dotted"
    case .audit: "list.bullet.rectangle.fill"
    case .diagnostics: "stethoscope"
    }
  }

  var group: AppSectionGroup {
    switch self {
    case .home, .gatewayDetails: .overview
    case .localClients, .chatgpt, .cloudflare: .connections
    case .general, .projects, .providers, .plugins: .configure
    case .profiles, .permissions: .access
    case .tunnels, .audit, .diagnostics: .activity
    }
  }
}

enum AppSectionGroup: String, CaseIterable, Identifiable, Sendable {
  case overview
  case connections
  case configure
  case access
  case activity

  var id: Self { self }
}

enum ServiceState: String, Sendable {
  case stopped
  case starting
  case running
  case stopping
  case degraded
  case failed

  var label: String {
    let key =
      switch self {
      case .stopped: "Stopped"
      case .starting: "Starting"
      case .running: "Running"
      case .stopping: "Stopping"
      case .degraded: "Degraded"
      case .failed: "Failed"
      }
    return AppLocalization.string(key)
  }
}

enum RiskLevel: String, Sendable {
  case low
  case elevated
  case high

  var label: String {
    AppLocalization.string(rawValue.capitalized)
  }
}

struct AppStatusSnapshot: Sendable {
  var serviceState: ServiceState
  var version: String
  var activeProfileName: String?
  var activeProjectCount: Int
  var providerCount: Int
  var runningProviderCount: Int
  var runningTunnelCount: Int
  var socketPath: String?
  var processIdentifier: Int32?
  var startedAt: Date?
  var lastError: String?
  var launchAtLogin: LoginItemState
}

enum LoginItemState: String, Sendable {
  case disabled
  case enabled
  case requiresApproval
  case unavailable

  var label: String {
    let key =
      switch self {
      case .disabled: "Disabled"
      case .enabled: "Enabled"
      case .requiresApproval: "Requires approval"
      case .unavailable: "Unavailable"
      }
    return AppLocalization.string(key)
  }
}

enum ProjectHealth: String, Sendable {
  case available
  case bookmarkStale
  case missing
  case unavailable

  var label: String {
    let key =
      switch self {
      case .available: "Available"
      case .bookmarkStale: "Bookmark stale"
      case .missing: "Missing"
      case .unavailable: "Unavailable"
      }
    return AppLocalization.string(key)
  }
}

struct ProjectSummary: Identifiable, Hashable, Sendable {
  var id: String
  var displayName: String
  var path: String
  var health: ProjectHealth
  var activeProfileID: String
  var access: ProjectAccess
  var effectiveAccess: ProjectAccess
  var profileRevision: Int64
  var permissionRevision: UInt64
  var lastResolvedAt: Date?
  var healthDetail: String? = nil
  var registeredAt: Date? = nil
}

struct ProfileSummary: Identifiable, Sendable {
  var id: String
  var displayName: String
  var summary: String
  var isActive: Bool
  var isEnabled: Bool
  var riskLevel: RiskLevel
  var permitsRemoteAccess: Bool
  var permissions: ProfileGrant
}

enum ProviderKind: String, Sendable {
  case builtin
  case cli
  case mcp
  case computerUse
  case external

  var label: String {
    let key =
      switch self {
      case .builtin: "Builtin"
      case .cli: "CLI"
      case .mcp: "MCP"
      case .computerUse: "Computer Use"
      case .external: "External"
      }
    return AppLocalization.string(key)
  }
}

struct ProviderSummary: Identifiable, Sendable {
  var id: String
  var displayName: String
  var kind: ProviderKind
  var state: ServiceState
  var version: String?
  var executablePath: String?
  var toolCount: Int?
  var lastDoctorMessage: String?
  var lastError: String?
  var lifecycleManaged: Bool = false
}

struct OpenAITunnelSummary: Identifiable, Sendable {
  var id: String
  var displayName: String
  var profileID: String
  var state: ServiceState
  var tunnelIdentifier: String?
  var endpoint: String?
  var connectedAt: Date?
  var reconnectAttempt: Int
  var lastError: String?
  var tunnelClientPath: String?
  var httpProxy: String?
}

struct OpenAITunnelConfigurationDraft: Identifiable, Sendable {
  var id: String
  var tunnelClientProfile: String
  var tunnelID: String
  var gatewayProfileID: String
  var tunnelClientPath: String?
  var httpProxy: String?
  var apiKey: String?
}

struct OpenAITunnelLogSnapshot: Sendable {
  var profileID: String
  var state: ServiceState
  var stdout: String
  var stderr: String
}

struct CloudflareTunnelSummary: Identifiable, Sendable {
  var id: String
  var configurationDigest: String
  var tunnelName: String
  var publicHostname: String
  var profileID: String
  var state: ServiceState
  var localPort: Int
  var metricsPort: Int
  var cloudflaredPath: String?
  var processIdentifier: Int32?
  var connectedAt: Date?
  var lastError: String?
  var oauthEnabled = false
  var oauthClientAllowlist: [String] = []
  var requiresRestart = false
}

struct LocalMCPConnectionSummary: Sendable {
  var command: String
  var arguments: [String]
  var cliInstallation: EmbeddedCLIInstallationStatus

  var displayCommand: String {
    ([command] + arguments).map(Self.shellToken).joined(separator: " ")
  }

  private static func shellToken(_ value: String) -> String {
    guard !value.isEmpty,
      value.unicodeScalars.allSatisfy({
        CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._/:")).contains($0)
      })
    else {
      return "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
    return value
  }
}

struct CloudflareTunnelConfigurationDraft: Identifiable, Sendable {
  var id: String
  var tunnelName: String
  var publicHostname: String
  var gatewayProfileID: String
  var localPort: Int
  var metricsPort: Int
  var cloudflaredPath: String?
  var tunnelToken: String?
  var regenerateAccessToken: Bool
  var oauthEnabled = false
  var oauthClientAllowlist = CloudflareTunnelConfigurationDraft.defaultOAuthClients
  var expectedTunnelDigest: String? = nil
}

extension CloudflareTunnelConfigurationDraft {
  static let defaultOAuthClients = ["claude.ai", "claude.com"]
}

struct CloudflareTunnelLogSnapshot: Sendable {
  var profileID: String
  var stdout: String
  var stderr: String
  var truncated: Bool
}

enum PermissionState: String, Sendable {
  case granted
  case denied
  case notGranted
  case notDetermined
  case unavailable
}

struct PermissionSummary: Identifiable, Sendable {
  var id: String
  var displayName: String
  var detail: String
  var state: PermissionState
  var settingsURL: URL?
  var checkedAt: Date
}

struct PermissionRequestOutcome: Sendable {
  var permissionID: String
  var state: PermissionState
  var systemPromptRequested: Bool
}

enum AuditDecision: String, Sendable {
  case allowed
  case denied
  case prepared
  case committed
  case failed

  var label: String {
    AppLocalization.string(rawValue.capitalized)
  }
}

struct AuditEntrySummary: Identifiable, Sendable {
  var id: String
  var requestID: String
  var timestamp: Date
  var decision: AuditDecision
  var caller: String
  var capability: String
  var projectName: String?
  var summary: String
  var inputDigest: String?
  var outputByteCount: Int?
}

enum DiagnosticLevel: String, Sendable {
  case information
  case warning
  case error
}

struct DiagnosticItem: Identifiable, Sendable {
  var id: String
  var title: String
  var value: String
  var detail: String?
  var level: DiagnosticLevel
}

struct ManifestRevisionSummary: Identifiable, Sendable {
  var id: String
  var digest: String
  var createdAt: Date
  var isCurrent: Bool
  var activationError: String?
}

struct ManifestSnapshot: Sendable {
  var path: String
  var content: String
  /// Digest of `content` as the manifest store computes it; edits publish against it.
  var digest: String
  var revisions: [ManifestRevisionSummary]
}

struct DiagnosticsSnapshot: Sendable {
  var generatedAt: Date
  var items: [DiagnosticItem]
  var logDirectory: String
  var applicationSupportDirectory: String
  var manifest: ManifestSnapshot
}

@MainActor
protocol AppControlPlane: PluginManaging, MCPRegistrationManaging, ClientAccessManaging,
  LocalClientRegistering, WorktreeRecoveryServicing, PrivacyPermissionControlling,
  CloudflareSetupServicing
{
  func startApplication() async throws
  func maintainApplication() async
  func stopApplication() async

  func fetchStatus() async throws -> AppStatusSnapshot
  func fetchReadiness() async throws -> [ProductReadinessSnapshot]
  func fetchProjects() async throws -> [ProjectSummary]
  func fetchProfiles() async throws -> [ProfileSummary]
  func fetchProviders() async throws -> [ProviderSummary]
  func fetchOpenAITunnels() async throws -> [OpenAITunnelSummary]
  func fetchCloudflareTunnels() async throws -> [CloudflareTunnelSummary]
  func fetchPermissionRequests() async throws -> GatewayPermissionView
  func fetchPermissionObjectNames() async throws -> PermissionObjectNames
  func requestPermission(id: String) async throws -> PermissionRequestOutcome
  func fetchAudit() async throws -> [AuditEntrySummary]
  func fetchDiagnostics() async throws -> DiagnosticsSnapshot

  func startGateway() async throws
  func stopGateway() async throws
  func setLaunchAtLoginEnabled(_ enabled: Bool) async throws

  func registerProject(at url: URL) async throws
  func repairProject(id: String, at url: URL) async throws
  func removeProject(id: String) async throws
  func setProjectAccess(
    _ access: ProjectAccess, projectID: String, profileID: String,
    expectedProfileRevision: Int64, expectedPermissionRevision: UInt64
  ) async throws

  func activateProfile(id: String) async throws

  func startProvider(id: String) async throws
  func stopProvider(id: String) async throws
  func doctorProvider(id: String) async throws

  func startOpenAITunnel(id: String) async throws
  func reconnectOpenAITunnel(id: String) async throws
  func stopOpenAITunnel(id: String) async throws
  func fetchOpenAITunnelLogs(id: String) async throws -> OpenAITunnelLogSnapshot
  func doctorOpenAITunnel(id: String) async throws
  func provisionOpenAITunnel(id: String) async throws
  func saveOpenAITunnelConfiguration(_ draft: OpenAITunnelConfigurationDraft) async throws
  func deleteOpenAITunnel(id: String) async throws

  func stopCloudflareTunnel(id: String) async throws
  func doctorCloudflareTunnel(id: String) async throws
  func fetchCloudflareTunnelLogs(id: String) async throws -> CloudflareTunnelLogSnapshot
  func saveCloudflareTunnelConfiguration(
    _ draft: CloudflareTunnelConfigurationDraft
  ) async throws -> String?
  func deleteCloudflareTunnel(id: String) async throws

  func installCommandLineTool() async throws -> EmbeddedCLIInstallationStatus
  func commandLineToolStatus() async throws -> EmbeddedCLIInstallationStatus
  func localMCPConnection() async throws -> LocalMCPConnectionSummary

  func saveManifest(_ content: String, expectedDigest: String) async throws
  func rollbackManifest(to revisionID: String) async throws
  func exportDiagnostics(to destination: URL) async throws
}

enum AppControlPlaneError: LocalizedError {
  case unavailable(String)

  var errorDescription: String? {
    switch self {
    case .unavailable(let reason):
      reason
    }
  }
}

@MainActor
final class UnavailableControlPlane: AppControlPlane {
  private let reason: String

  init(
    reason: String =
      "The local Computer MCP control plane is not connected. Runtime integration must inject an AppControlPlane implementation."
  ) {
    self.reason = reason
  }

  func startApplication() async throws { throw unavailable() }
  func maintainApplication() async {}
  func stopApplication() async {}
  func fetchStatus() async throws -> AppStatusSnapshot { throw unavailable() }
  func fetchReadiness() async throws -> [ProductReadinessSnapshot] { throw unavailable() }
  func fetchProjects() async throws -> [ProjectSummary] { throw unavailable() }
  func fetchProfiles() async throws -> [ProfileSummary] { throw unavailable() }
  func fetchProviders() async throws -> [ProviderSummary] { throw unavailable() }
  func fetchMCPRegistrations() async throws -> MCPRegistrationSnapshot { throw unavailable() }
  func mcpCredentialStatus(id: String) async throws -> MCPRegistrationCredentialStatus {
    throw unavailable()
  }
  func changeMCPCredential(id: String, expectedBindingDigest: String, token: String?) async throws {
    throw unavailable()
  }
  func doctorMCPRegistration(id: String, projectID: String) async throws
    -> MCPRegistrationDoctorReport
  {
    throw unavailable()
  }
  func recoverMCPProcessReceipt(
    id: String, projectID: String, receiptID: String, expectedReceiptDigest: String,
    expectedCurrentDigest: String
  ) async throws { throw unavailable() }
  func changeMCPRegistration(
    _ change: MCPRegistrationChange, apply: Bool, expectedCurrentDigest: String?
  ) async throws -> MCPRegistrationChangePreview { throw unavailable() }
  func fetchPlugins() async throws -> PluginHostSnapshot { throw unavailable() }
  func doctorPlugin(id: String) async throws -> PluginDoctorReport { throw unavailable() }
  func pluginReleaseArtifacts(repository: String, repositoryID: Int64, tag: String?, page: Int)
    async throws -> GitHubPluginReleaseArtifacts
  { throw unavailable() }
  func searchPlugins(query: String, kind: IntegrationKind?, page: Int, refresh: Bool) async throws
    -> PluginCatalogSearchResult
  { throw unavailable() }
  func changePlugins(_ change: PluginHostChange, expectedRevision: Int64) async throws
    -> PluginHostSnapshot
  { throw unavailable() }
  func fetchOpenAITunnels() async throws -> [OpenAITunnelSummary] { throw unavailable() }
  func fetchCloudflareTunnels() async throws -> [CloudflareTunnelSummary] { throw unavailable() }
  func fetchPermissions() async throws -> [PermissionSummary] { throw unavailable() }
  func ownerPolicyEditorService() async throws -> OwnerPolicyEditorService {
    throw unavailable()
  }
  func fetchPrivacyPermissionInventory() async throws -> PrivacyPermissionInventory {
    throw unavailable()
  }
  func saveProviderPermissions(
    reviewed: ProviderPermissionOptions, permissions: Permissions, fullAccess: Bool,
    sandboxSettings: ProviderSandboxSettings, editingApproval: Bool
  ) async throws { throw unavailable() }
  func revokeProviderPermissions(reviewed: ProviderPermissionOptions) async throws {
    throw unavailable()
  }
  func fetchProjectWorktrees() async throws -> [ProjectWorktreeInventory] { throw unavailable() }
  func fetchRecoveryStores() async throws -> [RecoveryStoreView] { throw unavailable() }
  func worktreeRecoveryEpoch() async throws -> UUID { throw unavailable() }
  func reviewWorktreeRemoval(_ target: ManagedWorktreeRemovalTarget, epoch: UUID) async throws
    -> ManagedWorktreeRemovalReview
  { throw unavailable() }
  func confirmWorktreeRemoval(
    _ review: ManagedWorktreeRemovalReview, discard: Bool, epoch: UUID
  ) async throws { throw unavailable() }
  func worktreeRemovalOutcome(_ review: ManagedWorktreeRemovalReview) async throws
    -> ManagedWorktreeRemovalOutcome
  { throw unavailable() }
  func reviewRecoveryRelease(
    storeKey: String, generation: UUID, selections: [RecoveryRecordSelection], epoch: UUID
  ) async throws -> RecoveryReleaseReview { throw unavailable() }
  func confirmRecoveryRelease(_ review: RecoveryReleaseReview, epoch: UUID) async throws
    -> RecoveryOperationStatus
  { throw unavailable() }
  func prepareRecoveryMaintenance(storeKey: String, generation: UUID, epoch: UUID) async throws
    -> RecoveryMaintenancePreparation
  { throw unavailable() }
  func runRecoveryMaintenance(_ review: RecoveryMaintenanceReview, epoch: UUID) async throws
    -> RecoveryOperationStatus
  { throw unavailable() }
  func recoveryOperation(handle: RecoveryOperationHandle) async throws -> RecoveryOperationLookup {
    throw unavailable()
  }
  func resumeRecoveryOperation(handle: RecoveryOperationHandle, epoch: UUID) async throws
    -> RecoveryOperationStatus
  { throw unavailable() }

  func fetchPermissionRequests() async throws -> GatewayPermissionView { throw unavailable() }
  func fetchProfilePermissionOptions(id: GatewayProfileID) async throws -> ProfilePermissionOptions
  {
    throw unavailable()
  }
  func saveProfilePermissions(_ grant: ProfileGrant, reviewed: ProfilePermissionOptions)
    async throws
  {
    throw unavailable()
  }
  func confirmPermissionAuthority(epoch: UUID, expectedRevision: UInt64, profiles: [ProfileGrant])
    async throws
  { throw unavailable() }
  func answerPermissionRequest(id: UUID, answer: PermissionAnswer?, expectedRevision: UInt64)
    async throws
  { throw unavailable() }
  func fetchPermissionObjectNames() async throws -> PermissionObjectNames { .init() }
  func requestPermission(id: String) async throws -> PermissionRequestOutcome {
    throw unavailable()
  }
  func fetchAudit() async throws -> [AuditEntrySummary] { throw unavailable() }
  func fetchDiagnostics() async throws -> DiagnosticsSnapshot { throw unavailable() }

  func startGateway() async throws { throw unavailable() }
  func stopGateway() async throws { throw unavailable() }
  func setLaunchAtLoginEnabled(_ enabled: Bool) async throws { throw unavailable() }
  func registerProject(at url: URL) async throws { throw unavailable() }
  func repairProject(id: String, at url: URL) async throws { throw unavailable() }
  func removeProject(id: String) async throws { throw unavailable() }
  func setProjectAccess(
    _ access: ProjectAccess, projectID: String, profileID: String,
    expectedProfileRevision: Int64, expectedPermissionRevision: UInt64
  ) async throws {
    throw unavailable()
  }
  func activateProfile(id: String) async throws { throw unavailable() }
  func startProvider(id: String) async throws { throw unavailable() }
  func stopProvider(id: String) async throws { throw unavailable() }
  func doctorProvider(id: String) async throws { throw unavailable() }
  func startOpenAITunnel(id: String) async throws { throw unavailable() }
  func reconnectOpenAITunnel(id: String) async throws { throw unavailable() }
  func stopOpenAITunnel(id: String) async throws { throw unavailable() }
  func fetchOpenAITunnelLogs(id: String) async throws -> OpenAITunnelLogSnapshot {
    throw unavailable()
  }
  func doctorOpenAITunnel(id: String) async throws { throw unavailable() }
  func provisionOpenAITunnel(id: String) async throws { throw unavailable() }
  func saveOpenAITunnelConfiguration(_ draft: OpenAITunnelConfigurationDraft) async throws {
    throw unavailable()
  }
  func deleteOpenAITunnel(id: String) async throws { throw unavailable() }
  func cloudflareConnections() async throws -> CloudflareConnections { throw unavailable() }
  func startQuickTunnel(customPath: String?) async throws -> CloudflareQuickConnection {
    throw unavailable()
  }
  func stopQuickTunnel() async {}
  func quickAccessToken(id: String) async throws -> String { throw unavailable() }
  func cloudflaredStatus(customPath: String?) async throws -> CloudflaredToolStatus {
    throw unavailable()
  }
  func installCloudflared(customPath: String?) async throws { throw unavailable() }
  func rollbackCloudflared() async throws { throw unavailable() }
  func makeProvisioningSession(customPath: String?) async throws -> CloudflareProvisioning {
    throw unavailable()
  }
  func validateDomain(_ preview: CloudflareProvisioningPreview, customPath: String?) async throws {
    throw unavailable()
  }
  func saveDomain(
    _ preview: CloudflareProvisioningPreview, session: CloudflareProvisioning, customPath: String?
  ) async throws -> (id: String, token: String?) { throw unavailable() }
  func startCloudflareTunnel(id: String) async throws { throw unavailable() }
  func stopCloudflareTunnel(id: String) async throws { throw unavailable() }
  func doctorCloudflareTunnel(id: String) async throws { throw unavailable() }
  func fetchCloudflareTunnelLogs(id: String) async throws -> CloudflareTunnelLogSnapshot {
    throw unavailable()
  }
  func saveCloudflareTunnelConfiguration(
    _ draft: CloudflareTunnelConfigurationDraft
  ) async throws -> String? { throw unavailable() }
  func deleteCloudflareTunnel(id: String) async throws { throw unavailable() }
  func installCommandLineTool() async throws -> EmbeddedCLIInstallationStatus {
    throw unavailable()
  }
  func commandLineToolStatus() async throws -> EmbeddedCLIInstallationStatus {
    throw unavailable()
  }
  func localMCPConnection() async throws -> LocalMCPConnectionSummary { throw unavailable() }
  func fetchClientRegistrations() async throws -> [ClientRegistrationStatus] { throw unavailable() }
  func previewClientRegistration(client: RegistrationClient, operation: ClientRegistrationOperation)
    async throws -> ClientRegistrationPlan
  { throw unavailable() }
  func applyClientRegistration(_ plan: ClientRegistrationPlan) async throws
    -> ClientRegistrationResult
  { throw unavailable() }
  func saveManifest(_ content: String, expectedDigest: String) async throws {
    throw unavailable()
  }
  func rollbackManifest(to revisionID: String) async throws { throw unavailable() }
  func exportDiagnostics(to destination: URL) async throws { throw unavailable() }

  private func unavailable() -> AppControlPlaneError {
    .unavailable(reason)
  }
}

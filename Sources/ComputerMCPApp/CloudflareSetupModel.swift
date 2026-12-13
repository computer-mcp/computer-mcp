import AppKit
import Combine
import ComputerMCPControlPlane
import Foundation

struct CloudflareEndpoint: Identifiable, Equatable {
  let id: String
  let mcpURL: URL
  let temporary: Bool
  let oauthClients: [String]
  let verification: CloudflareVerification?
  var credentialRejected = false
}

struct CloudflareConnections: Equatable {
  var warning: String?
  var quick: CloudflareQuickConnection?
  var endpoints: [CloudflareEndpoint] = []
}

enum CloudflareClientLinks {
  static let antigravityGuide = URL(string: "https://antigravity.google/docs/mcp/")!
  static let gemini = URL(string: "https://gemini.google.com/apps")!

  static func claude(_ endpoint: URL) -> URL? {
    guard endpoint.scheme == "https", endpoint.host != nil, endpoint.user == nil,
      endpoint.password == nil, endpoint.port == nil, endpoint.path == "/mcp",
      endpoint.query == nil, endpoint.fragment == nil
    else { return nil }
    var url = URLComponents()
    url.scheme = "https"
    url.host = "claude.ai"
    url.path = "/customize/connectors"
    let plain = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
    guard let encoded = endpoint.absoluteString.addingPercentEncoding(withAllowedCharacters: plain)
    else { return nil }
    url.percentEncodedQuery =
      "modal=add-custom-connector&connectorName=Computer%20MCP&connectorUrl=" + encoded
    return url.url
  }
}

@MainActor
protocol CloudflareSetupServicing: AnyObject {
  func cloudflareConnections() async throws -> CloudflareConnections
  func startQuickTunnel(customPath: String?) async throws -> CloudflareQuickConnection
  func stopQuickTunnel() async
  func quickAccessToken(id: String) async throws -> String
  func cloudflaredStatus(customPath: String?) async throws -> CloudflaredToolStatus
  func installCloudflared(customPath: String?) async throws
  func rollbackCloudflared() async throws
  func makeProvisioningSession(customPath: String?) async throws -> CloudflareProvisioning
  func validateDomain(_ preview: CloudflareProvisioningPreview, customPath: String?) async throws
  func saveDomain(
    _ preview: CloudflareProvisioningPreview, session: CloudflareProvisioning, customPath: String?
  ) async throws -> (id: String, token: String?)
  func startCloudflareTunnel(id: String) async throws
}

@MainActor
final class CloudflareSetupModel: ObservableObject {
  @Published private var connections = CloudflareConnections()
  @Published var selectedID: String?
  @Published private(set) var tool: CloudflaredToolStatus?
  @Published private(set) var customPath: String?
  @Published private(set) var statusMessage: String?
  @Published private(set) var errorMessage: String?
  @Published private(set) var notice: String?
  @Published private(set) var canCancel = false
  @Published private(set) var domainActive = false
  @Published private(set) var deviceCode: CloudflareDeviceCode?
  @Published private(set) var accounts: [CloudflareAccount] = []
  @Published private(set) var zones: [CloudflareZone] = []
  @Published private(set) var accountID: String?
  @Published private(set) var zoneID: String?
  @Published private(set) var preview: CloudflareProvisioningPreview?
  @Published private(set) var recovery: CloudflareProvisioningReceipt?
  @Published var subdomain = "mcp"
  @Published var localPort = 8_765

  var onChange: () -> Void = {}
  var onNewCredential: (String) -> Void = { _ in }
  var endpoints: [CloudflareEndpoint] { connections.endpoints }
  var quick: CloudflareQuickConnection? { connections.quick }
  var selected: CloudflareEndpoint? {
    endpoints.first { $0.id == selectedID } ?? endpoints.first
  }
  var busy: Bool { statusMessage != nil }

  private let service: any CloudflareSetupServicing
  private let preferences: UserDefaults?
  private static let executableKey = "cloudflaredExecutablePath"
  private var operation: Task<Void, Never>?
  private var provisioning: CloudflareProvisioning?
  private var reading: UUID?
  private var copiedAt: Int?
  private var shuttingDown = false

  init(service: any CloudflareSetupServicing, preferences: UserDefaults? = nil) {
    self.service = service
    self.preferences = preferences
    self.customPath = preferences?.string(forKey: Self.executableKey)
  }

  func watch() async {
    await refresh()
    await inspectTool()
    while !Task.isCancelled && !shuttingDown {
      do { try await Task.sleep(for: .seconds(3)) } catch { break }
      if !busy { await refresh() }
    }
    if domainActive && canCancel { cancel() }
  }

  func refresh() async {
    guard !shuttingDown, !Task.isCancelled else { return }
    let id = UUID()
    reading = id
    do {
      let state = try await service.cloudflareConnections()
      guard reading == id, !Task.isCancelled else { return }
      if let previous = quick, previous.id != state.quick?.id {
        clearCopiedAuthorization()
        if state.quick == nil && !busy {
          notice = AppLocalization.string(
            "The temporary connection closed. Start a new one to reconnect.")
        }
      }
      if connections != state {
        if errorMessage == connections.warning { errorMessage = state.warning }
        connections = state
        if !endpoints.contains(where: { $0.id == selectedID }) { selectedID = endpoints.first?.id }
        onChange()
      }
    } catch {
      guard reading == id, !Task.isCancelled else { return }
      // A stale endpoint must never offer a credential or display a verified connection.
      connections = CloudflareConnections()
      errorMessage = AppLocalization.errorDescription(error)
    }
  }

  func startQuick() {
    guard !domainActive, quick == nil else { return }
    perform("Starting a temporary connection…", cancellable: true) { [self] in
      let connection = try await service.startQuickTunnel(customPath: customPath)
      if Task.isCancelled {
        await service.stopQuickTunnel()
        throw CancellationError()
      }
      selectedID = connection.id
      await refresh()
      await inspectTool()
    }
  }

  func stopQuick() {
    guard quick != nil else { return }
    perform("Stopping the temporary connection…") { [self] in
      await service.stopQuickTunnel()
      clearCopiedAuthorization()
      await refresh()
    }
  }

  func copyQuickAuthorization() {
    guard let id = quick?.id, selected?.id == id else { return }
    perform("Copying the authorization header value…") { [self] in
      let token = try await service.quickAccessToken(id: id)
      guard !Task.isCancelled, quick?.id == id, selected?.id == id else { return }
      let pasteboard = NSPasteboard.general
      pasteboard.prepareForNewContents(with: .currentHostOnly)
      let item = NSPasteboardItem()
      item.setData(Data(), forType: .init("org.nspasteboard.ConcealedType"))
      item.setString("Bearer \(token)", forType: .string)
      guard pasteboard.writeObjects([item]) else {
        throw AppControlPlaneError.unavailable("Could not copy the authorization header value.")
      }
      copiedAt = pasteboard.changeCount
      notice = AppLocalization.string("Header value copied. Keep it private.")
    }
  }

  private func clearCopiedAuthorization() {
    guard let copiedAt else { return }
    self.copiedAt = nil
    if NSPasteboard.general.changeCount == copiedAt {
      NSPasteboard.general.clearContents()
    }
  }

  func selectExecutable() {
    guard !busy, !domainActive else { return }
    let panel = NSOpenPanel()
    panel.canChooseDirectories = false
    panel.allowsMultipleSelection = false
    panel.prompt = AppLocalization.string("Choose cloudflared")
    guard panel.runModal() == .OK, let url = panel.url else { return }
    setExecutable(url.path)
  }

  func resetExecutable() { setExecutable(nil) }

  private func setExecutable(_ path: String?) {
    guard !busy, !domainActive else { return }
    customPath = path
    preferences?.set(path, forKey: Self.executableKey)
    tool = nil
    perform("Checking cloudflared…") { [self] in await inspectTool() }
  }

  private func inspectTool() async {
    let path = customPath
    do {
      let status = try await service.cloudflaredStatus(customPath: path)
      if !Task.isCancelled, path == customPath { tool = status }
    } catch {
      if !Task.isCancelled, path == customPath {
        errorMessage = AppLocalization.errorDescription(error)
      }
    }
  }

  func installOrUpdate() {
    guard customPath == nil, !domainActive else { return }
    perform("Installing cloudflared…", cancellable: true) { [self] in
      try await service.installCloudflared(customPath: nil)
      await inspectTool()
    }
  }

  func rollback() {
    guard customPath == nil, !domainActive, tool?.canRollback == true else { return }
    perform("Restoring cloudflared…") { [self] in
      try await service.rollbackCloudflared()
      await inspectTool()
    }
  }

  func beginDomain() {
    guard !busy, !domainActive else { return }
    domainActive = true
    recovery = nil
    perform("Signing in to Cloudflare…", cancellable: true) { [self] in
      let session = try await service.makeProvisioningSession(customPath: customPath)
      provisioning = session
      try Task.checkCancellation()
      let available = try await session.login { [weak self] code in
        Task { @MainActor in
          guard let self, self.provisioning === session, self.canCancel, self.accounts.isEmpty
          else { return }
          self.deviceCode = code
        }
      }
      deviceCode = nil
      try Task.checkCancellation()
      guard !available.isEmpty else {
        throw AppControlPlaneError.unavailable("No Cloudflare accounts are available.")
      }
      accounts = available
      if available.count == 1, let first = available.first {
        try await fetchZones(for: first.id, in: session)
      }
    }
  }

  func chooseAccount(_ id: String) {
    guard let session = provisioning, accounts.contains(where: { $0.id == id }) else { return }
    perform("Loading domains…", cancellable: true) { [self] in
      try await fetchZones(for: id, in: session)
    }
  }

  private func fetchZones(for id: String, in session: CloudflareProvisioning) async throws {
    accountID = id
    zones = []
    zoneID = nil
    preview = nil
    recovery = nil
    let available = try await session.zones(accountID: id)
    try Task.checkCancellation()
    zones = available
    if available.count == 1 { zoneID = available.first?.id }
  }

  func chooseZone(_ id: String) {
    guard !busy, zones.contains(where: { $0.id == id }) else { return }
    zoneID = id
    preview = nil
    recovery = nil
    dismissMessage()
  }

  func reviewDomain() {
    guard let session = provisioning, let accountID, let zoneID, preview == nil else { return }
    let label = subdomain
    let port = localPort
    perform("Checking the domain and tunnel…", cancellable: true) { [self] in
      let proposal = try await session.preview(
        accountID: accountID, zoneID: zoneID, subdomain: label, localPort: port)
      try await service.validateDomain(proposal, customPath: customPath)
      try Task.checkCancellation()
      preview = proposal
      recovery = await session.recovery
    }
  }

  func editDomain() {
    guard !busy else { return }
    preview = nil
    dismissMessage()
  }

  func confirmDomain() {
    guard let session = provisioning, let proposal = preview else { return }
    perform("Setting up your tunnel…", cancellable: true) { [self] in
      // The service consumes this approval once, including on a failed or partial save.
      let saved: (id: String, token: String?)
      do {
        saved = try await service.saveDomain(proposal, session: session, customPath: customPath)
      } catch {
        preview = nil
        throw error
      }
      canCancel = false
      await endDomain()
      if let token = saved.token, !shuttingDown { onNewCredential(token) }
      onChange()
      guard !Task.isCancelled, !shuttingDown else { return }
      statusMessage = AppLocalization.string("Starting the named tunnel…")
      try await service.startCloudflareTunnel(id: saved.id)
      selectedID = saved.id
      await refresh()
      await inspectTool()
      onChange()
    }
  }

  private func endDomain() async {
    deviceCode = nil
    if let session = provisioning {
      provisioning = nil
      let removed = await session.close()
      recovery = await session.recovery
      if !removed {
        notice = AppLocalization.string(
          "Cloudflare sign-out needs attention. Check the device authorization in your account.")
      }
    }
    preview = nil
    accounts = []
    zones = []
    accountID = nil
    zoneID = nil
    domainActive = false
  }

  func dismissMessage() {
    errorMessage = nil
    notice = nil
  }

  func cancel() {
    guard canCancel else { return }
    canCancel = false
    if let operation {
      deviceCode = nil
      statusMessage = AppLocalization.string("Cancelling…")
      operation.cancel()
    } else {
      perform("Signing out…") { [self] in await endDomain() }
    }
  }

  func shutdown() async {
    shuttingDown = true
    reading = nil
    operation?.cancel()
    await operation?.value
    await endDomain()
    clearCopiedAuthorization()
    await service.stopQuickTunnel()
    connections = CloudflareConnections()
  }

  private func perform(
    _ label: String, cancellable: Bool = false,
    action: @escaping @MainActor () async throws -> Void
  ) {
    guard !busy, !shuttingDown else { return }
    dismissMessage()
    statusMessage = AppLocalization.string(label)
    canCancel = cancellable
    reading = nil
    operation = Task {
      do {
        try await action()
      } catch {
        deviceCode = nil
        if !Task.isCancelled {
          errorMessage = AppLocalization.errorDescription(error)
          if let session = provisioning { recovery = await session.recovery }
        }
      }
      if domainActive && (Task.isCancelled || accounts.isEmpty) { await endDomain() }
      canCancel = domainActive
      statusMessage = nil
      operation = nil
    }
  }
}

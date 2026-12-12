import ComputerMCPCore
import Foundation
import Testing

@testable import ComputerMCPApp
@testable import ComputerMCPControlPlane

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct CloudflareSetupModelTests {
  @Test func clientLinkEncodesEndpointAndRejectsSecretsAndUnsafeURLs() throws {
    let endpoint = try #require(URL(string: "https://example.test/mcp"))
    let link = try #require(CloudflareClientLinks.claude(endpoint))
    #expect(link.scheme == "https")
    #expect(link.host == "claude.ai")
    #expect(link.absoluteString.contains("connectorUrl=https%3A%2F%2Fexample.test%2Fmcp"))
    let components = try #require(URLComponents(url: link, resolvingAgainstBaseURL: false))
    #expect(
      components.queryItems?.first(where: { $0.name == "connectorUrl" })?.value
        == endpoint.absoluteString)
    for value in [
      "http://example.test/mcp", "https://user:secret@example.test/mcp",
      "https://example.test:443/mcp", "https://example.test/mcp?token=secret",
      "https://example.test/mcp#secret", "https://example.test/other",
    ] {
      #expect(CloudflareClientLinks.claude(try #require(URL(string: value))) == nil)
    }
  }

  @Test func selectionTracksReplacementAndFailedReadsClearEndpoints() async throws {
    let service = SetupService()
    let model = CloudflareSetupModel(service: service)
    let a = endpoint("a")
    let b = endpoint("b")
    service.state.endpoints = [a, b]
    await model.refresh()
    #expect(model.selected == a)
    model.selectedID = "b"
    await model.refresh()
    #expect(model.selected == b)
    service.state.endpoints = [a]
    await model.refresh()
    #expect(model.selectedID == "a")
    #expect(model.selected?.verification == nil)
    service.readError = true
    await model.refresh()
    #expect(model.endpoints.isEmpty)
    #expect(model.selected == nil)
    #expect(model.errorMessage != nil)
  }

  @Test func staleReadCannotOverwriteNewerStateOrFailure() async throws {
    let service = SetupService()
    let model = CloudflareSetupModel(service: service)
    let started = AsyncStream<Void>.makeStream()
    var pending: CheckedContinuation<CloudflareConnections, any Error>?
    service.read = {
      try await withCheckedThrowingContinuation { continuation in
        pending = continuation
        started.continuation.yield(())
      }
    }
    let first = Task { await model.refresh() }
    var iterator = started.stream.makeAsyncIterator()
    await iterator.next()
    service.read = nil
    service.state.endpoints = [endpoint("new")]
    await model.refresh()
    pending?.resume(returning: CloudflareConnections(endpoints: [endpoint("old")]))
    await first.value
    #expect(model.endpoints.map(\.id) == ["new"])
    #expect(model.errorMessage == nil)
    started.continuation.finish()
  }

  @Test func quickStartStopAndUnexpectedReplacement() async throws {
    let service = SetupService()
    let model = CloudflareSetupModel(service: service)
    model.startQuick()
    try await waitUntil { !model.busy }
    #expect(service.startCount == 1)
    #expect(model.quick?.id == "quick")
    #expect(model.selected?.id == "quick")
    #expect(model.selected?.verification == nil)
    model.startQuick()
    #expect(service.startCount == 1)
    model.stopQuick()
    try await waitUntil { !model.busy }
    #expect(service.stopCount == 1)
    #expect(model.quick == nil)
    model.startQuick()
    try await waitUntil { !model.busy }
    service.state = CloudflareConnections(endpoints: [endpoint("named")])
    await model.refresh()
    #expect(model.selected?.id == "named")
    #expect(model.notice != nil)
    #expect(model.selected?.verification == nil)
  }

  @Test func cancellingStartupStopsLateConnection() async throws {
    let service = SetupService()
    let model = CloudflareSetupModel(service: service)
    let started = AsyncStream<Void>.makeStream()
    var pending: CheckedContinuation<CloudflareQuickConnection, any Error>?
    service.start = {
      try await withCheckedThrowingContinuation { continuation in
        pending = continuation
        started.continuation.yield(())
      }
    }
    model.startQuick()
    var iterator = started.stream.makeAsyncIterator()
    await iterator.next()
    model.cancel()
    pending?.resume(returning: quickConnection())
    try await waitUntil { !model.busy }
    #expect(service.stopCount == 1)
    #expect(model.quick == nil)
    #expect(model.errorMessage == nil)
    started.continuation.finish()
  }

  @Test func quickStartFailureIsVisibleAndDoesNotPublishConnection() async throws {
    let service = SetupService()
    service.start = { throw CloudflareProvisioningError.commandFailed }
    let model = CloudflareSetupModel(service: service)
    model.startQuick()
    try await waitUntil { !model.busy }
    #expect(model.errorMessage != nil)
    #expect(model.quick == nil)
    #expect(model.endpoints.isEmpty)
  }

  @Test func committedCredentialSurvivesCancellationRace() async throws {
    let fixture = try DomainFixture()
    defer { fixture.remove() }
    let service = SetupService()
    service.session = fixture.session
    let started = AsyncStream<Void>.makeStream()
    var pending: CheckedContinuation<(id: String, token: String?), any Error>?
    service.save = {
      try await withCheckedThrowingContinuation { continuation in
        pending = continuation
        started.continuation.yield(())
      }
    }
    let model = CloudflareSetupModel(service: service)
    var credentials: [String] = []
    model.onNewCredential = { credentials.append($0) }
    model.beginDomain()
    try await waitUntil { !model.busy }
    model.reviewDomain()
    try await waitUntil { !model.busy }
    #expect(model.preview != nil)
    model.confirmDomain()
    var iterator = started.stream.makeAsyncIterator()
    await iterator.next()
    model.cancel()
    pending?.resume(returning: ("named", "fixture-credential"))
    try await waitUntil { !model.busy }
    #expect(credentials == ["fixture-credential"])
    #expect(service.startedIDs.isEmpty)
    #expect(!model.domainActive)
    #expect(model.deviceCode == nil)
    let commands = await fixture.runner.history()
    #expect(commands.contains { $0.starts(with: "auth delete") })
    started.continuation.finish()
  }

  @Test func resetRestoredPathAndWatchShutdown() async throws {
    let suite = "CloudflareSetupModelTests-" + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    defaults.set("/fixture/cloudflared", forKey: "cloudflaredExecutablePath")
    let service = SetupService()
    let model = CloudflareSetupModel(service: service, preferences: defaults)
    #expect(model.customPath == "/fixture/cloudflared")
    model.installOrUpdate()
    #expect(service.installCount == 0)
    model.resetExecutable()
    try await waitUntil { !model.busy }
    #expect(model.customPath == nil)
    #expect(defaults.string(forKey: "cloudflaredExecutablePath") == nil)
    #expect(service.inspectedPaths == [nil])
    let watch = Task { await model.watch() }
    try await waitUntil { service.readCount > 0 && service.inspectedPaths.count > 1 }
    await model.shutdown()
    watch.cancel()
    await watch.value
    #expect(service.stopCount == 1)
    #expect(model.endpoints.isEmpty)
    let reads = service.readCount
    await model.refresh()
    #expect(service.readCount == reads)
  }

  @Test func domainRequiresReviewAndConfirmationAndCleansUp() async throws {
    let fixture = try DomainFixture()
    defer { fixture.remove() }
    let service = SetupService()
    service.session = fixture.session
    let model = CloudflareSetupModel(service: service)
    model.confirmDomain()
    #expect(service.saveCount == 0)
    model.beginDomain()
    try await waitUntil { !model.busy }
    #expect(model.accounts.count == 1)
    #expect(model.zones.count == 1)
    #expect(model.deviceCode == nil)
    model.reviewDomain()
    try await waitUntil { !model.busy }
    #expect(model.preview?.hostname == "mcp.example.com")
    #expect(service.validateCount == 1)
    #expect(service.saveCount == 0)
    let before = await fixture.runner.history()
    #expect(
      !before.contains {
        $0.starts(with: "tunnels create") || $0.starts(with: "dns records create")
      })
    model.editDomain()
    #expect(model.preview == nil)
    model.confirmDomain()
    #expect(service.saveCount == 0)
    model.reviewDomain()
    try await waitUntil { !model.busy }
    model.confirmDomain()
    try await waitUntil { !model.busy }
    #expect(service.saveCount == 1)
    #expect(service.startedIDs == ["named"])
    #expect(!model.domainActive)
    #expect(model.preview == nil)
    #expect(model.accounts.isEmpty)
    let after = await fixture.runner.history()
    #expect(after.contains { $0.starts(with: "auth delete") })
  }
}

@MainActor
private func waitUntil(_ condition: () -> Bool) async throws {
  for _ in 0..<2_000 {
    if condition() { return }
    try await Task.sleep(for: .milliseconds(1))
  }
  Issue.record("Timed out waiting for model state")
  throw CancellationError()
}

private func endpoint(_ id: String) -> CloudflareEndpoint {
  CloudflareEndpoint(
    id: id, mcpURL: URL(string: "https://example.test/mcp")!, temporary: false, oauthClients: [],
    verification: nil)
}

private func quickConnection() -> CloudflareQuickConnection {
  CloudflareQuickConnection(
    id: "quick", publicURL: URL(string: "https://example.trycloudflare.com")!,
    profileID: GatewayProfileID(rawValue: "fixture")!, startedAt: Date(timeIntervalSince1970: 0),
    oauthClients: [])
}

@MainActor
private final class SetupService: CloudflareSetupServicing {
  var state = CloudflareConnections()
  var readError = false
  var read: (() async throws -> CloudflareConnections)?
  var start: (() async throws -> CloudflareQuickConnection)?
  var session: CloudflareProvisioning?
  var save: (() async throws -> (id: String, token: String?))?
  var readCount = 0
  var startCount = 0
  var stopCount = 0
  var installCount = 0
  var validateCount = 0
  var saveCount = 0
  var startedIDs: [String] = []
  var inspectedPaths: [String?] = []

  func cloudflareConnections() async throws -> CloudflareConnections {
    readCount += 1
    if let read { return try await read() }
    if readError { throw CloudflareProvisioningError.commandFailed }
    return state
  }
  func startQuickTunnel(customPath: String?) async throws -> CloudflareQuickConnection {
    startCount += 1
    if let start { return try await start() }
    let connection = quickConnection()
    state.quick = connection
    state.endpoints = [
      CloudflareEndpoint(
        id: connection.id, mcpURL: connection.mcpURL, temporary: true, oauthClients: [],
        verification: nil)
    ]
    return connection
  }
  func stopQuickTunnel() async {
    stopCount += 1
    state.quick = nil
    state.endpoints = []
  }
  func quickAccessToken(id: String) async throws -> String {
    throw CloudflareProvisioningError.closed
  }
  func cloudflaredStatus(customPath: String?) async throws -> CloudflaredToolStatus {
    inspectedPaths.append(customPath)
    return CloudflaredToolStatus(managedVersion: "fixture")
  }
  func installCloudflared(customPath: String?) async throws { installCount += 1 }
  func rollbackCloudflared() async throws {}
  func makeProvisioningSession(customPath: String?) async throws -> CloudflareProvisioning {
    guard let session else { throw CloudflareProvisioningError.closed }
    return session
  }
  func validateDomain(_ preview: CloudflareProvisioningPreview, customPath: String?) async throws {
    validateCount += 1
  }
  func saveDomain(
    _ preview: CloudflareProvisioningPreview, session: CloudflareProvisioning, customPath: String?
  ) async throws -> (id: String, token: String?) {
    saveCount += 1
    if let save { return try await save() }
    return ("named", nil)
  }
  func startCloudflareTunnel(id: String) async throws { startedIDs.append(id) }
}

private let fixtureAccount = String(repeating: "a", count: 32)
private let fixtureZone = String(repeating: "b", count: 32)

private actor DomainRunner {
  private var commands: [String] = []
  func history() -> [String] { commands }
  func run(_ command: CloudflareProvisioningCommand) async throws {
    let args = Array(command.arguments.dropFirst())
    commands.append(args.joined(separator: " "))
    if args.starts(with: ["auth", "create"]) {
      try await command.stderr(
        Data(
          "To authorize cf, please visit:\nhttps://dash.cloudflare.com/device\nand enter the code:\nABCD-1234\nYou have 5 minutes to approve this request.\n"
            .utf8))
      return
    }
    if args.starts(with: ["auth", "delete"]) { return }
    let result: String
    if args.starts(with: ["accounts", "list"]) {
      result = "[{\"id\":\"\(fixtureAccount)\",\"name\":\"Account\"}]"
    } else if args.starts(with: ["zones", "list"]) {
      result =
        "[{\"id\":\"\(fixtureZone)\",\"name\":\"example.com\",\"account\":{\"id\":\"\(fixtureAccount)\"}}]"
    } else if args.starts(with: ["zones", "get"]) {
      result =
        "{\"id\":\"\(fixtureZone)\",\"name\":\"example.com\",\"account\":{\"id\":\"\(fixtureAccount)\"}}"
    } else if args.starts(with: ["dns", "records", "list"])
      || args.starts(with: ["tunnels", "list"])
    {
      result = "[]"
    } else {
      throw CloudflareProvisioningError.invalidResponse
    }
    try await command.stdout(Data(result.utf8))
  }
}

private final class DomainFixture {
  let root: URL
  let runner = DomainRunner()
  let session: CloudflareProvisioning
  init() throws {
    root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
      .appendingPathComponent(".build/cloudflare-model-" + UUID().uuidString)
    let directories = AppControlPlaneServiceDirectories(
      applicationSupport: root.appendingPathComponent("support"),
      logs: root.appendingPathComponent("logs"))
    try directories.prepare()
    session = CloudflareProvisioning(
      node: "/fixture/node", entry: "/fixture/cf", directories: directories
    ) { [runner] command in
      try await runner.run(command)
    }
  }
  func remove() { try? FileManager.default.removeItem(at: root) }
}

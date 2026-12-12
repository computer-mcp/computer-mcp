import ComputerMCPTunnels
import Foundation
import Testing

@testable import ComputerMCPControlPlane
@testable import ComputerMCPCore
@testable import ComputerMCPPlatform

@Suite
final class ProductReadinessTests {
  private let startedAt = Date(timeIntervalSince1970: 2_000)

  @Test
  func testLocalJourneyTransitionsFromBlockedToReadyAndVerified() {
    var input = baseInput()
    input.cliInstallation = nil

    let blocked = ProductReadinessEvaluator.evaluate(journey: .local, input: input)
    #expect(blocked.status == .blocked)
    #expect(blocked.nextAction?.redactedTarget == "home")

    input.cliInstallation = installedCLI()
    let ready = ProductReadinessEvaluator.evaluate(journey: .local, input: input)
    #expect(ready.status == .ready)
    #expect(ready.checks.first?.id == "app.control_socket")

    input.auditEvents = [
      AuditEvent(
        occurredAt: startedAt.addingTimeInterval(1),
        requestID: "local-request",
        caller: .localMCP,
        profileID: .localAdmin,
        capabilityID: "system.time",
        decision: .allowed
      )
    ]
    let verified = ProductReadinessEvaluator.evaluate(journey: .local, input: input)
    #expect(verified.status == .verified)
    #expect(verified.verifiedRequest?.requestID == "local-request")
  }

  @Test
  func testChatGPTVerificationRequiresCurrentMatchingTunnelIdentity() {
    var input = baseInput()
    input.openAITunnels = [readyOpenAITunnel()]
    input.auditEvents = [
      AuditEvent(
        occurredAt: startedAt.addingTimeInterval(-1),
        requestID: "stale",
        caller: .secureTunnel,
        tunnelInstanceID: "chatgpt",
        tunnelProfileID: "computer-mcp",
        profileID: .chatGPTObserve,
        capabilityID: "system.time",
        decision: .allowed
      ),
      AuditEvent(
        occurredAt: startedAt.addingTimeInterval(2),
        requestID: "wrong-profile",
        caller: .secureTunnel,
        tunnelInstanceID: "chatgpt",
        tunnelProfileID: "other-profile",
        profileID: .chatGPTObserve,
        capabilityID: "system.time",
        decision: .allowed
      ),
    ]

    let ready = ProductReadinessEvaluator.evaluate(journey: .chatgpt, input: input)
    #expect(ready.status == .ready)
    #expect(ready.verifiedRequest == nil)

    input.auditEvents.append(
      AuditEvent(
        occurredAt: startedAt.addingTimeInterval(3),
        requestID: "verified-chatgpt",
        caller: .secureTunnel,
        tunnelInstanceID: "chatgpt",
        tunnelProfileID: "computer-mcp",
        profileID: .chatGPTObserve,
        capabilityID: "system.time",
        decision: .allowed
      )
    )
    let verified = ProductReadinessEvaluator.evaluate(journey: .chatgpt, input: input)
    #expect(verified.status == .verified)
    #expect(verified.verifiedRequest?.requestID == "verified-chatgpt")
  }

  @Test
  func testCloudflareRevocationImmediatelyDropsReadiness() throws {
    var input = baseInput()
    input.gateway.profileID = .cloudflareObserve
    input.cloudflareTunnels = [try readyCloudflareTunnel(accessTokenPresent: true)]
    input.auditEvents = [
      AuditEvent(
        occurredAt: startedAt.addingTimeInterval(1),
        requestID: "verified-cloudflare",
        caller: .cloudflareTunnel,
        principalDigest: "current-credential",
        tunnelInstanceID: "cloudflare",
        tunnelProfileID: "production",
        profileID: .cloudflareObserve,
        capabilityID: "system.time",
        decision: .allowed,
        errorDetails: .object(["tool_result": .string("success")])
      )
    ]

    let verified = ProductReadinessEvaluator.evaluate(journey: .cloudflare, input: input)
    #expect(verified.status == .verified)

    input.cloudflareTunnels = [try readyCloudflareTunnel(accessTokenPresent: false)]
    let revoked = ProductReadinessEvaluator.evaluate(journey: .cloudflare, input: input)
    #expect(revoked.status == .blocked)
    #expect(revoked.verifiedRequest == nil)
  }

  @Test func cloudflareReadinessRequiresTheRunningConfiguration() throws {
    var input = baseInput()
    let original = try readyCloudflareTunnel(accessTokenPresent: true)
    input.auditEvents = [
      AuditEvent(
        occurredAt: startedAt.addingTimeInterval(1), requestID: "successful-tool",
        caller: .cloudflareTunnel, principalDigest: "current-credential",
        tunnelInstanceID: "cloudflare", tunnelProfileID: "production",
        profileID: .cloudflareObserve, capabilityID: "system.time", decision: .allowed,
        errorDetails: .object(["tool_result": .string("success")]))
    ]
    input.cloudflareTunnels = [original]
    #expect(
      ProductReadinessEvaluator.evaluate(journey: .cloudflare, input: input).status == .verified)

    let launchChanges: [(String, (inout CloudflareTunnelConfiguration) -> Void)] = [
      ("hostname", { $0.publicHostname = "replacement.example.com" }),
      ("local port", { $0.localPort += 1 }),
      ("gateway profile", { $0.gatewayProfile = .cloudflareOperate }),
      ("metrics port", { $0.metricsPort += 1 }),
      ("executable", { $0.cloudflaredPath = "/fixture/cloudflared" }),
      ("tunnel name", { $0.tunnelName = "replacement" }),
    ]
    for (field, edit) in launchChanges {
      var changedTunnel = original
      edit(&changedTunnel.configuration)
      #expect(changedTunnel.status.requiresRestart(for: changedTunnel.configuration), "\(field)")
      input.cloudflareTunnels = [changedTunnel]
      let changed = ProductReadinessEvaluator.evaluate(journey: .cloudflare, input: input)
      let check = try #require(changed.checks.first { $0.id == "cloudflare.tunnel_running" })
      #expect(check.status == .fail, "\(field)")
      #expect(check.nextAction?.redactedTarget == "cloudflare", "\(field)")
      #expect(changed.status != .ready && changed.status != .verified, "\(field)")
      #expect(changed.verifiedRequest == nil, "\(field)")

      input.cloudflareTunnels = [original]
      #expect(!original.status.requiresRestart(for: original.configuration))
      let restored = ProductReadinessEvaluator.evaluate(journey: .cloudflare, input: input)
      #expect(restored.status == .verified, "\(field)")
      #expect(restored.verifiedRequest?.requestID == "successful-tool", "\(field)")
    }

    var policy = original.configuration
    policy.oauthEnabled.toggle()
    #expect(!original.status.requiresRestart(for: policy))
    policy = original.configuration
    policy.oauthClientAllowlist = ["client.example"]
    #expect(!original.status.requiresRestart(for: policy))
  }

  @Test
  func testNotConfiguredAndJSONSchemaRemainStableAndRedacted() throws {
    let snapshot = ProductReadinessEvaluator.evaluate(
      journey: .chatgpt,
      input: baseInput()
    )
    #expect(snapshot.status == .notConfigured)
    #expect(snapshot.schemaVersion == 1)

    let data = try JSONEncoder().encode(snapshot)
    let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    #expect(object["schema_version"] as? Int == 1)
    #expect(object["generated_at"] != nil)
    #expect(object["journey"] as? String == "chatgpt")
    let checks = try #require(object["checks"] as? [[String: Any]])
    let firstCheck = try #require(checks.first)
    #expect(Set(firstCheck.keys) == ["id", "status", "required", "summary", "detail"])
    #expect(String(decoding: data, as: UTF8.self).contains("secret") == false)
  }

  @Test func cloudflareVerificationRequiresCurrentCredentialAndGrantProfile() throws {
    var input = baseInput()
    var tunnel = try readyCloudflareTunnel(accessTokenPresent: true)
    tunnel.credentialProfiles = ["new-token": .cloudflareObserve, "live-grant": .cloudflareOperate]
    input.cloudflareTunnels = [tunnel]
    func event(
      _ principal: String?, profile: GatewayProfileID = .cloudflareObserve,
      capability: String = "project.list"
    ) -> AuditEvent {
      AuditEvent(
        occurredAt: startedAt.addingTimeInterval(1), requestID: "request",
        caller: .cloudflareTunnel,
        principalDigest: principal, tunnelInstanceID: "cloudflare", tunnelProfileID: "production",
        profileID: profile,
        capabilityID: capability, decision: .allowed,
        errorDetails: .object(["tool_result": .string("success")]))
    }
    for principal in [nil, "old-token", "revoked-grant"] as [String?] {
      input.auditEvents = [event(principal)]
      #expect(
        ProductReadinessEvaluator.evaluate(journey: .cloudflare, input: input).verifiedRequest
          == nil)
    }
    input.auditEvents = [event("new-token")]
    #expect(
      ProductReadinessEvaluator.evaluate(journey: .cloudflare, input: input).status == .verified)
    input.auditEvents = [event("live-grant", profile: .cloudflareOperate)]
    #expect(
      ProductReadinessEvaluator.evaluate(journey: .cloudflare, input: input).status == .verified)
    input.auditEvents = [event("live-grant", profile: .cloudflareObserve)]
    #expect(
      ProductReadinessEvaluator.evaluate(journey: .cloudflare, input: input).verifiedRequest == nil)
    input.auditEvents = [
      event("live-grant", profile: .cloudflareOperate, capability: "oauth.tokens_issued")
    ]
    #expect(
      ProductReadinessEvaluator.evaluate(journey: .cloudflare, input: input).verifiedRequest == nil)
    tunnel.credentialProfiles.removeValue(forKey: "live-grant")
    input.cloudflareTunnels = [tunnel]
    input.auditEvents = [event("live-grant", profile: .cloudflareOperate)]
    #expect(
      ProductReadinessEvaluator.evaluate(journey: .cloudflare, input: input).verifiedRequest == nil)
  }

  @Test func cloudflareVerificationRequiresSuccessfulCurrentToolExecution() throws {
    var input = baseInput()
    input.cloudflareTunnels = [try readyCloudflareTunnel(accessTokenPresent: true)]
    func event(
      caller: GatewayCallerKind = .cloudflareTunnel, principal: String = "current-credential",
      tunnel: String = "cloudflare", name: String = "production",
      profile: GatewayProfileID = .cloudflareObserve, time: Date,
      capability: String = "system.time", decision: AuditDecision = .allowed,
      details: JSONValue? = .object(["tool_result": .string("success")])
    ) -> AuditEvent {
      AuditEvent(
        occurredAt: time, requestID: "request", caller: caller, principalDigest: principal,
        tunnelInstanceID: tunnel, tunnelProfileID: name, profileID: profile,
        capabilityID: capability, decision: decision, errorDetails: details)
    }
    let current = startedAt.addingTimeInterval(1)
    let unrelated = [
      event(caller: .secureTunnel, time: current),
      event(principal: "old-credential", time: current),
      event(tunnel: "other", time: current),
      event(name: "other", time: current),
      event(profile: .cloudflareOperate, time: current),
      event(time: startedAt.addingTimeInterval(-1)),
      event(time: current, capability: "oauth.tokens_issued"),
      event(time: current, decision: .denied),
      event(time: current, decision: .failed),
      event(time: current, details: nil),
      event(time: current, details: .object([:])),
      event(time: current, details: .object(["tool_result": .string("failure")])),
    ]
    for candidate in unrelated {
      input.auditEvents = [candidate]
      #expect(
        ProductReadinessEvaluator.evaluate(journey: .cloudflare, input: input).verifiedRequest
          == nil)
    }
    input.auditEvents = [event(time: current)]
    #expect(
      ProductReadinessEvaluator.evaluate(journey: .cloudflare, input: input).status == .verified)
  }

  private func baseInput() -> ProductReadinessInput {
    ProductReadinessInput(
      generatedAt: startedAt.addingTimeInterval(10),
      gateway: AppGatewayServiceSnapshot(
        state: .running,
        profileID: .localAdmin,
        socketPath: "/private/tmp/computer-mcp.sock",
        processIdentifier: 123,
        startedAt: startedAt,
        connectionCount: 0,
        lastError: nil
      ),
      cliInstallation: installedCLI(),
      projectCount: 1,
      openAITunnels: [],
      cloudflareTunnels: [],
      auditEvents: []
    )
  }

  private func installedCLI() -> EmbeddedCLIInstallationStatus {
    EmbeddedCLIInstallationStatus(
      state: .installed,
      destination: "/Users/example/.local/bin/computer-mcp",
      target: "/fixture/Computer MCP.app/Contents/Resources/computer-mcp",
      destinationDirectoryIsOnPath: true
    )
  }

  private func readyOpenAITunnel() -> OpenAITunnelReadinessInput {
    OpenAITunnelReadinessInput(
      configuration: OpenAITunnelConfiguration(
        id: "chatgpt",
        tunnelClientProfile: "computer-mcp",
        tunnelID: "tunnel-id",
        gatewayProfile: .chatGPTObserve,
        manifestPath: "/fixture/Computer MCP.app/manifest.json",
        gatewayExecutablePath: "/fixture/Computer MCP.app/Contents/Resources/computer-mcp"
      ),
      status: OpenAITunnelStatus(
        profileID: "chatgpt",
        state: .running,
        sessionID: "session",
        processID: 124,
        startedAt: startedAt
      ),
      dependencyAvailable: true,
      credentialReady: true
    )
  }

  private func readyCloudflareTunnel(
    accessTokenPresent: Bool
  ) throws -> CloudflareTunnelReadinessInput {
    let configuration = CloudflareTunnelConfiguration(
      id: "cloudflare",
      tunnelName: "production",
      publicHostname: "mcp.example.com",
      gatewayProfile: .cloudflareObserve,
      tunnelTokenReference: try SecretReference(
        account: "cloudflare.cloudflare.tunnel-token"
      ),
      accessTokenReference: try SecretReference(
        account: "cloudflare.cloudflare.access-token"
      )
    )
    return CloudflareTunnelReadinessInput(
      configuration: configuration,
      status: CloudflareTunnelStatus(
        launchConfiguration: configuration.transportConfiguration,
        profileID: "cloudflare",
        state: .running,
        processID: 125,
        originURL: "http://127.0.0.1:8765/mcp",
        publicURL: "https://mcp.example.com/mcp",
        metricsURL: "http://127.0.0.1:20241/metrics",
        startedAt: startedAt,
        lastError: nil
      ),
      dependencyAvailable: true,
      tunnelTokenPresent: true,
      accessTokenPresent: accessTokenPresent,
      credentialProfiles: accessTokenPresent ? ["current-credential": .cloudflareObserve] : [:]
    )
  }
}

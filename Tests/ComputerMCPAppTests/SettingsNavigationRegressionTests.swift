import ComputerMCPCore
import ComputerMCPPermissions
import Foundation
import Testing

@testable import ComputerMCPApp
@testable import ComputerMCPGateway

@MainActor
@Suite
struct SettingsNavigationRegressionTests {
  @Test
  func historyIgnoresDeselectionAndReplacesForwardBranch() {
    let model = ComputerMCPAppModel(
      controlPlane: UnavailableControlPlane(), onboardingPreferences: MemoryOnboarding())
    #expect(model.currentSection == .home)
    #expect(!model.canGoBack && !model.canGoForward)
    model.goBack()
    model.selectedSection = nil
    model.selectedSection = .home
    #expect(!model.canGoBack)

    model.selectedSection = .localClients
    model.selectedSection = .projects
    model.selectedSection = .cloudflare
    model.goBack()
    #expect(model.currentSection == .projects && model.canGoForward)
    model.goBack()
    #expect(model.currentSection == .localClients)
    model.goForward()
    #expect(model.currentSection == .projects)
    model.selectedSection = .permissions
    #expect(!model.canGoForward)
    model.goForward()
    #expect(model.currentSection == .permissions)
    model.goBack()
    #expect(model.currentSection == .projects)
  }

  @Test
  func journeyEntryPreselectsItsTransportAndPreservesHistory() {
    let model = ComputerMCPAppModel(
      controlPlane: UnavailableControlPlane(), onboardingPreferences: MemoryOnboarding())
    #expect(model.selectedTunnelTransport == .openAI)

    model.selectedSection = .cloudflare
    model.selectedSection = .tunnels
    #expect(model.currentSection == .tunnels)
    #expect(model.selectedTunnelTransport == .cloudflare)
    model.selectedSection = nil
    #expect(model.currentSection == .tunnels && model.selectedTunnelTransport == .cloudflare)
    model.goBack()
    #expect(model.currentSection == .cloudflare && model.canGoForward)
    model.goForward()
    #expect(model.currentSection == .tunnels && model.selectedTunnelTransport == .cloudflare)

    model.selectedSection = .chatgpt
    model.selectedSection = .tunnels
    #expect(model.currentSection == .tunnels && model.selectedTunnelTransport == .openAI)
    model.goBack()
    #expect(model.currentSection == .chatgpt && model.canGoForward)
    model.goForward()
    #expect(model.currentSection == .tunnels && model.selectedTunnelTransport == .openAI)
  }

  @Test
  func unrelatedEntryRestoresManualChoiceAfterJourneyPreselection() {
    let model = ComputerMCPAppModel(
      controlPlane: UnavailableControlPlane(), onboardingPreferences: MemoryOnboarding())
    model.selectedSection = .tunnels
    model.selectedTunnelTransport = .cloudflare
    model.selectedSection = .chatgpt
    model.selectedSection = .tunnels
    #expect(model.selectedTunnelTransport == .openAI)
    model.selectedSection = .projects
    model.selectedSection = .tunnels
    #expect(model.selectedTunnelTransport == .cloudflare)

    model.selectedTunnelTransport = .openAI
    model.selectedSection = .cloudflare
    model.selectedSection = .tunnels
    #expect(model.selectedTunnelTransport == .cloudflare)
    model.selectedSection = .diagnostics
    model.selectedSection = .tunnels
    #expect(model.selectedTunnelTransport == .openAI)
  }

  @Test
  func destinationsRemainGroupedAndLocalClientsShareOverviewRegistrationLoading() {
    #expect(AppSection.allCases.filter { $0.group == .overview } == [.home, .gatewayDetails])
    #expect(
      AppSection.allCases.filter { $0.group == .connections } == [
        .localClients, .chatgpt, .cloudflare,
      ])
    #expect(
      AppSection.allCases.filter { $0.group == .configure } == [
        .general, .projects, .providers, .plugins,
      ])
    #expect(AppSection.allCases.filter { $0.group == .access } == [.profiles, .permissions])
    #expect(
      AppSection.allCases.filter { $0.group == .activity } == [
        .tunnels, .audit, .diagnostics,
      ])
    #expect(AppSection.allCases.filter(\.showsClientRegistrations) == [.home, .localClients])
  }

  @Test
  func generalNavigationSearchAndIsolatedPreferences() throws {
    let suite = "ComputerMCPAppTests.network.\(UUID().uuidString)"
    let otherSuite = "ComputerMCPAppTests.network.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    let otherDefaults = try #require(UserDefaults(suiteName: otherSuite))
    defer {
      defaults.removePersistentDomain(forName: suite)
      otherDefaults.removePersistentDomain(forName: otherSuite)
    }
    let preferences = AppNetworkPreferences(defaults: defaults)
    let model = ComputerMCPAppModel(
      controlPlane: UnavailableControlPlane(), networkPreferences: preferences,
      onboardingPreferences: MemoryOnboarding())
    #expect(!model.useSystemProxy)
    #expect(!AppNetworkPreferences(defaults: otherDefaults).useSystemProxy)
    model.selectedSection = .general
    #expect(model.currentSection == .general)
    model.goBack()
    #expect(model.currentSection == .home)
    model.goForward()
    #expect(model.currentSection == .general)
    model.useSystemProxy = true
    #expect(AppNetworkPreferences(defaults: defaults).useSystemProxy)
    #expect(!AppNetworkPreferences(defaults: otherDefaults).useSystemProxy)
    let reopened = ComputerMCPAppModel(
      controlPlane: UnavailableControlPlane(), networkPreferences: preferences,
      onboardingPreferences: MemoryOnboarding())
    #expect(reopened.useSystemProxy)
    reopened.useSystemProxy = false
    #expect(!preferences.useSystemProxy)
    #expect(AppSection.general.matchesSearch("system proxy", locale: Locale(identifier: "en")))
    #expect(AppSection.general.matchesSearch("系统代理", locale: Locale(identifier: "zh-Hans")))
    #expect(
      !AppSection.general.matchesSearch("unrelated-search-term", locale: Locale(identifier: "en")))
  }

  @Test
  func welcomeChoicePersistsCompletionAndNavigatesWithoutLosingHistory() {
    let preferences = MemoryOnboarding()
    let model = ComputerMCPAppModel(
      controlPlane: UnavailableControlPlane(), onboardingPreferences: preferences)
    #expect(model.isPresentingWelcome)
    model.finishWelcome(selecting: .localClients)
    #expect(preferences.completedVersion == UserDefaultsOnboardingPreferences.currentVersion)
    #expect(!model.isPresentingWelcome && model.currentSection == .localClients)
    model.goBack()
    #expect(model.currentSection == .home)
    model.showWelcome()
    #expect(model.isPresentingWelcome)
    model.finishWelcome(selecting: .cloudflare)
    #expect(model.currentSection == .cloudflare)
    let reopened = ComputerMCPAppModel(
      controlPlane: UnavailableControlPlane(), onboardingPreferences: preferences)
    #expect(!reopened.isPresentingWelcome)
  }

  @Test
  func sessionOnlyConsentDefaultsToSessionAndSubmitsReviewedRevisions() async {
    let service = SessionConsentService()
    let model = ClientAccessModel(controlPlane: service)
    await model.reload()
    model.requestFullAccess(service.session)
    #expect(model.pendingConsent?.lifetime == .thisSession)
    #expect(model.pendingConsent?.session.maximumConsentLifetime == .thisSession)
    #expect(await model.approve())
    #expect(service.grantedLifetime == .thisSession)
    #expect(service.sessionRevision == 4 && service.trustRevision == 0)
    #expect(model.pendingConsent == nil)
  }

}

@MainActor
private final class MemoryOnboarding: OnboardingPreferenceStoring {
  var completedVersion = 0
  func markCompleted(version: Int) { completedVersion = version }
}

@MainActor
private final class SessionConsentService: ClientAccessManaging {
  let profile = GatewayControlProfile(
    grant: .init(id: .chatGPTOperate, fullAccess: true, allowedCallers: [.localMCP]),
    persisted: false)
  var session: GatewayControlSessionSnapshot {
    .init(
      id: "session", principalID: "client", profileID: .chatGPTOperate,
      caller: .localMCP, revision: 4, accessLimit: .init(), ended: false,
      fullAccessConsent: nil, profile: profile, maximumConsentLifetime: .thisSession)
  }
  var grantedLifetime: GatewayFullAccessLifetime?
  var sessionRevision: Int64?
  var trustRevision: Int64?

  func fetchClientAccess() async throws -> ClientAccessSnapshot {
    .init(sessions: [session], trusts: [])
  }

  func grantClientFullAccess(
    id: String, lifetime: GatewayFullAccessLifetime, expectedRevision: Int64,
    expectedTrustRevision: Int64
  ) async throws {
    grantedLifetime = lifetime
    sessionRevision = expectedRevision
    trustRevision = expectedTrustRevision
  }
}

import ComputerMCPMacOS
import ComputerMCPTestSupport
import Foundation
import Testing

@testable import ComputerMCPGateway

@Suite(.timeLimit(.minutes(1)))
struct GatewayPermissionRuntimeOwnershipTests {
  @Test func sharedAuthorityKeepsFirstBindingAndReleasesWithLastOwner() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let path = root.appendingPathComponent("gateway.sqlite").path
    let counter = TestAuthorizationEpochCounter()
    let firstReader = TestManagedPolicyReader()
    let secondReader = TestManagedPolicyReader()
    var firstPlatform = MacOSPlatform.services
    firstPlatform.permissionPolicyReader = firstReader
    var secondPlatform = MacOSPlatform.services
    secondPlatform.permissionPolicyReader = secondReader

    var database: GatewayDatabase? = try GatewayDatabase(path: path)
    _ = database!.permissionStore(counter: counter)
    let observed = try await exerciseSharedLookups(
      database: database!, firstPlatform: firstPlatform, secondPlatform: secondPlatform,
      firstReader: firstReader)

    #expect(await eventually { observed.wrapper == nil })
    let databaseStillOwnsState =
      observed.database != nil && observed.service != nil && observed.coordinator != nil
    #expect(databaseStillOwnsState)
    var retainedAuthority: GatewayPermissionRuntime? = try await exerciseRecreatedWrapper(
      database: database!, platform: secondPlatform, firstReader: firstReader,
      observed: observed)

    database = nil
    let authorityKeepsDatabaseAlive = withExtendedLifetime(retainedAuthority) {
      retainedAuthority != nil && observed.database != nil
        && retainedAuthority?.service === observed.service
        && retainedAuthority?.coordinator === observed.coordinator
    }
    #expect(authorityKeepsDatabaseAlive)
    retainedAuthority = nil
    #expect(
      await eventually {
        observed.database == nil && observed.service == nil && observed.coordinator == nil
      })

    let reopened = try GatewayDatabase(path: path)
    _ = reopened.permissionStore(counter: counter)
    let replacement = try reopened.permissionRuntime(platform: secondPlatform)
    try await replacement.ready()
    #expect((replacement.service.policyReader as? TestManagedPolicyReader) === secondReader)
  }
}

private final class WeakPermissionObjects {
  weak var database: GatewayDatabase?
  weak var wrapper: GatewayPermissionRuntime?
  weak var service: GatewayPermissionService?
  weak var coordinator: ExecutionRevocationCoordinator?

  init(database: GatewayDatabase, wrapper: GatewayPermissionRuntime) {
    self.database = database
    self.wrapper = wrapper
    service = wrapper.service
    coordinator = wrapper.coordinator
  }
}

private func exerciseSharedLookups(
  database: GatewayDatabase, firstPlatform: PlatformServices, secondPlatform: PlatformServices,
  firstReader: TestManagedPolicyReader
) async throws -> WeakPermissionObjects {
  let firstAuthority = try database.permissionRuntime(platform: firstPlatform)
  try await firstAuthority.ready()
  let secondAuthority = try database.permissionRuntime(platform: secondPlatform)
  #expect(firstAuthority === secondAuthority)
  #expect((secondAuthority.service.policyReader as? TestManagedPolicyReader) === firstReader)

  let authorities = try await withThrowingTaskGroup(of: GatewayPermissionRuntime.self) { group in
    for _ in 0..<16 {
      group.addTask { try database.permissionRuntime(platform: secondPlatform) }
    }
    var results: [GatewayPermissionRuntime] = []
    for try await authority in group { results.append(authority) }
    return results
  }
  #expect(authorities.count == 16)
  for authority in authorities {
    #expect(authority === firstAuthority)
    #expect((authority.service.policyReader as? TestManagedPolicyReader) === firstReader)
  }
  return WeakPermissionObjects(database: database, wrapper: firstAuthority)
}

private func exerciseRecreatedWrapper(
  database: GatewayDatabase, platform: PlatformServices, firstReader: TestManagedPolicyReader,
  observed: WeakPermissionObjects
) async throws -> GatewayPermissionRuntime {
  let authority = try database.permissionRuntime(platform: platform)
  #expect(authority.service === observed.service)
  #expect(authority.coordinator === observed.coordinator)
  #expect((authority.service.policyReader as? TestManagedPolicyReader) === firstReader)
  try await authority.ready()
  return authority
}

private func eventually(_ condition: () -> Bool) async -> Bool {
  let deadline = ContinuousClock.now.advanced(by: .seconds(5))
  repeat {
    if condition() { return true }
    try? await Task.sleep(for: .milliseconds(10))
  } while ContinuousClock.now < deadline
  return condition()
}

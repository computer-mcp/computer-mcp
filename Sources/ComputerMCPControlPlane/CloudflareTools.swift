import ComputerMCPCore
import ComputerMCPGateway
import ComputerMCPProcess
import ComputerMCPTunnels
import Foundation

extension AppControlPlaneService {
  private var cloudflareTools: CloudflareToolInstaller {
    get throws {
      guard let architecture = CloudflareToolReleases.Architecture.current else {
        throw CloudflareToolError.unsupportedPlatform
      }
      return CloudflareToolInstaller(
        applicationSupport: directories.applicationSupport,
        searchDirectories: CloudflareToolReleases.searchDirectories(
          path: ProcessInfo.processInfo.environment["PATH"]),
        releases: CloudflareToolReleases(architecture: architecture),
        commandRunner: ManagedCommandRunner(launcher: platform.launcher))
    }
  }

  func resolveCloudflared(_ customPath: String?) async -> String? {
    guard let installer = try? cloudflareTools else { return nil }
    return try? await CloudflareToolCommands.operations.perform {
      installer.resolveCloudflared(customPath)
    }
  }

  package func prepareCloudflared(customPath: String? = nil, update: Bool = false) async throws
    -> String
  {
    try await cloudflareTools.prepareCloudflared(customPath: customPath, update: update)
  }

  package func prepareCloudflareCLI() async throws -> (node: String, entry: String) {
    try await cloudflareTools.prepareCloudflareCLI()
  }

  package func cloudflaredToolStatus(customPath: String? = nil) async -> CloudflaredToolStatus {
    guard let installer = try? cloudflareTools else {
      return CloudflaredToolStatus(
        managedVersion: "", error: CloudflareToolError.unsupportedPlatform.errorDescription)
    }
    return await installer.cloudflaredToolStatus(customPath: customPath)
  }

  package func rollbackCloudflared() async throws {
    try await cloudflareTools.rollbackCloudflared()
  }
}

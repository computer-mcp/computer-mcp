import Foundation
import Testing

@testable import ComputerMCPTunnels

@Suite struct CloudflareToolReleasesTests {
  @Test func versionAndPathRules() {
    #expect(
      CloudflareToolReleases.cloudflaredVersion("cloudflared version 2026.12.0 (built today)")
        == "2026.12.0")
    for value in [
      "cloudflared 2026.12.0", "other version 1.2.3", "cloudflared version 1.2",
      "cloudflared version 1.2.3-beta", "cloudflared version 1..3",
    ] {
      #expect(CloudflareToolReleases.cloudflaredVersion(value) == nil)
    }
    let directories = CloudflareToolReleases.searchDirectories(
      path: ":relative:/synthetic/bin::./local:/another")
    #expect(Array(directories.prefix(2)) == ["/synthetic/bin", "/another"])
    #expect(!directories.contains("relative"))
  }

  @Test func executableArchitectureAndRedirectRules() {
    let arm = CloudflareToolReleases(architecture: .arm64)
    var header = Data([0xcf, 0xfa, 0xed, 0xfe, 12, 0, 0, 1, 0, 0, 0, 0, 2, 0, 0, 0])
    header.append(Data(repeating: 0, count: 16))
    #expect(arm.architecture.acceptsExecutable(header))
    #expect(!CloudflareToolReleases.Architecture.intel.acceptsExecutable(header))
    #expect(!arm.architecture.acceptsExecutable(header.prefix(31)))
    header[12] = 1
    #expect(!arm.architecture.acceptsExecutable(header))
    #expect(
      arm.cloudflared.permitsRedirect(
        to: URL(string: "https://release-assets.githubusercontent.com/file")!))
    for address in [
      "http://release-assets.githubusercontent.com/file",
      "https://release-assets.githubusercontent.com.evil.test/file",
      "https://user@release-assets.githubusercontent.com/file",
      "https://release-assets.githubusercontent.com:444/file",
    ] {
      #expect(!arm.cloudflared.permitsRedirect(to: URL(string: address)!))
    }
    #expect(
      !arm.cf.permitsRedirect(to: URL(string: "https://release-assets.githubusercontent.com/file")!)
    )
  }
}

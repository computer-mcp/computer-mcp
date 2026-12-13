import Foundation

package struct CloudflareToolReleases: Sendable {
  package enum Architecture: Sendable {
    case arm64
    case intel

    package static var current: Self? {
      #if arch(arm64)
        .arm64
      #elseif arch(x86_64)
        .intel
      #else
        nil
      #endif
    }

    /// Both publishers ship thin, little-endian Mach-O executables for each architecture.
    package func acceptsExecutable(_ header: Data) -> Bool {
      let cpu: UInt8 = self == .arm64 ? 12 : 7
      return header.count >= 32
        && header.starts(with: [0xcf, 0xfa, 0xed, 0xfe, cpu, 0, 0, 1])
        && header.dropFirst(12).starts(with: [2, 0, 0, 0])
    }
  }

  package struct Asset: Equatable, Sendable {
    package enum Kind: Sendable {
      case cloudflared
      case cf
      case node
    }

    package let kind: Kind
    package let url: URL
    package var version: String
    package var sha256: String

    package var byteLimit: Int {
      switch kind {
      case .cloudflared: 32 * 1_024 * 1_024
      case .cf: 8 * 1_024 * 1_024
      case .node: 64 * 1_024 * 1_024
      }
    }

    package var nodeMember: String {
      url.deletingPathExtension().deletingPathExtension().lastPathComponent + "/bin/node"
    }

    package func permitsRedirect(to destination: URL) -> Bool {
      kind == .cloudflared && destination.scheme == "https"
        && destination.host == "release-assets.githubusercontent.com"
        && (destination.port == nil || destination.port == 443)
        && destination.user == nil && destination.password == nil && destination.fragment == nil
    }
  }

  package let architecture: Architecture
  package var cloudflared: Asset
  package var node: Asset
  package var cf: Asset

  package init(architecture: Architecture) {
    self.architecture = architecture
    let arm = architecture == .arm64
    let daemonVersion = "2026.12.0"
    let daemonName = "cloudflared-darwin-\(arm ? "arm64" : "amd64").tgz"
    cloudflared = Asset(
      kind: .cloudflared,
      url: URL(
        string:
          "https://github.com/cloudflare/cloudflared/releases/download/\(daemonVersion)/\(daemonName)"
      )!,
      version: daemonVersion,
      sha256: arm
        ? "898c3fbb9660b56c1badc03e9cb978e9c503c206dc9ce611126da681de726d60"
        : "09d1bf18ac1659e14d008e4111be2e312b0227173ace39f96219c8e1fa3bf5a7")
    let nodeVersion = "24.24.0"
    let nodeName = "node-v\(nodeVersion)-darwin-\(arm ? "arm64" : "x64").tar.gz"
    node = Asset(
      kind: .node,
      url: URL(string: "https://nodejs.org/dist/v\(nodeVersion)/\(nodeName)")!,
      version: nodeVersion,
      sha256: arm
        ? "a729e07b7a04780eaf657544ab0a6d6c25a64a06f835cbc4caf50d9fe4126e14"
        : "584e8ea7a28ae61bd74d550c23883026b6febf7c0def35588a0ff62128875272")
    let cliVersion = "1.1.0"
    cf = Asset(
      kind: .cf,
      url: URL(string: "https://registry.npmjs.org/cf/-/cf-\(cliVersion).tgz")!,
      version: cliVersion,
      sha256: "c182ed45982e23f50ee88f0c75602b8a40d775a6b847f2b7c4f05fe78dc1e081")
  }

  package static func searchDirectories(path: String?) -> [String] {
    (path ?? "").split(separator: ":").filter { $0.hasPrefix("/") }.map(String.init)
      + ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin"]
  }

  package static func cloudflaredVersion(_ output: String) -> String? {
    let words = output.split(whereSeparator: \.isWhitespace)
    guard words.count >= 3, words[0] == "cloudflared", words[1] == "version" else { return nil }
    let parts = words[2].split(separator: ".", omittingEmptySubsequences: false)
    guard parts.count == 3, parts.allSatisfy({ UInt($0) != nil && $0.allSatisfy(\.isNumber) })
    else { return nil }
    return String(words[2])
  }
}

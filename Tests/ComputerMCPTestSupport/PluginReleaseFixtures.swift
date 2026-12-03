import ComputerMCPCore
import ComputerMCPPlugins
import Crypto
import Foundation

package let releaseManifestFixture = """
  id = 'combined'
  name = 'Combined'
  version = '1.2.3'
  plugin_api = 1
  [[mcp]]
  id = 'native'
  transport = 'http'
  url = 'https://example.invalid/mcp'
  """

package func pluginArtifactFixture(
  bytes: Data = Data("archive fixture".utf8), assetID: Int64 = 11,
  manifest text: String = releaseManifestFixture
)
  -> GitHubPluginArtifact
{
  let parsed = try! PluginManifest.parse(text)
  let manifest = Data(text.utf8)
  let blob = Data("blob \(manifest.count)\0".utf8) + manifest
  return GitHubPluginArtifact(
    declaration: PluginCatalogEntry(
      repositoryID: 7, repository: "computer-mcp/combined", publisherID: 315_005_910,
      revision: String(repeating: "a", count: 40),
      manifestBlobSHA: Insecure.SHA1.hash(data: blob).map { String(format: "%02x", $0) }.joined(),
      manifestSHA256: SHA256.hash(data: manifest).map { String(format: "%02x", $0) }.joined(),
      pluginID: parsed.id, name: parsed.name, version: parsed.version,
      summary: parsed.description, mcp: parsed.mcp.map(\.id), cli: parsed.cli.map(\.id),
      skills: parsed.skills.map(\.id)),
    releaseID: 9, tag: "release/1.2.3", prerelease: false,
    assetID: assetID, name: "combined.zip", size: Int64(bytes.count),
    sha256: SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined())
}

package func releaseAssetFixture(
  id: Int = 11, artifact: GitHubPluginArtifact = pluginArtifactFixture()
) -> [String: JSONValue] {
  return [
    "id": .number(Double(id)), "name": .string(artifact.name),
    "size": .number(Double(artifact.size)),
    "state": .string("uploaded"), "digest": .string("sha256:" + artifact.sha256),
    "url": .string("https://api.github.com/repos/computer-mcp/combined/releases/assets/\(id)"),
  ]
}

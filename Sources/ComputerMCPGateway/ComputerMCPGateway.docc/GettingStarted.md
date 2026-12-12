# Getting Started

Build and test the root package:

```sh
/usr/bin/swift build
/usr/bin/swift test
Scripts/build-app.sh
open "dist/Computer MCP.app"
```

The App owns the manifest, database, bookmarks, Keychain secrets,
gateway socket, providers, transports, and audit stream. Add projects and
review profile grants before enabling a transport.

Normal App use does not require a TOML file. On first launch, choose the local
MCP, ChatGPT, or Cloudflare path. Overview shows gateway and connection
status. Open Local Clients to review registrations.

Install the signed embedded CLI from the App. It links to
`~/.local/bin/computer-mcp` and uses the App's owner-only control socket:

```sh
computer-mcp app status
computer-mcp project list
computer-mcp profile list
computer-mcp tools list
computer-mcp doctor --journey local
```

Register the App-owned bridge with Codex after reviewing the generated command:

```sh
computer-mcp install codex --app --dry-run
computer-mcp install codex --app
```

For ChatGPT, use OpenAI Secure MCP Tunnel. For a fixed Cloudflare address,
use guided setup on a domain you manage or supply an existing named tunnel
and token. Check these independent transports with the owner CLI.

```sh
computer-mcp tunnel openai list
computer-mcp tunnel cloudflare list
computer-mcp doctor --journey chatgpt
computer-mcp doctor --journey cloudflare --json
```

`doctor` JSON uses stable `schema_version: 1`, contains only redacted targets,
and exits successfully only when the selected path is `ready` or `verified`.

For a temporary trial, start Quick Tunnel on the App's Cloudflare page.
Approve OAuth pairing in Client access or use the run's secret header.
Check a successful tool call on the selected connection. Stopping Quick
invalidates its credentials and grants.

Schema 1 manifests declare static providers, policy, and profile
`allowed_callers`. Runtime project grants live in GRDB. The App keeps saved
tunnel credentials in Keychain and Quick credentials in memory.

## Standalone development

Explicit standalone mode does not use App state:

```sh
swift run computer-mcp config validate --config Examples/computer-mcp.toml
swift run computer-mcp tools list --config Examples/computer-mcp.toml
swift run computer-mcp serve stdio --config Examples/computer-mcp.toml
```

Do not run it as a second service owner.

## Validation

Real Apps, tunnels, external CLIs, ChatGPT, and browsers are maintained in the
independent Computer MCP Validation Suite:

```sh
/usr/bin/swift test --package-path Tools/Validation
/usr/bin/swift run --package-path Tools/Validation \
  computer-mcp-validate test-case validate
/usr/bin/swift run --package-path Tools/Validation \
  computer-mcp-validate runbook generate --output validation-runbook.md
```

An external-consumer pass must correlate transport, request, local audit, and
independent result evidence. Local component tests and probes are auxiliary.

## Codex and Skills

For Codex runtime setup and operation, see the independent
[Codex plugin](https://github.com/computer-mcp/plugin-codex).
The default manifest's generic Codex CLI registration stores the absolute entry
path discovered from `PATH` or a known installation location, preserving symbolic
links across installer upgrades. Existing configured paths remain unchanged.
Skills are a gateway permission independent of Codex. Generic CLI execution and
process spawning require permission admission and an enforceable execution
context; profile names do not grant access.

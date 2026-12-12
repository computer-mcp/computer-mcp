# Gateway

## Purpose

Computer MCP is a policy-enforced execution gateway. Its current tool catalog
combines configured local capabilities, downstream MCP discovery and verified
CLI command-tree projections. Plugins package MCP, CLI and Skills contributions;
direct registrations and plugin contributions share the registry, routing,
authorization and lifecycle. The gateway does not plan, rank, select or
semantically rewrite tools.

`ComputerMCPGateway` owns the platform-neutral runtime, provider router, admission,
permission requests, receipts, continuations, host services, HTTP adapter, domain stores,
owned work and audit. `ComputerMCPMacOS` supplies platform services and assembles
tool providers. The control plane supplies management through
`GatewayManagementProvider` and local HTTP client control through
`GatewayClientControlProvider`; the gateway retains generation checks, authorization
and audit. Proxy authentication uses the injected `SecretStore` with noninteractive
MCP HTTP reads, and bound host services use the injected Git executable.

`ComputerMCPWorktrees` owns repository coordination, private repository topology,
publication, merge and removal journals. Gateway adapters authorize every touched
path, bind execution use leases and publish derived project generations without
restarting the connection. See [Worktrees](Worktrees.md) and the
[operating flow](../Reference/Worktrees.md).

## App-owned Topology

```text
ChatGPT Web
  -> OpenAI Secure MCP Tunnel
  -> embedded computer-mcp bridge
  -> private Unix-domain socket

Remote MCP client
  -> Cloudflare Quick Tunnel or remotely managed named tunnel
  -> App loopback authenticated Streamable HTTP

Both -> Computer MCP.app -> AppGatewayService
     -> caller/profile policy + project resolution + audit
     -> domain provider
```

The App is the only service owner. OpenAI bridge connections and
Cloudflare HTTP requests create MCP SDK sessions bound to distinct
remote callers and allowed profiles. The private sockets check peer
credentials and are accessible only to the current user. Each Cloudflare
origin listens on loopback. A static Bearer token selects the connection's
profile. An OAuth access token selects the profile approved for its grant.

Standalone `serve` stdio and HTTP modes remain development and diagnostic
surfaces. They load a TOML manifest directly and do not share App-managed
bookmarks or Keychain state.

## Routing

`GatewayRuntime` composes `GatewayToolProvider` instances through
`GatewayProviderRouter`. Providers return `ToolDefinition` values through
`definitions()`, pairing MCP metadata with an explicit `CapabilityDescriptor`
for catalog classification and a `ToolRequirement` for path, project, privacy,
execution and forwarding requirements. Classification metadata is not grant
authority.
Configured and reexported MCP tools declare their descriptors during discovery
using configuration risk and downstream declarations.

The execution sequence is:

1. Resolve the exact tool name and host-owned provider identity.
2. Bind the verified principal, configured caller, profile and `project_id`.
3. Resolve current permissions, managed ceilings, project/path requirements and
   the exact host-owned route through the permission library.
4. Return a durable request for missing requestable permissions, or persist
   permission admission and its audit event before preparing execution.
5. Install the enforceable execution context and dispatch to one provider.
6. Bound output and persist the digest-only outcome before returning it. A failed
   completion write reports an unknown outcome and never authorizes replay.

Unknown tools, projects and providers fail closed. Domain adapters validate
their own protocol methods inside the scope delegated by the host.

Each provider call receives a `ToolInvocation` with an explicit
`InvocationContext`: host admission, the live control session and the selected
continuation route. Call-scoped downstream discovery, execution and observation
receive the same context. Shared catalog refresh uses the empty context so one
session cannot narrow another session’s catalog; that context cannot launch a
program. Cold downstream discovery requires an admitted catalog request. Gateway constructs `InvocationAdmission` after authorization for
MCP tools; builtin tools carry nil admission. Blocking executor hops pass the
context as an argument. Downstream authorization reads the live session at the
time of each check, including after restriction or revocation.

Gateway interprets the continuation route as an `MCPContinuationTarget`. Exact
continuations select their existing connection and fail if its identity or work
acquisition changed; they cannot start a replacement. The proxy captures the
selected route before detached execution and revalidates the selected owner
there. Started-call observers and host invocation request/work leases retain
their own lifetimes after the RPC returns. Host callbacks recover live authority
from retained invocations. Execution-owner routing and request tracing remain
Gateway-owned state.

Profile permission updates apply without restarting unrelated transports. They
invalidate stale consent, reconcile pending requests and revoke affected running
executions. Sessions retain their verified principal and profile; selecting a
default profile affects new admissions. Disconnect ends connection-scoped work;
standing work remains subject to current authority and explicit cancellation.

MCP requests with a caller-stable id reserve a durable receipt before dispatch.
Synchronous and asynchronous routes use the same identity and input digest.
Duplicate inputs observe the original execution; conflicting inputs fail.
Results are bounded and can be read without starting a provider. After loss of
an executing instance, an unresolved receipt reports an unknown outcome and
does not authorize replay. Cancellation delivery, execution outcome and
process cleanup are separate facts. This is a receipt layer, not a scheduler
or a promise that arbitrary downstream work survives a host restart.

## Project Model

The App registers folders with persistent security bookmarks and stable ids.
The symlink-resolved canonical root is the registration identity, so adding the
same directory through another path spelling returns the existing project.
Historical duplicate ids can be repaired through a reviewed, digest-bound
deduplication plan; aliases preserve prior audit and ownership references.
`project.list` and `project.describe` expose only ID, display name and access
status without Project permission; root and detailed metadata require access. When
multiple projects are available, a scoped call must include `project_id`;
there is no mutable global current directory.

Manifest `[[projects]]` entries support standalone development. App bookmarks
are persisted separately and are not copied into TOML.

## Source Types

| Source | Registration | Execution |
| --- | --- | --- |
| CLI | `[[cli.commands]]` or plugin contribution | Verified command-tree projection and deterministic argv; explicit raw CLI access |
| MCP | `[[mcp.servers]]` or plugin contribution | Persistent stdio or Streamable HTTP client session |
| Builtin | `[builtin].enabled` | Explicit typed local capability |
| Skills | `[skills]` or accessible plugin contribution | Bounded reads inside admitted Skill roots; archive-installed contributions are unavailable |
| Native AX fallback | Screen / Desktop control permissions | Generic UI observation/control with TCC preflight |
| Shell | `policy.shell_enabled`, Project `write` and an enforceable execution context | Direct argv or shell script with complete process I/O |

CLI trees define projected tools and exact argument constraints. Raw
`cli.describe`, `cli.help` and `cli.exec` remain available under their own policy;
raw calls cannot bypass declared tree constraints. Missing structured coverage
is reported explicitly.

Downstream MCP registrations select all tools or a whitelist. Discovery,
pagination, schema updates and reconnects update the same validated catalog and
routes atomically. On transports with notifications, the gateway sends only
changes visible to each caller.
Tool annotations do not grant access or override host read-only boundaries.
Codex execution uses the independent MCP adapter plugin; native Computer Use
connects directly through its MCP declaration or a manual MCP registration.

## ChatGPT And Codex

ChatGPT Web is a remote MCP consumer and reaches the App through Secure MCP
Tunnel. Other compatible clients can use an authenticated Cloudflare endpoint.
Neither can use local Codex MCP configuration or directly reach localhost.

Codex has two distinct relationships:

- Computer MCP can invoke the [Codex plugin](https://github.com/computer-mcp/plugin-codex)
  through the ordinary MCP registration contract.
- Codex can use Computer MCP as an external MCP server through
  `computer-mcp install codex --app`. Claude Code and Claude Desktop use the
  same bridge through `install claude-code --app` and
  `install claude-desktop --app`. The control plane previews a client-specific
  plan, then rechecks its fingerprint under the per-user writer lock before
  applying it. Client registration grants no gateway authority.

These relationships share no implicit authority. Both are evaluated by the
same explicit gateway profile and project policy.

Skills aggregate calls select accessible roots within the permission transaction.
Each scanned root carries a library-purpose read requirement and, for a plugin
contribution, Plugin use. An inaccessible root is omitted from aggregate results;
an explicitly selected root retains its permission refusal or request.

Archive-installed plugin Skills remain unavailable because their content resides
under protected host storage alongside private installation state. Plugin use
and Skills permissions do not bypass the host-data boundary.

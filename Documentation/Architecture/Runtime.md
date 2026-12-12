# Runtime

## App Control Plane

`Computer MCP.app` creates `AppControlPlaneService`, starts
`AppGatewayService`, and listens on a current-user Unix-domain socket. The
embedded `computer-mcp bridge` transparently pumps MCP messages between stdio
and that socket.

| Component | Responsibility |
| --- | --- |
| `AppControlPlaneOperations` | Shared lifecycle-aware App/CLI use cases, validation, restart/reconnect coordination, and rollback |
| `AppControlPlaneService` | Directories, database, manifest revisions, bookmarks, profiles, providers, Tunnel, Keychain, and launch at login |
| `AppGatewayService` | Own the private socket and one MCP SDK server per client connection |
| `GatewayRuntime` | Compose providers, apply policy, route calls, and audit outcomes |
| `GatewayProviderRouter` | Publish validated tool definitions, capabilities, and exact provider routes as one immutable snapshot |
| `MCPRuntimeAdapter` | Construct MCP SDK servers for App and standalone modes |
| `GatewayStdioSocketBridge` | Bridge MCP stdio to the Gateway Socket |
| `ControlSocketService` | Adapt owner-only CLI calls to shared App control operations without creating another control plane |
| `GatewayHTTPRuntime` | Own each loopback HTTP origin and its principal-bound MCP sessions |
| `CloudflareQuickProcess` | Discover the temporary public URL and supervise the Quick Tunnel process |
| `AppFileLogger` | Bounded, rotated, redacted lifecycle JSONL |

Fresh installation is a valid fail-closed server with no project. It supports
MCP initialization and project onboarding tools without granting filesystem
access.

Project registrations and live access are separate. A missing directory or
failed bookmark affects that project, not initialization or other healthy
projects. `project.list` and `project.describe` expose `access.status`
and a stable resolution error for projects visible to the caller. Management
CLI and App health checks resolve access explicitly and close their temporary
scope. No provider is created for an inaccessible project; if all are
inaccessible, core diagnostics remain available. Explicit project selection
never falls back to another directory, and grants are checked before revealing
access errors. A runtime created without access needs fresh construction after
the directory or authorization is restored.
Duplicate registration IDs and invalid provider configuration still reject
construction.

Every new project execution revalidates its current registration and bookmark
access, then compares the resolved folder with the runtime's admitted physical
identity (canonical path, device, inode and available creation time). Replacing a
folder at the same path, redirecting a symlink, or losing bookmark access denies
new calls, including continuations selected through an old owner. Existing work
retains its owner and is not terminated by this check. Terminal result retention
uses the same physical identity. Temporary validation scopes are balanced;
bookmark resolution does not display system UI or persist a refreshed bookmark
during a call. Project diagnostics report current access failures without
executing providers. These checks do not grant macOS privacy permissions or
provide an operating-system filesystem sandbox.

The control socket and gateway socket are distinct and mode `0600`. CLI
administration binds `local-cli`; MCP bridge clients bind `local-mcp` or an
authenticated transport caller. Static definitions live in the schema 1
manifest, grants/desired state in GRDB, bookmarks in App storage, and all
secrets in Keychain.

Standalone tool commands own a temporary GatewayRuntime. List, inspection, and
execution share a scoped lifetime that awaits runtime shutdown on success or
failure before the CLI returns. This boundary closes owned MCP connections;
it does not acknowledge cleanup inside an independently crashed downstream
service or make an unknown write result safe to replay.

Product entry points construct runtimes through `GatewayRuntime.make`. It moves
synchronous discovery onto a blocking queue and retains each acquired project
access, registry and router as construction progresses. Failed or cancelled
construction joins the same cleanup that a completed runtime uses. Registry
ownership transfers to its router after successful catalog validation. Cleanup
runs in reverse acquisition order, retaining project access until its provider
cleanup finishes. Concurrent runtime or router shutdown callers await one shared
completion task. The synchronous initializer starts cleanup when it fails;
callers that need the completion boundary use the asynchronous factory.

App control-plane catalog queries, profile discovery, tunnel surface audits,
local tool execution and socket-session creation construct GatewayRuntime on a
blocking-operation queue. Downstream discovery therefore does not occupy the
control actor or Swift's cooperative executor. Before publishing a runtime or
derived catalog, the service checks cancellation and compares the current
manifest, registered projects, persisted profiles and plugin selection with
the inputs captured before discovery. A changed input rejects the pending
result and closes the constructed runtime; callers refresh before retrying.
Profile mutations also validate their inputs before starting discovery.
Bookmark refresh writes compare the stored registration with the record that
was resolved, inside the database transaction. A concurrent edit or removal wins
over a pending refresh. A successful refresh that changes discovery inputs can
require the caller to reconnect with the refreshed registration.

Temporary catalogs and tunnel audits await runtime shutdown on success and
failure. The App listener owns admitted runtimes; a disconnected socket session
releases its protocol server without cancelling listener-owned work.
Cancellation during synchronous initialization
is checked when the bounded discovery returns, then shutdown is awaited; it
does not immediately interrupt startup. Once a tool has been dispatched, its
result and audit remain governed by the tool-call lifecycle rather than being
discarded and automatically retried when configuration changes.

The App can run one Quick Tunnel alongside named tunnels. It binds an
ephemeral port on `127.0.0.1` before starting `cloudflared`.
`TemporaryHTTPEndpoint` rejects requests until the process reports a valid
HTTPS subdomain of `trycloudflare.com` and a registered connection. Activation
binds the exact public Host, issuer and credentials to one run. A loopback
Host is refused. Stop and process exit close admission and the run's OAuth
store before asynchronous cleanup. Failed startup releases the listener and
child process. The App never restores Quick as desired state.

Named tunnel startup has one owned task per profile. Stop cancels and joins a
pending start before closing any published origin and process; concurrent stops
join the same task, and replacement starts are refused during either transition.
The process starts through `ExecutionLauncher` under
[host administration](SecurityAndPrivacy.md#execution-admission). Stop joins
confirmed execution cleanup before releasing
the origin, token file and log descriptors.
Startup rechecks the host configuration, project, grant and plugin inputs
around origin creation and process publication. Its downstream MCP client uses
the host's credential provider. Version probes use the bounded command runner on
the provider-probe queue, with the inherited launch environment captured
explicitly; truncated, timed-out or failed probes cannot authorize startup.

Saving a different public hostname leaves the running origin at its previous
address. The App excludes that connection from the address picker and
verification until the running and saved URLs agree. Stop and start the
tunnel to use the new address.

MCP connection diagnostics resolve a single registration and a registered project
through the App control plane. An ephemeral GatewayRuntime retains the selected
launch configuration and standard connection lifecycle, with an explicit read-only
diagnostic profile and no database authority. Discovery runs after host context
attachment; unrelated MCP, CLI and plugin contributions are excluded from the
probe. The result describes connection/catalog health rather than tool execution
or the caller's production permissions.

Manual MCP registrations are host-owned manifest entries. Their App editor
and owner-only `mcp` CLI share preview and activation operations, with an
expected manifest digest checked inside the store's serialized write transaction.
Plugin contributions retain package ownership and are changed through plugin
settings. Disabling a manual entry retains its configuration and grant references
but excludes its mapped tools, reexports and session capabilities from runtime
access. Removal requires the host's tool mappings and profile references to be
resolved first; it does not delete external dependencies.

SwiftUI and the embedded CLI both call `AppControlPlaneOperations` for
mutations. Project, profile, manifest, provider, gateway, and Tunnel actions
therefore share validation, running-gateway restart, desired-Tunnel
reconnection, and rollback behavior. The CLI reaches that layer through the
owner-only control socket; it does not open App storage as a second service
owner.

App startup brings the App Control Plane, Control Socket, and Gateway Socket to
readiness before restoring desired remote transports in the background. Status
and list operations do not query Keychain; credentials are verified only for an
explicit `doctor`/`start` operation or background restoration of a transport
whose desired state is running. Background presence checks explicitly disable
authentication UI. The provisioned Data Protection Keychain access group does
not bind credentials to an individual App binary, so routine builds with the
stable signed identity do not stall local App/CLI management on an owner
prompt.
Blocking Security framework operations run on a store-owned serial dispatch
queue and resume async callers through continuations; they never occupy
Swift's cooperative executor. Launch-at-login status is observed on a separate
blocking executor and cached, so a delayed Service Management XPC response
cannot hold the App Control Plane actor or its status UI.

OpenAI Tunnel definitions persist only transport identity and policy fields.
They may include a credential-free HTTP proxy URL; when absent, the runtime
resolves the active fixed macOS HTTPS/HTTP proxy at launch. Proxy credentials
remain outside the product configuration contract.
At launch, the App injects the absolute path of its signed embedded CLI into
the Control Plane's runtime view; that derived bundle path is never written to
the manifest. Provisioning, Doctor, App actions, and CLI actions therefore use
the same current App binary even when the App is relocated. The Gateway creates
an owner-only bridge credential for the lifetime of its socket, and the Tunnel
profile references that exact current credential path. A spawned Tunnel must
remain alive through a bounded startup-stability window before its state may
become `running`; an immediate exit fails closed and enters the reconnect
backoff instead of producing a false healthy state.


## Local Client Registration

`ClientRegistrationService` in `ComputerMCPControlPlane` binds a configuration
location and exact child environment when previewing a Codex, Claude Code or
Claude Desktop registration. Its immutable private plan contains only the named
entry; the displayable plan omits private values. Apply serializes Computer MCP
writers through `client-registration.lock` in the production per-user state directory
(shared by production and Development Apps and the CLI),
rechecks the private plan's SHA-256 fingerprint and executes only those actions.
The App retains its preview plan through confirmation; the CLI uses `--expect`
for a reviewed replacement or removal of a different entry.

Codex state comes from its read-only JSON query. Claude Code state comes from
its user-scope JSON file; its CLI owns writes and restorable replacement
recovery. Desktop presence and running-state checks are injected by the macOS
composition root. Desktop writes require the App to be closed, preserve other
JSON fields and permissions, and use a private same-directory temporary file
with a final identity/content check and exclusive publication for new files.
Without a Desktop platform implementation its state is unavailable.

`RegistrationProcessRunner` in `ComputerMCPProcess` spawns an independent process
group with an exact environment, bounded output and a deadline. A timeout kills
the group and waits for confirmed child exit. An unconfirmed exit stops all
later steps and recovery. Claude Code failures with confirmed exit reconcile
against the bound file and restore the old supported entry only while its name
is absent. Registration results contain step outcomes and a redacted final
state; client diagnostics and recovery JSON never reach presentation.
## Execution Planes

External-provider diagnostics carry a resolved launch directory and merged
environment through executable/interpreter inspection and version/contract
probes. Explicit configuration selects an installation; failure does not
silently probe a different installation. A successful probe describes that
operation, independently of MCP connection health or GUI permission readiness.
The package doctor remains a non-executing configuration/file inspection.

The default version/contract probe runner uses the shared CLI process lifecycle
with closed stdin, bounded output and process-group timeout cleanup. The inspected
environment is supplied as a complete child environment; lower layers do not
add host variables again. Normal Shell sessions retain their explicit environment
inheritance behavior. App provider refresh runs on a blocking-operation queue
outside the control-plane actor and publishes results only while its captured
configuration is current and the requesting task is not cancelled. Cancellation
discards publication; an already-running synchronous probe still has its bounded
execution and cleanup deadline.

Codex MCP registration planning and explicit OpenAI Tunnel client paths use
the same non-executing file/interpreter inspection. Automatic OpenAI Tunnel
discovery requires a successful version probe before returning a launch path.
Neither check installs an interpreter or verifies protocol or authentication
readiness.

Plugin dependency discovery and package diagnostics share a resolver. Host
bindings take precedence over PATH and declared macOS application locators.
Application lookup validates the bundle identifier and executable containment,
then passes the selected path to the ordinary file/interpreter inspection.
Diagnostics report the binding source. Discovery neither starts applications nor
establishes their signing identity, publisher provenance or runtime compatibility.

- CLI: registered executables use raw argv or a validated CLI Tree. Direct and
  package trees share ordered argv/stdin encoding and immutable catalog providers;
  execution reuses managed process sessions with per-call ownership and cancellation.
  Status, raw help/exec, tree exporters and projected calls use the registry's
  host environment with registration overrides. Relative executable paths and
  PATH entries resolve against the configured CLI project directory. Default
  raw command runners capture that host environment; tree execution receives
  the complete merged environment without adding ambient process values.
  Declared executable checks run inside each authorized call, before target argv,
  with bounded capture/time and executable/interpreter identity comparisons.
  Listings and static diagnostics do not execute file-backed compatibility checks.
  Publisher hints do not change the host execution-permission boundary. See
  [CLI Trees](../Reference/CLITrees.md) for the contract and refresh behavior.
- Shell/process: launcher-owned sessions with stdin, cursor output,
  timeouts, cancellation, process-group cleanup, and byte limits. A shared
  nonblocking pipe reader delivers available bytes without waiting for a full
  buffer and applies consumer backpressure between bounded reads. Session
  completion joins both output readers, including inherited pipe writers.
- Downstream MCP: persistent MCP SDK clients over stdio or Streamable
  HTTP. Stdio launch admission and current availability follow
  [Security and Privacy](SecurityAndPrivacy.md#execution-admission); configured
  environments and explicit host-service descriptors do not supply launch authority.
  Clients support tools, resources, prompts, list-changed events, and
  cancellation. Each project registry owns an independently scoped client,
  connection pool, and tool-change stream. Authorization wrappers preserve the
  host policy when creating that scope. Stopping one registry closes its own
  sessions, not another project's sessions with the same registration IDs.
- Builtin/Skills: bounded typed operations inside resolved project or Skill
  roots.
- Computer Use: native macOS observation/action service with non-prompting TCC
  preflight, main-thread AX action dispatch, host-process self-target denial,
  and post-action verification.
- Plugins: MCP contributions use the same downstream registration and routing
  contracts. Runtime-specific guidance belongs to each plugin, including the
  [Codex plugin](https://github.com/computer-mcp/plugin-codex).

Each runtime keeps an in-process work ledger distinct from authorization and
durable execution receipts. An invocation owns its lifetime through its return,
a shell session through process and stream cleanup, and an MCP request through
its observed response or confirmed local transport teardown. Cancelling a
request does not release that ownership. Lost observation marks it uncertain;
closing an HTTP connection cannot establish that remote execution stopped.
Providers that advertise the versioned MCP work resource also retain ownership
for jobs and handles that outlive their tool response. The host binds each
acquisition to a host-generated invocation reference on that exact scoped
connection. Complete, bounded reports can release these owners; stale,
malformed, foreign-instance or unavailable reports retain uncertainty. A local
supervisor's exit alone cannot prove its detached jobs stopped. Providers without
this declaration retain ordinary MCP behavior; their replies do not establish
the lifetime of opaque background work. See the
[provider work contract](../Reference/MCPProtocol.md#downstream-provider-work).

Downstream MCP initialization and ready-session requests have independent
budgets. Expiry invalidates the connection and identifies the failed stage.
Automatic provider work observations use a separate single-flight read: expiry
marks observation uncertain without closing the provider or cancelling its work.
Cancellation is checked before queued work begins and after initialization;
an already issued action can still have an uncertain outcome. Tool calls are
not replayed automatically. Configuration values are described
in [Config](../Reference/Config.md).

Awaited downstream MCP calls carry cancellation through the provider and
authorization wrappers to their exact SDK request ID. Reexports, aliases and
the waiting form of `mcp.tools.call` share this path. Cancellation during shared
initialization prevents subsequent dispatch, while the initialization retains
its own startup budget. Once dispatched, cancellation is advisory. Delivery has
a 250 ms budget; failed or stalled delivery retires the affected connection and
joins the cancellation writer. Replacement and explicit shutdown wait for the
retained retirement cleanup. A successfully delivered cancellation leaves sibling
requests on that connection running. Independently started calls retain their
explicit request lifecycle and are managed through `mcp.requests.cancel`.

A ready session survives local argument rejection, an unknown cancellation
selector, an explicitly cancelled request, and downstream method-not-found,
invalid-parameter, server-defined, or URL-elicitation errors. The original error
still reaches the caller; other requests retain their session and ownership.
A tool's `isError` result likewise remains a result, including its structured
content. The upstream SDK conversion decodes the complete typed content array,
preserving text, images, audio, resource links, embedded text/binary resources,
supported annotations and metadata. Empty protocol content stays empty;
malformed or unsupported content fails the response instead of returning a
partial success. Ordinary JSON tool outputs are rendered as text when they do
not contain a protocol content array. Initialization failures always retire the
generation. Timeouts,
transport failures, malformed data, and ambiguous SDK failures also retain the
conservative retirement path. The pinned SDK uses `internalError` for local
disconnection as well as protocol errors, so that case does not establish a
reusable connection.

Gateway request IDs are reserved before the asynchronous SDK dispatch and remain
exclusive while their request is being established or awaited. Started requests
retain their own native request ID. Completion observers are keyed and checked
against that native identity, so an old cancelled request cannot remove the
state of a newer request that reuses its gateway ID. Shutdown joins all retained
observers, including cancelled requests whose completion is still pending.

Each downstream connection is a single, non-reopenable generation. The pool
retains retiring generations and coalesces concurrent shutdown calls. A successor
waits for its predecessor's confirmed cleanup before initializing; a process
whose exit cannot be confirmed blocks replacement. The request timeout reports
the failed operation promptly, while explicit client shutdown also joins that
retirement. Neither transition retries an issued tool call.

HTTP registrations may select a Keychain bearer-token reference bound to their
exact endpoint. Only host configuration or plugin host settings own this
binding; package manifests do not. App-owned runtimes, project-scoped clients
and connection diagnostics use the same Keychain provider. Each HTTP exchange
resolves its current value off the UI thread with authentication prompts
disabled. Missing credentials fail before a request is sent. HTTP sessions are
ephemeral by default and reject redirects; neither authentication failures nor
redirects replay a POST. Credential management uses the local owner control
plane and leaves configuration, plugin ownership and grants unchanged.
The HTTP transport owns the authenticated, bounded best-effort session DELETE;
client facades delegate disconnect to that transport.
The transport correlates active HTTP response readers with typed MCP request
IDs. A cancellation notification closes and joins the matching POST or resumed
GET reader, preserving other requests and the session event stream. Disconnect
also joins outstanding response readers after cancellation or a transport error.

The upstream socket tracks each connection through authentication, session
creation and awaited runtime cleanup. The connection task owns session cleanup;
socket shutdown closes admission and channels, then joins those owners before
releasing its event loop. Concurrent socket shutdown calls wait for the same
completion. An idle registration-change reservation excludes retiring sessions
as well as clients still exchanging messages.

The upstream HTTP lifecycle serializes listener startup and shutdown. Stopping
closes admission, stops active and retiring sessions, joins session construction,
releases the event loop, and shuts down the shared registry. Concurrent stop and
listener-wait callers join that same cleanup. Listener restart is rejected while
cleanup is pending, and a waiter from a completed listener generation cannot
stop a subsequent listener.

The shared managed-line process primitive bounds protocol lines and receive
queues, drains stderr, and joins startup, readers and pipe writes on shutdown.
For a prepared provider, the transport uses the verified executable and working
directory from its execution context and attaches the host-created channel when
the provider uses scoped Host services. An unprepared launch uses a supervisor
that owns the child process group and cleans it up when its owner exits.
Shutdown closes stdin before escalating through TERM and KILL against the
recorded group. Process-group ownership covers descendants that stay in the
group.

For stdio, the scoped client's project directory is the base for an absent,
empty, `project`, or relative registration `cwd`. The transport resolves the
command and its interpreters in that directory using the scoped host
environment plus registration overrides. It retains the resolved lookup path,
including a selected symlink, for launch. This runtime context is not serialized
into plugin declarations or the source manifest. Explicit connection validation
uses the configuration directory and closes its client on success or failure.

Gateway-owned stdio sessions also receive immutable caller/profile, runtime,
project and transport provenance through a protected launch environment
entry. Direct and plugin registrations use the same injection path. Each call
must retain its connection's caller/profile/transport identity; its request ID
and selected granted project can vary. This metadata is neither a grant nor
an OS sandbox. See [MCP Protocol](../Reference/MCPProtocol.md#downstream-host-context)
for the wire contract and authorization boundary.

## Scoped Plugin Host Services

Callback-enabled owned stdio adapters receive a private standard MCP endpoint.
The host retains caller grants, project registrations, permission authority and
audit; the adapter owns domain state and vendor protocol execution.
`MCPHostInvocation` records the live outer call without exporting a credential.
The host sends the invocation UUID in downstream request metadata. For a
worktree add or remove, it also sends the operation UUID reserved for that
mutation. See the [Host Services wire reference](../Reference/HostServices.md)
for the metadata keys and request fields.
`host.invocations.describe` resolves that identity within the private channel
and checks current authorization. Independently started MCP requests retain the
record until their response or confirmed local cleanup, including after their
outer Gateway call has returned a started receipt.
Validated provider work retains the creating call's context through its immutable
acquisition reference, including derived work after the response. Complete work
observations release the context only after its final owner disappears; failed
observations retain it. Background contexts do not consume active-call slots.
Exact-ID context inspection rechecks the current grant. Mutation services require
an active forwarded request; background retention does not extend that mutation
window. Private services compare the durable call record with its in-process lease,
exact action and arguments, then check current grants. Before forwarding a
lifecycle mutation the host durably reserves an operation; a callback atomically
claims that reservation under current authority, and the operation records the
outcome. Binding is lazy so plugin catalog startup does not depend on a partially
constructed Gateway runtime.

Callback-enabled calls require a bound project, including the generic MCP
entry point. A sole registered project can be selected automatically;
multiple registrations require an explicit selection. Host authorization keeps
its initialization source: configuration and builtin grants can exist without
a profile row, while runtimes initialized with persisted authority require that
row to remain present. Current persisted restrictions are reapplied to callbacks.

`MCPBoundHostServices` serves the `projects-v1` private namespace: invocation and
operation inspection, host worktree creation, listing and removal through
`GatewayWorktreeService` and the worktree lifecycle library, and bounded
diagnostics. The host and provider each advertise the contract marker; lifecycle
dispatch requires both. Plugins declare their semantic actions in tool metadata;
call records, operations and project grants remain in the Gateway Database.
Permission-ledger admission binds the live call record, and nothing a plugin
stores substitutes for current ledger and invocation proof.

See [Scoped host services](../Reference/HostServices.md) for configuration,
wire surface, scope checks, bounds and recovery behavior.

## Tool Catalog Lifecycle

Each project router owns an immutable snapshot of tool definitions,
capabilities, and exact provider routes. Complete discovery and validation run
before an atomic replacement. Reexport naming is resolved from the explicit
host prefix choice, including an empty prefix that preserves native tool names.
Registration identity remains attached to the definition and capability rather
than inferred from its textual name. Host-management names are reserved in each
provider snapshot, so neither initialization nor a subsequent refresh can
replace them. Failed refreshes preserve the validated snapshot and record an error. Dispatch resolves the current route and rejects a capability
that changed after authorization. Shutdown cancels and drains refresh work before
releasing providers and downstream connections.

Downstream tool-list notifications invalidate the catalog. Each subscribed
upstream SDK server compares its caller-visible tool definitions before
sending a list-change notification. Subscriptions carry bounded invalidation
signals. In SSE mode, HTTP holds one pending invalidation until the first
GET subscription opens, then flushes events as they arrive. Quick uses
stateful JSON with no subscription or event replay. Every `tools/list`
refreshes the catalog.
See [MCP Protocol](../Reference/MCPProtocol.md) for refresh intervals,
manual refresh behavior, and client update requirements.

## Downstream process ownership

Stdio MCP launches acquire a private ownership receipt before spawning. Its
scope is the canonical project root and registration ID within the host's
recovery storage. A file-backed Gateway database uses a sibling
`<database filename>.mcp-processes` directory; clients without a file-backed
database use `computer-mcp-mcp-processes` in the process's platform temporary
directory. Recovery requires the same storage namespace. HTTP connections do
not own local processes and do not use these receipts.

The receipt records the host PID and process start time, not credentials,
arguments, plugin grants or executable authorization. In an unprepared launch,
the supervisor and watchdog inherit the receipt lock. In a prepared provider
launch, the lock stays in the host and the launcher tracks the provider
execution. The native command never inherits the receipt lock. New sessions from live host owners
remain independent. If an owner has exited or its PID has been reused while
the process lock remains held, startup fails with `mcp.cleanup_pending`.
Releasing the orphaned lock permits the next startup to reconcile the receipt.
Confirmed shutdown removes its own receipt. An explicitly failed cleanup or
damaged receipt remains blocking and requires inspection; absence of a process
lock alone does not clear a recorded host-service cleanup failure.

The App-owned connection doctor shares the runtime's storage namespace without
obtaining its database or callback authority. It inspects receipts before
launching and after closing the probe. App and CLI recovery retire one reviewed
receipt with matching configuration and receipt digests under the same scope
lock. The receipt must be independently lockable and explicitly record confirmed
host-service cleanup. Missing confirmation and damaged records remain blocking;
recovery does not infer grant revocation from process exit. No replacement is
started automatically.

The stdio connection observes owned transport termination independently of the
SDK request loop. Once process and host-service cleanup finishes, it retires
that exact pooled generation and disconnects the SDK client so pending
initialization, catalog and tool requests complete with an error. Connection
retirement joins that observer as well as startup
and request tasks. An exited native process does not consume the remaining
startup budget, and a replacement still waits for confirmed ownership release.

Ownership files are private regular files, opened without following links and
checked for hard-link aliases. Short per-scope file transactions serialize
inspection and publication; they do not impose a single live MCP session per
registration. Receipt inspection never signals another process or replays a
tool call. Plugin installation ownership and downstream execution ownership
are separate: an installation recovery operation cannot clear process receipts.

## Policy And Results

Every call is bound to `ExecutionContext` containing a verified authorization
principal, caller provenance, profile, and optional project id. The gateway
resolves declared requirements and evaluates them with `GatewayPermissionService`.
Missing requestable permissions return a durable request. Explicit denies and
managed exclusions fail without a prompt. Owner answers bind exact retry identity;
allowed calls execute directly with a prepared context and never implicitly replay.

MCP tools advertise a title, input schema, output schema, standard annotations,
and return the bounded JSON value as both compatible text and structured
content. Process event streams use monotonic cursors so output limits
do not destroy resume semantics.

## Standalone Runtime

`computer-mcp serve` runs stdio directly from TOML.
`computer-mcp serve http` adds a SwiftNIO Streamable HTTP endpoint and optional
fixed bearer authentication for compatible clients. These are development
surfaces and do not replace the App-owned service.

Remote transports are separate App-owned lifecycles:

- OpenAI Secure MCP Tunnel owns a credentialed stdio bridge to the gateway
  socket and binds `secure-tunnel`.
- Each Cloudflare Quick or named tunnel owns an authenticated loopback
  Streamable HTTP origin and binds `cloudflare-tunnel`.

They may run concurrently. Each has its own lifecycle and audit provenance.

## Worktree publication

Source and derived projects share live source permission authority. A lifecycle
mutation publishes a fresh project/provider generation for later calls on the
same session. App-managed and standalone composition retain the originating
execution owner so output IDs and cursors continue to resolve. Source removal
retains derived storage as inaccessible recovery state; reusing a path or ID does
not adopt it. See [Worktrees](Worktrees.md).

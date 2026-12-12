# CLI Reference

The signed `computer-mcp` CLI is embedded in `Computer MCP.app`. App-owned
commands connect to the owner-only control socket under Application Support and
operate the same manifest, database, bookmarks, Keychain records, providers,
transports, and audit stream as the App. Each App-owned command accepts
`--control-socket <path>` to select a specific running App instance. An explicit
socket never falls back to another App. App management commands reject combining
`--config` and `--control-socket`. Standalone `serve http` can expose its own
client-access control socket explicitly, as described below.

Install it from the App or from the bundled executable:

```sh
"/Applications/Computer MCP.app/Contents/Resources/computer-mcp" install cli
computer-mcp install cli --status
```

The installer creates `~/.local/bin/computer-mcp` without `sudo`. It will not
replace a regular file or an unrelated valid link. Add that directory to
`PATH` if Doctor reports it missing.

## Build identity

`computer-mcp build-info` emits JSON by default; `--format human` prints readable
fields. Both include `plugin_api` with `minimum` and `maximum`, currently `1` and
`1`. The range identifies supported plugin manifest schemas and runtime contracts;
see [Plugin Packages](PluginPackages.md#compatibility-refusals).

## Command surface

```text
computer-mcp app capabilities
computer-mcp app status [--control-socket <control-socket>]
computer-mcp app start [--control-socket <control-socket>]
computer-mcp app stop [--control-socket <control-socket>]
computer-mcp app restart [--control-socket <control-socket>]
computer-mcp app launch-at-login [--control-socket <control-socket>] [--enabled] [--no-enabled]
computer-mcp clients list [--control-socket <control-socket>] [--id <id>] [--after-id <after-id>] [--limit <limit>]
computer-mcp clients allow [--control-socket <control-socket>] <id> [--expected-revision <expected-revision>] [--full-access] [--always-allow-client] [--expected-trust-revision <expected-trust-revision>]
computer-mcp clients limit [--control-socket <control-socket>] <id> [--expected-revision <expected-revision>] --limits-file <limits-file>
computer-mcp clients end [--control-socket <control-socket>] <id> [--expected-revision <expected-revision>]
computer-mcp clients trusts [--control-socket <control-socket>] [--id <id>] [--after-id <after-id>] [--limit <limit>]
computer-mcp clients revoke [--control-socket <control-socket>] <id> [--expected-revision <expected-revision>]
computer-mcp clients authorizations [--control-socket <control-socket>] [--id <id>] [--after-id <after-id>] [--limit <limit>] [--tunnel-id <tunnel-id>]
computer-mcp clients authorize [--control-socket <control-socket>] <pairing-code> [--tunnel-id <tunnel-id>] --profile <profile> [--authorization-digest <authorization-digest>]
computer-mcp clients deny [--control-socket <control-socket>] <pairing-code> [--tunnel-id <tunnel-id>]
computer-mcp clients grants [--control-socket <control-socket>] [--id <id>] [--after-id <after-id>] [--limit <limit>] [--tunnel-id <tunnel-id>]
computer-mcp clients revoke-grant [--control-socket <control-socket>] <id>
computer-mcp doctor [--journey <journey>] [--json] [--control-socket <control-socket>]
computer-mcp build-info [--format <format>]
computer-mcp config path [--control-socket <control-socket>]
computer-mcp config show [--control-socket <control-socket>]
computer-mcp config defaults
computer-mcp cli-tree validate <file> [--expected-version <expected-version>]
computer-mcp cli-tree check <file> [--expected-version <expected-version>] --executable <executable> [--working-directory <working-directory>]
computer-mcp config validate [--control-socket <control-socket>] [--config <config>] [--connect]
computer-mcp config export [--control-socket <control-socket>] [--output <output>]
computer-mcp config import [--control-socket <control-socket>] --input <input> [--apply] [--expected-current-digest <expected-current-digest>]
computer-mcp config history [--control-socket <control-socket>] [--limit <limit>]
computer-mcp config rollback [--control-socket <control-socket>] <revision-id>
computer-mcp project list [--control-socket <control-socket>]
computer-mcp project add [--control-socket <control-socket>] <path> [--display-name <display-name>]
computer-mcp project repair [--control-socket <control-socket>] <id> <path> [--display-name <display-name>]
computer-mcp project remove [--control-socket <control-socket>] <id>
computer-mcp project access [--control-socket <control-socket>] <id> --profile <profile> --access <access> --expected-profile-revision <expected-profile-revision> --expected-permission-revision <expected-permission-revision>
computer-mcp project deduplicate [--control-socket <control-socket>] [--apply] [--expected-plan-digest <expected-plan-digest>] [--allow-metadata-conflicts]
computer-mcp profile list [--control-socket <control-socket>]
computer-mcp profile show <id> [--control-socket <control-socket>]
computer-mcp profile activate <id> [--control-socket <control-socket>]
computer-mcp profile permissions --file <file> --expected-permission-revision <expected-permission-revision> [--control-socket <control-socket>]
computer-mcp tunnel openai list [--control-socket <control-socket>]
computer-mcp tunnel openai doctor [--control-socket <control-socket>] <id>
computer-mcp tunnel openai start [--control-socket <control-socket>] <id>
computer-mcp tunnel openai reconnect [--control-socket <control-socket>] <id>
computer-mcp tunnel openai stop [--control-socket <control-socket>] <id>
computer-mcp tunnel openai provision [--control-socket <control-socket>] <id> [--force]
computer-mcp tunnel openai logs [--control-socket <control-socket>] <id>
computer-mcp tunnel openai save [--control-socket <control-socket>] <id> --tunnel-client-profile <tunnel-client-profile> --tunnel-id <tunnel-id> --gateway-profile <gateway-profile> [--tunnel-client-path <tunnel-client-path>] [--http-proxy <http-proxy>] [--api-key-stdin]
computer-mcp tunnel openai remove [--control-socket <control-socket>] <id>
computer-mcp tunnel cloudflare list [--control-socket <control-socket>]
computer-mcp tunnel cloudflare doctor [--control-socket <control-socket>] <id>
computer-mcp tunnel cloudflare start [--control-socket <control-socket>] <id>
computer-mcp tunnel cloudflare stop [--control-socket <control-socket>] <id>
computer-mcp tunnel cloudflare logs [--control-socket <control-socket>] <id>
computer-mcp tunnel cloudflare save [<options>] <id> --tunnel-name <tunnel-name> --public-hostname <public-hostname> --gateway-profile <gateway-profile>
computer-mcp tunnel cloudflare remove [--control-socket <control-socket>] <id>
computer-mcp tools list [--control-socket <control-socket>] [--config <config>] [--caller <caller>] [--profile <profile>] [--project-id <project-id>]
computer-mcp tools inspect <name> [--control-socket <control-socket>] [--config <config>] [--caller <caller>] [--profile <profile>] [--project-id <project-id>]
computer-mcp tools call <name> [--arguments-json <arguments-json>] [--control-socket <control-socket>] [--config <config>] [--caller <caller>] [--profile <profile>] [--project-id <project-id>]
computer-mcp tools inventory --config <config> [--caller <caller>] [--profile <profile>] [--project-id <project-id>]
computer-mcp permissions status [--control-socket <control-socket>]
computer-mcp permissions requests [--control-socket <control-socket>]
computer-mcp permissions answer <id> --answer <answer> --expected-revision <expected-revision> [--control-socket <control-socket>]
computer-mcp permissions confirm-authority [--control-socket <control-socket>] --epoch <epoch> --expected-permission-revision <expected-permission-revision> --profiles-file <profiles-file>
computer-mcp audit list [--control-socket <control-socket>] [--limit <limit>]
computer-mcp audit export --database <database> [--request-id <request-id>] [--limit <limit>]
computer-mcp providers list [--control-socket <control-socket>]
computer-mcp providers doctor [--control-socket <control-socket>] [<id>]
computer-mcp providers discover --config <config>
computer-mcp mcp list [--control-socket <control-socket>]
computer-mcp mcp show [--control-socket <control-socket>] <id>
computer-mcp mcp doctor <id> --project-id <project-id> [--control-socket <control-socket>]
computer-mcp mcp recover-process <id> --project-id <project-id> --receipt-id <receipt-id> --expected-receipt-digest <expected-receipt-digest> --expected-current-digest <expected-current-digest> [--control-socket <control-socket>]
computer-mcp mcp credential <subcommand>
computer-mcp mcp credential status <id> [--control-socket <control-socket>]
computer-mcp mcp credential set <id> --expected-binding-digest <expected-binding-digest> [--control-socket <control-socket>] [--stdin]
computer-mcp mcp credential remove <id> --expected-binding-digest <expected-binding-digest> [--control-socket <control-socket>]
computer-mcp mcp add --registration-file <registration-file> [--control-socket <control-socket>] [--apply] [--expected-current-digest <expected-current-digest>]
computer-mcp mcp configure --registration-file <registration-file> [--control-socket <control-socket>] [--apply] [--expected-current-digest <expected-current-digest>]
computer-mcp mcp enable <id> [--control-socket <control-socket>] [--apply] [--expected-current-digest <expected-current-digest>]
computer-mcp mcp disable <id> [--control-socket <control-socket>] [--apply] [--expected-current-digest <expected-current-digest>]
computer-mcp mcp remove <id> [--control-socket <control-socket>] [--apply] [--expected-current-digest <expected-current-digest>]
computer-mcp plugins list [--control-socket <control-socket>]
computer-mcp plugins show [--control-socket <control-socket>] <id>
computer-mcp plugins doctor [--control-socket <control-socket>] <id>
computer-mcp plugins register <path> [--control-socket <control-socket>] --expected-revision <expected-revision>
computer-mcp plugins configure <id> --settings-file <settings-file> [--control-socket <control-socket>] --expected-revision <expected-revision>
computer-mcp plugins enable <id> [--control-socket <control-socket>] --expected-revision <expected-revision>
computer-mcp plugins disable <id> [--control-socket <control-socket>] --expected-revision <expected-revision>
computer-mcp plugins select <id> [--installation-id <installation-id>] [--bundled] [--control-socket <control-socket>] --expected-revision <expected-revision>
computer-mcp plugins remove <installation-id> [--control-socket <control-socket>] --expected-revision <expected-revision>
computer-mcp plugins search [<query>] [--kind <kind>] [--page <page>] [--refresh] [--control-socket <control-socket>]
computer-mcp plugins artifacts <repository> --repository-id <repository-id> [--tag <tag>] [--page <page>] [--control-socket <control-socket>]
computer-mcp plugins install-release <selection-file> [--control-socket <control-socket>] --expected-revision <expected-revision>
computer-mcp plugins install <archive> --id <id> --version <version> --sha256 <sha256> [--control-socket <control-socket>] --expected-revision <expected-revision>
computer-mcp plugins uninstall <installation-id> [--control-socket <control-socket>] --expected-revision <expected-revision>
computer-mcp plugins recover [--control-socket <control-socket>] --expected-revision <expected-revision>
computer-mcp install cli [--status] [--replace-invalid-link]
computer-mcp uninstall cli
computer-mcp install codex [--name <name>] [--client-cli <client-cli>] [--dry-run] [--expect <expect>] [--config <config>] [--app] [--socket <socket>] [--server-executable <server-executable>]
computer-mcp install claude-code [--name <name>] [--client-cli <client-cli>] [--dry-run] [--expect <expect>] [--config <config>] [--app] [--socket <socket>] [--server-executable <server-executable>]
computer-mcp install claude-desktop [--name <name>] [--client-cli <client-cli>] [--dry-run] [--expect <expect>] [--config <config>] [--app] [--socket <socket>] [--server-executable <server-executable>]
computer-mcp uninstall codex [--name <name>] [--client-cli <client-cli>] [--dry-run] [--expect <expect>]
computer-mcp uninstall claude-code [--name <name>] [--client-cli <client-cli>] [--dry-run] [--expect <expect>]
computer-mcp uninstall claude-desktop [--name <name>] [--client-cli <client-cli>] [--dry-run] [--expect <expect>]
computer-mcp serve stdio --config <config> [--caller <caller>] [--profile <profile>] [--project-id <project-id>] [--database <database>]
computer-mcp serve http --config <config> [--caller <caller>] [--profile <profile>] [--project-id <project-id>] [--database <database>] [--host <host>] [--port <port>] [--public-base-url <public-base-url>] [--control-socket <control-socket>]
computer-mcp bridge [--socket <socket>] [--tunnel-credential-file <tunnel-credential-file>] [--tunnel-profile-id <tunnel-profile-id>] [--client-identity <client-identity>]
```

Use `--help` on any command for the authoritative options and exit behavior.

## Client access

The local App control socket handles OAuth pairing and grants for configured
named tunnels and the current Quick Tunnel.

```sh
computer-mcp clients authorizations
computer-mcp clients authorize <pairing-code> --profile cloudflare-observe
computer-mcp clients deny <pairing-code>
computer-mcp clients grants
computer-mcp clients revoke-grant <grant-id>
```

`authorizations` and `grants` page their named result arrays with `--id`,
`--after-id`, `--limit` (default 100, maximum 200) and optional `--tunnel-id`.
Pending rows include pairing code, client host, redirect host and expiry.
`authorize` and `deny` accept `--tunnel-id` to resolve ambiguous codes. Approval
requires an explicit `--profile`. The selected profile must
allow `cloudflare-tunnel`. Pairing lasts ten minutes and decisions are single-use.
Pass `--authorization-digest <digest>` to bind approval to the chosen
profile's reviewed `authorization_digest` from `profile show` (also returned by
`profile list`). The digest covers effective authorization from the active
manifest and persisted permission overrides. If its mode or
permissions have changed, approval fails; review the current profile before
trying again. The argument is optional for CLI approvals.
Grant revocation immediately invalidates its tokens. OAuth approval retains
the separate local Full access consent requirement.

Enable OAuth on a named tunnel with `tunnel cloudflare save … --oauth-enabled`.
Use `--no-oauth-enabled` to disable it. Repeat `--oauth-client-host <host>` to
replace its exact CIMD host allowlist. Omitting these options preserves saved
OAuth settings. New CLI entries default off with hosts `claude.ai` and `claude.com`.
See [Cloudflare OAuth setup](CloudflareRunbook.md#oauth-client-pairing).

`clients list` returns `sessions` sorted by ID and a `next_after_id` cursor.
Each row includes the connection's exact `revision` and matching
`trust_revision`. `clients trusts` returns saved `trusts` with their revisions,
including revoked entries. Both accept `--id`, `--after-id` and `--limit`
(default 100, maximum 200). These are live pages, not a retained snapshot.

```sh
computer-mcp clients list
computer-mcp clients allow <connection-id> --full-access
computer-mcp clients limit <connection-id> --limits-file limits.json
computer-mcp clients end <connection-id>
computer-mcp clients trusts
computer-mcp clients revoke <trust-id>
```

`allow --full-access` selects Full access execution mode for a profile already
configured with `full_access = true`. It does not grant Project, Screen or any
other permission, change `policy.shell_enabled`, or supply an unavailable
execution backend. The default is **This Session**. Quick Tunnel rejects
`--always-allow-client`. On eligible connections this flag saves consent
for the same authenticated principal, caller and
unchanged profile and permission environment. Reconnecting reuses valid saved
consent and its standing work. Profile edits, permission-environment changes and
saved-trust revocation invalidate that consent, including when no connection is
active. Missing or invalidated consent requires fresh local owner approval;
reconnecting or restoring previous settings cannot renew it.

`limit --limits-file <file>` accepts a [`ManagedPolicy` JSON](Config.md#managedpolicy-json) document and may only
narrow the selected connection's existing ceiling. `end` retires its connection
scope; permission reconciliation revokes affected work. `revoke` changes saved
trust and affects connections relying on that trust.

Mutations read the selected record once, capture its revisions and submit one
write. Automation can supply `--expected-revision` and, for `allow`,
`--expected-trust-revision` to use previously reviewed values. Stale values fail
without retry or silently adopting new authority. Successful operations return
JSON; control failures return an `error` object with `code` and `message` and
exit nonzero. Argument parsing failures use standard CLI diagnostics. After an
unknown transport outcome, inspect access before deciding whether to try again.

For an independently started HTTP gateway, use a separate database and a private
absolute Unix socket. App-managed databases are refused before startup changes
their schema or epoch counter; manage the App through its local control socket.
The standalone epoch counter is bound to its database location and requires an
accessible login Keychain (or the signed distribution’s Keychain access group).

```sh
computer-mcp serve http --config /absolute/computer-mcp.toml --database /absolute/state.sqlite --control-socket /absolute/private/control.sock
computer-mcp clients list --control-socket /absolute/private/control.sock
computer-mcp clients allow <connection-id> --full-access --control-socket /absolute/private/control.sock
```

The standalone profile must already allow Full access. Consent does not rewrite
that manifest or enable Shell. Persistent consent also requires `--database` and an authenticated HTTP principal; anonymous
or memory-only hosts can use This Session. The existing HTTP authentication,
loopback, origin and request-size guards apply. The socket uses current-user peer
validation and accepts only local-CLI identity. Its commands are absent from the
remote MCP catalog. Its listener and accepted connections close with the owning
HTTP runtime, and a control request from an old startup generation cannot affect
a later one. It has no authority over the production App.
Structured inspection and mutation results are JSON; configuration display and
export are TOML.

## `doctor`

`doctor` reads the App-owned readiness engine. The default journey is `local`.
It exits 0 only when the selected journey is `ready` or `verified`; all other
states exit 1.

`doctor --journey cloudflare` selects the first running named tunnel or,
if none is running, the first configured one. Verification requires a
successful tool call on that connection since startup. If the saved hostname
differs from the running address, stop and start the tunnel and verify again.
Check Quick Tunnel separately on the App's **Cloudflare** page.

Use `--control-socket <path>` to check an isolated App control plane. Without
this option, `doctor` connects to the installed App's default control socket.

`--json` emits `schema_version: 1` with an ISO-8601 `generated_at`, journey,
status, checks, an optional redacted next action, and an optional redacted
verified request. If the App or owner-only Control Socket is unavailable, the
same parseable contract reports a blocked `app.control_socket` check. Internal
errors and credential values are not copied into the fallback result.

## Manual MCP registrations

HTTP bearer credentials use the same owner control plane for both manual and
plugin registrations. Configure the [endpoint and Keychain reference](Config.md#http-credentials)
first, then read `mcp credential status <id>`. It returns presence and the binding
digest, never the token. `set` requires that digest and `--stdin`; read the token
from a pipe or redirected secret source, not a command argument or interactive
terminal. Input is bounded to 16 KiB, with an optional trailing newline. `remove`
requires the same digest and deletes only the selected Keychain item.

Credential commands return JSON. A mutation failure exits nonzero; an unknown
outcome must be inspected before retrying. Tokens are excluded from output,
configuration and credential-operation audit digests. Subsequent HTTP exchanges
read the current token; changing it does not cancel an already issued request
or perform OAuth login, refresh or server-side revocation. The App exposes the
same operations through **Manage credential** in the MCP registrations list.

The App's Providers → Manage MCP panel and `mcp` commands use the same
App-owned manifest operations. `list` includes manual and resolved plugin
contributions; `show <id>` returns one entry and the current manifest digest.
Plugin-owned contributions are edited through plugin settings.

`mcp doctor <id> --project-id <id>` and the App's **Check connection** action
inspect the selected registration's configuration, credential availability,
executable/interpreter and process-cleanup records. Connection and catalog
checks are unavailable in this build: an enabled registration that passes the
preliminary checks returns `execution.unavailable` at the `execution` stage.
The command does not start a provider or open an MCP connection.

The JSON report records the configuration digest, observation time, status,
failure stage and executable/interpreter inspection. Unavailable, failed and
disabled checks exit with status one. Configuration/control errors use the usual
CLI error path. The report excludes launch environment values and credentials;
it does not invoke downstream tools or change registration/profile grants.

For stdio registrations, `process_receipts` reports host-local process cleanup
state using the same database-adjacent ownership storage as the App runtime.
Inspection may initialize private empty bookkeeping directories; it does not
launch processes or retire failed records. A blocking record produces the
`cleanup` stage before execution availability is considered.
Records identify their receipt, digest, owner PID, state, launch blocking and
whether recovery is currently safe. `running` is an independent live session;
`stopped` can be reconciled by the next launch. `cleanup_pending` means an
orphaned process lock is still held. `cleanup_failed` requires inspection;
`host_cleanup_unconfirmed` and `invalid` cannot be cleared through recovery.

After reviewing a record with `recoverable: true`, use **Recover released
record** in the App, or `mcp recover-process` with its ID and digest plus the
report's `current_digest`. The host rechecks both the configuration and the
exact receipt under its storage lock. Recovery requires all inherited process
locks released and recorded confirmation of host authorization cleanup. It
retires that receipt and returns `{"recovered":true}`; it does not launch a
replacement, change grants, signal a process or replay calls. Configuration
changes, damaged records and unconfirmed cleanup fail closed. Check again
before retrying; never remove these files merely because a PID is absent.

Normal HTTP shutdown makes one best-effort session termination request with a
two-second request timeout. A server may refuse termination or be unreachable;
connection health is not proof that the remote server deleted its session state.

`add` and `configure` read a JSON object of at most 1 MiB using the
[`mcp.servers` fields](Config.md). `configure` replaces the entire registration:
copy the `server` object from `show`, retain fields you want to preserve, and
edit that object. Unknown fields are rejected. For example:

```json
{
  "id": "design",
  "enabled": false,
  "transport": "streamable_http",
  "url": "https://mcp.example.com/mcp",
  "exposure": "reexport",
  "prefix": "design",
  "allowed_tools": ["get_screenshot"]
}
```

All five mutation commands preview by default. Review the proposed settings,
then repeat the same command with `--apply` and
`--expected-current-digest <current_digest>` from that preview. A stale digest
rejects the change; obtain and review a fresh preview. Applying prepares the new
runtime configuration before publication and keeps existing client connections.
The same connection can list and invoke the new tools; existing work retains its
original owner. A failed candidate leaves the prior configuration active. A lost
response does not prove failure: inspect the current configuration before retrying.
Adding or enabling a registration does not grant profile permissions or install
dependencies. Candidate discovery does not prove authenticated tool execution.

Disabling retains launch settings, selection and profile references while
excluding the registration from new discovery and invocation. Existing work can
continue on its original owner while its current permissions remain valid. Removal rejects
registrations still referenced by tool mappings or profile grants; disable
them or explicitly review those references first. External executables and
registration input files are retained.

Use `--control-socket <path>` on any `mcp` command to select an isolated
owner-only App instance. Without it, the command addresses the production App.
The CLI can be run from any working directory; a relative registration file
path is interpreted relative to the invoking directory.

## External provider diagnostics

`config validate --config <config> --connect` actively initializes downstream
MCP sessions and lists their tools. Relative launch directories are based on
the specified configuration directory. It closes its client after successful
validation and after a connection error. This is distinct from static manifest
validation and from the external-provider probes below. Disabled registrations
are reported as `state: "disabled", checked: false` without connecting them.

`providers list` reads the App's recorded provider health. `providers doctor`
runs version and diagnostic probes through the App-owned control plane and
records their results. `providers discover --config <config>` runs probes
locally against the specified manifest and emits a JSON report; it does not
contact the running App or change its provider records.

Configured MCP and CLI probes use the registration's working directory and
environment overrides. An absent, empty, or `project` directory selects the
configuration project; a relative directory is based there. Relative
executables and relative or empty PATH entries resolve in the selected launch
directory. Executable and shebang-interpreter checks precede execution.

When several registrations match a provider, discovery selects the first in
this order: enabled MCP registrations, then CLI
registrations, preserving registration order. An unavailable selected launch
is reported directly, not replaced by another installation. PATH and common
installation locations are searched when no registration matches. A symlink's
launch path is retained. Truncated probe output cannot establish success.

These commands execute external version/help/diagnostic code. They do not
open an MCP session, exercise GUI actions, install dependencies, or grant
permissions. Their results establish only the reported probe scope, not full
integration readiness. For non-executing package checks, use
`plugins doctor <id>`; see [Plugin Packages](PluginPackages.md).

## Local client registration

`install` and `uninstall` support `codex`, `claude-code` and `claude-desktop`.
Registration installs only the generated stdio command under `computer-mcp`,
or the name selected with `--name`. It grants no gateway permissions.

App mode registers the running CLI's absolute path and the App Gateway Socket:

```sh
computer-mcp install codex --app --dry-run
computer-mcp install claude-code --app --dry-run
computer-mcp install claude-desktop --app --dry-run
computer-mcp install codex --app
```

Use the embedded CLI at
`/Applications/Computer MCP.app/Contents/Resources/computer-mcp`, or its installed
symlink. `--server-executable` selects a different executable. `--socket` with
`--app` selects a particular App instance; the default is the production App's
Gateway Socket. The App's **Local Clients** page connects, updates and removes
clients with the embedded CLI and socket. It applies the exact plan reviewed.

Standalone mode validates the manifest before planning and registers
`serve stdio --config <absolute-path>`:

```sh
computer-mcp install claude-code --config Examples/computer-mcp.toml --dry-run
```

Exactly one of `--app` and `--config` is required for install. `--client-cli`
selects the Codex or Claude Code executable explicitly; Claude Desktop rejects
it. Otherwise discovery uses the host's executable directories followed by
`~/.local/bin`, independently of inherited `PATH`. `--server-executable` is
available only for install. Removal needs neither a manifest nor an existing
server executable:

```sh
computer-mcp uninstall codex --dry-run
computer-mcp uninstall claude-code --name computer-mcp --dry-run
computer-mcp uninstall claude-desktop --dry-run
```

The states are `unavailable`, `not_registered`, `registered`, `different` and
`unreadable`. Registered means exact command and argument string equality;
a symlink or an old App path is different. Only positively observed absence
means not registered. Unavailable or unreadable clients cannot be changed.
An already registered install, or removal of an absent entry, is a no-op.
Service status JSON includes `uncertain`: it is true when the status read or
the client's version probe ended without a confirmed process exit. In that case,
`state` reports the last observed state.

`--dry-run` prints the displayable schema-1 plan as snake_case JSON:

```json
{
  "schema_version": 1,
  "client": "claude-code",
  "operation": "register",
  "server_name": "computer-mcp",
  "location": {
    "configuration_file": "/home/alex/.claude.json",
    "configuration_variable": "CLAUDE_CONFIG_DIR"
  },
  "state": "different",
  "observed_entry": {
    "type": "stdio",
    "command": "user-server",
    "argument_count": 2,
    "environment_names": ["TOKEN"],
    "header_names": []
  },
  "server": {"executable": "/path/computer-mcp", "arguments": ["bridge", "--client-identity", "local-mcp", "--socket", "/path/gateway.sock"]},
  "actions": [
    {"step": "remove", "command": {"executable": "/path/claude", "arguments": ["mcp", "remove", "--scope", "user", "computer-mcp"]}},
    {"step": "add", "command": {"executable": "/path/claude", "arguments": ["mcp", "add", "--scope", "user", "computer-mcp", "--", "/path/computer-mcp", "bridge", "--client-identity", "local-mcp", "--socket", "/path/gateway.sock"]}}
  ],
  "requires_confirmation": true,
  "warnings": [],
  "applies_after": "Start a new Claude Code session.",
  "fingerprint": "<64 hexadecimal SHA-256 characters>"
}
```

Optional fields are omitted. A bound configuration directory appears as
`configuration_value`; when Claude Code's override was absent, that field is
absent and the child variable stays unset. Desktop actions contain `file`, a
redacted `before` entry summary when present, and `after` with the generated
command for registration. Desktop plans ask you to close the App and other
programs that edit its configuration. A refused plan includes `refusal_code`.

The fingerprint hashes the complete private plan: client, operation, name,
bound location, client executable, exact child environment, observed state and
complete named entry, generated server command, actions, refusal and warnings.
The private entry and recovery payload are never printed. The observed summary
shows only type, command or URL origin, argument count, and environment/header
names. Argument values, URL userinfo/path/query/fragment, environment/header
values and unrelated configuration fields are excluded.

Without `--dry-run`, safe changes apply directly. Replacing or removing a
`different` entry exits 1 with `confirmation_required` and the displayable plan.
Review a dry run, then repeat the same command with `--expect <fingerprint>`.
Any entry change causes `changed_since_preview`. Apply takes a per-user writer
lock and rechecks the bound location before writing.

| Client | Reads | Writes | Takes effect |
| --- | --- | --- | --- |
| Codex | `mcp get <name> --json` with bound `CODEX_HOME` (default `~/.codex`) | `mcp add <name> -- <command>` or `mcp remove <name>` | New session |
| Claude Code | Only the named entry in `$CLAUDE_CONFIG_DIR/.claude.json`, or `~/.claude.json` | CLI `mcp remove/add --scope user`; replacement recovery uses private `add-json` only while absent | New session |
| Claude Desktop | Named entry in `~/Library/Application Support/Claude/claude_desktop_config.json` | Same-directory atomic rename preserving other fields and existing mode; new files use `0600` and require an existing support directory | Reopen App |

Claude Code replacement requires a restorable stdio entry containing only
`type`, `command`, `args`, `env`, or HTTP/SSE with only `type`, `url`, `headers`.
An absent `type` implies stdio; a present value must be `"stdio"`, `"http"` or
`"sse"`. The complete serialized recovery invocation must fit the runtime
`ARG_MAX`, including the child environment and argument/environment pointers,
with a 2 KiB safety margin. Otherwise replacement is refused as
`unsupported_entry` before planning removal.
A failed step with confirmed process exit is reconciled against the file;
recovery never removes another writer's entry. Desktop rejects symbolic links,
nonregular files, malformed/nonobject JSON and a running Desktop App. Its final
check compares bytes, inode, mode and size. Other client writers remain subject
to their own CLI protections; an existing Desktop file can still be overwritten
by a writer racing after the final check.

Registration processes receive exactly `HOME`, `USER`, `LOGNAME`, `TMPDIR`,
`LANG`, the bound configuration variable when present, and a `PATH` beginning
with the client executable's directory followed by host search directories and
`~/.local/bin`. Processes have a 30-second deadline and a 1 MiB limit per output
stream. On timeout the process group receives SIGKILL and its direct child is
reaped before reconciliation. Failure to confirm exit within two seconds
returns `uncertain` and runs no later step. Raw client stdout/stderr are private.
An unconfirmed probe or read takes precedence over fingerprint comparison in
apply and the CLI's `--expect` check. Its result names the step and the last
observed state; apply retains the reviewed observation when its recheck is
unconfirmed.

Exit codes: **0** for a successful preview/apply or no-op, **1** for refusal or
failure, **2** for an uncertain process outcome, **64** for invalid CLI options.
Apply JSON includes `outcome`, `steps` (step, outcome, optional exit_code),
`final_state`, optional redacted `final_entry` and `error_code`, and
`applies_after`. Optional `recovery` reports the reconciled state after a Claude
Code replacement removed the original entry, failed to install the planned entry
and attempted recovery: `restored` when the confirmed read equals the original
private entry, or `not_restored` when it confirms a different entry or absence.
This comparison is independent of the restore process's exit status, including
a timeout with confirmed exit. It exposes no entry contents and is omitted in
every other case, including unreadable reconciliation and uncertain outcomes.
Stable error codes are `changed_since_preview`,
`confirmation_required`, `unsupported_entry`, `client_running`, `unavailable`,
`unreadable`, `writer_busy`, `write_failed`, `invalid_input`,
`invalid_server_executable`, `support_directory_missing`, `process_failed`,
and `uncertain`.

## Project registration repair

`project add` resolves symlinks and is idempotent for an existing canonical
root. `project repair <id> <path>` renews folder access or binds an existing
project to a selected folder. It preserves the canonical ID, creation time,
aliases and profile grants; the display name stays unchanged unless supplied.
The selected folder receives those existing permissions. A folder registered to
another canonical project is rejected. The App exposes the same operation
through each project's Repair action and native folder chooser.

Repair advances affected profile authorization, including wildcard grants, and
reconciles requests, consent and execution authority against the new path identity.
New calls use the selected folder after candidate validation; old-owner calls
still require their original folder identity and current access. Failure or
concurrent configuration changes preserve the previous registration.

To repair older duplicates, first preview:

```sh
computer-mcp project deduplicate [--control-socket <control-socket>]
```

Review canonical ids, aliases, profile changes, and metadata conflicts, then
apply the unchanged plan with its digest. `--allow-metadata-conflicts` is an
explicit choice to keep the oldest registration metadata. The operation never
deletes the project directory; retired ids remain aliases for historical
references.

Removal and deduplication commit project records, affected profile grants, and
permission reconciliation together. A failed commit leaves them unchanged. Each
affected profile receives one new authorization revision; historical audit records retain their original state. Running work is reconciled
against the changed authority. Concurrent
configuration changes invalidate prepared project changes and require a retry.

The owner commands for adding, repairing, removing and deduplicating projects prepare the
new runtime configuration before committing. Connected clients stay connected;
new calls use the published configuration while existing work keeps its original
runtime. A failed candidate leaves prior registration and routing intact. Removing
a project revokes access to its old scope and reconciles affected executions.

## Host permission commands

`project access` sets an explicit project permission for one profile. `ask`
removes that project entry, so the profile wildcard applies when present and
otherwise access is requestable. `deny` overrides a wildcard and prevents
requests; `read` and `write` grant the selected level. Capture the profile and
permission revisions from `profile show`; stale edits fail without retry.

`profile permissions --file <grant.json> --expected-permission-revision <revision>`
replaces one canonical profile grant. Save the JSON object returned by
`profile show`, retain its `id` and `authorization_revision`, edit its permission
and setting fields, and submit the `permission_revision` from that same response.
The host compares both revisions; stale edits fail without rebasing.

Every `profile` and `permissions` subcommand accepts `--control-socket <path>`
for an isolated owner-only App instance. Omitting it selects the production App.
Profile permission tables and TOML values are documented in [Configuration](Config.md).
Full access is independent of permissions and still requires local owner
consent. Program launches require an enforceable execution context; Shell also
requires `policy.shell_enabled`.

Edits update the shared profile, invalidate stale consent and reconcile affected
requests, running work and retained-result access. Switching the active profile
selects subsequent admissions; established connections keep their verified binding.

Use `permissions requests` to inspect `{revision, epoch, suspended, unconfirmed_profile_ids, profiles, sources, requests}`.
Each request entry contains its `request`, `profile_id` and `always_is_shared`.
Managed source identity, state and diagnostics explain effective limits. The App’s
Privacy & Security page presents requests and offers Only this time, Always and
Don’t Allow. Project registration requests offer Allow and Don’t Allow.
Always changes the profile for all clients sharing it. Requests expire after one day.

Answer the exact reviewed request locally:

```sh
computer-mcp permissions answer <request-uuid> --answer only_this_time --expected-revision <revision>
```

Other answers are `always` and `deny`. Project registration requests accept only
`always` (the App’s **Allow**) or `deny` (**Don’t Allow**). Answering does not
dispatch the operation.
The original client retries its exact call with the returned request identity;
changed arguments, route, subject or expired authority cannot reuse the answer.
Explicit denies and managed failures do not become grant prompts.

After a database restore or epoch recovery, saved profiles remain inactive until
local owner review. Read `permissions requests`, review every returned profile
including wildcard grants, custom network hosts and allowed callers,
and save the complete `profiles` array as JSON. The App offers the same explicit
review from Privacy & Security. Confirm that captured snapshot with:

```sh
computer-mcp permissions confirm-authority --epoch <uuid> --expected-permission-revision <revision> --profiles-file reviewed-profiles.json
```

The epoch, permission revision, every profile ID and every profile authorization
revision must match. Missing profiles and stale reviews fail; the command does
not reload or retry the review. Confirmation activates the reviewed saved
profiles for the current epoch. Existing pending and one-time authority is not
replayed. The standalone HTTP owner's private socket exposes the same requests,
answer and confirmation contracts when selected with `--control-socket`.

## App-owned operation

`plugins list/show/register/configure/enable/disable/select/remove` manage local
development registrations and host-owned plugin settings through this same
control plane. Mutations require the `state.revision` returned by list/show.
They preflight configuration conflicts and do not interrupt connected Gateway
clients. See [Plugin Packages](PluginPackages.md#management-cli) for source
selection, exact settings fields, diagnostics, and isolated control sockets.

`plugins doctor <id>` checks the selected package, including disabled
contributions, through the same read-only use case as the App's **Check package**
action. JSON includes the configuration revision, checked time, dependencies,
per-check results, `scope` and `notChecked`. Exit 1 indicates a failed check or
control error; exit 0 can include explicitly unverified checks. It does not
enable contributions, execute probes, connect to servers, install dependencies,
prompt for permissions or change settings. File checks do not prove working
runtime health. See [Explicit Package Checks](PluginPackages.md#explicit-package-checks).

`plugins install <archive> --id <id> --version <version> --sha256 <digest>`
installs or updates a local package through the App's bounded worker.
`plugins uninstall <installation-id>` revokes one artifact and cleans only its
owned files; `plugins recover` retries pending owned-file cleanup. All three
require `--expected-revision`. Successful JSON may include cleanup `issues`;
runtime failures return structured errors and nonzero status. Previous versions
remain selectable for rollback. Neither archive installation nor digest checking
establishes official publisher provenance or installs external dependencies.

`plugins search [query] --kind mcp|cli|skills --page <number> --refresh`
reads the official static plugin catalog through the same persistent cache as
the App. It returns JSON metadata, not an installation or a permission grant.
Filtering precedes local pagination; follow `next_page` when present. The `catalog`
object reports generation, validation time and stale status. A failed refresh
returns a saved valid snapshot with issues; without one, runtime failures return a
JSON `error` object and a nonzero exit status. Argument parsing
errors use the standard CLI usage diagnostics. See
[Official Search](PluginPackages.md#official-search) for provenance, caching,
network limits, and failure behavior.

`plugins artifacts <owner/repository> --repository-id <id> [--tag <tag>]`
selects catalog release archives locally, defaulting to the latest compatible stable
release. It also returns recorded versions, withdrawal status and prerequisites.
Use the repository name and numeric identity from search, and follow `next_page`
for additional local asset pages. Withdrawn/incompatible releases expose no
installable archives. Save one complete `artifacts` entry as a JSON file;
`plugins install-release <selection.json> --expected-revision <revision>`
revalidates that selection, downloads its bytes and installs it through the
same App-owned transaction. The selection file is bounded to 256 KiB. New
plugins remain disabled, and updates retain settings and older versions.
Runtime and selection-file failures return JSON errors with a nonzero exit
status. Metadata, downloads and archive checks have separate bounded deadlines;
connection loss does not prove rollback. Read list/show before retrying a write.

`app`, `project`, `profile`, `tunnel`, and `tools` use the App control plane.
If the App is not running, the CLI fails with actionable startup guidance; it
does not silently create another database or gateway.

`config import` is two phase. The first invocation validates the candidate,
shows a secret-free diff, and returns the current digest. `--apply` requires
that digest so a concurrent App edit cannot be overwritten. Apply never starts
a stopped transport. It prepares candidate runtimes, commits the manifest and
resolved state, then publishes routing while keeping current connections and
old work. Failed candidates or conflicting edits leave the prior admitted state
active. Manifest rollback uses the same candidate and publication checks.

Project, profile, manifest, gateway, and Tunnel lifecycle writes all use the
same lifecycle-aware operations as the App. A local CLI call therefore performs
the same validation, publication, and lifecycle behavior as the corresponding
UI action. Explicit gateway restart remains a separate operation.

The owner-only control CLI is deliberately not registered as a remotely
executable `cli.exec` provider. Doing so would let a remote caller inherit the
local-admin control-socket identity. Remote callers may inspect only projects
already granted to their profile; adding an authorization root remains a local
App or CLI operation. Computer Use rejects Accessibility actions aimed at the
Computer MCP host process rather than using its UI as an administration path.

OpenAI and Cloudflare commands are distinct namespaces and cannot select a
transport from ambient arguments. `doctor` is read-only and redacts secrets.
New OpenAI API keys and Cloudflare named-tunnel tokens are accepted only from
standard input through `--api-key-stdin` or `--tunnel-token-stdin`; the CLI has
no option that places either credential in argv. Updating a configuration
without either flag preserves its existing Keychain secret.

`tunnel cloudflare` manages local profiles for remotely managed named tunnels.
Supply `--local-port`, `--metrics-port` and `--cloudflared-path` on each save
to retain nondefault values. Use `--regenerate-access-token` to rotate the
client credential. Protect the save result, which includes any newly generated
token. Removing a local profile leaves the Cloudflare tunnel and DNS in place.

## `bridge`

`bridge` translates line-delimited MCP stdio to the App's private gateway
socket:

```sh
computer-mcp bridge
```

The App supplies private credential/profile options to its owned Secure MCP
Tunnel process. Local clients use the local-MCP identity. The command does not
load TOML or start a second control plane.

App-owned `tools call` requests retain their execution owner across CLI process
exits and subsequent calls. Background handles continue through the same owner
after configuration changes. The owner control service works while the gateway
listener is stopped; stopping or restarting that listener does not cancel local
administration work. Stopping the owner control service or exiting the App joins
its owned processes and clears its retained results. Each continuation still
requires current project access and permission-ledger authority.

## Explicit standalone mode

Standalone development requires `--config`:

```sh
computer-mcp serve stdio --config Examples/computer-mcp.toml
COMPUTER_MCP_HTTP_ACCESS_TOKEN=<development-only-value> \
  computer-mcp serve http --config Examples/computer-mcp.toml

computer-mcp tools list --config Examples/computer-mcp.toml [--control-socket <control-socket>]
computer-mcp tools inspect project.info --config Examples/computer-mcp.toml [--control-socket <control-socket>]
```

Standalone mode uses in-process state and TOML paths. It does not use App
bookmarks, the App database, or App Keychain transport credentials. An explicit
`--database <path>` preserves gateway state and uses a durable Darwin Keychain
authorization watermark plus a writer lock outside the database tree. The
namespace follows the database’s canonical logical location, so replacing its
bytes retains rollback protection and separate locations have separate authority.
A raw native executable uses the login Keychain; a provisioned App distribution
uses its access group. An inaccessible Keychain fails without a memory fallback.
The optional database may be used for a Validation Run; omitting it keeps the database in memory. Never point this
option at the App database or run standalone mode as a second service owner.

Standalone `tools list`, `tools inspect`, and `tools call` close their owned
Gateway connections before returning, including when an operation fails.
`tools call` prints the tool's JSON result and exits with status 1 when
`isError` is true, in both standalone and App-owned modes. An unknown tool
passed to `tools inspect` is a command validation error (exit status 64).
An unsuccessful call does not authorize an automatic retry of a write.

## Computer MCP Validation Suite

Validation tooling is intentionally absent from the root package. From the
repository root:

```sh
/usr/bin/swift run --package-path Tools/Validation \
  computer-mcp-validate test-case validate
/usr/bin/swift run --package-path Tools/Validation \
  computer-mcp-validate test-case list
/usr/bin/swift run --package-path Tools/Validation \
  computer-mcp-validate runbook generate --output validation-runbook.md
```

There is no pass-entry command. PASS is derived only from a verified Validation
Evidence Bundle with complete transport, request, audit, and independent result
correlations.

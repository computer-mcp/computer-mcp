# Plugin Packages

A Plugin is an independently owned repository and distribution package. Its
root `computer-mcp-plugin.toml` describes a nonempty combination of MCP, CLI,
and Skills contributions. A declaration-only package needs neither
`Package.swift` nor an executable. An adapter or helper belongs to the package
that supplies its implementation.

This reference describes package declarations, host-owned source selection and
settings, and the gateway's internal composition contract. Parsing a declaration
does not establish publisher trust, artifact integrity, or user authorization.

## Identity and Compatibility

| Field | Meaning |
| --- | --- |
| `id` | Stable package identity |
| `name` | Nonempty display name |
| `version` | Semantic release version, including optional prerelease/build identifiers |
| `plugin_api` | Required positive integer identifying the manifest schema and runtime contract; this host supports `1...1` |
| `description` | Optional package description |
| `repository` | Optional HTTPS repository URL; a claim, not verified provenance |
| `compatibility.minimum_host` | Inclusive minimum host release |
| `compatibility.maximum_host` | Exclusive maximum host release |
| `compatibility.platforms` | Nonempty unique subset of the supported platforms (`macos`); omitted means `macos` |
| `compatibility.architectures` | Optional unique subset of `arm64` and `x86_64`; omitted or empty permits both |
| `compatibility.artifacts` | Optional named archive targets |

Package, dependency, and contribution IDs contain lowercase ASCII letters,
digits, hyphens, or underscores, start with a letter or digit, and are at most
128 bytes. Contribution IDs are unique across all three kinds within a package;
dependency IDs have their own namespace. There are at most 1024 contributions.
Compatibility compares semantic precedence; build metadata does not change it.

A release can declare separate archive targets in the same tagged manifest; see
the [combined declaration example](#combined-declaration-example).

Each target must fit within the release-wide platform and architecture constraints.
Names identify one ZIP/TAR archive, are unique ignoring case, and match the selected
release asset exactly. At most 100 declarations are permitted. Every declared
archive must be published, and every published installable archive must be declared
when the list is present. All archives contain the exact same root manifest bytes
as the tag. Targets are declarations; they do not establish binary validity or
execution permission. Every field and runtime behavior belongs to the declared
`plugin_api`. API 1 includes the accepted
[Coding Harness contract](../Decisions/CodingHarness.md#plugins); the
[Plugin API decision](../Decisions/PluginAPI.md#plugin_api) defines versioning.
Host release bounds constrain releases within that API, such as requiring a host fix.

Without an artifact list, every archive inherits the release target. Local installation retains a declared archive's filename; renaming
it does not choose another target. The installation record preserves the selected
name, and activation and diagnostics recheck its target. Bundled distribution
checks the selected archive against every requested App architecture.

### Compatibility refusals

`computer-mcp build-info` reports the host's `plugin_api.minimum` and
`plugin_api.maximum`. Compatibility produces one structured refusal, in this order:

| Condition | Error code | Action |
| --- | --- | --- |
| Plugin API above the host range | `plugin.host_update_required` | Update Computer MCP |
| Plugin API below the host range | `plugin.plugin_update_required` | Update the plugin |
| Platform, architecture or selected artifact does not target this Mac | `plugin.platform_unsupported` | Use a package built for this Mac |
| Host below `minimum_host` | `plugin.host_update_required` | Update Computer MCP |
| Host at or above `maximum_host` | `plugin.plugin_update_required` | Update the plugin |

The refusal JSON carries `plugin_id`, `version`, `reason` and `requirement`. The requirement
records the declared API and supported range, the declared platform and artifact
targets and this host's platform/architecture, or the declared host range and
current host version. Its message names the action. Archive preparation,
installation, bundled collection, release verification, catalog issues, resolution
diagnostics, store issues and doctor checks retain that same value. Control and
CLI errors include it as `error.refusal`; audit JSON retains it in `error_details`.
The App's plugin models expose it alongside message text. See the accepted
[Plugin API decision](../Decisions/PluginAPI.md) for rationale.

## Executables and External Dependencies

An `executable` has exactly one of three fields:

- `path`: a normalized package-relative path to a package-owned executable.
- `platform_paths`: a map from each declared platform to its package-relative
  executable, such as `{ macos = "bin/adapter" }`.
- `dependency`: the ID of a declared, user/vendor-owned external dependency.

A `platform_paths` map covers exactly `compatibility.platforms` (default
`macos`). Keys use the same supported platform set as compatibility declarations.
Every value must be a normalized relative path.
Package loading and executable inspection select the current host platform's
path. An archive must contain that selected executable.
A missing selected file is an error; the host never tries another platform or
adds an executable suffix. CLI Tree helpers follow the same selection rule.
The field is part of plugin API `1`.

Each `[[dependencies]]` entry has `id`, ordered executable base names in
`commands`, optional ordered `applications` locators, human-readable
`instructions`, and an optional HTTPS `documentation` URL. At least one command
or application locator is required. Each application locator has
`bundle_identifier` and an `executable` path relative to the application bundle
root, such as `Contents/MacOS/vendor`. Paths are normalized and may not escape
the bundle through symlinks. There are at most 32 distinct application locators
per dependency. Instructions are text, not installation commands executed
by the loader. Loading a package does not search for, install, update, copy, or
run an external executable. Missing external executables do not make the
immutable declaration malformed.

Resolution uses an explicit host binding first, then ordered command names in
the host search path, then application locators. macOS chooses the installed
application for a bundle identifier; the host verifies that identifier and path
containment before inspecting the selected executable. It neither launches the
application nor recursively scans installation directories. A selected program
with a missing interpreter, missing executable or execution-access failure stays
selected for diagnostics; the host does not silently choose another installation.
When macOS cannot locate a vendor installation, use an explicit host binding.
Bundle identity is discovery metadata, not signature or publisher verification.

Enabled contribution resolution checks package-owned and externally bound
executables with the same non-executing inspection used by `cli.status` and
`mcp.servers.status`. It checks regular-file type, execution access and a bounded
script header, then resolves script interpreters against the child working
directory and environment. An explicit binding is retained on failure; it does
not silently switch to another installation. A known executable failure omits
the affected contribution and reports `dependencyUnavailable` or
`executableUnavailable`. Independent Skills remain available.

Plain `/usr/bin/env command` and unquoted, unescaped `env -S command` forms can
be inspected. When `command` is declared in a dependency's `commands`, its
resolved host binding is also the launch interpreter: the host invokes that
absolute executable with the interpreter options, script path and contribution
arguments. This applies to stdio MCP, registered CLI calls and CLI Tree helpers,
discovery and compatibility checks. The child PATH is unchanged. Invalid bindings
stay selected and do not fall back to another interpreter; conflicting bindings
for one command name are configuration errors. Fixed shebang paths retain their
declared interpreter. Environment assignments, other env options and complex split
strings, unreadable headers and unsupported header encodings report
`executableUnverified`; uncertainty alone does not suppress a registration.
The App's registration diagnostics and management CLI's list/show
responses include the executable and interpreter inspection. Neither resolution
nor those read operations executes a plugin, installs a runtime or prompts for
system permissions. File checks do not establish binary compatibility,
signatures, protocol health or the caller's authority to perform an action.

### Explicit Package Checks

Use **Check package** in the App or `computer-mcp plugins doctor <id>` to inspect
an identity from `plugins list`, including disabled packages and contributions.
This reads the selected source, revalidates its declaration identity and package
paths, checks declared host compatibility, and inspects every declared external
dependency and MCP/CLI executable or tree helper. Checks use the same source
selection, dependency bindings and executable inspection as activation. A broken
selected source is reported; it does not silently switch to bundled fallback.

The JSON report includes `pluginID`, `revision`, `checkedAt`, `enabled`, `source`,
`version`, `dependencies`, `checks`, `status`, `scope`, and `notChecked`. Each
dependency retains its declaration and reports an executable path, if resolved,
and `resolutionSource`: `host_override`, `path`, `application_bundle`, or
`unresolved`. Executable
checks identify their contribution/dependency and child working directory, with
the file/interpreter observation. Human setup instructions are stored once in
the dependency declaration, shared by all checks referencing that ID. Skill checks
validate the declared directory, not the correctness of its guidance or scripts.

The current scope is `configuration_and_files`. Aggregate `status` is `failed`
when any check fails, otherwise `unverified` when an observation is inconclusive,
otherwise `passed`. Read `notChecked` even after a passing report: runtime
version, binary compatibility, connections and system permissions are not
verified by these checks. No contribution, version probe, connection, installer
or permission prompt is started. Source selection, grants, enabled state and the
settings revision are unchanged; the owner control plane retains its normal
audit record.

The CLI returns the report as JSON, with exit status 1 for failed checks and 0
for passed or explicitly unverified observations. Control failures return the
normal JSON `error` object and exit status 1; parsing errors use CLI usage
diagnostics. The App keeps the previous dated observation visible if a refresh
fails, shows the failure, and cancels the read when the sheet closes.

## Permissions and sandbox declarations

This section defines the accepted API 1 declaration contract. Declarations are
requests for owner review, not grants, signatures or proof that a provider can
run. Installation alone grants nothing. The reviewed identity includes these
declarations and the MCP requirement map.

### Permission entries

Each `[[permissions]]` has exactly `id`, `access`, `purpose`, and, for Files and
Folders only, `category`. Purposes are nonempty text after trimming whitespace,
contain no NUL, and describe the use shown to the owner. IDs are the following
permission names, not package IDs or Swift enum case names:

| `id` | `access` | Additional field / owner selection |
| --- | --- | --- |
| `project` | `read`, `write` | Owner selects registered projects at enablement |
| `plugin` | `use` | Owner selects plugin identities at enablement |
| `mcp-server` | `read`, `all` | Owner selects directly registered server identities at enablement |
| `files-and-folders` | `read` | Required `category`: `desktop`, `documents`, `downloads`, `icloud-drive`, `network-volumes`, `removable-volumes` |
| `screen`, `desktop-control`, `local-network`, `machine`, `unified-logs`, `skills` | `allow` | No object or category field |

`allow` maps to the permission model's `access` value; `machine` maps to Machine
information. Project write includes read, and MCP server all includes read.
Duplicate IDs are invalid, except distinct Files and Folders categories. A
package cannot encode object selections, `*`, denials or grants in an entry.
Those are host-owned decisions, not portable package declarations.

For Project, Plugin and MCP server selections, the owner may explicitly choose
`*`: every object without its own entry, including objects registered later.
It is never the target of an invocation. An explicit object entry wins over
`*`, including a narrower value or `deny`. Files and Folders has no wildcard.
An explicit denial produces no permission request and cannot be undone by a
package update, a sandbox exception or a project override. Managed limits cap
both object-specific and wildcard grants.

Enablement commits the selected declaration digest, objects, permissions,
settings and any Full access consent against current authority revisions.
The declaration digest covers exactly the canonical form of `[[permissions]]`,
`[sandbox]` and the contribution requirement declarations. The
`host_service_contract` protocol marker is not authority and is excluded.
An update that widens any declaration, including adding a requested permission,
waits for the owner; the previous approval stays in force for the previous
declarations. An update that only narrows declarations takes effect immediately
and is shown to the owner. A purpose-only change keeps the approval and shows
the new purpose to the owner because it changes no authority. An update that
changes no declaration keeps the approval. A changed package cannot use the
previous approval for wider authority.

Update classes follow the authority flowing through the plugin. Increasing the
plugin's own permission or sandbox requests is widening; reducing them is
narrowing. Caller requirement declarations have the opposite ordering:
lowering or removing a requirement admits less-privileged callers and is
widening; raising or adding a requirement is narrowing. Moving a tool from
declared to undeclared is narrowing because the conservative undeclared rule
applies. Moving from undeclared to declared is widening unless the declared set
equals the complete conservative set. These comparisons use the resolved
default and per-tool overrides. An update containing any widening part waits
as a whole; the previous approval and requirement projection remain in force.
Narrowing applies immediately and is shown to the owner. Purpose-only changes
keep the approval and show the new purposes.
Declining a declaration does not create its grant. Partial grants remain visible
and operations needing the missing authority are refused through the ordinary
permission-request rules.

### Sandbox fields

`[sandbox]` accepts only `network`, `purpose`, `read_exceptions`, and
`full_access`. Omission means sandbox execution, network `none` and no read
exceptions. `full_access` defaults to false.

| Field | Syntax and meaning |
| --- | --- |
| `network` | `"none"`, `"trusted"`, `"full"`, or `{ level = "custom", hosts = ["api.example.com"], include_trusted = false }` |
| `purpose` | Required nonempty purpose for an explicitly declared `network` or `full_access = true`; invalid when neither is present |
| `read_exceptions` | Array of `{ path = "~/.example/config.json", purpose = "Why this configuration must be read." }`; each entry names a file or directory relative to the user's home and has its own required purpose |
| `full_access` | Boolean request for execution without the sandbox; true requires local owner consent at enablement |

The network syntax is the same as the project's network setting. A custom table
requires all three keys and rejects other keys. Host rules use the host's
`NetworkHost` normalization: DNS names, IP literals, or `*.example.com` for
subdomains only, not the apex. URLs, ports, paths, a bare `*`, malformed hosts
and duplicate canonical rules are invalid. `include_trusted` explicitly controls
union with the host-maintained trusted list. Network full permits any internet
host through the egress proxy; it is not Full access. Local destinations still
need Local network, and loopback remains restricted to the host's proxy.

Read-exception declarations use `~/` followed by one or more normalized path
components, naming either a file or a directory. Absolute paths, other relative
forms, empty components, trailing slash, `.` or `..`, NUL, environment variables
and globs are invalid. `~` and `~other-user/…` are not accepted. The `~/` prefix
is a host-resolved home reference, not shell expansion.

At enablement the host resolves the declaration against the current user's
home, independently of the plugin's container HOME, and canonicalizes it,
resolving symlinks and filesystem casing. The owner reviews the resolved
canonical path and may replace it with another location they choose; a
replacement is displayed as owner-chosen. Approval stores the declared
home-relative path, the approved canonical path, its identity evidence and
the revision. A target that does not exist is individually unavailable and is
shown to the owner; enablement may proceed without that exception. If the path
appears later, the exception needs review before it can apply. An unverifiable
target cannot be approved.
Duplicate canonical targets are rejected. The approved file, or directory and
its descendants, is read-only; symlink traversal never expands that boundary.
Paths in examples are illustrative declarations, not host defaults.

At every launch the host re-resolves the effective location: the declared path
against the current user's home unless the owner selected a replacement, in
which case that chosen location is re-resolved. The declared path remains in
the approval even when replaced. If the canonical target or its identity
differs from the approval, including a retargeted symlink or replaced path,
the exception is not applied and the plugin needs review again. A launch never
silently adopts a different target or falls back to another location.

The approved canonical location, including an owner-chosen replacement, must
lie in a user-data area denied by the default configuration. An exception
reopens only that default denial. It cannot reopen host data or credentials,
another principal's container, an explicit owner/managed denial, or a project's permission boundary;
it grants no writes, project access or Files and Folders permission. The owner
reviews the actual canonical location and purpose, within policy limits.

`full_access = true` cannot coexist with `network` or `read_exceptions`, even
`network = "none"` or an empty exception array. Those settings would imply a
sandbox boundary that does not apply. Full access does not grant Project,
Screen or other permissions, does not include Full Disk Access, and does not
inherit the App's privacy responsibility. Permission declarations still apply.
Every unknown key, wrong type, missing purpose or incompatible combination
invalidates the manifest; the total manifest remains bounded to 1 MiB.

Approved settings become plugin defaults across granted projects. Owner
per-source-project overrides replace the selected setting, then managed,
owner and project limits constrain it; omitted overrides inherit the default.
A read exception never cancels a denial. Worktrees inherit the source's
resolved settings. Changes are revision-bound and invalidate dependent running
authority rather than silently updating an existing process.

### Provider containers and discovery

Ordinary executions use worktree-owned home, cache and temporary directories.
Each provider principal (a plugin package or directly registered local server)
has one persistent host-provisioned private container. Its processes use it
for HOME, cache and state, shared across its projects and delegating clients,
plus a per-execution temporary directory. Host tools and sandboxed programs of
other principals cannot read or write it. Full access programs run as the user outside that guarantee; the
owner consents to that scope at enablement and sees it when granting Plugin use.
Container contents never establish permissions or operation ownership.
Projectless discovery uses the defaults and network level, writes only the
container and private scratch, and borrows no project authority. Even a Full access
provider must satisfy this discovery boundary or report an explicit failure.

### Complete declaration examples

This sandboxed package requests one project, an existing configuration file and
a configuration directory. Both declarations resolve from the current user's
home for owner review. Its network list is independent of Project permission:

```toml
id = "example-agent"
name = "Example Agent"
version = "0.1.0"
plugin_api = 1

[[permissions]]
id = "project"
access = "write"
purpose = "Edit and test the project selected by the owner."

[sandbox]
network = { level = "custom", hosts = ["api.example.com"], include_trusted = false }
purpose = "Contact the model service."
read_exceptions = [
  { path = "~/.example-agent/config.json", purpose = "Read the service configuration." },
  { path = "~/Library/Application Support/Example Agent", purpose = "Read the existing vendor configuration directory." }
]

[[dependencies]]
id = "vendor"
commands = ["example-agent"]
instructions = "Install the vendor executable separately."

[[mcp]]
id = "agent"
transport = "stdio"
executable = { dependency = "vendor" }
requirements = { project = "write" }
tool_requirements = { status = { project = "read", permissions = ["machine"] } }
```

A valid Full access request retains its separate permission declarations:

```toml
id = "example-native"
name = "Example Native"
version = "0.1.0"
plugin_api = 1

[[permissions]]
id = "project"
access = "write"
purpose = "Run the selected project's native commands."

[sandbox]
full_access = true
purpose = "The native command needs user-authorized writes outside its container."

[[dependencies]]
id = "vendor"
commands = ["example-native"]
instructions = "Install the native command separately."

[[cli]]
id = "commands"
executable = { dependency = "vendor" }
```

This complete package is invalid: a permission purpose cannot be omitted.

```toml
id = "invalid-purpose"
name = "Invalid Purpose"
version = "0.1.0"
plugin_api = 1

[[permissions]]
id = "screen"
access = "allow"

[[skills]]
id = "guide"
path = "skills"
```

This complete package is invalid: Full access and sandbox network settings
cannot be combined, regardless of the network level.

```toml
id = "invalid-mode"
name = "Invalid Mode"
version = "0.1.0"
plugin_api = 1

[sandbox]
full_access = true
network = "none"
purpose = "Run the native integration."

[[skills]]
id = "guide"
path = "skills"
```

This complete package is invalid: read-exception declarations must be
home-relative, not absolute paths.

```toml
id = "invalid-path"
name = "Invalid Path"
version = "0.1.0"
plugin_api = 1

[sandbox]
read_exceptions = [{ path = "/Library/Application Support/Example Agent", purpose = "Read existing configuration." }]

[[skills]]
id = "guide"
path = "skills"
```

Other invalid declarations include `access = "all"` for Project, `access =
"read"` for Screen, an unknown Files and Folders category, a duplicate permission,
`objects = ["*"]` in a permission entry, an exception without its own purpose,
and a custom network table without `include_trusted`.

Invalid read-exception paths also include `.example/config.json` (no `~/`
prefix), `$HOME/.example` (environment variable), `~/../shared` (parent
traversal), `~/.example/*` (glob), and `~other-user/.example` (another home).
A syntactically valid declaration still needs owner review: resolution into
host data, credentials or an explicitly denied location cannot be approved.

## Contributions

### MCP

Each `[[mcp]]` has an `id` and `transport`. Stdio requires `executable` and may
include `args` and a package-relative `cwd`; HTTP requires `url` and rejects
process fields. Transport names use the host's existing `stdio`,
`streamable_http`, `http`, and `sse` values. URLs require HTTP(S), a host, and no
embedded user/password or fragment. A `prefix` can recommend tool names, and
`capabilities` declares a unique subset of `tools`, `resources`, `prompts`, and
`events` (default: `tools`). Neither field grants caller access.

The manifest does not copy MCP tool schemas. Tool selection, risk assignments,
environment/secret bindings, and exposure decisions belong to the host;
`allow_any_tool`, `allowed_tools`, `tool_risks`, and `env` are not manifest fields.

### MCP requirements

Each `[[mcp]]` may declare `requirements`, the contribution-wide default, and
`tool_requirements`, a table keyed by exact downstream tool name. Names are
case-sensitive and are matched before host prefixes or forwarding aliases.
A per-tool entry replaces the entire manifest default for that tool; it does
not merge individual fields. The host's minimum effects are always added.

A requirement value has exactly these fields:

| Field | Values / permission-model projection |
| --- | --- |
| `project` | Required: `"none"`, `"read"`, `"write"`; maps to `ToolRequirement.Access.none`, `.read`, `.projectWrite` |
| `permissions` | Optional unique array, default `[]`: `screen`, `desktop-control`, `local-network`, `machine`, `unified-logs`, `skills`; each maps to its `ToolRequirement.Privacy` permission with value `.access` |
| `files_and_folders` | Optional unique array, default `[]`, of the six category names above; each maps to `.filesAndFolders(category)` with value `.read` |

`sourceProjectWrite` is selected by host lifecycle effects, not a way for a
manifest to write a source checkout. `requiresFullAccess`, execution ownership,
path selectors, target forwarding and contribution provenance remain host-owned
`ToolRequirement` inputs; they cannot be disabled in this table. In particular,
remote execution still needs Full access. Declared Project requirements resolve the
actual selected project and inherited source authority; Files and Folders
requirements name categories, not arbitrary path grants. Host path resolution
and forwarded-target checks still apply. A tool naming a project additionally
needs the host's named-project access, even if its manifest says `"none"`.

All requirement sets are conjunctive. Project write satisfies Project read;
a privacy permission or Plugin use does not satisfy either. Permissions the
provider needs are requested separately with `[[permissions]]`; requirement
maps describe what the caller needs and never grant the provider authority.
Every call requires Plugin use for the verified package plus the resolved tool
requirements, and checks the provider's own authority. This applies to direct,
re-exported, generated and forwarded routes and their continuations. Directly
registered servers retain MCP server read/all admission, independently of this
package declaration format.

An explicit default covers every tool without an override. With no default,
an exact override covers only its named tool; every other discovered tool is
**undeclared**. An undeclared tool requires every permission the plugin principal
holds, at its effective level and for its concrete targets, except Machine
information and Skills. The set is not limited to the call's project or inferred
reachability. Plugin use of the called plugin is required in addition and cannot
stand in for any permission in that set. If the host cannot resolve the complete
set safely, it refuses the call. A `*` grant the plugin holds is a target
covering every object, including objects registered later, so the caller needs
`*` at the same level or higher, and also each of the plugin's explicit grants
that exceeds its `*` level. The plugin's explicit `deny` entries require nothing.
Changing provider grants changes this
conservative requirement set. An explicit
`{ project = "none" }` is a declared empty set, still subject to additive host
effects; omission is not an empty set. Runtime schemas and effect metadata
cannot supply or lower manifest requirements. A changed reviewed digest
invalidates the cached requirement projection.

For example, suppose `example-auditor` holds Project write for `alpha`, Project
read for `beta`, Plugin use for `formatter`, MCP server all for `build`, Downloads
read and Screen, plus the default Machine information and Skills permissions.
Calling its undeclared `inspect` tool in `alpha` requires the caller to hold
every one of those grants at those levels and targets, except the two defaults,
plus Plugin use for `example-auditor`. A caller lacking access to `beta`,
`formatter` or `build` is refused even if `inspect` advertises itself as read-only.

This complete valid package declares the conjunction of Screen, Desktop control
and a category read for one tool, with a read-only override for another:

```toml
id = "example-observer"
name = "Example Observer"
version = "0.1.0"
plugin_api = 1

[[permissions]]
id = "screen"
access = "allow"
purpose = "Observe the owner's desktop."

[[permissions]]
id = "desktop-control"
access = "allow"
purpose = "Perform the requested desktop action."

[[permissions]]
id = "files-and-folders"
category = "downloads"
access = "read"
purpose = "Read the selected download."

[[dependencies]]
id = "vendor"
commands = ["example-observer"]
instructions = "Install the observer executable separately."

[[mcp]]
id = "observer"
transport = "stdio"
executable = { dependency = "vendor" }
tool_requirements = { observe = { project = "none", permissions = ["screen"] }, act = { project = "none", permissions = ["screen", "desktop-control"], files_and_folders = ["downloads"] } }
```

There is no default here. A newly discovered tool requires the conservative
set: a caller with only Screen cannot use it to obtain Desktop control or
Downloads access. By contrast, in `example-agent` above, `status` replaces the
write default with Project read and Machine information, while every other
tool inherits Project write. A [host-recognized mutating action](HostServices.md#host-actions) on `status`
still adds Project write.

This complete package is invalid: `project` accepts access levels, not a
permission-model enum spelling, and unknown requirement keys are rejected.

```toml
id = "invalid-requirement"
name = "Invalid Requirement"
version = "0.1.0"
plugin_api = 1

[[mcp]]
id = "remote"
transport = "streamable_http"
url = "https://example.com/mcp"
requirements = { project = "projectWrite", full_access = false }
```

Missing `project`, an unknown or repeated privacy/category value, a non-table
requirement, an empty tool name, or duplicate exact tool keys is invalid.
Per-tool names are nonempty, NUL-free strings; they are downstream names, not
contribution IDs. An absent declaration is valid and invokes the conservative
rule. All tables remain subject to the manifest's strict decoding and 1 MiB
bound. Requirement maps do not copy tool input/output schemas.

A stdio contribution using project host services also declares
`host_service_contract = "projects-v1"`. Other values and its use on an HTTP
contribution are invalid. This reviewed compatibility marker grants neither a
host channel nor lifecycle permission; host-owned settings still enable the
channel. The matching launch, peer and action fields are specified in
[Scoped host services](HostServices.md#contract-and-launch-context).

### Managed vendor execution

A managed stdio contribution declares a `vendor_execution` table with a
declared `dependency` ID, a package-relative `signature` file, and a `files`
map from package-relative paths to lowercase SHA-256 digests. The inventory
covers the signature, the adapter executable, and the package files used to
encode and correlate vendor operations. The package archive includes those
files at their declared paths. Host verifies them against the selected
manifest and uses the executable selected by its normal dependency resolver.

The JSON signature declares `capability`, `dependency`, `probe`, `workload`,
`version_stdout`, and `tools`. The capability is
`io.github.computer-mcp/vendor-execution-v1`. The probe is `["--version"]` and
`version_stdout` gives its exact UTF-8 stdout. `workload` gives the fixed
argument vector. `tools` maps exact downstream tool names to `acquire`,
`detached_acquire`, `prompt`, `detached_prompt`, `mode`, `stop`, `answer`,
`close`, or `observe`. These effects bind the private operations to the
admitted invocation. The owner still approves the package and its permissions.

Host supplies `--host-vendor-execution` and the inherited vendor channel. The
adapter completes the private `initialize` exchange and advertises the
capability as `true` in its MCP initialize result's experimental capabilities.
Its private writes carry the admitted invocation, acquisition, and workload
IDs. A short frame can use UTF-8 `data` directly. A frame split across requests
uses one UUID in `frame`, a byte `offset`, a Boolean `final`, and base64
`data` with up to 196,608 decoded bytes per chunk. One vendor line including
its newline may occupy up to 1 MiB. A definitive refusal such as
`vendor_effect_denied` or `vendor_effect_stale` confirms zero bytes for that
write. `vendor_write_unknown` requires stream retirement and forbids replay.

### CLI

Each `[[cli]]` has `id`, `executable`, optional `description`, and optional
package-relative `cwd`. An optional `tree` identifies a machine-readable source:

| `tree.kind` | Required fields | Meaning |
| --- | --- | --- |
| `file` | `path` | Package-relative command-tree document; no helper or args |
| `introspection` | Nonempty `args` | Exact arguments for the contribution's executable; no path or helper |
| `helper` | `helper` executable reference | Package helper or declared dependency, with optional args; no path |

These fields identify a source; parsing them does not execute introspection or
verify a command tree's contents. Omission does not imply structured command
coverage. Command-tree validation and argument encoding are separate from
package-directory validation.

Activation resolves these sources into the same CLI registration used by direct
integrations. The Gateway validates their [CLI Tree contract](CLITrees.md), then
publishes typed tools using the shared argv/stdin encoder and managed process
runtime. Tree-bearing registrations require `allowAnyArgs` to remain false;
generic execution cannot bypass their declared input constraints.

A plugin tree exporter runs as provider discovery in the provider’s projectless
read-only sandbox; this grants no caller invocation.

Every caller-run native CLI invocation needs Project write, including commands described
as lint, help, version checks or introspection. A manifest or command-tree
annotation cannot reduce that requirement. Plugin use is also required for a
plugin contribution. Host `cli.help` reads the stored help document and does not
execute a command; its Machine information requirement is distinct. CLI entries
accept neither MCP `requirements` nor `tool_requirements`.

### Skills

Each `[[skills]]` entry has `id`, a package-relative directory `path`, and an
optional `description`. Directory validation does not execute Skill scripts or
grant their recommended tools. Skill content and resource reads retain their
own size and containment checks. Reading a plugin Skill requires Skills and
Plugin use. Guidance is data; invoking a tool or running a Skill script requires
that route's own permissions, including Project write for native CLI execution.
Skill entries accept neither MCP requirement field.

## Combined Declaration Example

This illustrative package refers to an external executable and a `skills/`
directory in its own repository:

```toml
id = "example-integration"
name = "Example Integration"
version = "1.2.3"
plugin_api = 1

[compatibility]
platforms = ["macos"]

[[compatibility.artifacts]]
name = "example-arm64.zip"
platforms = ["macos"]
architectures = ["arm64"]

[[compatibility.artifacts]]
name = "example-intel.zip"
platforms = ["macos"]
architectures = ["x86_64"]

[[dependencies]]
id = "vendor"
commands = ["example-cli"]
instructions = "Install the vendor CLI separately and make it available to the host."

[[mcp]]
id = "native"
transport = "stdio"
executable = { dependency = "vendor" }
args = ["mcp"]

[[cli]]
id = "commands"
executable = { dependency = "vendor" }
tree = { kind = "introspection", args = ["schema", "--json"] }

[[skills]]
id = "guidance"
path = "skills"
```

The example's introspection arguments are illustrative, not a required command
for every CLI. A package must describe its actual executable's contract.

## Validation and File Safety

The host first reads only `id`, `version` and `plugin_api`, ignoring other
fields. Missing, non-integer or non-positive `plugin_api` is `invalid_manifest`,
with the field named. An unsupported positive API is refused before strict
decoding of that version's schema. Unknown fields are rejected at every level
of a supported manifest. The manifest must be UTF-8
and no larger than 1 MiB. Package-relative paths reject absolute paths, tilde
expansion, backslashes, NULs, empty components, and `.`/`..` components.

Package-directory validation checks referenced directories, regular files, and
helper executable bits. Contained symbolic links are resolved; dangling links
and links outside the package fail. After canonicalization, each component is
opened with no-follow semantics, and file type, size, and bounded contents are
checked through the opened descriptor. This anchors an individual read against
path replacement; it does not turn a writable development checkout into an
immutable installed artifact. Runtime activation must validate the exact
package revision it will use.

Loading never executes helpers, introspection, Skill scripts, or installation
instructions. It also does not infer official identity from a manifest's name
or repository URL.

### Archive Staging

The internal `PluginArchiveExtractor` decodes ZIP (stored or compressed), TAR,
and gzip-compressed TAR with the macOS system library. It accepts ordinary
files and directories; links, device nodes, FIFOs, encrypted entries and sparse
maps are rejected. Archive paths must be UTF-8, relative, and free of control
characters, backslashes, colons and traversal components. TAR's leading `./`
and a directory's trailing slash are normalized. Duplicate entries, file versus
directory conflicts, and case/Unicode spelling collisions fail the whole
extraction. Implicit parent directories count toward the entry limit.

Default bounds are 512 MiB of archive input, 1 GiB of extracted file contents,
256 MiB per file, 20,000 entries including implicit parents, 32 path components,
4,096 path bytes and 255 bytes per component. Expanded stream accounting also
bounds header/padding overhead to 64 MiB beyond the payload budget. Limits can
be reduced for callers/tests, not raised above these ceilings.

The destination must be new, under a current-user-owned directory that is not
group/world-writable. Descriptor-relative, no-follow writes use exclusive file
creation. Directories and executables receive owner-only mode `0700`; other
files receive `0600`. Archive ownership, special permission bits, ACLs and
xattrs are not restored. File and parent-directory synchronization precede
success. Failure/cancellation reclaims only the newly owned staging directory;
a replaced root name or cleanup failure is reported instead of deleting a
different directory or claiming cleanup succeeded.

`PluginArchivePreparation` runs the host's own CLI through its hidden
`_plugin-archive --sha256 <digest>` entry point. This is an implementation
detail, not a Plugin runtime or a user-facing installation command. The host
opens a nonempty regular archive with read-only/no-follow semantics and passes
that descriptor as stdin. Each job receives a new private working directory,
bounded stdout/stderr, and only explicit system `PATH`, `LANG` and job-local
`TMPDIR` environment values. Host credentials and configuration are not
inherited. The worker executable must come from the host, never the package.

Before decoding, the worker copies stdin in 64 KiB chunks to a new owner-read-only
file and incrementally computes SHA-256. It requires an exact lowercase
64-character expected digest. Decoding reads that verified private copy, not a
second opening of the mutable source. A mismatch never reaches the parser.
Neither the digest nor the worker receipt proves publisher identity or grants
permissions. The original archive is never removed or changed.

The CLI worker lowers only its own CPU limit to 30 seconds, per-file limit to
512 MiB and core-dump limit to zero. The host requests cancellation at its
60-second deadline and confirms termination before cleanup; a child alarm
provides an independent 60-second deadline. Resident
memory is sampled every 20 milliseconds and the worker exits above 512 MiB or
if sampling fails. This is a sampled safeguard, **not a hard allocation cap**:
an allocation can overshoot before the next sample. Small macOS `RLIMIT_AS` and
`RLIMIT_DATA` values cannot reliably be established for Swift's reserved virtual
address space. Separate processes and cleared environments do not constitute an
OS security sandbox; no package code is executed during preparation.

The host validates the bounded JSON receipt, loads the package manifest and
referenced files, checks the selected identity/version and host compatibility,
then supplies the package to a scoped installation operation. Failure,
cancellation and normal scope exit reclaim only that job's staging root, after
the worker has exited. An installation transaction may move its payload into
an owned final directory before committing state. Preparation alone is not a
completed installation; the store commits source selection separately.

### Artifact Transactions and Recovery

`PluginStore.installArchive` prepares a local archive under a host-owned storage
root. Before starting the worker, it records the new installation directory's
persistent volume UUID, inode and birth time in the local database. The volume UUID
is read from the open directory descriptor. Device numbers remain as compatibility
data for previous hosts; the current host uses the volume UUID for durable
validation and device numbers for live descriptor/name comparisons. Reboot-time device renumbering therefore
does not invalidate a durable receipt. A filesystem without a readable persistent
volume UUID cannot supply a new ownership receipt. These ownership receipts
are separate from portable settings and must not be accepted from an imported
manifest or plugin. Each root admits one filesystem transaction at a time using
a nonblocking file lock. The worker inherits that lock reference, so losing the
parent reference does not permit another host to clean files while the worker
is writing. On normal completion the host explicitly unlocks and closes its
reference after joining the worker and all file operations. This also releases
lock copies briefly inherited by unrelated forked children before exec, without
waiting for their descriptor cleanup. Abnormal destruction only closes the host
reference, leaving the orphan worker protected. Contention returns a retryable
busy error; it never interrupts the other process.

After preparation, the actor rechecks the configuration revision, exclusively
renames the complete payload to its final `package` directory, synchronizes the
directories, validates the proposed composition and commits source selection
with a database revision comparison. Any pre-commit failure preserves the
previous selected version. Earlier installed versions remain available for
explicit selection/rollback. Host enabled state, grants, component settings and
external executable overrides survive updates. A new identity starts disabled.

Uninstall first revokes the exact artifact record and its selection, then
reclaims only its receipted directory. It retains settings, other versions,
development checkouts and external products. If another installation reference
points into the directory, uninstall refuses the change. A cleanup failure after
a successful database commit returns the committed state with a recovery issue;
it must not delete a successfully installed version as an apparent rollback.

Before resolving an enabled managed artifact, a runtime acquires a shared file
lease under the installation transaction lock. Cleanup requires the exclusive
lease, so uninstall can revoke selection while retaining files and their
ownership receipt for later recovery. Multiple runtimes may hold the same
artifact; releasing one does not release another's protection. Lease files are
host-owned, outside the package payload, and validated against symlinks, file
ownership and the receipted directory identity.

Downstream MCP launch receipts also bind the managed artifact identity. Cleanup
checks these persisted receipts, including after the runtime or host exits.
For unprepared launches it also checks for locks inherited by the supervisor
and watchdog. An uncertain cleanup receipt retains
the artifact until the existing reviewed process-recovery procedure succeeds.
Legacy receipts lack artifact provenance, so live or uncertain legacy owners
conservatively retain files. Neither a supervisor exit nor a released host
reference proves that all inherited owners have finished.

Recovery holds the same lock. A receipted committed installation retains its
package and loses only reserved staging files. A missing package directory,
symlink, non-directory or non-private payload produces an issue without
revoking the installation record. An uncommitted directory can be
reclaimed only when its identity and direct-child location still match. Missing
uncommitted directories allow receipt cleanup. Replaced, out-of-root or
still-referenced directories are preserved and reported. Unrecorded files are
preserved, including a directory created immediately before a crash prevented
its ownership receipt from being committed. Recovery does not infer ownership
from a UUID-looking name, process ID or age.

Committed receipts containing a legacy device number are upgraded under the
installation lock only after their recorded device, inode, birth time, private
ownership and selected package location match. The database compares the original
receipt before replacing only its identity; settings, grants, selections and their
revision are unchanged. Verified recovery also refreshes the compatible device
field in durable receipts so immediate executable rollback remains readable by
the previous host. A changed legacy device number cannot establish the
original volume and remains a recovery issue; reinstall the affected package.
Live or uncertain MCP receipts with legacy directory provenance conservatively
retain matching files after this migration.

App and owner-only CLI mutations use the same prepared runtime publication.
Existing work retains its runtime and artifact leases across plugin changes;
new calls use the published configuration. Connection ownership includes session
creation and downstream cleanup, including after a client disconnects. Stopping
the socket server waits for those owners to finish before reporting completion.
The host chooses its embedded archive worker and stores installations under
its Application Support `Plugins` directory; neither path is a plugin or
control-socket argument. An unavailable embedded worker fails without a PATH
fallback. Worker startup uses the host execution launcher under
[host administration](../Architecture/SecurityAndPrivacy.md#execution-admission).
Its explicit archive and lock descriptors
remain owned until termination is confirmed, including output overflow, timeout
and cancellation. App and CLI archive installation accepts a local file. The host's
GitHub release installer adds public provenance verification to this same
transaction; it does not grant additional runtime permissions.

After claiming its control socket, the App attempts owned-file recovery before
restoring gateway clients, including when the gateway is disabled. Recovery is
also attempted on a standalone gateway service's first start. Store-wide failure
is retained as `recovery_error`; per-plugin recovery warnings join `issues`.
Other integrations may start after a busy or damaged plugin store is reported.
`plugins recover` retries cleanup with the current revision, without changing
source selections or grants. Unknown directories are preserved. A stale recovery
request is rejected without falsely marking the store as damaged.

## Host Settings and Composition

`PluginSettings` belongs to the host, independently of a package version. A
package defaults to disabled. Enabling it permits its contributions to be
resolved; it does not grant MCP tools or unrestricted CLI arguments. Each
contribution can be disabled separately and can have a host-selected
registration ID. Absent an override, the registration ID is
`plugin-<package-id-byte-count>-<package-id>-<component-id>`; the length prefix
keeps distinct package/component pairs unambiguous.

MCP settings use the same exposure, prefix, all/allowlist selection, and
host-assigned tool risks as direct MCP registrations. An omitted or null `prefix`
follows the package recommendation or registration ID. An explicit `"prefix": ""`
preserves native downstream tool names; the App exposes **Preserve downstream
tool names**. This choice survives editing and does not modify the package.
Names that collide with another provider or a host management tool are rejected,
including during catalog refresh, rather than renamed or silently overwritten. All combined with a
nonempty allowlist is invalid. An empty allowlist grants no downstream tools.
Profile and project policy still apply to both generic calls and reexported
tools. A CLI with a declared command tree cannot also grant unrestricted raw
arguments. Skill roots retain their bounded read policy and do not grant the
tools described in their content.

`PluginResolver` consumes the selected package, host settings, and host-resolved
external executable bindings. An unavailable external binding produces a
component diagnostic and installation guidance; independent contributions such
as Skills can still resolve. Host incompatibility produces no registrations.
The executable checks establish file presence, regular-file type, and executable
permissions, not protocol connectivity, interpreter availability, or version
compatibility of the external product.

`GatewayPluginComposition` combines resolved contributions with direct
registrations into one runtime configuration. Duplicate selected package IDs,
registration conflicts, and invalid exposure prefixes fail validation. The
source configuration remains unchanged and exportable; expanded contributions
are not copied into the main TOML. Contribution origins retain package identity,
component identity, version, and host-owned source provenance.

For a trusted owned stdio contribution, `hostServices: true` enables the private
[scoped host-services connection](HostServices.md). The default is false; HTTP
rejects this choice. The App's **Allow scoped host services** toggle and the
owner CLI settings JSON persist the same value. It is a host override, never a
manifest field, and survives ordinary source updates without granting tools or
local-admin authority by itself.

## Source Selection and Persistent State

`PluginStore` persists installation references, selected sources, and host
settings in the gateway's existing database. Each mutation supplies the revision
it read. The database atomically compares that revision and saves the next
snapshot; a stale update must reload before retrying. Invalid or oversized state
leaves the previous snapshot intact. Serialized state is limited to 4 MiB.

App-managed changes also capture the registered projects, project aliases,
profile authorization and plugin settings before preparation. The commit compares
these inputs in the same database transaction as the plugin revision check.
A concurrent project or authorization edit rejects the plugin change and
preserves that edit; reload before retrying. Provider health and execution
receipts do not invalidate this configuration snapshot.

Runtime construction uses its captured plugin snapshot for contribution resolution
and managed artifact leases. Authenticated sessions derived from that runtime
retain the same plugin sources while checking current profile authorization.

A development registration records the canonical source directory, declared
identity and version, registration time, and a SHA-256 fingerprint of the parsed
manifest. That fingerprint is neither an archive digest nor a signature and
does not make development files immutable. Re-registering an unchanged source
reuses its record. A changed declaration requires an explicit refresh before
activation; selecting an older record cannot restore files changed in place.

A selected installation takes precedence over a bundled package of the same
identity. Clearing the selection restores bundled fallback while retaining the
host's enabled state and overrides. A broken selected source is diagnosed
instead of silently activating a different version. Duplicate bundled identities
are invalid. These source choices all feed the same resolver and policy path;
the source label does not grant privileges or establish verified provenance.

Removing a development registration removes its host reference and selected
pointer, not its checkout, external executables, or host overrides. If an enabled
identity has no selected or bundled source, resolution reports it unavailable.
Settings for temporarily absent components remain available when those
components return in a selected package.

## Bundled Inventory

`Scripts/build-app.sh` prepares the archives pinned in
`Resources/PluginArchives/index.json` before sealing the App. The index is a
build input: each entry contains an `id`, semantic `version`, archive basename
and SHA-256. The host's bounded archive worker checks the same integrity,
identity, compatibility and filesystem rules used by artifact installation.
All requested App architectures must be permitted. An invalid package fails
the build and removes only the newly created plugin resource directory.
Existing output is never overwritten by the collection command.

Archives are generated distribution inputs from independent plugin repositories,
not a second source checkout. Rebuild an archive in its owning repository,
review the input changes, and update its pinned digest when adopting a new
version. The build emits `ReleaseMetadata/BundledPlugins.json` describing the
input archives. These digests identify the inputs, not post-signing executable
bytes. Neither the index nor the receipt establishes a GitHub publisher.

Package files become ordinary readable App resources; package executables retain
executable permissions. Native code must contain both App architectures and is
signed before the outer App. Plugin scripts, external dependency installers and
contributed tools are not executed during collection. Host settings remain
outside the signed bundle.

The bundled `computer-use` package contains a native stdio MCP registration and
the `observe-act-verify` Skill. The vendor's `SkyComputerUseClient mcp` remains an
external dependency. Bind its actual executable in host settings when needed;
installation and caller compatibility remain vendor-owned. A catalog listing
does not establish working GUI observation or actions.

The App and its embedded CLI load package directories from
`Contents/Resources/Plugins` in their own App bundle. Discovery is tied to the
running executable, not the working directory, PATH, or a plugin-supplied path.
A standalone CLI has no implicit bundled packages. A missing resource directory
means an empty inventory.

Each immediate, non-hidden child is a package directory with the same
`computer-mcp-plugin.toml` and resource validation used by local packages.
Inventory scanning is limited to 128 entries. Links, non-directory entries,
unreadable directories and an exceeded inventory bound reject that inventory;
the host reports an issue and continues serving unrelated registrations.
Malformed package declarations are reported individually. Duplicate plugin IDs
exclude every bundled candidate with that ID; directory ordering never chooses
a winner. A bundled source label does not authenticate a GitHub publisher.

`plugins list` and `plugins show` include `bundled` descriptions and
`effective_settings`, which merge conservative host defaults with saved
overrides. `state` remains the exact database snapshot, and reads do not create
installation records, grant permissions, or advance its revision. A previously
unconfigured bundled plugin appears disabled and can be edited or enabled using
the same owner-only management operations as an installed plugin. New MCP
components start with an empty tool whitelist; raw CLI arguments remain denied.

The App's Sources section identifies the bundled version and path. Its settings
editor includes the bundled components even before the first saved settings.
Use the selected plugin's `effective_settings` object when preparing a CLI
configuration change. Saving or enabling writes host state in the database,
never the App bundle. An explicitly selected user installation overrides the
bundled source. **Use bundled fallback** or `plugins select ID --bundled`
restores the bundled choice without changing saved grants or enabled state.

## App Management

Open **Plugins** in the App's Configure group to register a local package,
inspect its recorded sources, select a source, enable or disable contributions,
or remove a development registration. New identities start disabled. Removing
a local registration retains its package files and host settings.

**Install archive** accepts a local ZIP/TAR/gzip file and an expected plugin ID,
version and SHA-256 from a trusted source. It installs a new identity or selects
an updated version while retaining earlier records. **Use this source** selects
a retained version for rollback. **Uninstall** confirms removal of one artifact
record and only its owned files; development checkouts, other versions and host
settings remain. **Retry file recovery** reports remaining cleanup issues, which
stay visible even when the affected identity has no installed source.

The installation sheet retains its opening revision and disables duplicate
submissions while saving. A committed operation with cleanup warnings succeeds
and displays those warnings; it is not automatically repeated. Archive digest
verification does not establish an official publisher or artifact signature.

**Edit settings** provides component switches, MCP gateway/reexport exposure,
prefix and registration overrides, explicit tool whitelists or all current and
future tools, raw CLI argument permission, and external executable bindings.
An empty whitelist permits no tools. Existing host risk assignments are retained
when editing these fields. Enabling a package does not change caller profiles.

The editor saves against the revision at which it was opened. If the CLI or
another window changes plugin state, saving fails and refreshes the list; the
draft is not automatically retried or rebased. Reopen the editor to review the
current choices. Failed refreshes retain the displayed list and show an error.

The App and management CLI use the same host transactions. Source and dependency
diagnostics describe registration readiness, not verified connection health.
Selecting bundled fallback with no matching bundled package leaves the
contributions unavailable.

## Official Search

Use **Search official plugins** in the App's Plugins page or
`computer-mcp plugins search [query] [--kind mcp|cli|skills]`. Both call the same
App-owned static catalog service. A search never installs a package, runs code,
changes registrations or grants access. Installed plugin inventory stays local.

The service reads `https://computer-mcp.github.io/plugins/index.json`, a complete
publisher-generated schema 3 snapshot. Each release's `compatibility` includes
`plugin_api`, platform/architecture targets and host bounds. Only schema 3 is read. The publisher pins the official GitHub
organization `computer-mcp` by numeric ID `315005910`, admits repositories by
numeric identity and verifies published tags, commits, declarations and release
archives. Each repository supplies its current stable version and any newer
prerelease. The catalog includes channels, compatibility, prerequisites,
archive identities and explicit withdrawals. It is discovery metadata, not a
signature, execution grant or replacement for installation-time GitHub checks.

Query words match repository, plugin ID, name and description; `--kind` filters
contributions. Search includes the current stable, non-withdrawn release when it
passes the same API, platform/artifact and host-range evaluation and has a matching archive.
Host and plugin releases are paired; incompatible current versions do not cause
historical compatibility fallback. Each archive is filtered by its declared target. Filtering happens before
pagination. Each local page contains at most 10 matching plugins. Search, paging
and release selection use the same complete snapshot and make no organization,
default-branch or Contents API requests.

A refresh makes one credential-free conditional request using ETag, or
Last-Modified when ETag is unavailable. The ordinary refresh interval is 10 minutes;
manual refresh has a 30-second minimum and respects exponential failure backoff
and bounded server retry delays. Concurrent readers share one fetch. Successful
200/304 validation persists the body, validators and validation time together in
`Application Support/Computer MCP/Cache/PluginCatalog/index.json` (the candidate
App uses its own support directory). Generation time describes content publication;
a successful 304 refreshes validation time without inventing a new generation.

Malformed, truncated, oversized, unsupported-schema and regressing snapshots,
HTTP errors, offline operation and timeouts preserve the last known-good snapshot.
The result reports stale status and issues. With no valid snapshot, failure stays
an error rather than a successful empty list. A later snapshot can supersede a
record only with a strictly newer version of the same plugin and numeric repository;
a stable version requires a stable successor. It cannot otherwise remove current
releases, rewrite package identities or undo a withdrawal. Superseded releases
are absent from discovery; published GitHub tags and files remain immutable. Cache
writes serialize with other writers and cannot overwrite a newer generation.
A cache storage failure is visible while valid in-memory results remain usable.

The isolated HTTP session inherits no cookies, credentials or authorization
headers and never reads GitHub CLI credentials. Redirects and authentication
challenges are refused. The fixed endpoint response is bounded to 4 MiB, including
actual decompressed bytes, with 8-second idle and 10-second resource timeouts.
The decoded document contains at most 1,024 releases. Disk cache reads are bounded
and reject symbolic links. Cancellation prevents stale UI publication; a shared
bounded refresh can finish for other readers.

CLI success is a snake-case `PluginCatalogSearchResult` JSON object, including
`publisher_id`, `checked_repositories` (snapshot repository count), `fetched_at`,
optional `next_page`, and `catalog` generation, revision, publication/validation
times, stale status and next refresh time.
`fetched_at` follows the control plane's numeric Foundation reference-date
encoding (seconds since 2001-01-01 UTC). Runtime failure is
`{"error":{"code":"plugin.catalog.rate_limited","message":"..."}}` with
nonzero exit status; an unavailable App uses `control.unavailable`. Parser
errors use the normal command usage diagnostics. No token or raw HTTP error
body is included. A fixture catalog proves positive discovery behavior but is
not proof of a published official package. Live read-only verification can be
run separately without touching the production App:

```sh
COMPUTER_MCP_LIVE_CATALOG_TEST=1 /usr/bin/swift test --filter testOfficialPluginSearchAgainstPublicCatalogFromIsolatedCLI
```

That test creates a temporary control socket and database, invokes the built
CLI from its temporary working directory, and removes only its own fixture.
It requires a deployed complete official catalog and connectivity to its static
endpoint; it does not publish metadata or substitute a fixture for a real response.

### Release Artifacts

Release selection reads the cached catalog locally. It defaults to the current
stable version; an exact tag selects that current stable or newer prerelease. Results
include current versions, channel, withdrawal/compatibility state and runtime
prerequisites. Withdrawn versions and versions refused for this host have no
selectable archives. An explicitly selected tag reports its structured refusal
in `issues`, and every version includes its refusal when present.
Selection records retain publisher, repository, release and asset IDs, tag commit,
declaration hashes, filename, size and archive SHA-256. Archive pages contain at
most 10 entries with explicit continuation. Discovery does not download packages.

Installation revalidates repository ownership and release membership before
download and again before commit. It checks membership through the release's
asset listing, not the repository-wide asset endpoint. Metadata work has a
30-second deadline, including pagination. The downloaded archive and its raw
manifest bytes must match the selected artifact and release declaration.
Moved tags, changed assets, transferred repositories and stale host revisions
fail before registration commits. Host state retains the verified selection in
`source.github_release`; local archives have no such receipt. The receipt is
host-owned installation provenance, not a plugin claim, importable grant or
code signature.

Downloads request the fixed GitHub asset API endpoint. A direct HTTP 200 or up
to three explicit HTTP 302 redirects to
`https://release-assets.githubusercontent.com` are accepted. Redirect requests
use fresh headers; host credentials, cookies and signed redirect URLs are not
stored or reported. Transfers have a 120-second total deadline and 15-second
idle timeout. Binary content is streamed through a 64 KiB write buffer into a
private receipted staging file, bounded by the selected size and checked with
SHA-256. Length mismatches, content encodings, unsupported content types,
unexpected origins and authentication challenges fail explicitly. Cancellation
joins the writer before the caller closes the output or reclaims its directory.
No download or package inspection executes plugin code or installs external
dependencies.

In the App, open **Plugins → Search official plugins → Choose release archive**.
Choose the latest compatible stable release or a recorded tag, including a
prerelease. Withdrawn and incompatible versions remain visible with their status. Choose a ZIP/TAR/gzip archive appropriate for the
Mac; the host validates the selected archive's platform, architecture and host
version compatibility against the freshly fetched tagged declaration.
Asset pages stay on the displayed tag. A failed catalog refresh keeps saved
results visible with stale status; installation still requires fresh selected-release
GitHub verification and exact archive/manifest checks.

**Download and install** uses the same transaction as local archive installation.
New identities start disabled; updates preserve host settings and earlier
versions. An open selection keeps its original configuration revision; after a
conflict, close and reopen it to review the current state. **Cancel installation**
waits for the download/worker and cleanup to finish. If the transaction already
committed, its successful result remains authoritative. Source details retain
the verified release tag, release/asset IDs, commit and digest.

The CLI workflow is `plugins search` → `plugins artifacts <owner/repo>
--repository-id <id>` → `plugins install-release <selection.json>
--expected-revision <revision>`. The selection file contains one complete entry
from the `artifacts` array (at most 256 KiB), with the returned snake-case keys.
The listing itself neither downloads bytes nor changes plugin state. Use `--tag`
for an exact published release and follow `next_page`, including empty pages.
The publisher verifies discovery metadata; installation revalidates the exact
official repository and release identity.
Neither command retries a failed write. The owner socket call waits for the
bounded host operation: losing that connection does not prove cancellation or
rollback. Read `list`/`show` before retrying an operation with an unknown outcome.

## Management CLI

The `plugins` command family uses the App's owner-only control socket and its
existing database and audit stream. It does not write a second standalone
configuration. `list` and `show` return JSON with `state`, `contributions`,
`diagnostics`, `issues`, and optional `recovery_error`. `state.revision` is the revision required by each
mutation; it is global to plugin state, including when `show` filters one ID.

| Command | Operation |
| --- | --- |
| `plugins list` | Read recorded source selections, settings, origins and resolution diagnostics |
| `plugins show <id>` | Read one recorded plugin identity |
| `plugins doctor <id>` | Check source, declared host compatibility, dependencies and files, including disabled contributions; report unverified runtime checks explicitly |
| `plugins search [query] [--kind mcp\|cli\|skills] [--page <number>] [--refresh]` | Read compatible published plugins from the static catalog with local pagination and explicit cache status |
| `plugins artifacts <repository> --repository-id <id> [--tag <tag>] [--page <number>]` | Read a published release's exact installable archive selections and pagination |
| `plugins install-release <selection.json> --expected-revision <revision>` | Revalidate, download and install one selected official release archive |
| `plugins register <path> --expected-revision <revision>` | Register or explicitly refresh a local development directory; new identities start disabled |
| `plugins install <archive> --id <id> --version <version> --sha256 <digest> --expected-revision <revision>` | Verify and install/update a local archive; retain settings and previous versions |
| `plugins uninstall <record> --expected-revision <revision>` | Revoke an artifact and remove only matching owned files; retain settings and other versions |
| `plugins recover --expected-revision <revision>` | Retry ledger-owned file recovery without changing the configuration revision |
| `plugins configure <id> --settings-file <file> --expected-revision <revision>` | Replace that identity's host settings with a bounded JSON document |
| `plugins enable <id> --expected-revision <revision>` | Enable using existing host choices; unavailable sources remain diagnosed |
| `plugins disable <id> --expected-revision <revision>` | Disable contributions and retain source, grants and overrides |
| `plugins select <id> --installation-id <record> --expected-revision <revision>` | Select an existing installation record |
| `plugins select <id> --bundled --expected-revision <revision>` | Clear the override and select bundled fallback when available |
| `plugins remove <record> --expected-revision <revision>` | Withdraw a development installation reference, retaining source files and host settings |

All commands accept `--control-socket <path>` for an explicitly selected isolated
App instance. Without it they use the production App control socket. Paths passed
to `register` and `install` are resolved relative to the CLI caller's working directory before
being sent to the App. `remove` takes a record ID, never a filesystem deletion
target.

`install`, `uninstall`, and `recover` return the committed host snapshot as JSON.
Nonempty `issues` can accompany exit status zero: inspect them before retrying
cleanup, rather than repeating a successful installation. Runtime failures return
a JSON `error` with `code` and `message` and a nonzero exit status. Codes distinguish
`plugin.stale_revision`, `plugin.installation_busy`, `plugin.change_in_progress`,
`plugin.worker_unavailable`, and `plugin.archive.<reason>` failures. Parser errors
use standard CLI usage diagnostics. If the control connection is lost, inspect
list/show before retrying a change whose outcome is unknown.

Settings JSON uses the model field names `enabled`, `mcp`, `cli`, `skills`, and
`dependencyExecutables`. MCP choices have `enabled`, `registrationID`, `exposure`,
`prefix`, `allowAnyTool`, `allowedTools`, `toolRisks`, `hostServices`, and `args`; CLI choices have
`enabled`, `registrationID`, and `allowAnyArgs`; Skill choices have `enabled` and
`registrationID`. Unknown fields fail. Omitted settings use the defaults described
above. `configure` replaces rather than merges settings: start from the current
`state.settings[<id>]` object to preserve other choices. The file is limited to
4 MiB and must not contain secrets. Settings embedded in list/show and mutation
reports retain these same field names, including nested contribution settings,
so they can be copied directly into `configure`.

For stdio MCP contributions, omitted or null `args` follows the package's default
arguments. An array replaces the complete argument list; `[]` explicitly passes
none. Values are passed as exact argv elements, including empty strings, spaces,
Unicode, and newlines, without shell interpretation. The host permits up to 1024
arguments and 256 KiB of argument text, with no NUL bytes. HTTP contributions
reject argument overrides. These settings survive updates and source selection;
they do not modify package files, executable bindings, or grants. In the App,
**Override process arguments** edits one argument per row. Leave it off to follow
package defaults. Store credential references using the integration's documented
secret mechanism, never as launch arguments.

`dependencyExecutables` maps declared dependency IDs to absolute user-owned
executable paths. Otherwise the host searches absolute entries in its own launch
`PATH` for the manifest's command names. This does not alter `PATH`, search a
shell's startup files, install a product, or establish interpreter/version/
connection health. Contributions and resolution diagnostics describe file and
configuration readiness, not a successful MCP handshake or tool invocation.

The host validates a proposed composition before committing its revision. Main
manifest loading and import validation also check the enabled plugin composition.
Conflicts leave the previous plugin snapshot intact. MCP grant references remain
valid for identities recorded in host settings when a contribution is disabled
or unavailable; such references do not create a runtime or authorize another
registration. Expanded registrations and this host reference context are not
serialized into the main TOML.

Plugin registration changes prepare runtime candidates for each admitted client
identity and profile before committing the plugin revision. Existing clients keep
using their current runtime during preparation. New identities wait for publication.
The commit compares the captured manifest and database inputs, then switches routing
before notifying clients of catalog changes. Subsequent calls on the same connection
use the published configuration; continuations of existing work retain their original
runtime and files until that work finishes. Current authorization applies to both.

Failed preparation, cancellation or a concurrent configuration change leaves the
previous plugin revision and routing intact. Runtime capacity includes current,
retained, preparing and closing generations; a change that exceeds it is rejected.
Listener shutdown joins an in-progress publication and its resource cleanup.
Preparation validates enabled contributions, including downstream discovery where
required by their exposure. It does not prove a vendor account or model is usable.

For an HTTP contribution, host `mcp.<component>.authentication` settings may
contain `endpoint` and `keychain_account`. The endpoint must exactly match the
package's URL; a package update cannot retarget a saved credential. The manifest
cannot declare this binding or contain the token. The App's MCP list and
`mcp credential` commands manage its Keychain value independently of package
versions. Disabling or uninstalling a package retains the user's credential.
For an inactive registered plugin, `mcp credential` can resolve the selected
declaration and host binding before activation. Configure the endpoint binding,
set the credential, then enable the plugin. Ambiguous registration IDs, changed
source declarations and mismatched endpoints cannot select a credential target.
See [HTTP credentials](Config.md#http-credentials).

Publisher risk metadata accepts the version-1 `workspace-write` value as project
write risk. This wire compatibility does not apply to host TOML configuration,
which uses `project-write`.

## Isolated Host smoke fixture

Provision the test fixture once on macOS from a clean Host checkout at the full
commit pinned by the plugin. The command prints the fixture directory under the
cache's `macos-<architecture>/<host-revision>` entry. Use a dedicated SwiftPM
scratch directory. `--scratch-path` can reuse a compatible build in that checkout.

```sh
python3 Scripts/provision-plugin-smoke.py "$HOST_REVISION" "$FIXTURE_CACHE"
```

Keep the entire provisioned directory together. It contains the runner, the
production CLI and archive worker, the native execution bootstrap, Swift runtime
libraries and resource bundles, `host-revision`, and `SHA256SUMS`. Verify a fetched
fixture's trusted artifact digest and the included inventory before reuse. The
plugin gate invokes the prebuilt runner with its exact Host pin and a request
file. It can run from the plugin checkout independently of SwiftPM or Host sources.

```sh
"$HOST_FIXTURE/computer-mcp-plugin-smoke" "$HOST_REVISION" "$REQUEST_JSON"
```

The request contains the plugin packager's absolute archive path, its SHA-256,
the package ID and version, and one contribution call. Keys use this form.

```json
{
  "archive": "/absolute/path/plugin.zip",
  "sha256": "64 lowercase hexadecimal digits",
  "pluginID": "example",
  "version": "1.0.0",
  "dependencyExecutables": { "vendor": "/absolute/path/to/fixture-peer" },
  "call": {
    "kind": "mcp",
    "component": "native",
    "tool": "example.echo",
    "arguments": { "text": "smoke" }
  }
}
```

- `kind: "mcp"` selects one declared stdio MCP contribution and calls its named
  downstream tool through the public gateway socket after catalog discovery.
- `kind: "cli"` selects one declared CLI tree contribution. `tool` is the command
  ID in the tree or its advertised MCP tool name. The runner resolves the command
  against the installed registration in the gateway catalog.
- `dependencyExecutables` binds declared dependencies to absolute fixture
  executables. Supply the executable for the selected contribution's external or
  managed vendor dependency. Use a deterministic peer for vendor protocols.
- Optional `projectFiles` maps individual filenames to UTF-8 text. The runner
  writes them into the disposable project before the call. For a project-write
  declaration the Host creates a managed worktree, and relative file arguments
  resolve within that worktree.

The fixture calls `computer-mcp plugins install` through a private App control
socket, checks the child exit status, and enables the selected contribution with
reviewed sandbox permissions. Its private database, project, sockets and provider
containers are removed after the run. The fixture uses an in-memory secret
store, and the provider runs with native sandboxing and with network access
disabled. It grants the selected gateway client access to the installed package,
its named MCP server when applicable, and any declared project access within the
disposable project. The selected MCP tool gets a read-only risk setting when the
archive declares no project-write access. For an explicitly bound fixture peer,
declared screen and desktop-control approvals exist only in the fixture ledger.

Stdout is the actual gateway `tools/call` result as JSON. The runner exits
nonzero on setup, installation, transport or tool failure, including a nonzero
CLI child exit. The plugin gate checks the exit status and asserts the
plugin-specific expected result from stdout. Full product tests own vendor
protocol behavior and cross-boundary acceptance at the exact plugin and Host pair.

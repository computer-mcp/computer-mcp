# Computer MCP Validation Suite

Computer MCP Validation Suite is the independent release-validation package at
`Tools/Validation`. Its executable is `computer-mcp-validate`; it is not a root
package target and is never embedded in the App, embedded CLI, or DMG.

## Scope and release authority

The [Release Reference](Release.md) owns formal candidate acceptance,
installed diagnostics, publication, and operator commands.
`Scripts/release-checks.json` owns their executable checks.

The Validation Suite supplies test cases, fixtures, correlated evidence, and
specialized readiness reports. Its `report release-manifest` workflow is an
optional additional evidence package, selected with `INCLUDE_EVIDENCE_MANIFEST=1`
when assembling release assets. The default formal publication does not include
that manifest. Selecting it requires its complete catalog and verification
records; a partial manifest cannot pass. A fixture or manifest does not replace
the formal candidate's installed acceptance.

The vocabulary is fixed:

- a **Validation Test Case** defines prerequisites, steps, expected results,
  evidence requirements, cleanup, and risk;
- a **Validation Run** is one execution of a Test Case;
- a **Validation Evidence Bundle** correlates observations from that run;
- **Capability Coverage** projects verified evidence over the generated tool
  inventory;
- a **Production Readiness Report** is the fail-closed JSON and Markdown result.

A probe is an auxiliary observation. It cannot independently produce PASS.

## Build and test

```sh
/usr/bin/swift build --package-path Tools/Validation
/usr/bin/swift test --package-path Tools/Validation
/usr/bin/swift run --package-path Tools/Validation \
  computer-mcp-validate --help
```

The repository's `Scripts/verify-package-boundary.sh` and
`Scripts/verify-cli-interface.sh` gates require an executable ripgrep. They use
`rg` from the calling environment by default; set `RIPGREP_EXECUTABLE` to an
existing installation's executable path when it is not on that PATH. The scripts
do not install tools or change the user's PATH. A missing executable, failed
version check or search error fails validation; only ripgrep's ordinary no-match
status can establish that a forbidden pattern is absent.

`verify-cli-interface.sh` accepts `COMPUTER_MCP_TEST_CONTROL_SOCKET` as an
absolute isolated test Control Socket path. Without it, Doctor uses an absent
socket beneath the script's temporary directory and must return the valid
unavailable JSON contract. It never falls back to the production App. The
isolated local-permission CLI acceptance test covers a running host's success
path.

## Plugin worktree consumer

`MCPBoundHostServicesTests` includes a deterministic `projects-v1` caller that
needs no plugin checkout. It checks the host contract marker, uses the
host-reserved invocation and operation IDs with the dispatched arguments, creates,
lists and removes a host worktree through the shared lifecycle, recovers a lost
reply by operation inspection, and covers repeated callbacks, changed selections,
unclaimed reservations, revoked authority and unknown or retired methods.
`MCPProxyClientTests` refuses lifecycle dispatch to a real stdio provider whose
marker is missing or different, before any host invocation or `tools/call`.

`PluginWorktreeConsumerTests` runs a separately built consumer against the current
host over the private socket. Creation and a deliberately dropped reply run in one
host test process; that host exits, and a second host process opens the same
store, answers the consumer's operation inspection and removes the worktree. A
separate case serves a host without the contract marker and requires the consumer
to refuse before any lifecycle call.

In an isolated checkout of the consumer repository under review, copy
`Tests/ComputerMCPMacOSTests/Fixtures/HostWorktreeConsumerBridgeTests.swift.txt`
from this repository to `Tests/CodexAdapterTests/HostWorktreeConsumerBridgeTests.swift`
and build its tests with SwiftPM's native build system. From this repository run:

```sh
COMPUTER_MCP_TEST_PLUGIN_CONSUMER_WORKTREE=/absolute/path/to/isolated/plugin-checkout \
  /usr/bin/swift test --build-system native --filter PluginWorktreeConsumerTests
```

Record both revisions and remove the copied fixture and isolated consumer checkout
after the run. The consumer process uses private HOME, TMPDIR and database state
and invokes no vendor model or user App Server. This test validates the private
host-service contract; it does not establish plugin enablement, delegated-principal
launches or installed-App TCC acceptance.

## Host worktree native acceptance

The named **Host worktree HTTP acceptance** invocation is mandatory when accepting
changes to the worktree lifecycle. It uses isolated repositories and file-backed
hosts with production permission admission, Darwin execution and HTTP transport.
Run it for each supported Git binary, recording the host revision, Git version,
command and result:

```sh
COMPUTER_MCP_TEST_WORKTREE_HTTP_ACCEPTANCE=1 \
COMPUTER_MCP_TEST_WORKTREE_GIT=/absolute/path/to/git \
  /usr/bin/swift test --build-system native --no-parallel \
  --filter 'WorktreeHTTPAcceptanceTests|WorktreeHTTPAdmissionTests|WorktreeHTTPRestartTests'
```

The primary create/edit/build/commit/rebase/merge/remove/delete sequence uses one
session without approval or reconnect, in standalone and App-managed hosts.
Separate cases cover standing-authority reconnect, foreign principals, expired
connection consent, and a killed host reopening persisted state. Restart marks
lost executions interrupted without replay and checks retained commit, tag, tree
and blob objects after branch deletion and garbage collection. The restart child
fixture is started only by its parent test.

The named **Host worktree cold build acceptance** runs
`GatewayWorktreeBuildTests/coldNativePackageBuildAndFilteredTests` with
`COMPUTER_MCP_WORKTREE_BUILD_SPEC` naming a JSON object containing `source`,
`mirrors`, `locations`, `swift`, `sdk`, `filter` and `evidence`. `source` is a
fresh disposable source archive; `mirrors` contains independent local Git mirrors;
`locations` maps dependency URLs to mirror names. The test copies these into an
isolated host worktree, launches a native build and the selected tests through
production execution admission, and uses private home and SwiftPM caches. Run it
on both the host candidate and a pinned representative plugin. Record dependency
pins, durations and storage sizes; remove all disposable inputs afterward.

The named **Owner database upgrade acceptance** invocation is
`OwnerDatabaseUpgradeAcceptanceTests` with `COMPUTER_MCP_TEST_OWNER_DB_COPY` naming
an explicitly authorized, disposable copy directory containing `gateway.sqlite`,
`computer-mcp.toml` and `source-base.txt` (the original manifest's base URL).
Acquire the source files read-only and never open the installed database with
SQLite. The test opens a second scratch copy, activates its upgraded manifest,
compares identities, stored rows and permission migration, and checks retry.
Verify the originals remain unchanged and delete both copies after the run.
These opt-in cases being skipped does not constitute acceptance.

## Native catalog fixture acceptance

The Validation catalog fixture test requires an explicit native CLI path. The
formal `validation` stage in `Scripts/release-checks.json` builds the CLI in the
current checkout and binds it to `COMPUTER_MCP_EXECUTABLE` before running the
Validation tests, including both catalog profiles. To run the catalog suite
directly against this checkout:

```sh
COMPUTER_MCP_EXECUTABLE="$PWD/.build/debug/computer-mcp" \
  /usr/bin/swift test --package-path Tools/Validation --build-system native \
  --filter CapabilityFixturePlanTests
```

Direct test invocations without that opt-in skip the catalog test. The formal
check supplies it on every run; a skip is not catalog acceptance. Independent read
probes require both a read-only capability and its read-only annotation; a
permission request is not an unattended read probe.

## Builtin catalog snapshot

`BuiltinToolCatalogSnapshotTests` compares the complete host-owned MCP catalog
with `Tests/ComputerMCPMacOSTests/Fixtures/builtin-tool-catalog.json`. It enables every
default builtin, skills, CLI/MCP gateway surfaces and processes,
and includes runtime discovery, execution owners, permission requirements,
Computer Use and remote management. An isolated project, an in-memory database, empty plugin
sources and a downstream stub keep discovery independent of installed tools,
user directories and network access. No tool is executed.

The snapshot records exported names, titles, descriptions, schemas, annotations,
metadata, permission requirements, classification risk, project requirement,
local-only and network flags. JSON keys are sorted; failures identify added, removed
and changed tools and fields. Update it **only for intentional changes that receive review**:

```sh
COMPUTER_MCP_UPDATE_CATALOG_SNAPSHOT=1 /usr/bin/swift test \
  --filter BuiltinToolCatalogSnapshotTests
git diff -- Tests/ComputerMCPMacOSTests/Fixtures/builtin-tool-catalog.json
/usr/bin/swift test --filter BuiltinToolCatalogSnapshotTests
```

`python3 Scripts/verify-module-graph.py package` checks declared SwiftPM target
dependencies against the layers, permitted same-layer edges and macOS boundaries
in `Scripts/module-graph.json`. The package boundary gate checks neutral source
imports and system paths. Tests live with their owning targets under
`Tests/<Target>Tests/`; macOS composition tests and their copied fixtures live in
`Tests/ComputerMCPMacOSTests/`.

## Command hierarchy

```text
computer-mcp-validate test-case list|validate
computer-mcp-validate runbook generate
computer-mcp-validate inventory generate
computer-mcp-validate fixture project generate
computer-mcp-validate fixture manifest generate
computer-mcp-validate fixture mcp serve
computer-mcp-validate probe app catalog|call|full-catalog
computer-mcp-validate probe provider discover
computer-mcp-validate probe http call
computer-mcp-validate probe downstream verify
computer-mcp-validate probe gateway verify
computer-mcp-validate evidence correlate|verify
computer-mcp-validate report generate|verify
computer-mcp-validate report verification-record generate|verify
computer-mcp-validate report release-manifest|verify-release-manifest
```

Use `--help` at every level for authoritative arguments.

The downstream HTTP Validation Test Case pins the official
`@modelcontextprotocol/server-everything` package at `2026.7.4` and runs its
`streamableHttp` transport on loopback. The Validation Run must record the package
version and registry integrity with its external evidence; do not use an unpinned
`latest` package in readiness evidence.

## Canonical Test Case catalog

`validation-test-cases.json` is the only maintained Test Case catalog. Swift
code does not duplicate scenario definitions. Its `schema_version` is 1 and
each Test Case contains exactly:

```text
id
category
transports
profiles
prerequisites
steps[{id,instruction}]
expected_results
evidence_requirements[{kind,correlation_key,description}]
cleanup_steps
risk_level
```

Generate a reviewable runbook from the catalog:

```sh
/usr/bin/swift run --package-path Tools/Validation \
  computer-mcp-validate test-case validate
/usr/bin/swift run --package-path Tools/Validation \
  computer-mcp-validate runbook generate --output validation-runbook.md
```

Actions against real ChatGPT, Safari, OpenAI Secure MCP Tunnel, Cloudflare
Tunnel, the installed App or user-owned provider sessions belong only in
Validation Runs. They never become automated Swift tests. Opt-in package
regressions may use an explicitly selected native executable against disposable
local state and loopback fixtures; they do not produce external-consumer or
production-readiness evidence.

Automated fixtures use repository-local ignored build storage or a uniquely
created temporary directory. They never use Desktop, Documents, iCloud Drive,
or another user-content directory. Fixture state is removed after its owned
processes stop; cleanup failure fails validation.

## Disposable GUI target

`Tests/ComputerMCPMacOSTests/Fixtures/gui_acceptance.swift` is an AppKit target for
manual Validation Runs. It exposes a counter and two buttons, writes its PID,
counter and running state to an explicitly supplied receipt, and closes after
120 seconds. It is a copied test resource, not an automatically launched test.
Build a private target from the repository root:

```sh
GUI_RUN=$(mktemp -d /tmp/computer-mcp-gui.XXXXXX)
GUI_APP="$GUI_RUN/GUI Fixture.app"
mkdir -p "$GUI_APP/Contents/MacOS"
cp Tests/ComputerMCPMacOSTests/Fixtures/gui_acceptance.plist "$GUI_APP/Contents/Info.plist"
/usr/bin/swiftc -swift-version 6 -parse-as-library \
  Tests/ComputerMCPMacOSTests/Fixtures/gui_acceptance.swift \
  -o "$GUI_APP/Contents/MacOS/GUIFixture" -framework AppKit
/usr/bin/open -n -W "$GUI_APP" --args "$GUI_RUN/state.json"
```

The final command waits for this target to exit. Drive it from a separate
terminal or authorized MCP client using a disposable Gateway configuration and
project rooted at `GUI_RUN`. Do not point acceptance commands at the normal
App control socket. Keep the receipt and raw results in the Validation Run.

For CUA, first discover the actual authorized catalog and observe this target
using its receipted PID. Perform one increment and observe the counter again.
For the AX path, query that PID with `computer.accessibility.query`; identify
`fixture-increment` from the returned references, perform its `AXPress`, then
query `fixture-counter` and verify `AXValue` equals `Count 1`. References come
from the current query, not a saved child path. Independently require the
receipt's counter to equal one. Use a fresh target for each provider path.

Record caller executable/signing identity, permission state, vendor errors and
whether a system authorization flow occurred. A successful catalog or AX test
does not prove CUA execution. If an action reports an error, observe the target
and receipt before considering a retry; an error may accompany an effective
action. Never automatically repeat an uncertain CUA action through AX.
Use the close button or the bounded automatic exit, and confirm both the
receipt's stopped state and the launched target's process exit before cleanup.
An error returned by the close action is not itself proof of failed cleanup.

## Plugin acceptance

Host contract tests use local fixture adapters for callbacks, permissions, routing,
connection lifetime and cleanup. Installed release checks inspect a selected
plugin through the generic management CLI. Codex runtime and end-to-end
acceptance belong to the [Codex plugin](https://github.com/computer-mcp/plugin-codex).

## Evidence contract

Validation Evidence Bundle schema 3 uses three layers:

- `contract`: static inventory and schema identity;
- `runtime`: transport request, execution, audit, and independent result;
- `external_consumer`: consumer result correlated across its transport to the
  same gateway request, audit record, and result.

The consumer is represented by `consumer.kind` and `transport`, so the schema
supports ChatGPT, a standard MCP client behind Cloudflare, and future external
consumers without consumer-specific evidence fields.

Correlation starts from a strict schema-2 **Validation Observation Bundle**.
Every observation supplies the Test Case, explicit assertion IDs, the Gateway
request ID returned by Computer MCP, and independently observed cleanup/result
digests. External-consumer observations additionally supply
`consumer_result_id`, such as a stable result item in the maintained ChatGPT
response. `transport_request_id` is required for runtime observations and
optional for an external consumer whose UI does not expose its MCP JSON-RPC ID.
The local audit must still contain the transport request when that transport
can observe it. No local value is presented as if ChatGPT supplied it.

Schema 3 records the reviewed result class and the dispatched call's admission
record. Each request has exactly one terminal audit row. `passed` requires an
`allowed` terminal without an error, plus one matching `permission.admitted`
record written before gateway dispatch. The admission and terminal must identify
the same request, caller, profile, capability, input and transport. An admission
never proves an outcome. `expected_denial` requires a `denied` terminal with a
stable error code. A pre-admission denial or failure has only its terminal;
a dispatched failure also retains its admission. Owner Control Socket commands
use their separate terminal recorder. A `failed` outcome never proves acceptance.
Missing, duplicate or mismatched audit records reject the evidence.

The lifecycle is:

```text
Validation Test Case
  -> consumer or runtime observation
  -> Validation Observation Bundle
  -> exact GRDB audit correlation
  -> sealed Validation Evidence Bundle
  -> fail-closed Production Readiness Report
```

For example, a ChatGPT observation uses `layer = external_consumer`,
`consumer.kind = chatgpt`, `transport = openai_secure_mcp_tunnel`, a stable
`consumer_result_id`, the returned `gateway_request_id`, Tunnel provenance,
explicit `step.*` and `expected_result.*` assertions, and an independently
captured `cleanup.*` postcondition. It does not invent a transport request ID
that Safari does not expose.

Local Control Socket and Gateway Socket calls can produce observations through
`probe app call --observations ...`. An authenticated full-catalog runtime probe
may use the OpenAI Secure MCP Tunnel identity only when the audit-derived Tunnel
instance, Tunnel profile, and Gateway Socket connection are all present; it
remains runtime evidence and cannot claim a ChatGPT consumer result.

`probe http call --observations ...` requires a consumer kind and tunnel
profile ID for named Cloudflare observations. The isolated
`cloudflare_quick_tunnel` probe records runtime evidence with an ephemeral
instance ID, no consumer or release profile, and a `local-app` caller on the
inner `streamable_http` audit. The App's authenticated Quick Tunnel uses
`cloudflare-tunnel` and records its own tunnel instance and name on
`cloudflare_tunnel` audit events. Verify each named deployment separately.

`evidence correlate` queries the unique terminal and any
required matching admission for every Gateway request, then seals both snapshots
in the canonical Evidence Bundle.

The specialized release-manifest catalog contains 22 publisher-verifiable Test
Cases, all required when generating that manifest. It includes the isolated
Quick Tunnel boundary plus automated named-tunnel lifecycle, authentication,
cleanup, and profile-separation coverage. A live Cloudflare named deployment is
outside this catalog because its account, domain, public hostname, and runtime
token are owned by the deploying user. The Cloudflare runbook remains the
deployment acceptance procedure when a user chooses that transport.

Mutation probes call granted operations directly. A `permission.required` result contains durable request IDs and the `_permission_request_ids` retry field. The local owner answers in the App or through `computer-mcp permissions answer`; the original caller then explicitly retries the same tool with unchanged arguments and every request ID. Only this time applies to one matching retry and the execution it starts. The validation client checks this structured contract and never repeats an operation automatically.

Cancellation delivery and downstream execution are distinct observations. The
downstream lifecycle fixture requires its task's cancellation marker as an
independent stopping postcondition and records the host execution receipt with
`mcp.requests.read` separately (`server`, `request_id`, bounded `offset` and
`max_bytes`); a sent notification alone does not pass that lifecycle case.

The full-catalog probe still calls every advertised tool and requires one
correlated audit row and an independently validated result per call.

PASS fails closed unless every applicable Test Case, capability, profile,
transport, request, audit record, and independent result correlation is
present. Evidence generated only by probes remains pending.

## Artifacts

Raw run data and secrets stay outside the repository. The repository may
contain only a redacted Production Readiness Report and a SHA256 manifest for
its external Validation Evidence Bundles.

Generate both report formats:

```sh
/usr/bin/swift run --package-path Tools/Validation \
  computer-mcp-validate report generate \
  --inventory capability-inventory.json \
  --fixture capability-fixture.json \
  --evidence-bundle validation-evidence.json \
  --json production-readiness-report.json \
  --markdown production-readiness-report.md
```

The command exits unsuccessfully when the report is not ready.

To produce the optional public summary-only manifest, first verify the same
final App, embedded CLI, notarized DMG, private evidence archive, and all five
redacted journey/platform verification records. Then run
`report release-manifest`. The command accepts every Evidence Bundle used by
the ready report, verifies that each bundle is
bound to the final App and CLI digests, requires all 22 canonical Test Cases,
and emits
`Computer-MCP-<version>-EvidenceManifest.json`. It publishes hashes, Test Case IDs,
transports, and profiles only; request IDs, audit IDs, consumer result IDs,
credentials, raw inputs/outputs, and local paths remain in the private archive.

The five `--verification-record id=path` IDs required for this manifest are:

- `journey.local`
- `journey.chatgpt`
- `journey.cloudflare`
- `platform.apple_silicon_native`
- `platform.rosetta_x86_64`

Create each record with `report verification-record generate`. The command
hashes separate redacted procedure, result, and cleanup records, binds those
hashes to the final App executable, embedded CLI, DMG, version, build, commit,
and Team ID, and writes a sealed schema-1 document. It never copies the source
records into its JSON or terminal output. Use `report verification-record
verify` before packaging private evidence; arbitrary files are not accepted by
`report release-manifest` as verification records.

Keep the final redacted evidence directory outside the repository with this
layout:

```text
production-readiness-report.json
evidence-bundles/*.json
verification-records/journey.local.json
verification-records/journey.chatgpt.json
verification-records/journey.cloudflare.json
verification-records/platform.apple_silicon_native.json
verification-records/platform.rosetta_x86_64.json
```

Additional redacted supporting records may sit below the same directory. Seal
the directory without copying it into the repository:

```sh
Scripts/package-validation-evidence.sh \
  --source <external-redacted-evidence-directory> \
  --output <external-private-evidence-archive.tar.gz>
```

The packager verifies the ready report, every Evidence Bundle, the exact five
verification records, candidate consistency, report-to-bundle membership, and
secret/path redaction. It rejects symlinks, special files, empty files, and
credential-like filenames, then writes a separate `.sha256` receipt. The
resulting private archive is the file passed to `report release-manifest`.

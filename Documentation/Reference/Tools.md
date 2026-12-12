# Tools Reference

Local gateway and coding tools advertise a human-readable `title`, explicit
input schema, generic structured-result output schema, and operational
annotations. Successful calls return the same bounded JSON value as readable
JSON text and as `structuredContent.result`. Downstream MCP tools keep their
provider-declared schemas and result shape when the Swift SDK exposes them.

## Permission requirements and retry

The [catalog table](#catalog-permission-requirements) states each tool’s declared
permissions, values, Full access flag and conditional requirements. A declaration
does not make an execution backend available. See the [execution availability matrix](../Architecture/SecurityAndPrivacy.md#execution-admission).
Privacy permissions use `allow` in TOML (`access` in Codable values). Path-bearing
calls additionally check every canonical path: Project `read`/`write`, Files and
Folders `read` where applicable, and fixed host-data denials. The matrix also
describes the current refusal of host file and Git writes in both modes.
A tool's preview/dry-run flag does not lower its
catalog requirement. Plugin contributions add Plugin `use`; for plugin-owned MCP
servers that replaces the directly registered MCP server permission. Aggregate
catalogs include only entries visible under the corresponding permissions.

Execution continuation entries refer to the live authority of the originating
execution, including its one-time grants; they do not require a new standing grant
or permit another launch. Listings filter by that authority. Forwarders resolve
the target's requirements as for a direct call.

Tool listings publish the host declaration in `_meta.computer_mcp.requirements`.
Requestable tools remain discoverable within managed limits; listing does not
confer permission. The host resolves argument paths, project identity and plugin
or server provenance before evaluating every call.

`permission.required` returns `request_ids`, `request_group_id`, `requests` and
`retry`. Each request names its principal, permission, object, required value,
scope, purpose when available, expiry and local owner. After the owner answers,
retry the same tool and unchanged arguments with `_permission_request_ids` set
to all returned UUIDs. The host strips this reserved field before dispatch and
binds it to the exact invocation, route and current authority. Answers never
execute or automatically replay a call. Permission and execution availability are
independent: a retry still requires an enforceable execution context and can
return unavailable after permission is granted. Explicit denies and managed
exclusions produce refusals without pending requests.

A host file tool may discover another required folder while accessing a file or
instruction chain. That access fails and returns requests bound to the original
call. `call_dispatched: true` distinguishes this failure from admission requests
(`false`). Earlier operations may have had effects: review them before explicitly
retrying. An answer applies to the retry, never to the already admitted call.
Directory inventories omit inaccessible children without requesting access to them.
A `permission.denied` response does not state whether the call had already started;
review the operation's result and effects before retrying.

Programs can discover missing hosts through the execution's egress proxy and
missing readable folders through trusted system sandbox reports. The denied
operation still fails. Folder reports are best effort: missing reports or reports
whose process lifetime cannot be attributed produce no request. Explicit denies,
managed exclusions and fixed sandbox boundaries, including host data, produce none.
The root process is recorded before release. A descendant becomes attributable
only after the host verifies its membership; its first report can be lost, as can
reports from short-lived descendants or while the system log reader is starting.
Reports arriving after a synchronous result are not added to that already returned
result. A retained execution's later result read can expose them.

Known loopback destinations are refused without a request. An ungranted hostname
produces its host request before DNS resolution. Once granted, its resolved
addresses must still pass the fixed address and route boundaries; a hostname
answer cannot open loopback or override those boundaries.
If an admitted destination needs Local network, it can produce another request
and require a further explicit retry carrying the earlier answer.

Execution results retain their handles, output, exit status and provider errors.
When requests are available, `_meta.computer_mcp.permission_requests` and
`structuredContent.gateway_execution.permission_requests` contain groups with the
same request and retry fields, `call_dispatched: true`, `execution_id`, and
`original_call` (`tool` and `project_id`). Each runtime `request_group_id` is its
execution ID: identical calls can have separate retry groups, whose IDs must not
be combined. Control-interface errors also include these groups in the error's
`permission_requests` field while preserving the provider's error details.
Process and shell snapshots can also include `permission_request_ids`. Retry
the original call with unchanged arguments, not the result-reading call. Only an
explicit retry receives the answered permissions, including earlier **Only this
time** answers carried by that retry. The running execution's grants stay fixed.

Cold dynamic downstream tool calls can return `permission.catalog_required`.
First make an admitted `mcp.tools.list` request to establish the exact catalog;
then retry the tool call. Discovery that needs a program launch is subject to
its own execution context and may be unavailable.

## Catalog permission requirements

This table is checked against the complete host catalog snapshot by
`BuiltinToolCatalogSnapshotTests`. Each host tool has exactly one row. Dynamic
CLI trees and downstream/plugin tools follow the conditional rules in their
sections below.

The permissions column records the catalog declaration. **Retained execution**
conditions use the originating execution’s live grants, including Only this time,
instead of obtaining fresh standing permissions; the declaration’s read/write
values describe the continuation's operation. **Forward** checks the resolved
target's requirements, including its Full access flag. **No** only means the
wrapper's own declaration does not require Full access. Plugin-owned MCP targets
use Plugin `use` in place of the directly registered MCP server permission.
Catalog selections filter entries under their corresponding permissions.

<!-- tool-requirements:start -->
| Tool | Declared permissions | Full access required | Conditions |
| --- | --- | --- | --- |
| `archive.create` | Project `write`; Resolved paths (read, write) | No | None |
| `archive.extract` | Project `write`; Resolved paths (read, write) | No | None |
| `archive.list` | Project `read`; Resolved paths (read) | No | None |
| `archive.read_file` | Project `read`; Resolved paths (read) | No | None |
| `cli.describe` | Machine information `allow` | No | None |
| `cli.exec` | Project `write` | No | Start execution; Plugin `use` if contributed: CLI argument id |
| `cli.help` | Machine information `allow` | No | None |
| `cli.list` | Machine information `allow` | No | None |
| `cli.status` | Machine information `allow` | No | None |
| `computer.accessibility.action` | Desktop control `allow` | No | None |
| `computer.accessibility.query` | Screen `allow` | No | None |
| `computer.displays` | Screen `allow` | No | None |
| `computer.keyboard.key` | Desktop control `allow` | No | None |
| `computer.keyboard.text` | Desktop control `allow` | No | None |
| `computer.permissions` | Screen `allow` | No | None |
| `computer.pointer.click` | Desktop control `allow` | No | None |
| `computer.pointer.move` | Desktop control `allow` | No | None |
| `computer.pointer.position` | Screen `allow` | No | None |
| `computer.screenshot` | Screen `allow` | No | None |
| `computer.scroll` | Desktop control `allow` | No | None |
| `computer.verify` | Screen `allow` | No | None |
| `computer.windows` | Screen `allow` | No | None |
| `csv.read` | Project `read`; Resolved paths (read) | No | None |
| `env.describe` | Machine information `allow` | No | None |
| `file.append` | Project `write`; Resolved paths (write) | No | None |
| `file.chmod` | Project `write`; Resolved paths (write) | No | None |
| `file.compare_trees` | Project `read`; Resolved paths (read) | No | None |
| `file.copy` | Project `write`; Resolved paths (read, write) | No | None |
| `file.count` | Project `read`; Resolved paths (read) | No | None |
| `file.diff` | Project `read`; Resolved paths (read) | No | None |
| `file.disk_usage` | Project `read`; Resolved paths (read) | No | None |
| `file.download` | Project `write`; Resolved paths (write) | No | Network URL: url |
| `file.duplicates` | Project `read`; Resolved paths (read) | No | None |
| `file.exists` | Project `read`; Resolved paths (read) | No | None |
| `file.find` | Project `read`; Resolved paths (read) | No | None |
| `file.hash` | Project `read`; Resolved paths (read) | No | None |
| `file.head` | Project `read`; Resolved paths (read) | No | None |
| `file.hexdump` | Project `read`; Resolved paths (read) | No | None |
| `file.insert_text` | Project `write`; Resolved paths (write) | No | None |
| `file.list` | Project `read`; Resolved paths (listDirectory) | No | None |
| `file.metadata` | Project `read`; Resolved paths (read) | No | None |
| `file.mkdir` | Project `write`; Resolved paths (write) | No | None |
| `file.move` | Project `write`; Resolved paths (write) | No | None |
| `file.outline` | Project `read`; Resolved paths (read) | No | None |
| `file.permissions` | Project `read`; Resolved paths (read) | No | None |
| `file.read` | Project `read`; Resolved paths (read) | No | None |
| `file.read_context` | Project `read`; Resolved paths (read) | No | None |
| `file.read_files` | Project `read`; Resolved paths (read) | No | None |
| `file.read_lines` | Project `read`; Resolved paths (read) | No | None |
| `file.read_window` | Project `read`; Resolved paths (read) | No | None |
| `file.readlink` | Project `read`; Resolved paths (read) | No | None |
| `file.remove_xattr` | Project `write`; Resolved paths (write) | No | None |
| `file.replace_lines` | Project `write`; Resolved paths (write) | No | None |
| `file.replace_text` | Project `write`; Resolved paths (write) | No | None |
| `file.resolve` | Project `read`; Resolved paths (read) | No | None |
| `file.search` | Project `read`; Resolved paths (read) | No | None |
| `file.stat` | Project `read`; Resolved paths (read) | No | None |
| `file.symlink` | Project `write`; Resolved paths (read, write) | No | None |
| `file.tail` | Project `read`; Resolved paths (read) | No | None |
| `file.timeline` | Project `read`; Resolved paths (read) | No | None |
| `file.touch` | Project `write`; Resolved paths (write) | No | None |
| `file.trash` | Project `write`; Resolved paths (write) | No | None |
| `file.tree` | Project `read`; Resolved paths (listDirectory) | No | None |
| `file.type` | Project `read`; Resolved paths (read) | No | None |
| `file.volume_info` | Project `read`; Resolved paths (read) | No | None |
| `file.write` | Project `write`; Resolved paths (write) | No | None |
| `file.write_files` | Project `write`; Resolved paths (write) | No | None |
| `file.xattrs` | Project `read`; Resolved paths (read) | No | None |
| `git.add` | Project `write`; Resolved paths (write) | No | None |
| `git.blame` | Project `read`; Resolved paths (read) | No | None |
| `git.branch` | Project `read`; Resolved paths (read) | No | None |
| `git.branch_create` | Project `write`; Resolved paths (read) | Yes | None |
| `git.branch_delete` | Source Project `write`; Resolved paths (read) | No | None |
| `git.branch_rename` | Project `write`; Resolved paths (read) | Yes | None |
| `git.branch_switch` | Project `write`; Resolved paths (read) | Yes | None |
| `git.clean` | Project `write`; Resolved paths (write) | No | None |
| `git.clean_preview` | Project `read`; Resolved paths (read) | No | None |
| `git.commit` | Project `write`; Resolved paths (write) | No | None |
| `git.commit_files` | Project `read`; Resolved paths (read) | No | None |
| `git.compare_refs` | Project `read`; Resolved paths (read) | No | None |
| `git.config` | Project `read`; Resolved paths (read) | No | None |
| `git.conflicts` | Project `read`; Resolved paths (read) | No | None |
| `git.diff` | Project `read`; Resolved paths (read) | No | None |
| `git.diff_check` | Project `read`; Resolved paths (read) | No | None |
| `git.diff_summary` | Project `read`; Resolved paths (read) | No | None |
| `git.file_at_revision` | Project `read`; Resolved paths (read) | No | None |
| `git.file_history` | Project `read`; Resolved paths (read) | No | None |
| `git.files` | Project `read`; Resolved paths (read) | No | None |
| `git.grep` | Project `read`; Resolved paths (read) | No | None |
| `git.ignored` | Project `read`; Resolved paths (read) | No | None |
| `git.is_ancestor` | Project `read`; Resolved paths (read) | No | None |
| `git.log` | Project `read`; Resolved paths (read) | No | None |
| `git.merge` | Source Project `write`; Resolved paths (read) | No | None |
| `git.merge_base` | Project `read`; Resolved paths (read) | No | None |
| `git.reflog` | Project `read`; Resolved paths (read) | No | None |
| `git.refs` | Project `read`; Resolved paths (read) | No | None |
| `git.remotes` | Project `read`; Resolved paths (read) | No | None |
| `git.resolve_ref` | Project `read`; Resolved paths (read) | No | None |
| `git.restore_worktree` | Project `write`; Resolved paths (write) | No | None |
| `git.root` | Project `read`; Resolved paths (read) | No | None |
| `git.show` | Project `read`; Resolved paths (read) | No | None |
| `git.staged_file` | Project `read`; Resolved paths (read) | No | None |
| `git.stash_push` | Project `write`; Resolved paths (write) | Yes | None |
| `git.stash_show` | Project `read`; Resolved paths (read) | No | None |
| `git.stashes` | Project `read`; Resolved paths (read) | No | None |
| `git.status` | Project `read`; Resolved paths (read) | No | None |
| `git.submodules` | Project `read`; Resolved paths (read) | No | None |
| `git.tag_create` | Project `write`; Resolved paths (read) | Yes | None |
| `git.tag_delete` | Project `write`; Resolved paths (read) | Yes | None |
| `git.tag_show` | Project `read`; Resolved paths (read) | No | None |
| `git.tags` | Project `read`; Resolved paths (read) | No | None |
| `git.tracking_status` | Project `read`; Resolved paths (read) | No | None |
| `git.unstage` | Project `write`; Resolved paths (write) | No | None |
| `git.worktree_add` | Source Project `write`; Resolved paths (read) | No | None |
| `git.worktree_list` | Project `read`; Resolved paths (read) | No | None |
| `git.worktree_remove` | Project `write`; Resolved paths (read) | No | None |
| `image.info` | Project `read`; Resolved paths (read) | No | None |
| `json.read` | Project `read`; Resolved paths (read) | No | None |
| `json.write` | Project `write`; Resolved paths (write) | No | None |
| `jsonl.read` | Project `read`; Resolved paths (read) | No | None |
| `logs.query` | Unified logs `allow` | No | None |
| `macos.applications` | Machine information `allow` | No | None |
| `macos.default_application` | Machine information `allow`; Resolved paths (read) | No | None |
| `macos.frontmost_application` | Machine information `allow` | No | None |
| `macos.running_applications` | Machine information `allow` | No | None |
| `macos.screens` | Machine information `allow` | No | None |
| `macos.spotlight_search` | Machine information `allow`; Resolved paths (read) | No | None |
| `macos.user_directories` | Machine information `allow` | No | None |
| `markdown.frontmatter` | Project `read`; Resolved paths (read) | No | None |
| `markdown.link_check` | Project `read`; Resolved paths (read) | No | None |
| `markdown.links` | Project `read`; Resolved paths (read) | No | None |
| `markdown.section` | Project `read`; Resolved paths (read) | No | None |
| `markdown.tables` | Project `read`; Resolved paths (read) | No | None |
| `mcp.connections.close` | MCP server `all` (argument server) | No | Plugin `use` if contributed: MCP argument server |
| `mcp.events.read` | MCP server `read` (argument server) | No | Plugin `use` if contributed: MCP argument server |
| `mcp.prompts.get` | MCP server `read` (argument server) | No | Plugin `use` if contributed: MCP argument server |
| `mcp.prompts.list` | MCP server `read` (argument server) | No | Plugin `use` if contributed: MCP argument server |
| `mcp.requests.cancel` | MCP server `all` (argument server) | No | Retained execution cancel (request_id); Plugin `use` if contributed: MCP argument server |
| `mcp.requests.list` | MCP server `read` (argument server) | No | Retained execution list; Plugin `use` if contributed: MCP argument server |
| `mcp.requests.read` | MCP server `read` (argument server) | No | Retained execution read (request_id); Plugin `use` if contributed: MCP argument server |
| `mcp.resources.list` | MCP server `read` (argument server) | No | Plugin `use` if contributed: MCP argument server |
| `mcp.resources.read` | MCP server `read` (argument server) | No | Plugin `use` if contributed: MCP argument server |
| `mcp.resources.templates.list` | MCP server `read` (argument server) | No | Plugin `use` if contributed: MCP argument server |
| `mcp.servers.list` | MCP server `read` (catalog) | No | Plugin `use` if contributed: MCP catalog |
| `mcp.servers.status` | MCP server `read` (argument server) | No | Plugin `use` if contributed: MCP argument server |
| `mcp.tools.call` | None | No | Forward tool(arguments) on server; check target requirements |
| `mcp.tools.describe` | MCP server `read` (argument server) | No | Plugin `use` if contributed: MCP argument server |
| `mcp.tools.find` | MCP server `read` (argument server) | No | Plugin `use` if contributed: MCP argument server |
| `mcp.tools.list` | MCP server `read` (argument server) | No | Plugin `use` if contributed: MCP argument server |
| `media.info` | Project `read`; Resolved paths (read) | No | None |
| `network.arp` | Machine information `allow` | No | None |
| `network.connections` | Machine information `allow` | No | None |
| `network.dns` | Machine information `allow` | No | None |
| `network.hardware_ports` | Machine information `allow` | No | None |
| `network.http_check` | Machine information `allow` | No | None |
| `network.interfaces` | Machine information `allow` | No | None |
| `network.listeners` | Machine information `allow` | No | None |
| `network.locations` | Machine information `allow` | No | None |
| `network.ping` | Machine information `allow` | No | None |
| `network.proxy` | Machine information `allow` | No | None |
| `network.resolve` | Machine information `allow` | No | None |
| `network.routes` | Machine information `allow` | No | None |
| `network.services` | Machine information `allow` | No | None |
| `network.tcp_check` | Machine information `allow` | No | None |
| `network.vpn` | Machine information `allow` | No | None |
| `network.wifi` | Machine information `allow` | No | None |
| `pdf.info` | Project `read`; Resolved paths (read) | No | None |
| `pdf.text` | Project `read`; Resolved paths (read) | No | None |
| `plist.read` | Project `read`; Resolved paths (read) | No | None |
| `plist.write` | Project `write`; Resolved paths (write) | No | None |
| `plugin.artifacts` | Machine information `allow` | No | None |
| `plugin.configure` | None | Yes | None |
| `plugin.describe` | Machine information `allow` | No | None |
| `plugin.disable` | None | Yes | None |
| `plugin.enable` | None | Yes | None |
| `plugin.install` | None | Yes | None |
| `plugin.list` | Machine information `allow` | No | None |
| `plugin.search` | Machine information `allow` | No | None |
| `plugin.uninstall` | None | Yes | None |
| `plugin.update` | None | Yes | None |
| `policy.probe` | None | No | None |
| `process.cancel` | Project `write` | No | Retained execution cancel (process_id) |
| `process.list` | Project `read` | No | Retained execution list |
| `process.read` | Project `read` | No | Retained execution read (process_id) |
| `process.spawn` | Project `write` | No | Start execution; Plugin `use` if contributed: CLI argument id |
| `process.write` | Project `write` | No | Retained execution input (process_id) |
| `profile.limit` | None | No | None |
| `profile.show` | None | No | None |
| `project.add` | None | Yes | None |
| `project.agent_files` | Project `read`; Resolved paths (read) | No | None |
| `project.archive_files` | Project `read`; Resolved paths (read) | No | None |
| `project.artifact_directories` | Project `read`; Resolved paths (read) | No | None |
| `project.asset_files` | Project `read`; Resolved paths (read) | No | None |
| `project.ci_files` | Project `read`; Resolved paths (read) | No | None |
| `project.commands` | Project `read`; Resolved paths (read) | No | None |
| `project.config_files` | Project `read`; Resolved paths (read) | No | None |
| `project.data_files` | Project `read`; Resolved paths (read) | No | None |
| `project.dependency_files` | Project `read`; Resolved paths (read) | No | None |
| `project.describe` | None | No | None |
| `project.directory_stats` | Project `read`; Resolved paths (listDirectory) | No | None |
| `project.documentation_files` | Project `read`; Resolved paths (read) | No | None |
| `project.empty_directories` | Project `read`; Resolved paths (listDirectory) | No | None |
| `project.env_files` | Project `read`; Resolved paths (read) | No | None |
| `project.executable_files` | Project `read`; Resolved paths (read) | No | None |
| `project.file_types` | Project `read`; Resolved paths (read) | No | None |
| `project.git_changes` | Project `read`; Resolved paths (read) | No | None |
| `project.grant` | None | Yes | None |
| `project.ignore_files` | Project `read`; Resolved paths (read) | No | None |
| `project.info` | Project `read`; Resolved paths (read) | No | None |
| `project.infra_files` | Project `read`; Resolved paths (read) | No | None |
| `project.instructions` | Project `read`; Resolved paths (read) | No | None |
| `project.large_files` | Project `read`; Resolved paths (read) | No | None |
| `project.list` | None | No | None |
| `project.log_files` | Project `read`; Resolved paths (read) | No | None |
| `project.manifests` | Project `read`; Resolved paths (read) | No | None |
| `project.open` | Desktop control `allow` | No | None |
| `project.outline` | Project `read`; Resolved paths (read) | No | None |
| `project.project_roots` | Project `read`; Resolved paths (read) | No | None |
| `project.recent_files` | Project `read`; Resolved paths (read) | No | None |
| `project.remove` | None | Yes | None |
| `project.repair` | None | Yes | None |
| `project.request` | None | No | None |
| `project.reveal` | Desktop control `allow` | No | None |
| `project.schema_files` | Project `read`; Resolved paths (read) | No | None |
| `project.source_files` | Project `read`; Resolved paths (read) | No | None |
| `project.status` | Project `read`; Resolved paths (read) | No | None |
| `project.symlinks` | Project `read`; Resolved paths (read) | No | None |
| `project.test_files` | Project `read`; Resolved paths (read) | No | None |
| `project.todos` | Project `read`; Resolved paths (read) | No | None |
| `runtime.owners.call` | None | No | Forward tool(arguments); check target requirements |
| `runtime.owners.list` | Project `read`; Resolved paths (read) | No | None |
| `service.status` | Machine information `allow` | No | None |
| `shell.cancel` | Project `write` | No | Retained execution cancel (session_id) |
| `shell.list` | Project `read` | No | Retained execution list |
| `shell.read` | Project `read` | No | Retained execution read (session_id) |
| `shell.run` | Project `write`; Resolved paths (write) | No | Start execution |
| `shell.spawn` | Project `write`; Resolved paths (write) | No | Start execution |
| `shell.write` | Project `write` | No | Retained execution input (session_id) |
| `skills.describe` | Skills `allow` | No | Plugin `use` if contributed: Skills skill name in root_id |
| `skills.files` | Skills `allow` | No | Plugin `use` if contributed: Skills skill name in root_id |
| `skills.frontmatter` | Skills `allow` | No | Plugin `use` if contributed: Skills skill name in root_id |
| `skills.link_check` | Skills `allow` | No | Plugin `use` if contributed: Skills skill name in root_id |
| `skills.links` | Skills `allow` | No | Plugin `use` if contributed: Skills skill name in root_id |
| `skills.list` | Skills `allow` | No | Plugin `use` if contributed: Skills argument root_id |
| `skills.outline` | Skills `allow` | No | Plugin `use` if contributed: Skills skill name in root_id |
| `skills.read` | Skills `allow` | No | Plugin `use` if contributed: Skills skill name in root_id |
| `skills.read_file` | Skills `allow` | No | Plugin `use` if contributed: Skills skill name in root_id |
| `skills.read_files` | Skills `allow` | No | Plugin `use` if contributed: Skills skill name in root_id |
| `skills.read_package` | Skills `allow` | No | Plugin `use` if contributed: Skills skill name in root_id |
| `skills.roots` | Skills `allow` | No | Plugin `use` if contributed: Skills catalog |
| `skills.search` | Skills `allow` | No | Plugin `use` if contributed: Skills argument root_id |
| `skills.search_files` | Skills `allow` | No | Plugin `use` if contributed: Skills skill name in root_id |
| `skills.section` | Skills `allow` | No | Plugin `use` if contributed: Skills skill name in root_id |
| `skills.tables` | Skills `allow` | No | Plugin `use` if contributed: Skills skill name in root_id |
| `skills.validate` | Skills `allow` | No | Plugin `use` if contributed: Skills skill name in root_id |
| `sqlite.query` | Project `read`; Resolved paths (read) | No | None |
| `sqlite.schema` | Project `read`; Resolved paths (read) | No | None |
| `structured.get` | Project `read`; Resolved paths (read) | No | None |
| `system.cpu` | Machine information `allow` | No | None |
| `system.groups` | Machine information `allow` | No | None |
| `system.info` | Machine information `allow` | No | None |
| `system.kernel` | Machine information `allow` | No | None |
| `system.load` | Machine information `allow` | No | None |
| `system.locale` | Machine information `allow` | No | None |
| `system.memory` | Machine information `allow` | No | None |
| `system.path` | Machine information `allow` | No | None |
| `system.power` | Machine information `allow` | No | None |
| `system.processes` | Machine information `allow` | No | None |
| `system.software` | Machine information `allow` | No | None |
| `system.thermal` | Machine information `allow` | No | None |
| `system.time` | Machine information `allow` | No | None |
| `system.uptime` | Machine information `allow` | No | None |
| `system.user` | Machine information `allow` | No | None |
| `system.volumes` | Machine information `allow` | No | None |
| `system.which` | Machine information `allow` | No | None |
| `toml.read` | Project `read`; Resolved paths (read) | No | None |
| `xml.read` | Project `read`; Resolved paths (read) | No | None |
| `yaml.read` | Project `read`; Resolved paths (read) | No | None |
<!-- tool-requirements:end -->

## `project.request`

Requests registration of an existing absolute folder with `path` and `access`
(`read` or `write`). It requires an authenticated principal, but no existing
Project grant or Full access. The host returns a registration request naming the
canonical folder and requested access. The local owner chooses **Allow** or
**Don't Allow**; registration has no **Only this time** option.

Allow verifies the folder and bookmark identity again, then commits registration
and the profile's standing Project permission together. Don't Allow changes
neither. Concurrent requests for the same canonical folder share its reserved
project identity. Requests for an existing project can raise its access; a
worktree inherits that grant from its source project, covering the source and its
worktrees. The local prompt shows the requested folder and the source grant root.
Retry `project.request` with unchanged arguments and its `_permission_request_ids`
after the owner answers. While pending it returns the same request. After Allow
it returns `{"project_id": "…"}` for the requested folder, including a worktree's
own ID; after Don't Allow it returns `permission.denied` without another prompt.
The retry rechecks current authority. Once registered, the next connected call
can use the project.
Registering a folder does not execute its instruction files, skills or project
configuration. Direct project registration and removal remain owner operations.

## Worktree workflow

Use `git.worktree_add` in the source project, then use its returned `project_id`
for file tools, sandbox programs and commits. Fetch and rebase explicitly when the
base advances; `git.merge` fast-forwards committed work into the source checkout.
Remove the worktree and then delete its merged branch. Standing source Project
write permission applies throughout; no new grant or reconnect is needed.
See [Worktrees](Worktrees.md) for the sequence and recovery, and the
[Git lifecycle schemas](#git-worktree-lifecycle) for arguments and results.

## Execution owners

`runtime.owners.list` lists retained work in one granted `project_id`. It
requires current Project access and matching ownership. An optional `server` filters MCP registration
IDs. `limit` defaults to 50 and accepts 1–100; pass the returned `next_cursor` as
`after` to continue. Pages contain at most 128 KiB of encoded rows, so a byte
budget can end a page before its requested count. This is a live directory;
owners may appear or expire between pages. Listing does not start providers.

Each row contains an `owner` locator, work `kind`, `uncertain` and `current`
flags, and optional registration, connection and resource identifiers. Resource
descriptions larger than 4 KiB are omitted. The locator identifies the originating
runtime, project and one host-owned lifetime. It conveys no permission and
expires when that lifetime ends. Confirmed completed Shell/process output remains
available through ordinary result reads for its retention period, independently
of execution ownership.

`runtime.owners.call` selects an exact owner when duplicate native handles are
ambiguous or a call needs a retained provider instance. It evaluates the
target's resolved requirements and current permissions. Supply the `owner` unchanged,
the same `project_id`, the gateway `tool` name and its original `arguments`:

```json
{
  "project_id": "project",
  "owner": {
    "runtime_id": "D26F63CA-B15C-423D-AB83-C1A7CABD1721",
    "project_id": "project",
    "ownership_id": "EA1521A4-3195-4E5B-9CE1-84682609E97A"
  },
  "tool": "provider.session.inspect",
  "arguments": {"session_id": "native-session"}
}
```

The selected owner must belong to the caller's authenticated principal, profile
and project. MCP calls use its original connection and registration; resource
continuations also require the matching native resource acquisition. Shell and
registered-process calls require the exact owned session or process ID. Selecting
a stale, foreign or disconnected owner fails without launching a replacement.
Owner tools cannot recursively target themselves. Native tool arguments do not
receive the locator.

A permission retry must select the same owner, tool, arguments, project and
provider identity. Changing the owner cannot reuse an answer. `target_execution` in a successful
wrapped result identifies the selected invocation; ordinary `gateway_execution`
identifies the routing call. Permission checks still run immediately before the
target executes.

## `cli.list`

Lists directly registered and Plugin-contributed CLI providers. Entries include
`has_interface` and `has_tree`; `cli.describe` provides their registration details.
Validated [CLI Trees](CLITrees.md) contribute typed tools to the same catalog.

## `cli.describe`

Returns one CLI provider's configuration metadata, mechanical interface and tree source.
Environment values are not returned.

Arguments:

```json
{
  "id": "lark"
}
```

## `cli.status`

Reports whether registered CLI provider executables can be resolved without
invoking provider command trees. Omit `id` to inspect all configured providers.

`resolution` retains `exists`, `is_executable`, `resolved_path` and
`resolution_source`, and includes `status`, `is_regular_file`, `is_script`, a
diagnostic `message` and nested `interpreters`. Inspection uses the host launch
environment merged with that CLI's `env`, including its PATH override and cwd.
An executable script can report `interpreter_unavailable` even when its file
exists and has execution permission. `passed` means static file/interpreter
checks passed, not that a command, binary format, version or permissions were
validated. `unverified` requires further inspection; it is not a successful probe.

Arguments:

```json
{
  "id": "git"
}
```

## `cli.help`

For file-backed trees, returns the declared node's description, input schema,
coverage and help argv with `executed: false`. Unknown paths are rejected.
Executable tree exporters are not run by this read-only capability.

For a CLI without a tree, accepts only an empty `path` and returns registration
metadata (`id`, `path`, `description`, `interface`, `executed: false`). Help never
starts the registered executable or an executable tree exporter.

Arguments for a file-backed tree:

```json
{
  "id": "lark",
  "path": ["im", "+chat-search"]
}
```

## `cli.exec`

CLI command-tree tools, whose names come from the configured tree, have the same
Project `write` and Plugin `use` (when contributed) requirements as `cli.exec`,
and do not declare a Full access requirement.

Executes a registered local CLI through this MCP gateway with explicit argv.
Use this for raw registrations that permit arbitrary arguments. Tree-backed
registrations use their projected typed tools and reject raw `cli.exec` and
`process.spawn` calls.

Arguments:

```json
{
  "id": "lark",
  "argv": [
    "im",
    "+chat-search",
    "--query",
    "design team",
    "--format",
    "json"
  ]
}
```

Result text contains JSON with `stdout`, `stderr`, `exit_code`, `timed_out`, and
truncation flags.

## `mcp.servers.list`

Lists TOML-registered downstream MCP servers visible to the current profile.

## `mcp.servers.status`

Reports non-executing readiness metadata for registered downstream MCP
servers without starting subprocesses or calling downstream tools. For stdio
servers it inspects the configured command and script interpreters using the
host environment merged with the server's `env`. `command_resolution` has the
same inspection fields as `cli.status`. `ready` is true when those static checks
pass, with `readiness_scope` set to `file_and_interpreter_checks`; it does not
prove initialization, tools, binary compatibility or system authorization.
For HTTP servers it reports parsed
URL metadata. Configured environment variable names are listed with values
redacted.

Arguments:

```json
{
  "server": "figma"
}
```

Omit `server` to inspect every downstream MCP server visible to the profile.

## `mcp.tools.list`

Calls downstream `tools/list` for one server. The complete paginated catalog is
filtered by the host's `allowed_tools` / `allow_any_tool` selection and the
profile's tool authority and risk limits. `profiles.mcp_servers` can explicitly
grant a registration to a local or remote profile. Counts, search results, and
descriptions use that same filtered catalog.

Arguments:

```json
{
  "server": "figma"
}
```

## `mcp.tools.describe`

Calls downstream `tools/list` for one server, then returns the exact matching
tool definition by name plus `call_context` for `mcp.tools.call`. Matching is
case-sensitive and exact; this is not semantic tool selection.

Arguments:

```json
{
  "server": "figma",
  "tool": "get_screenshot"
}
```

## `mcp.tools.find`

Calls downstream `tools/list` for one server, then filters the returned tool
definitions with deterministic string matching. It can match `name`,
`description`, or `all`; match modes are `contains`, `prefix`, `suffix`, and
`exact`. This is not semantic tool selection.

Arguments:

```json
{
  "server": "bilibili",
  "query": "video_",
  "match": "prefix",
  "field": "name",
  "case_sensitive": false,
  "max_results": 50
}
```

## `mcp.tools.call`

Calls a tool on one downstream MCP server.
The exact tool name must be selected by the host's whitelist or all-tools policy;
discovery itself grants no authority. An explicit all-tools grant includes future
tools, while a whitelist grants only its selected names. The host evaluates the actual target's requirements, selected server or plugin
permission, project scope and execution context.
Calls wait for the downstream result by default. For a long-running request
that must remain controllable by a sequential MCP consumer, set
`wait_for_result` to `false` and supply a nonempty caller-stable `request_id`.
The call then returns as soon as the downstream request is running. Use
`mcp.requests.list` for live activity, `mcp.requests.read` for its retained
result, and `mcp.requests.cancel` to request cancellation.

A supplied `request_id` deduplicates both waiting and start-only calls for the
same verified principal/profile/project and server. It must be nonempty and
at most 256 UTF-8 bytes. The same id with identical target, input and provider
configuration refers to the original dispatch; a different input is rejected.
A waiting retry returns an available complete result or directs the caller to
the receipt; it never dispatches again because output is missing. Calls without
an id have no durable deduplication contract. Unknown outcomes must be queried,
not replayed with a new id as an automatic recovery action.

Arguments:

```json
{
  "server": "figma",
  "tool": "get_screenshot",
  "arguments": {
    "fileKey": "...",
    "nodeId": "..."
  }
}
```

Start-only arguments:

```json
{
  "server": "fixture-stdio",
  "tool": "fixture_hang",
  "request_id": "caller-stable-request-id",
  "wait_for_result": false,
  "arguments": {}
}
```

## `mcp.connections.close`

Closes one exact retained downstream connection and joins its managed-process
teardown. This destructive operation affects **all work on that connection**.
Select a live owner with `runtime.owners.call` and pass `server` as the target's
only argument. Unbound or stale selections fail without starting a replacement.
Current target permissions and live ownership apply. Permission retries must
retain the same owner.

The result separates the observed outcomes:

| Field | Meaning |
| --- | --- |
| `transport_closed` | The selected local client transport has closed. |
| `managed_process_exit_confirmed` | Verified local managed-process exit; `null` for remote transport. |
| `remaining_owners` | Work leases still retained for the original connection. |
| `work_cleanup` | `confirmed` only when the managed process exited and no retained work remains; otherwise `unknown`. |

Remote transport closure does not prove remote work stopped. Provider-reported
native resources can remain uncertain after the provider exits, including
detached work. Use provider-native cleanup before closing when it can establish
completion. Unknown ownership is retained. Other connections keep running;
ordinary configuration changes do not implicitly request this stop operation.
A later new invocation may start a fresh connection under current configuration.

## `mcp.events.read`

Reads the retained connection and catalog-change events for one registered
downstream server. The query never starts or reconnects that server. Events are
in-memory observations of a particular session, with the latest 512 retained.

Pass `server`, optional `after_cursor` (default `0`), and `max_results` (1–500,
default `100`). Continue a page using both its `session_id` and `next_cursor`.
The response includes `oldest_available_cursor`, `latest_event_cursor`,
`has_more`, and `missed_events`; `cursor_state: "truncated"` reports an evicted
prefix. A continuation without `session_id` is unbound to an instance and
reports `session_verified: false`.

A session mismatch, a cursor beyond the current tail, or a continuation whose
session is unavailable returns an explicit `cursor.*` error. Start again at
`after_cursor: 0` without `session_id` to inspect the currently retained range;
this does not recover missing events. With no existing session, an initial read
returns `not_started` or `unavailable`, `session_id: null`, and an unknown missing
count (`missed_events: null`), rather than launching a provider.

## `mcp.requests.list`

Lists active downstream tool requests for one persistent provider session.
The `request_id` values are the caller-stable identifiers supplied to
`mcp.tools.call`.

## `mcp.requests.cancel`

Requests cancellation of one active downstream request by its caller-stable
`request_id`. This is a write-capability call and follows host policy. Delivery
does not prove that downstream execution stopped. Active tracking remains
until the real response or loss of the executing instance; late completion
remains queryable. Cancellation status, terminal outcome and cleanup are
reported separately. Only an owned process whose exit has been observed can
have confirmed cleanup; remote HTTP cleanup can remain unknown.

## `mcp.requests.read`

Reads the original request receipt without starting a connection or model run.
Required arguments are `server` and `request_id`; `offset` defaults to zero and
`max_bytes` defaults to 32768 (range 4–65536). Continue with `next_offset` to read
bounded UTF-8 JSON fragments. The receipt includes `state`, `cancellation`,
`cleanup`, `output_state`, byte counts, `has_more` and `truncated`. A complete
untruncated first page contains `result`; other pages use
`output_json_fragment`. Out-of-range and non-UTF-8-boundary cursors fail
explicitly. Reads are repeatable and still require the current tool grant.

Execution states are `dispatching`, `running`, `succeeded`, `failed` and
`outcome_unknown`. A lost instance cannot turn an unfinished receipt into
success or regain authority to replay it. `output_state` distinguishes
`pending`, `available`, `truncated`, `expired` and `unavailable`; a successful
empty result is not a missing result.

Retention is at most 256 KiB per result for 24 hours, with a 16 MiB aggregate
output budget. Old output may become unavailable earlier under this budget.
Up to 10,000 deduplication identities are retained; reaching the limit rejects
new dispatches before execution instead of evicting identities and risking
replay. These receipts are not a cross-restart scheduler. Stdio/HTTP providers
may not support execution recovery, and result loss is reported honestly.

## `mcp.resources.list`

Calls downstream `resources/list` for one server. Returned resources include
`read_context` for `mcp.resources.read` when a resource URI is present. This
does not read resource content.

Arguments:

```json
{
  "server": "figma",
  "cursor": "optional-page-cursor"
}
```

## `mcp.resources.templates.list`

Calls downstream `resources/templates/list` for one server. The gateway returns
templates as declared by the provider and does not expand URI templates.

Arguments:

```json
{
  "server": "figma",
  "cursor": "optional-page-cursor"
}
```

## `mcp.resources.read`

Calls downstream `resources/read` for one server and URI. The gateway forwards
the URI exactly and does not interpret it as a local filesystem or network path.

Arguments:

```json
{
  "server": "figma",
  "uri": "file:///example"
}
```

## `mcp.prompts.list`

Calls downstream `prompts/list` for one server. Returned prompts include
`get_context` for `mcp.prompts.get` when a prompt name is present. This does
not fetch prompt messages or choose a prompt semantically.

Arguments:

```json
{
  "server": "figma",
  "cursor": "optional-page-cursor"
}
```

## `mcp.prompts.get`

Calls downstream `prompts/get` for one server and prompt name. Prompt arguments,
when supplied, must be string values. The gateway forwards the name and
arguments exactly and does not interpret the returned messages.

Arguments:

```json
{
  "server": "figma",
  "name": "review",
  "arguments": {
    "path": "Sources"
  }
}
```

## MCP-Backed `[[tools]]`

Required permissions and Full access follow the underlying server/tool's
[effective risk mapping](Config.md#permissions-by-downstream-tool-risk).
A named project additionally needs Project `read` for a read-only target or
`write` for any other target. Host provisioning/removal actions require Source
Project `write`. Plugin contributions also follow the ownership rule above.

MCP-backed `[[tools]]` entries can expose selected downstream MCP tools as
top-level gateway tools. CLI commands are not exposed through `[[tools]]`.

## Local Provider Bridge

Domain CLIs that already expose MCP should be registered as downstream
`[[mcp.servers]]`, not rebuilt as gateway builtins. The repository includes
`Examples/computer-mcp-local-providers.toml` with examples for `apple-cli-mcp`,
`xhs mcp serve`, `wechat mcp serve`, `bili mcp serve`, `youtube mcp serve`, and
`ins mcp serve`.

`apple-cli-mcp` is the owner for Apple-domain workflows such as clipboard,
notifications, Finder behavior, application launching, and URL opening. The
gateway intentionally does not expose parallel builtins for those operations.
After listing the Apple provider tools, inspect `apple_cli_command_catalog` and
invoke `apple_cli_run` through `mcp.tools.call` when those are the provider tools
selected for the workflow.

When `apple-cli-mcp` cannot resolve its sibling `apple` executable, set
`APPLE_CLI_BIN_DIR` in that server's TOML `env` table to the directory that
contains `apple`. This is provider process configuration, not a gateway-owned
Apple capability.

Recommended flow:

```json
{
  "server": "apple"
}
```

Call `mcp.servers.status` first to check whether the provider executable is
available. For tools, use `mcp.tools.list`, `mcp.tools.describe`,
`mcp.tools.find`, and `mcp.tools.call`. For resources, use
`mcp.resources.list`, `mcp.resources.templates.list`, and `mcp.resources.read`.
For prompts, use `mcp.prompts.list` and `mcp.prompts.get`.

## Shell executions

`shell.run` waits for a command; `shell.spawn` returns a stable `session_id` for
background work. Use `shell.read` with `stdout_cursor` and `stderr_cursor` from the
previous response's `next_cursor`, `shell.write` to send text or base64 bytes or
close stdin, and `shell.cancel` to terminate the owned execution tree. Calls remain
subject to current permission-ledger execution authority. Starting work requires
an enforceable prepared context; a continuation never authorizes another launch.

Waiting commands default to `timeout_ms: 120000` and accept at most `600000`.
Background commands have no timeout unless requested. The default output budget is
8388608 bytes (8 MiB), shared by stdout and stderr; the newest bytes are retained.
Each snapshot includes `limits`, `dropped_bytes` and, after completion, `end_reason`
(`exited`, `signalled`, `timeout`, `cancelled`, `interrupted`, `launch_failed` or
`execution_failed`). A missing `limits.timeout_ms` means no deadline. An old cursor
returns retained data with `missed_bytes: true`; `start_cursor` identifies its
starting offset. `truncated` indicates that the stream has discarded output under
the retention limit; `next_cursor < end_cursor` indicates more retained data is
available to read.

Disconnecting a client does not change execution IDs or output cursors. Reconnect
with the same authorized principal, profile and project to continue reading.
Quick Tunnel keeps terminal sessions in memory for that run. Durable server
owners retain periodic output checkpoints. Recovered output requires
the original standing client trust revision or unchanged configured grant; output
from connection-only consent is not recovered for a new connection. After a host restart,
unfinished records become `interrupted` after surviving recorded processes are
cleaned up; commands are not automatically restarted. Owner shutdown and result
retention may remove records. Full access tree cancellation is best effort for
descendants that escape observation or launch through another service.

## `process.spawn`, `process.list`, `process.read`, `process.write`, `process.cancel`

Spawn, list, inspect, and cancel long-running commands by registered CLI id.
`process.list` reports only sessions created through `process.spawn`; it is not
a macOS process-table tool. `process.spawn` and `process.write` declare execution
requirements; stdin can direct an existing program to perform further work.
Permission checks apply equally to local and tunnel callers; a profile name does
not grant authority. A one-time admitted execution retains its authorized input,
output and cancellation access until revocation or expiry.
Use `policy.probe` to inspect the effective authorization without execution.
`process.cancel` reports the owned process lifecycle; downstream MCP cancellation
uses the separate `mcp.requests.cancel` and receipt-query surfaces.

Registered processes use the same execution lifecycle as shell sessions.
`process.read` accepts `stdout_cursor`, `stderr_cursor` and `max_bytes`; its
`execution` object contains stream cursors, limits, dropped bytes and end reason.
The existing top-level status, stdout and stderr fields remain available.
`process.write` accepts `process_id`, either `text` or `base64`, and optional
`close: true` to deliver EOF after queued writes. `process.cancel` uses the shared
execution owner's process-tree cancellation.

`cli.exec` uses the same bounded launcher and permission context. See
[execution availability](../Architecture/SecurityAndPrivacy.md#execution-admission)
for host helpers, Sandbox and Full access programs, and local MCP/plugin launches.
Shell additionally requires `policy.shell_enabled = true`.

## `policy.probe`

Preview one exact tool's resolved requirements for the active caller, profile,
project and connection. The result reports requirements and an allowed, requestable
or denied decision. It does not dispatch, create a pending request or consume
Only this time authority.

## Project discovery

`project.list` and `project.describe` expose stable project ID, display name and
access status without Project permission. Root paths and detailed metadata require
Project access. Every scoped tool accepts `project_id`; omission is rejected when
selection is ambiguous.

Project registration is an owner-controlled operation. Use the local App or
`computer-mcp project …` CLI, or the typed App-managed remote management contract
when its requirements are satisfied. Computer Use cannot operate the host's own
UI as an administration fallback.

## Plugin tools

Plugins own their tool schemas and runtime behavior. See the [Codex plugin](https://github.com/computer-mcp/plugin-codex)
for its coding tools, configuration, diagnostics and acceptance.

## Skills Gateway Contract

`skills.*` belongs to the main gateway, independently of Codex. When
`[skills].enabled = true`, ChatGPT, Codex, or any other authorized MCP client
can discover and read accessible configured skill packages directly. The mechanical flow
is `skills.list` or `skills.search`, then `skills.read`, followed by
`skills.files`, `skills.read_file(s)`, or `skills.read_package` for referenced
content. Skill reads never execute bundled scripts; subsequent actions remain
explicit calls through the same MCP gateway.

Without `root_id`, list, search and name-based reads scan only accessible roots.
Each scanned root is declared in the invocation's library read requirements;
plugin roots also require Plugin use. A denied or protected root does not prevent
results from other roots. Specifying `root_id` checks that root directly and can
return a permission request or refusal.

Archive-installed plugin Skills are unavailable while package content shares
protected host storage with private plugin state. Plugin use and Skills permissions
do not bypass the host-data boundary.

## `skills.roots`

Available only when `[skills].enabled = true`. Lists accessible configured local skill
roots and filesystem readiness metadata. It does not read skill contents.

## `skills.list`

Available only when `[skills].enabled = true`. Lists `SKILL.md` entries from
configured roots. Roots can contain a `SKILL.md` directly or immediate child
directories with `SKILL.md`.

Arguments:

```json
{
  "root_id": "agents-user",
  "max_results": 100
}
```

Returned rows include `root_id`, `name`, `directory_name`, `description`,
`path`, `skill_directory_path`, file metadata, `describe_context`,
`validate_context`, `read_context` for a follow-up `skills.read` call, and
`files_context` for listing the full skill directory.

## `skills.describe`

Available only when `[skills].enabled = true`. Returns a read-only package
manifest for one configured local skill. It reports entrypoint metadata,
resource directory counts for `agents/`, `references/`, `scripts/`, and
`assets/`, package-level file counts, truncation metadata, and follow-up
contexts. It does not read file contents, execute scripts, or select skills
semantically.

Arguments:

```json
{
  "root_id": "codex-system",
  "name": "skill-creator",
  "max_depth": 6,
  "max_scan_entries": 20000
}
```

Returned data includes `entrypoint.read_context`, package `resources` with
`list_context` for resource directories, `read_context` for `skills.read`, and
`files_context` for a full `skills.files` listing.

## `skills.validate`

Available only when `[skills].enabled = true`. Mechanically validates one
configured local skill package. It checks required `SKILL.md` frontmatter,
canonical naming hints, directory-name mismatch, unreadable paths, symlink
escapes, and truncation status. It returns structured issues with `severity`,
`code`, `message`, and `path`; `valid` is false only when at least one `error`
issue is present. It is read-only and does not execute bundled scripts such as
`quick_validate.py`.

Arguments:

```json
{
  "root_id": "codex-system",
  "name": "skill-creator",
  "max_bytes": 1048576,
  "max_depth": 6,
  "max_scan_entries": 20000
}
```

Returned data includes `frontmatter`, `entrypoint`, `resources`,
`error_count`, `warning_count`, `issues`, `describe_context`, `read_context`,
and `files_context`.

## `skills.frontmatter`

Available only when `[skills].enabled = true`. Reads leading YAML or TOML
frontmatter from one Markdown file inside a configured local skill package.
`path` defaults to `SKILL.md`; pass a skill-relative Markdown path such as
`references/guide.md` to inspect supporting files. The tool is read-only,
requires the file to remain inside the selected skill directory, and does not
infer skill trigger behavior, choose skills, summarize body content, or execute
package scripts.

Arguments:

```json
{
  "root_id": "agents-user",
  "name": "skill-creator",
  "path": "SKILL.md",
  "format": "auto",
  "max_bytes": 1048576,
  "max_depth": 128
}
```

The result includes `found`, `format`, delimiter flags, raw frontmatter text,
line numbers, `body_start_line`, and a parsed `value` when the frontmatter is
valid YAML or TOML. Missing frontmatter returns `found = false` with
`failure.reason = "missing_frontmatter"`. Unterminated frontmatter returns
`found = false` with `failure.reason = "unterminated_frontmatter"`. Malformed
frontmatter returns `found = true`, `parsed = false`, `parse_error`, and
`value = null`.

## `skills.read`

Available only when `[skills].enabled = true`. Reads full bounded `SKILL.md`
content for one configured local skill. The tool is read-only and does not
execute skill scripts or follow relative references by itself.

Arguments:

```json
{
  "root_id": "agents-user",
  "name": "coding-plan",
  "max_bytes": 1048576
}
```

`root_id` is optional unless the skill name or directory name is ambiguous.
`max_bytes` is capped by `[skills].max_bytes_per_skill`. The result includes
`content`, `content_bytes_read`, `content_truncated`, and `valid_utf8`.

## `skills.files`

Available only when `[skills].enabled = true`. Lists files inside one
configured skill directory, including `references/`, `scripts/`, `agents/`,
`assets/`, and other local support files. It is read-only and does not execute
scripts or follow symlink directories.

Arguments:

```json
{
  "root_id": "agents-user",
  "name": "skill-creator",
  "path": ".",
  "max_depth": 6,
  "max_results": 500
}
```

Rows include `path`, `type`, `outline_language`, size and modification
metadata, symlink metadata, and `read_context` for file entries. Outline-capable
file entries include `outline_context` for a follow-up `skills.outline` call.
Markdown file entries also include `link_check_context` for a follow-up
`skills.link_check` call. Directory entries include `list_context` for
continuing the listing from that subdirectory.

## `skills.read_file`

Available only when `[skills].enabled = true`. Reads a bounded file from inside
one configured skill directory by skill-relative path. It rejects absolute
paths, `..`, and symlink targets that resolve outside the selected skill
directory.

Arguments:

```json
{
  "root_id": "agents-user",
  "name": "skill-creator",
  "path": "references/source-role-map.md",
  "encoding": "utf8",
  "max_bytes": 1048576
}
```

`encoding` is `utf8` by default and may be `base64` or `auto` for binary
assets. In `auto` mode, valid UTF-8 files return UTF-8 content and non-UTF-8
files return base64 content. The result includes `content`,
`content_bytes_read`, `content_truncated`, `valid_utf8`, and the actual
returned `encoding`.

## `skills.read_files`

Available only when `[skills].enabled = true`. Reads multiple bounded files
from inside one configured skill directory by explicit skill-relative paths. It
uses a uniform requested `encoding` for every file, rejects absolute paths, `..`,
directories, missing files, and symlink targets that resolve outside the
selected skill directory, and does not execute scripts.

Arguments:

```json
{
  "root_id": "codex-system",
  "name": "skill-creator",
  "paths": ["agents/openai.yaml", "references/openai_yaml.md"],
  "encoding": "utf8",
  "max_bytes_per_file": 65536
}
```

`encoding` may be `utf8`, `base64`, or `auto`. In `auto` mode, each returned
file reports its actual encoding. The `paths` array must contain 1 to 50
values. Returned data includes one entry per file with `content`,
`content_bytes_read`, `content_truncated`, `valid_utf8`, and file metadata,
plus aggregate byte and truncation counts.

## `skills.read_package`

Available only when `[skills].enabled = true`. Reads a bounded snapshot of
files inside one configured skill directory, including `SKILL.md`,
`references/`, `scripts/`, `agents/`, `assets/`, and other local package files.
It is read-only, rejects path escapes, skips directories and symlinks, and never
executes bundled scripts.

Arguments:

```json
{
  "root_id": "agents-user",
  "name": "skill-creator",
  "path": ".",
  "encoding": "auto",
  "max_depth": 6,
  "max_files": 100,
  "max_bytes_per_file": 65536,
  "max_total_bytes": 1048576
}
```

`encoding` may be `utf8`, `base64`, or `auto`. In `auto` mode, valid UTF-8
files return UTF-8 content and non-UTF-8 files return base64 content. The result
includes returned `files`, `skipped` entries with reasons, aggregate byte counts,
and truncation metadata. Bounded package reads prioritize `SKILL.md`, then
`agents/openai.yaml`, then references, agents, scripts, assets, and remaining
package files so the entrypoint is preserved when byte budgets are tight.

## `skills.outline`

Available only when `[skills].enabled = true`. Returns a bounded mechanical
outline for one UTF-8 file inside a configured skill package. It uses the same
outline recognizers as `file.outline`, including Markdown headings and common
source declarations. It is read-only, skips fenced Markdown code blocks, does
not summarize content, does not choose files, and does not execute scripts.

Arguments:

```json
{
  "root_id": "agents-user",
  "name": "skill-creator",
  "path": "SKILL.md",
  "include_imports": false,
  "max_bytes": 1048576,
  "max_results": 200
}
```

`path` defaults to `SKILL.md`. Returned items include `line`, `kind`, `level`
when applicable, `name`, and raw outline text. Results also include
`read_file_context` for the same skill-relative file plus `section_context`,
`tables_context`, `links_context`, and `link_check_context` for Markdown files.

## `skills.section`

Available only when `[skills].enabled = true`. Extracts one raw Markdown
section by exact ATX heading text from one file inside a configured skill
package. It uses the same heading-boundary recognizer as `markdown.section`,
defaults to `SKILL.md`, skips fenced code blocks when finding headings, and
keeps the selected file inside the skill directory. The tool does not search
semantically, summarize content, follow links, choose skills, crawl packages,
or execute scripts.

Arguments:

```json
{
  "root_id": "agents-user",
  "name": "skill-creator",
  "path": "SKILL.md",
  "heading": "Baseline",
  "level": 2,
  "occurrence": 1,
  "include_heading": true,
  "max_bytes": 1048576,
  "max_section_bytes": 1048576
}
```

`path` defaults to `SKILL.md`. Use `skills.outline` first when the caller needs
to discover exact heading text and levels. The section starts at the matched
heading and ends before the next heading at the same or higher level. Missing
headings return `matched = false` with `failure.reason = "missing_heading"`.
Results include follow-up contexts for `skills.read_file`, `skills.outline`,
`skills.frontmatter`, `skills.tables`, `skills.links`, and
`skills.link_check` on the same skill-relative file.

## `skills.tables`

Available only when `[skills].enabled = true`. Extracts bounded
GitHub-flavored pipe tables from one Markdown file inside a configured skill
package. It uses the same mechanical table recognizer as `markdown.tables` and
keeps the selected file inside the skill directory. Fenced code blocks are
ignored by default. The tool does not infer table semantics, summarize skill
content, crawl packages, execute scripts, or choose skills.

Arguments:

```json
{
  "root_id": "agents-user",
  "name": "skill-creator",
  "path": "references/schemas.md",
  "include_code_blocks": false,
  "max_tables": 20,
  "max_rows_per_table": 100,
  "max_bytes": 1048576
}
```

`path` defaults to `SKILL.md`. Returned tables include `start_line`,
`end_line`, `header_line`, `delimiter_line`, `headers`, `alignments`, raw table
text, `row_count`, and bounded row data. Each row reports `raw_cells`,
normalized `cells` padded or truncated to the header column count,
`missing_cell_count`, and `extra_cells`. Results also include follow-up
contexts for `skills.read_file`, `skills.outline`, `skills.frontmatter`,
`skills.section`, `skills.links`, and `skills.link_check` on the same
skill-relative file.

## `skills.links`

Available only when `[skills].enabled = true`. Extracts a bounded mechanical
Markdown link inventory from one file inside a configured skill package. It
uses the same Markdown link parser as `markdown.links`, defaults to `SKILL.md`,
resolves reference links when reference definitions are included, maps local
targets to `target_skill_relative_path`, and keeps source and targets inside
the selected skill directory. It does not fetch URLs, check target existence,
check fragments, crawl packages, choose skills, or execute scripts.

Arguments:

```json
{
  "root_id": "agents-user",
  "name": "skill-creator",
  "path": "SKILL.md",
  "include_images": true,
  "include_reference_definitions": true,
  "include_autolinks": true,
  "include_code_blocks": false,
  "max_links": 200,
  "max_bytes": 1048576
}
```

Returned links include source line, link kind, label, raw destination,
`resolved_destination` for reference links, title, raw text, image/local/external
flags, and a `target` object with `target_skill_relative_path` when the target
is package-local. Package-local targets include `target_context` with
follow-up `skills.read_file`, `skills.outline`, `skills.section`,
`skills.tables`, `skills.links`, and `skills.link_check` calls when applicable.
Use `skills.link_check` after `skills.links` when the caller needs existence or
fragment validation.

## `skills.link_check`

Available only when `[skills].enabled = true`. Checks local Markdown links in
one file inside a configured skill package. It resolves reference definitions,
verifies that local targets stay inside the selected skill directory, checks
target existence, and optionally checks Markdown heading/id fragments. External
URLs and email links are reported as unchecked; the tool does not fetch URLs,
crawl packages, execute scripts, select skills, or infer instruction quality.

Arguments:

```json
{
  "root_id": "agents-user",
  "name": "skill-creator",
  "path": "SKILL.md",
  "include_images": true,
  "include_reference_definitions": true,
  "include_autolinks": true,
  "include_code_blocks": false,
  "check_fragments": true,
  "max_links": 200,
  "max_bytes": 1048576,
  "max_target_bytes": 1048576
}
```

`path` defaults to `SKILL.md`. Returned checks include source line, link kind,
raw destination, resolved destination for reference links, status, category,
issue text when applicable, and a `target` object with
`target_skill_relative_path` for follow-up `skills.read_file` calls. Status
values are mechanical: `ok`, `missing_target`, `missing_fragment`,
`missing_reference_definition`, `outside_skill`, `empty_destination`,
`external_unchecked`, and `fragment_unchecked`.
Results also include follow-up contexts for `skills.frontmatter`,
`skills.outline`, `skills.section`, `skills.tables`, and `skills.links` on the
same skill-relative Markdown file.

## `skills.search`

Available only when `[skills].enabled = true`. Performs deterministic
substring search over skill metadata and, when requested, bounded `SKILL.md`
content. It is not semantic skill selection.

Arguments:

```json
{
  "query": "swift",
  "root_id": "agents-user",
  "search_content": true,
  "max_results": 20,
  "max_bytes_per_skill": 65536
}
```

Matches include `matched_fields` for metadata hits and up to five
`content_matches` per skill when `search_content` is true.

## `skills.search_files`

Available only when `[skills].enabled = true`. Searches files inside one
configured local skill package by deterministic substring matching over
skill-relative paths and, when requested, bounded UTF-8 file content. It is
read-only and does not execute scripts.

Arguments:

```json
{
  "root_id": "codex-system",
  "name": "skill-creator",
  "query": "openai_yaml",
  "search_content": false,
  "max_depth": 6,
  "max_results": 100,
  "max_matches_per_file": 5,
  "max_file_bytes": 65536,
  "max_scan_entries": 20000
}
```

Returned rows include `path`, file metadata, `matched_fields`,
`content_matches` when `search_content=true`, and `read_context` /
`list_context` for follow-up `skills.read_file` or `skills.files` calls.

## `project.info`

Available only when `[builtin].enabled` includes `project.info`. Returns a
non-secret summary of the configured gateway: project root, policy values,
enabled builtins, CLI ids, MCP server ids, configured top-level tools, and
tool auth metadata.

Arguments:

```json
{}
```

## `project.status`

Available only when `[builtin].enabled` includes `project.status`. Returns a
read-only state summary of the configured project root: existence,
read/write capability, bounded top-level file/directory/symlink counts, and
whether a `.git` metadata marker exists at the root. It does not read file
contents, return top-level names, run Git, or traverse recursively.

Arguments:

```json
{
  "include_hidden": false,
  "max_entries": 5000
}
```

## `project.manifests`

Available only when `[builtin].enabled` includes `project.manifests`.
Returns existence and type metadata for a fixed catalog of common project
manifest and config markers at the configured project root, such as
`Package.swift`, `package.json`, `pyproject.toml`, `.github/workflows`, and
`README.md`. It does not read file contents, recurse, run package managers, or
infer the project stack.

Arguments:

```json
{
  "include_missing": false,
  "max_results": 49
}
```

## `project.recent_files`

Available only when `[builtin].enabled` includes `project.recent_files`.
Returns a bounded list of recently modified regular files under the configured
project using filesystem metadata only. It sorts by modification time
descending and then by project-relative path for ties. It does not read file
contents, run Git, or infer project semantics.

Arguments:

```json
{
  "include_hidden": false,
  "max_results": 25,
  "max_scan_entries": 10000
}
```

## `project.directory_stats`

Available only when `[builtin].enabled` includes `project.directory_stats`.
Returns bounded directory-level shape statistics grouped by the first child
under a project-contained path. It counts files, directories, symlinks, total
file bytes, and common project file categories using metadata only. It does
not read file contents, infer architecture, or run tools. Heavy dependency and
build artifact directories such as `node_modules`, `.build`, `vendor`, and
virtual environments are counted as skipped subtrees by default rather than
recursed into.

Arguments:

```json
{
  "path": ".",
  "include_hidden": false,
  "max_depth": 4,
  "max_results": 100,
  "max_scan_entries": 20000
}
```

Returned group rows include `project_relative_path`, `name`, `file_count`,
`directory_count`, `symlink_count`, `total_size_bytes`, category counts such as
`source_file_count` and `dependency_file_count`, and `skipped_subtree_count`.

## `project.artifact_directories`

Available only when `[builtin].enabled` includes
`project.artifact_directories`. Returns a bounded metadata-only list of common
generated, build output, cache, dependency install, coverage, and temporary
directories under a project-contained path. It does not read directory
contents, run cleanup commands, run Git, or delete anything.

Arguments:

```json
{
  "path": ".",
  "include_hidden": true,
  "max_depth": 8,
  "max_results": 200,
  "max_scan_entries": 20000
}
```

Returned directory rows include `project_relative_path`, `name`, `category`,
`kind`, `cleanup_risk`, filesystem metadata, and follow-up contexts for
`file.stat`, `file.disk_usage`, `file.tree`, and `project.directory_stats`.
Matched directories are returned as single rows and their descendants are not
recursed into.

## `project.empty_directories`

Available only when `[builtin].enabled` includes `project.empty_directories`.
Returns a bounded list of actually empty directories under a
project-contained path using filesystem metadata only. A directory containing
hidden entries is not treated as empty. `include_hidden` controls whether hidden
directories are traversed and returned. This tool does not delete directories,
run cleanup commands, or follow symlinks as directories.

Arguments:

```json
{
  "path": ".",
  "include_hidden": false,
  "max_depth": 8,
  "max_results": 200,
  "max_scan_entries": 20000
}
```

Returned directory rows include `project_relative_path`, `name`, `depth`,
`is_root`, `child_count`, `modified_at`, and follow-up context for an explicit
`project.reveal` call.

## `project.git_changes`

Available only when `[builtin].enabled` includes `project.git_changes` and a
CLI provider with `id = "git"` is registered. Returns structured
project-relative Git working tree change entries from fixed
`git status --porcelain=v1 -z --untracked-files=all` output. It does not read
file contents, run `git diff`, or infer tasks.

Arguments:

```json
{
  "paths": ["Sources"],
  "max_results": 200,
  "timeout_ms": 30000
}
```

Returned change rows include `status`, `index_status`, `worktree_status`,
`project_relative_path`, and `original_path` for rename/copy entries. The
payload also includes the exact `argv`, `status_counts`, a `status_legend`,
truncation flags, and command exit/stderr metadata.

## `project.file_types`

Available only when `[builtin].enabled` includes `project.file_types`.
Returns a bounded extension histogram for regular files under the configured
project using filesystem metadata only. It reports extension labels, file
counts, and summed byte sizes. It does not read file contents, run Git, or infer
project semantics.

Arguments:

```json
{
  "include_hidden": false,
  "max_groups": 50,
  "max_scan_entries": 10000
}
```

## `project.large_files`

Available only when `[builtin].enabled` includes `project.large_files`.
Returns a bounded list of the largest regular files under the configured
project using filesystem metadata only. It sorts by byte size descending and
then by project-relative path for ties. It does not read file contents, delete
files, or run cleanup commands.

Arguments:

```json
{
  "include_hidden": false,
  "max_results": 25,
  "max_scan_entries": 10000
}
```

## `project.symlinks`

Available only when `[builtin].enabled` includes `project.symlinks`.
Returns a bounded list of symbolic links under the configured project. It
reports each link path, raw destination, resolved target path, whether the
target exists, and whether the target remains project-contained. It does not
read target contents or follow links for execution.

Arguments:

```json
{
  "include_hidden": false,
  "max_results": 100,
  "max_scan_entries": 10000
}
```

## `project.executable_files`

Available only when `[builtin].enabled` includes `project.executable_files`.
Returns a bounded list of regular files under the configured project with the
executable bit set, using filesystem metadata only. It sorts by
project-relative path. It does not read file contents, infer script language,
or execute files.

Arguments:

```json
{
  "include_hidden": false,
  "max_results": 100,
  "max_scan_entries": 10000
}
```

## `project.todos`

Available only when `[builtin].enabled` includes `project.todos`. Searches
UTF-8 files under a project-contained file or directory for common TODO-style
markers. Defaults to `TODO`, `FIXME`, `HACK`, and `XXX`, with case-insensitive
token matching. Marker tokens are bounded by non-word characters so ordinary
words like `todos` are not returned as `TODO`. It returns mechanical line
matches; it does not summarize, infer priority, or execute commands.

Arguments:

```json
{
  "path": ".",
  "markers": ["TODO", "FIXME", "HACK", "XXX"],
  "case_sensitive": false,
  "include_hidden": false,
  "max_depth": 8,
  "max_files": 500,
  "max_matches": 100,
  "max_bytes_per_file": 1048576
}
```

## `project.env_files`

Available only when `[builtin].enabled` includes `project.env_files`. Finds
project env files such as `.env`, `.env.local`, and `example.env`, then returns
only variable key metadata. Values are always redacted and never returned. By
default the scan includes env files in visible directories and skips hidden
directories such as `.git`.

Arguments:

```json
{
  "path": ".",
  "include_hidden_directories": false,
  "max_depth": 6,
  "max_files": 100,
  "max_keys_per_file": 200,
  "max_bytes_per_file": 262144,
  "max_scan_entries": 20000
}
```

## `project.dependency_files`

Available only when `[builtin].enabled` includes `project.dependency_files`.
Finds common package manifest, requirements, lock, and checksum files under a
project-contained path. It uses filename metadata only and does not read file
contents, parse dependency names, infer install plans, or run package managers.

Arguments:

```json
{
  "path": ".",
  "include_hidden": false,
  "max_depth": 6,
  "max_results": 200,
  "max_scan_entries": 20000
}
```

Returned file rows include `project_relative_path`, `name`, `ecosystem`,
`role`, `type`, `size_bytes`, `modified_at`, `is_symlink`, `xml_readable`, and
`xml_context`. XML dependency manifests such as `pom.xml` return
`xml_context.tool = "xml.read"`.

## `project.project_roots`

Available only when `[builtin].enabled` includes `project.project_roots`.
Groups common dependency manifest, lock, requirements, and checksum files by
containing directory to find candidate project roots using filename metadata
only. It does not read manifests, infer build graphs, choose a primary project,
or run package managers.

Arguments:

```json
{
  "path": ".",
  "include_hidden": false,
  "max_depth": 6,
  "max_results": 200,
  "max_scan_entries": 20000
}
```

Returned candidate rows include `project_relative_path`, `ecosystems`,
`manifest_files`, `lock_files`, `checksum_files`, `dependency_file_count`,
`dependency_files`, and `is_project_root`.

## `project.documentation_files`

Available only when `[builtin].enabled` includes `project.documentation_files`.
Finds README, AGENTS, CONTRIBUTING, SECURITY, SUPPORT, changelog, license, and
docs-directory documentation files under a project-contained path. It uses
filename and path metadata only and does not read contents, summarize documents,
or infer policy.

Arguments:

```json
{
  "path": ".",
  "include_hidden": false,
  "max_depth": 6,
  "max_results": 200,
  "max_scan_entries": 20000
}
```

Returned file rows include `project_relative_path`, `name`, `category`,
`source`, `type`, `size_bytes`, `modified_at`, and `is_symlink`. Markdown rows
also include `markdown_links_context` and `markdown_link_check_context` for
explicit follow-up inspection through `markdown.links` and
`markdown.link_check`.

## `project.agent_files`

Available only when `[builtin].enabled` includes `project.agent_files`.
Finds project agent instruction and skill entrypoint files such as
`AGENTS.md`, `CLAUDE.md`, `GEMINI.md`,
`.github/copilot-instructions.md`, Cursor/Windsurf rules, and
`skills/*/SKILL.md` using path metadata only. It does not read instruction
contents or infer policy.

Arguments:

```json
{
  "path": ".",
  "include_hidden": true,
  "max_depth": 8,
  "max_results": 100,
  "max_scan_entries": 20000
}
```

Returned file rows include `project_relative_path`, `name`, `kind`, `source`,
`scope_project_relative_path`, `type`, `size_bytes`, `modified_at`,
`is_symlink`, and `read_context`. Use `read_context.tool = "file.read"` and the
returned path to read selected files through the gateway.

## `project.instructions`

Available only when `[builtin].enabled` includes `project.instructions`.
Returns the bounded agent instruction files that apply to one target
project-contained path. It walks from the project root to the target path's
scope directory and checks fixed instruction filenames, Cursor/Windsurf rule
directories, and immediate skill packages at each level. Skill entrypoints are
`SKILL.md` files inside `skills/`, `.agents/skills/`, `.claude/skills/`,
`.codex/skills/`, and `.github/skills/` packages. It does not recursively scan the full project,
summarize instructions, merge rules, or infer policy.

Arguments:

```json
{
  "path": "Sources/App/File.swift",
  "path_is_directory": false,
  "include_content": true,
  "max_bytes_per_file": 65536,
  "max_results": 50
}
```

`path` may point at a file, a directory, or a future path that does not exist
yet. When `path_is_directory` is omitted, existing paths use filesystem metadata;
nonexistent paths are treated as files unless the path ends in `/`.

Returned file rows include `project_relative_path`, `kind`, `source`,
`scope_project_relative_path`, `apply_order`, file metadata,
`content_included`, bounded `content`, `content_bytes_read`,
`content_truncated`, `valid_utf8`, and `read_context`. `apply_order` is root to
leaf; closer directory instructions have larger values. Skill rows use
`source: "skills_directory"`; their scope is the directory containing the skill
library. Contents retain their original UTF-8 bytes (including whitespace and
line endings). Truncation ends at a complete UTF-8 character within the bound;
`content_bytes_read` reports the returned prefix length. The reader may inspect
up to three additional bytes to validate a character crossing that bound.
Malformed UTF-8 is reported as `content: null`, `valid_utf8: false`.
Every source and target scope passes the
path permission checks, including future targets and symlinks. Instruction files
and skills are data: collecting them executes no project declaration.

## `project.test_files`

Available only when `[builtin].enabled` includes `project.test_files`. Finds
likely test/spec files under a project-contained path using path and filename
metadata only. It does not read file contents, infer test frameworks, or run
tests.

Arguments:

```json
{
  "path": ".",
  "include_hidden": false,
  "max_depth": 8,
  "max_results": 200,
  "max_scan_entries": 20000
}
```

Returned file rows include `project_relative_path`, `name`, `language`,
`match_source`, `style`, `type`, `size_bytes`, `modified_at`, and `is_symlink`.

## `project.ci_files`

Available only when `[builtin].enabled` includes `project.ci_files`. Finds
common CI/CD and hosted build pipeline configuration files under a
project-contained path using path and filename metadata only. It does not
read YAML or JSON contents, infer pipeline semantics, or run automation.

Arguments:

```json
{
  "path": ".",
  "include_hidden": true,
  "max_depth": 8,
  "max_results": 200,
  "max_scan_entries": 20000
}
```

Returned file rows include `project_relative_path`, `name`, `provider`,
`category`, `match_source`, `type`, `size_bytes`, `modified_at`, and
`is_symlink`.

## `project.infra_files`

Available only when `[builtin].enabled` includes `project.infra_files`. Finds
likely infrastructure, deployment, container, orchestration, and platform
configuration files such as Dockerfile, docker-compose, devcontainer,
Kubernetes manifests, Helm charts, Terraform, Packer, Nomad, Pulumi,
Serverless, Cloudflare Wrangler, Vercel, Netlify, Fly, Render, Railway, and
Procfile under a project-contained path using filename, extension, and
infra-directory metadata only. It does not read config contents, parse IaC,
infer topology, validate manifests, or run deployment tools.

Arguments:

```json
{
  "path": ".",
  "include_hidden": false,
  "max_depth": 8,
  "max_results": 200,
  "max_scan_entries": 20000
}
```

`include_hidden` defaults to false, but `.devcontainer` is scanned because it is
a common project infrastructure directory.

Returned file rows include `project_relative_path`, `name`, `extension`,
`category`, `provider`, `kind`, `format`, `match_source`, `json_readable`,
`toml_readable`, `yaml_readable`, `xml_readable`, `type`, `size_bytes`, `modified_at`,
`is_symlink`, `read_lines_context`, `stat_context`, `metadata_context`,
`json_context`, `toml_context`, `yaml_context`, and `xml_context`. Use the context objects for
explicit follow-up inspection through `file.read_lines`, `json.read`,
`toml.read`, `yaml.read`, `xml.read`, `file.stat`, or
`file.metadata`.

## `project.config_files`

Available only when `[builtin].enabled` includes `project.config_files`.
Finds common editor, formatter, linter, toolchain, and build-tool configuration
files under a project-contained path using path and filename metadata only.
It does not read config contents, infer rules, or run tools.

Arguments:

```json
{
  "path": ".",
  "include_hidden": true,
  "max_depth": 8,
  "max_results": 200,
  "max_scan_entries": 20000
}
```

Returned file rows include `project_relative_path`, `name`, `tool`,
`category`, `match_source`, `type`, `size_bytes`, `modified_at`, and
`is_symlink`.

## `project.ignore_files`

Available only when `[builtin].enabled` includes `project.ignore_files`.
Finds common ignore-rule files such as `.gitignore`, `.dockerignore`,
`.rgignore`, `.prettierignore`, deployment ignore files, and agent context
ignore files under a project-contained path using path metadata only. It does
not parse ignore rules, decide whether a path is ignored, or read file
contents. Use `git.ignored` when you need Git to check explicit paths against
Git ignore rules.

Arguments:

```json
{
  "path": ".",
  "include_hidden": true,
  "max_depth": 8,
  "max_results": 200,
  "max_scan_entries": 20000
}
```

Returned file rows include `project_relative_path`, `name`, `provider`,
`category`, `match_source`, `type`, `size_bytes`, `modified_at`, `is_symlink`,
and `read_context`. Use `read_context.tool = "file.read"` and the returned path
to read selected ignore files through the gateway.

## `project.asset_files`

Available only when `[builtin].enabled` includes `project.asset_files`.
Finds common project asset files such as images, icons, fonts, audio, video,
PDFs, presentations, and design-source files under a project-contained path
using extension and path metadata only. It does not read asset contents,
generate previews, inspect dimensions, extract metadata, or infer where assets
are used. Image rows include a follow-up `image.info` context for explicit
metadata inspection. PDF rows include a follow-up `pdf.info` context for
explicit page and document metadata inspection. Audio and video rows include a
follow-up `media.info` context for explicit AVFoundation metadata inspection.

Arguments:

```json
{
  "path": ".",
  "include_hidden": false,
  "max_depth": 8,
  "max_results": 500,
  "max_scan_entries": 20000
}
```

Returned file rows include `project_relative_path`, `name`, `extension`,
`category`, `subtype`, `type`, `size_bytes`, `modified_at`, `is_symlink`,
`stat_context`, `metadata_context`, and, for selected formats,
`image_info_context`, `pdf_info_context`, or `media_info_context`. Use the
context objects to inspect a selected asset through `file.stat`,
`file.metadata`, `image.info`, `pdf.info`, or `media.info`.

## `project.archive_files`

Available only when `[builtin].enabled` includes `project.archive_files`.
Finds common archive, compressed stream, installer, disk image, and application
package files under a project-contained path using extension and path metadata
only. It does not list archive entries, extract files, inspect package manifests,
or read contents.

Arguments:

```json
{
  "path": ".",
  "include_hidden": false,
  "max_depth": 8,
  "max_results": 500,
  "max_scan_entries": 20000
}
```

Returned file rows include `project_relative_path`, `name`, `extension`,
`category`, `format`, `list_supported`, `type`, `size_bytes`, `modified_at`,
`is_symlink`, `stat_context`, `metadata_context`, `list_context`, and
`read_file_context`. `list_context` and `read_file_context` are present only
for formats supported by `archive.list` and `archive.read_file`, such as zip,
jar, war, ear, and tar-family archives. `read_file_context.entry` is `null`
until the MCP consumer selects a concrete member from `archive.list`.

## `project.log_files`

Available only when `[builtin].enabled` includes `project.log_files`. Finds
likely log, process output, trace, and crash-report files under a
project-contained path using filename, extension, rotated suffix, and
`logs`-directory metadata only. It does not read log contents, infer severity,
summarize events, or follow live streams.

Arguments:

```json
{
  "path": ".",
  "include_hidden": false,
  "max_depth": 8,
  "max_results": 500,
  "max_scan_entries": 20000
}
```

Returned file rows include `project_relative_path`, `name`, `extension`,
`category`, `kind`, `match_source`, `type`, `size_bytes`, `modified_at`,
`is_symlink`, `tail_context`, `search_context`, and `stat_context`. Use
`tail_context.tool = "file.tail"` for explicit bounded tail reads, or
`search_context.tool = "file.search"` with a query for explicit content search.

## `project.data_files`

Available only when `[builtin].enabled` includes `project.data_files`. Finds
common data artifacts such as CSV, TSV, JSONL, SQLite, DuckDB, Parquet, Arrow,
Avro, ORC, Excel, and structured files in data-like directories under a
project-contained path using extension and path metadata only. It does not
read data contents, infer schemas, count rows, sample values, or inspect
databases.

Arguments:

```json
{
  "path": ".",
  "include_hidden": false,
  "max_depth": 8,
  "max_results": 500,
  "max_scan_entries": 20000
}
```

Returned file rows include `project_relative_path`, `name`, `extension`,
`category`, `format`, `match_source`, `text_readable`, `json_readable`,
`jsonl_readable`, `yaml_readable`, `xml_readable`, `type`, `size_bytes`, `modified_at`, `is_symlink`,
`stat_context`, `metadata_context`, `read_lines_context`, `tail_context`,
`count_context`, `json_context`, `jsonl_context`, `yaml_context`, and `xml_context`.
Text-readable data files return explicit `file.read_lines`, `file.tail`, and
`file.count` contexts. JSON files return `json_context.tool = "json.read"` only
when they are found inside a data-like directory. JSONL/NDJSON files return
`jsonl_context.tool = "jsonl.read"`. YAML files return
`yaml_context.tool = "yaml.read"`. XML files return
`xml_context.tool = "xml.read"`.

## `project.schema_files`

Available only when `[builtin].enabled` includes `project.schema_files`.
Finds likely API, interface, data, and database schema/contract files such as
OpenAPI, Swagger, AsyncAPI, GraphQL, Protocol Buffers, JSON Schema, Avro schema,
Prisma, WSDL, XSD, Thrift, FlatBuffers, and SQL migrations under a
project-contained path using filename, extension, and schema-directory
metadata only. It does not read schema contents, validate contracts, infer
models, generate clients, or inspect databases.

Arguments:

```json
{
  "path": ".",
  "include_hidden": false,
  "max_depth": 8,
  "max_results": 500,
  "max_scan_entries": 20000
}
```

Returned file rows include `project_relative_path`, `name`, `extension`,
`category`, `schema_kind`, `format`, `match_source`, `json_readable`,
`yaml_readable`, `xml_readable`, `type`, `size_bytes`, `modified_at`, `is_symlink`,
`read_lines_context`, `stat_context`, `metadata_context`, `json_context`,
`yaml_context`, and `xml_context`. Use `read_lines_context` for explicit bounded inspection
through `file.read_lines`; JSON-readable schema files also return
`json_context.tool = "json.read"` and YAML schema files return
`yaml_context.tool = "yaml.read"`. XML schema files such as XSD and WSDL return
`xml_context.tool = "xml.read"`.

## `project.source_files`

Available only when `[builtin].enabled` includes `project.source_files`.
Finds likely source, script, component, markup, style, header, and query files
under a project-contained path using file extension and path metadata only.
It does not read source contents, infer architecture, or run tools. Files that
also match `project.test_files` are excluded by default.

Arguments:

```json
{
  "path": ".",
  "include_hidden": false,
  "include_tests": false,
  "max_depth": 8,
  "max_results": 500,
  "max_scan_entries": 20000
}
```

Returned file rows include `project_relative_path`, `name`, `language`,
`kind`, `match_source`, `type`, `size_bytes`, `modified_at`, and `is_symlink`.

## `project.outline`

Available only when `[builtin].enabled` includes `project.outline`. Returns a
bounded mechanical outline across outline-capable project files by extracting
Markdown headings and common source declarations. It reads bounded UTF-8
windows from candidate files and does not summarize, infer architecture, build
a semantic graph, or run tools.

Arguments:

```json
{
  "path": ".",
  "include_hidden": false,
  "include_tests": false,
  "include_imports": false,
  "max_depth": 8,
  "max_files": 200,
  "max_items": 1000,
  "max_bytes_per_file": 262144,
  "max_scan_entries": 20000
}
```

Returned outline rows include `project_relative_path`, `language`, `line`,
`kind`, `level`, `name`, raw outline `text`, and follow-up contexts for
`file.read_context` and `file.outline`. Build/cache/vendor directories are
skipped by default through the same source-file traversal boundary.

## `project.commands`

Available only when `[builtin].enabled` includes `project.commands`.
Finds deterministic project command entrypoints from common manifests such as
`package.json` scripts, `Makefile` targets, `Justfile` recipes, and standard
SwiftPM, Cargo, and Go project commands. It reads only bounded manifest bytes,
does not execute commands, and returns `cli.exec` context plus whether the
suggested CLI provider is registered.

Arguments:

```json
{
  "path": ".",
  "include_hidden": false,
  "max_depth": 4,
  "max_results": 200,
  "max_scan_entries": 20000,
  "max_bytes_per_file": 262144
}
```

Returned command rows include `source_project_relative_path`,
`cwd_project_relative_path`, `ecosystem`, `kind`, `name`, `definition`,
`definition_source`, `executor_tool`, `suggested_cli_id`,
`registered_cli_provider`, `required_executable`, `argv`, and
`file_truncated`. For nested manifests, callers must respect
`cwd_project_relative_path`; `cli.exec` itself still uses the registered
provider working directory.

## `system.info`

Available only when `[builtin].enabled` includes `system.info`. Returns a
non-secret macOS and current gateway process summary. It does not return the
process environment.

Arguments:

```json
{}
```

## `system.kernel`

Available only when `[builtin].enabled` includes `system.kernel`. Returns
read-only macOS kernel and machine identity from `uname`, plus OS version and
processor counts from `ProcessInfo`. It does not execute a subprocess.

Arguments:

```json
{}
```

## `system.software`

Available only when `[builtin].enabled` includes `system.software`. Returns
read-only macOS product name, product version, and build version using fixed
`/usr/bin/sw_vers` argv, plus `ProcessInfo` version fields. It does not
execute a shell command.

Arguments:

```json
{
  "timeout_ms": 10000
}
```

## `system.locale`

Available only when `[builtin].enabled` includes `system.locale`. Returns
read-only current locale, preferred languages, calendar, and time-zone summary
from Foundation. It does not execute a subprocess.

Arguments:

```json
{}
```

## `system.memory`

Available only when `[builtin].enabled` includes `system.memory`. Returns
read-only macOS virtual-memory page counters and memory event counters using
`host_statistics64`. It does not inspect individual processes and does not
execute a subprocess.

Arguments:

```json
{}
```

## `system.load`

Available only when `[builtin].enabled` includes `system.load`. Returns
read-only macOS 1, 5, and 15 minute load averages using `getloadavg`, plus the
same values normalized by active processor count. It does not inspect
individual processes and does not execute a subprocess.

Arguments:

```json
{}
```

## `system.cpu`

Available only when `[builtin].enabled` includes `system.cpu`. Returns
read-only CPU counts, machine/model identifiers, optional CPU brand/frequency
fields, and architecture support flags from `ProcessInfo`, `sysctlbyname`, and
`uname`. Fields unavailable on a given Mac are returned as `null`. It does not
inspect processes and does not execute a subprocess.

Arguments:

```json
{}
```

## `system.thermal`

Available only when `[builtin].enabled` includes `system.thermal`. Returns
read-only thermal state, a mechanical thermal-state rank, low-power-mode status,
and processor counts from `ProcessInfo`. It does not inspect processes, read
files, execute subprocesses, or interpret the state.

Arguments:

```json
{}
```

## `system.time`

Available only when `[builtin].enabled` includes `system.time`. Returns the
current local time, Unix timestamp, current time zone, and system uptime. It is
read-only and does not execute a subprocess.

Arguments:

```json
{}
```

## `system.uptime`

Available only when `[builtin].enabled` includes `system.uptime`. Returns
read-only system uptime and a derived boot-time snapshot from
`ProcessInfo.systemUptime` and `Date`. It does not inspect processes, read
files, or execute subprocesses.

Arguments:

```json
{}
```

## `system.user`

Available only when `[builtin].enabled` includes `system.user`. Returns
read-only POSIX identity for the current gateway process: real/effective user
and group ids, passwd entry fields for those users, and group names for those
groups. It does not enumerate all users and does not execute subprocesses.

Arguments:

```json
{}
```

## `system.groups`

Available only when `[builtin].enabled` includes `system.groups`. Returns
read-only supplementary POSIX groups for the current gateway process, plus the
real and effective primary group ids. It resolves only those group ids through
`getgrgid`; it does not enumerate all groups and does not execute subprocesses.

Arguments:

```json
{}
```

## `system.power`

Available only when `[builtin].enabled` includes `system.power`. Runs the fixed
read-only command `/usr/bin/pmset -g batt` and returns the raw command result
with stdout, stderr, exit code, timeout, and truncation metadata.

Arguments:

```json
{
  "timeout_ms": 10000
}
```

## `system.volumes`

Available only when `[builtin].enabled` includes `system.volumes`. Lists mounted
macOS volumes with non-secret mount and capacity metadata. Hidden volumes are
skipped by default.

Arguments:

```json
{
  "include_hidden": false
}
```

## `system.processes`

Available only when `[builtin].enabled` includes `system.processes`. Reads a
bounded process snapshot in the host through libproc and sysctl. It reports
process ids, parent ids, user, state, CPU/memory percentages, elapsed time, and
`command`. The command contains the argument strings when the kernel permits
reading them. Otherwise it contains the executable path or name followed by
` [arguments unavailable]`, including for other users' processes such as
`launchd`. Environment variables are never returned. This tool is not enabled
in the ChatGPT tunnel sample profile by default because process information can
reveal local activity.

`cpu_percent` is lifetime user and system CPU time divided by elapsed wall time,
as a percentage of one CPU. `memory_percent` is resident bytes as a percentage of
physical memory. Unreadable task information produces `null` for these fields;
unreadable start time produces `null` for `elapsed`. State uses BSD state letters
with available priority, tracing, session and foreground indicators. Processes
that exit during inspection may be omitted. Results are ordered by PID.

`query` filters readable user, state and command text case-insensitively.
`max_results` limits matching records. `max_output_bytes` bounds the compact
JSON records inspected before filtering, counting one newline per record;
only complete records are returned. `timeout_ms` bounds enumeration. Any limit
that leaves an incomplete snapshot sets `truncated`. `result.timed_out` and
`result.stdout_truncated` identify timeout and byte limits respectively.
The response retains `argv` and `result.arguments` as empty arrays,
`result.executable` and `result.exit_code` as `null`, and empty `result.stderr`:
the snapshot is an in-process reading.

Arguments:

```json
{
  "query": "Terminal",
  "max_results": 200,
  "timeout_ms": 10000,
  "max_output_bytes": 1048576
}
```

## `system.which`

Available only when `[builtin].enabled` includes `system.which`. Locates an
executable basename on the gateway process `PATH` without running a shell and
without invoking the executable. The response includes whether it was found, the
first resolved path, optional all-match paths, and the number of PATH entries
searched; it does not return the full environment.

Arguments:

```json
{
  "name": "cloudflared",
  "all_matches": false
}
```

## `system.path`

Available only when `[builtin].enabled` includes `system.path`. Returns
structured gateway process `PATH` search directories without running a shell and
without returning other environment values. Each entry includes the original
path, standardized path, existence, directory/read/write/execute flags, and
duplicate information.

Arguments:

```json
{
  "include_missing": true,
  "max_entries": 200
}
```

## `logs.query`

Available only when `[builtin].enabled` includes `logs.query`. Queries a
bounded recent window of the macOS unified log with fixed
`/usr/bin/log show --style ndjson` argv. Both `last_seconds` and `max_entries`
are required; the tool does not start a live stream or invoke a shell.

The response separates decoded NDJSON `events` from `unparsed_lines` and
includes observed, returned, omitted, timeout, and truncation metadata. Unified
logs can contain sensitive local activity, so this tool belongs only in an
explicitly trusted profile and is not enabled by the ChatGPT tunnel or no-auth
examples.

Arguments:

```json
{
  "last_seconds": 300,
  "max_entries": 100,
  "predicate": "process == \"computer-mcp\"",
  "include_info": true,
  "include_debug": false,
  "timeout_ms": 30000,
  "max_output_bytes": 1048576
}
```

`last_seconds` is limited to 604800, `max_entries` to 10000, and `predicate`
to 4096 UTF-8 bytes. The predicate is passed as one argv value and is not shell
interpolated.

## `service.status`

Available only when `[builtin].enabled` includes `service.status`. Inspects one
macOS launchd service with fixed `/bin/launchctl print` argv. `domain` must be
`system`, `user`, or `gui`; user and GUI targets are always restricted to the
current gateway user id. `label` accepts only letters, digits, dots,
underscores, and hyphens.

The response reports `found` and an allowlisted set of status fields such as
state, pid, run count, program, and path. It intentionally omits raw launchctl
stdout and environment blocks. This slice is read-only and provides no
start/stop/enable/disable operation. It is available in the full local example,
not the ChatGPT tunnel or no-auth examples.

Arguments:

```json
{
  "domain": "gui",
  "label": "com.apple.Finder",
  "timeout_ms": 10000,
  "max_output_bytes": 1048576
}
```

## `network.interfaces`

Available only when `[builtin].enabled` includes `network.interfaces`. Runs
`/sbin/ifconfig` with fixed argv and returns the raw command result. Pass
`interface` to inspect one interface, or omit it to run `ifconfig -a`.
Interface names are validated as names, not arbitrary options.

Arguments:

```json
{
  "interface": "lo0",
  "timeout_ms": 10000
}
```

## `network.dns`

Available only when `[builtin].enabled` includes `network.dns`. Runs the fixed
read-only command `/usr/sbin/scutil --dns` and returns the raw command result
with stdout, stderr, exit code, timeout, and truncation metadata.

Arguments:

```json
{
  "timeout_ms": 10000
}
```

## `network.resolve`

Available only when `[builtin].enabled` includes `network.resolve`. Resolves a
hostname or IP address through the system resolver using `getaddrinfo` and
returns numeric addresses. It does not run shell commands. Unresolved hosts are
returned as a normal result with `resolved: false`, `error_code`, and `error`
instead of an MCP protocol error.

Arguments:

```json
{
  "host": "localhost",
  "family": "any",
  "max_results": 50
}
```

`family` may be `any`, `all`, `ipv4`, `inet`, `ipv6`, or `inet6`.

## `network.proxy`

Available only when `[builtin].enabled` includes `network.proxy`. Runs the fixed
read-only command `/usr/sbin/scutil --proxy` and returns the raw command result
with stdout, stderr, exit code, timeout, and truncation metadata. This reads the
current macOS proxy configuration; it does not make outbound network requests.

Arguments:

```json
{
  "timeout_ms": 10000
}
```

## `network.services`

Available only when `[builtin].enabled` includes `network.services`. Runs fixed
read-only `/usr/sbin/networksetup -listallnetworkservices` argv and returns the
raw command result with stdout, stderr, exit code, timeout, and truncation
metadata. This reads local macOS network service names and disabled markers; it
does not make outbound network requests.

Arguments:

```json
{
  "timeout_ms": 10000,
  "max_output_bytes": 1048576
}
```

## `network.hardware_ports`

Available only when `[builtin].enabled` includes `network.hardware_ports`. Runs
fixed read-only `/usr/sbin/networksetup -listallhardwareports` argv and returns
the raw command result with stdout, stderr, exit code, timeout, and truncation
metadata. This reads local macOS hardware port mappings and can include device
names and Ethernet addresses, so keep it out of public or anonymous profiles
unless that behavior is intentional.

Arguments:

```json
{
  "timeout_ms": 10000,
  "max_output_bytes": 1048576
}
```

## `network.wifi`

Available only when `[builtin].enabled` includes `network.wifi`. Uses fixed
read-only `/usr/sbin/networksetup` argv to discover or accept a Wi-Fi interface
device, then reads power state and current network association. It does not
scan nearby networks, join networks, change settings, make outbound network
requests, or expose full hardware-port raw output.

Arguments:

```json
{
  "device": "en0",
  "timeout_ms": 10000,
  "max_output_bytes": 1048576
}
```

Returned fields include `available`, `device`, `hardware_port`, `power`,
`associated`, `ssid`, fixed argv arrays, and bounded command summaries for
discovery, power, and current-network reads.

## `network.vpn`

Available only when `[builtin].enabled` includes `network.vpn`. Runs fixed
read-only `/usr/sbin/scutil --nc list` argv and parses macOS Network
Connection/VPN services into structured rows. It does not start, stop, select,
trigger, enable, disable, or show detailed VPN configuration.

Arguments:

```json
{
  "max_results": 100,
  "timeout_ms": 10000,
  "max_output_bytes": 1048576
}
```

Returned service rows include `enabled`, `status`, `connected`, `id`, `name`,
`protocol`, `type`, and `description`. The command summary intentionally omits
raw stdout.

## `network.locations`

Available only when `[builtin].enabled` includes `network.locations`. Runs
fixed read-only `/usr/sbin/networksetup -getcurrentlocation` and
`/usr/sbin/networksetup -listlocations` argv and returns both raw command
results with stdout, stderr, exit code, timeout, and truncation metadata. This
reads local macOS network location names and does not make outbound network
requests; keep it out of public or anonymous profiles unless that behavior is
intentional.

Arguments:

```json
{
  "timeout_ms": 10000,
  "max_output_bytes": 1048576
}
```

## `network.routes`

Available only when `[builtin].enabled` includes `network.routes`. Runs fixed
read-only `/usr/sbin/netstat -rn` argv and returns the raw command result with
stdout, stderr, exit code, timeout, and truncation metadata. This reads the
local routing table; it does not make outbound network requests.

Arguments:

```json
{
  "family": "all",
  "timeout_ms": 10000,
  "max_output_bytes": 1048576
}
```

`family` may be `all`, `inet`, or `inet6`.

## `network.connections`

Available only when `[builtin].enabled` includes `network.connections`. Runs
fixed read-only `/usr/sbin/netstat -an` argv and returns the raw command result
with stdout, stderr, exit code, timeout, and truncation metadata. This reads the
local connection table and can reveal local and remote endpoints, so keep it out
of public or anonymous profiles unless that behavior is intentional.

Arguments:

```json
{
  "family": "all",
  "timeout_ms": 10000,
  "max_output_bytes": 1048576
}
```

`family` may be `all`, `inet`, or `inet6`.

## `network.arp`

Available only when `[builtin].enabled` includes `network.arp`. Runs fixed
read-only `/usr/sbin/arp -an` argv and returns the raw command result with
stdout, stderr, exit code, timeout, and truncation metadata. This reads the
local IPv4 ARP neighbor cache and can reveal local network devices, so keep it
out of public or anonymous profiles unless that behavior is intentional.

Arguments:

```json
{
  "timeout_ms": 10000,
  "max_output_bytes": 1048576
}
```

## `network.ping`

Available only when `[builtin].enabled` includes `network.ping`. Runs bounded
`/sbin/ping -c <count> <host>` argv and returns the raw command result with
stdout, stderr, exit code, timeout, and truncation metadata. This performs ICMP
network I/O, so keep it out of public or anonymous profiles unless that
behavior is intentional.

Arguments:

```json
{
  "host": "127.0.0.1",
  "count": 3,
  "timeout_ms": 30000,
  "max_output_bytes": 1048576
}
```

## `network.tcp_check`

Available only when `[builtin].enabled` includes `network.tcp_check`. Runs fixed
`/usr/bin/nc -G <seconds> -zv <host> <port>` argv and returns the raw command
result with stdout, stderr, exit code, timeout, and truncation metadata. This
performs TCP network I/O to a caller-provided host, so keep it out of public or
anonymous profiles unless that behavior is intentional.

Arguments:

```json
{
  "host": "127.0.0.1",
  "port": 443,
  "connect_timeout_seconds": 5,
  "timeout_ms": 30000,
  "max_output_bytes": 1048576
}
```

## `network.http_check`

Available only when `[builtin].enabled` includes `network.http_check`. Runs
fixed `/usr/bin/curl` argv against one absolute `http` or `https` URL. It
supports `HEAD` and `GET`, returns curl metadata such as HTTP status, effective
URL, content type, redirect URL, transfer time, downloaded byte count, exit
code, stderr, timeout, and truncation flags, and can optionally return a bounded
GET body prefix. It does not send custom headers, request bodies, cookies, or
shell commands.

This performs outbound HTTP network I/O, so keep it out of public or anonymous
profiles unless that behavior is intentional. The full local sample enables it;
the ChatGPT tunnel, no-auth, and local-provider bridge samples do not.

Arguments:

```json
{
  "url": "http://127.0.0.1:8080/mcp",
  "method": "HEAD",
  "include_body": false,
  "follow_redirects": false,
  "max_redirects": 5,
  "connect_timeout_seconds": 5,
  "timeout_ms": 30000,
  "max_body_bytes": 4096,
  "max_output_bytes": 20480
}
```

Returned fields include `http_code`, `url_effective`, `content_type`,
`redirect_url`, `time_total_seconds`, `size_download_bytes`, optional bounded
`body`, `body_truncated`, `meta_found`, and the fixed curl `argv`.

## `network.listeners`

Available only when `[builtin].enabled` includes `network.listeners`. Runs fixed
`/usr/sbin/lsof -nP -iTCP -sTCP:LISTEN` argv and returns the raw command result
with stdout, stderr, exit code, timeout, and truncation metadata. This does not
make outbound network requests, but it can reveal local process names and
listening ports, so keep it out of public or anonymous profiles unless that
behavior is intentional.

Arguments:

```json
{
  "timeout_ms": 10000,
  "max_output_bytes": 1048576
}
```

## `macos.user_directories`

Available only when `[builtin].enabled` includes `macos.user_directories`.
Returns a fixed read-only catalog of common macOS user and application
directories such as Home, Desktop, Documents, Downloads, Movies, Music,
Pictures, user Library, user Applications, `/Applications`,
`/System/Applications`, and the current process temporary directory. It reports
existence and filesystem metadata only; it does not list directory contents,
read files, open Finder, or run shell commands.

Arguments:

```json
{
  "include_missing": true,
  "include_system": true,
  "include_temporary": true
}
```

Returned rows include `id`, `category`, `description`, `path`, `exists`,
`type`, `size_bytes`, `created_at`, `modified_at`, `is_readable`,
`is_writable`, `is_traversable`, `is_symlink`, and `symlink_destination`.

## `macos.default_application`

Available only when `[builtin].enabled` includes
`macos.default_application`. Returns the default macOS application, and
optionally candidate applications, that LaunchServices would use for either an
existing project-contained file path or an `http`, `https`, or `mailto` URL.
It is read-only: it does not open files, launch applications, make network
requests, or inspect UI content.

Provide exactly one target:

```json
{
  "path": "README.md",
  "url": "https://example.com",
  "include_candidates": false,
  "max_candidates": 20
}
```

For `path`, the file or directory must exist and remain inside the configured
project. For `url`, only `http`, `https`, and `mailto` schemes are accepted.
The result includes `target`, `default_application_available`,
`default_application`, `candidate_count`, `candidate_applications`, and
`truncated`.

## `macos.applications`

Available only when `[builtin].enabled` includes `macos.applications`. Lists
installed application bundles from standard macOS Applications directories. It
does not inspect windows, UI state, or the process table.

Arguments:

```json
{
  "include_system": true,
  "include_user": true,
  "max_results": 500,
  "max_depth": 3,
  "max_visited": 20000
}
```

## `macos.screens`

Available only when `[builtin].enabled` includes `macos.screens`. Lists
attached macOS screens with frame, visible frame, backing scale, color-space,
and device metadata. It is read-only and does not capture pixels.

Arguments:

```json
{}
```

## `macos.spotlight_search`

Available only when `[builtin].enabled` includes `macos.spotlight_search`.
Runs `/usr/bin/mdfind -onlyin` against a project-contained directory and
returns bounded, project-contained results. The `query` is the raw Spotlight
query string passed to `mdfind`; the gateway does not parse or optimize the
query language.

Arguments:

```json
{
  "path": ".",
  "query": "kMDItemFSName == '*.swift'",
  "max_results": 100,
  "timeout_ms": 10000,
  "max_output_bytes": 1048576
}
```

## `macos.running_applications`

Available only when `[builtin].enabled` includes
`macos.running_applications`. Lists running applications visible to the current
user session. It is read-only and does not inspect windows, screen content, or
app-specific state.

Arguments:

```json
{
  "include_background": false,
  "query": "Safari",
  "match": "contains",
  "case_sensitive": false,
  "max_results": 200
}
```

## `macos.frontmost_application`

Available only when `[builtin].enabled` includes
`macos.frontmost_application`. Returns the current frontmost macOS application
reported by the user session. It is read-only.

Arguments:

```json
{}
```

## `env.describe`

Available only when `[builtin].enabled` includes `env.describe`. Reports
environment variable names declared by gateway configuration and whether those
names exist in the gateway process environment. Values are always redacted. It
does not dump the full environment.

Arguments:

```json
{}
```

## `file.exists`

Available only when `[builtin].enabled` includes `file.exists`. Checks whether
a project-contained path exists without treating absence as an error. Use
`file.stat` when metadata is needed.

Arguments:

```json
{
  "path": "Package.swift"
}
```

## `file.list`

Available only when `[builtin].enabled` includes `file.list`. Lists entries
under a project-contained directory with deterministic sorting and bounded
output. Dotfiles are hidden unless `include_hidden` is true.

Arguments:

```json
{
  "path": ".",
  "include_hidden": false,
  "recursive_depth": 0,
  "max_entries": 200
}
```

## `file.tree`

Available only when `[builtin].enabled` includes `file.tree`. Returns a bounded
hierarchical JSON tree for a project-contained directory. It follows the same
containment, hidden-file, sorting, and symlink non-recursion rules as
`file.list`, but preserves parent/child structure for browsing.

Arguments:

```json
{
  "path": ".",
  "include_hidden": false,
  "max_depth": 2,
  "max_entries": 500,
  "directories_only": false
}
```

## `file.stat`

Available only when `[builtin].enabled` includes `file.stat`. Returns file
metadata without reading content.

Arguments:

```json
{
  "path": "Package.swift"
}
```

## `file.permissions`

Available only when `[builtin].enabled` includes `file.permissions`. Returns
POSIX mode, owner/group ids and names when available, current-process
read/write/execute access, and common macOS file flags for a
project-contained path. It is read-only and does not change permissions.

Arguments:

```json
{
  "path": "script.sh"
}
```

## `file.chmod`

Available only when `[builtin].enabled` includes `file.chmod`. Sets the POSIX
mode for a project-contained path without invoking `/bin/chmod`. This is a
non-recursive write operation. Use `expected_current_mode` when the caller wants
to assert the old mode before changing it. Set `dry_run` to validate the mode
change and return `would_mode_after_octal` without changing permissions.

Arguments:

```json
{
  "path": "script.sh",
  "mode": "0755",
  "expected_current_mode": "0644",
  "dry_run": false
}
```

## `file.type`

Available only when `[builtin].enabled` includes `file.type`. Returns MIME type
and charset for a project-contained file using fixed `/usr/bin/file -b --mime`
argv. It is read-only and does not return file content.

Arguments:

```json
{
  "path": "Package.swift",
  "timeout_ms": 10000,
  "max_output_bytes": 1048576
}
```

## `file.count`

Available only when `[builtin].enabled` includes `file.count`. Returns line,
word, and byte counts for a project-contained file using fixed
`/usr/bin/wc -l -w -c` argv. It is read-only and does not return file content.

Arguments:

```json
{
  "path": "README.md",
  "timeout_ms": 10000,
  "max_output_bytes": 1048576
}
```

## `file.disk_usage`

Available only when `[builtin].enabled` includes `file.disk_usage`. Returns
disk usage for a project-contained file or directory using fixed
`/usr/bin/du -sk` argv. It is read-only and returns allocated disk usage, not a
semantic project-size estimate.

Arguments:

```json
{
  "path": ".",
  "timeout_ms": 30000,
  "max_output_bytes": 1048576
}
```

## `file.volume_info`

Available only when `[builtin].enabled` includes `file.volume_info`. Returns
the mounted volume and filesystem capability metadata for a project-contained
path using Foundation URL resource values. It is read-only, does not run shell
commands, and complements `file.disk_usage`: use it to check the volume, free
capacity, read-only state, and supported filesystem features for a path.

Arguments:

```json
{
  "path": "."
}
```

## `file.find`

Available only when `[builtin].enabled` includes `file.find`. Finds files or
directories by name under a project-contained directory. Matching is
deterministic string matching; no semantic search or command catalog inference
is performed.

Arguments:

```json
{
  "path": ".",
  "query": ".swift",
  "match": "suffix",
  "case_sensitive": false,
  "include_hidden": false,
  "max_depth": 8,
  "max_results": 200,
  "max_visited": 20000
}
```

`match` can be `contains`, `prefix`, `suffix`, or `exact`.

## `file.search`

Available only when `[builtin].enabled` includes `file.search`. Searches UTF-8
text content under a project-contained file or directory. Output is bounded by
file count, match count, and bytes per file.

Arguments:

```json
{
  "path": ".",
  "query": "GatewayToolRegistry",
  "case_sensitive": false,
  "include_hidden": false,
  "max_depth": 8,
  "max_files": 500,
  "max_matches": 100,
  "max_bytes_per_file": 1048576
}
```

## `file.timeline`

Available only when `[builtin].enabled` includes `file.timeline`. Lists regular
non-symlink files under a project-contained directory using filesystem
modification timestamps. It does not read file contents, run Git, infer
"recent" semantics, or parse natural-language dates.

Arguments:

```json
{
  "path": ".",
  "include_hidden": false,
  "modified_after": "2026-07-09T00:00:00Z",
  "modified_before": "2026-07-10T00:00:00Z",
  "sort": "modified_desc",
  "max_depth": 8,
  "max_results": 200,
  "max_scan_entries": 20000
}
```

`modified_after` and `modified_before` are optional inclusive ISO8601 timestamp
bounds. `sort` is `modified_desc`, `modified_asc`, or `path`. Returned rows
include file metadata, follow-up read/stat/open/reveal contexts, and scan plus
result truncation flags.

## `file.read`

Available only when `[builtin].enabled` includes `file.read`. Reads a
project-contained file as UTF-8 text.

Arguments:

```json
{
  "path": "README.md",
  "max_bytes": 8192
}
```

## `file.read_files`

Available only when `[builtin].enabled` includes `file.read_files`. Reads
multiple explicitly named project-contained files in one call. This is a
batch form for known paths; it does not search, infer related files, follow
references, or walk directories. Use `file.find`, `file.search`, or
project inventory tools first when the paths are not known.

All files in one call use the same `encoding`, either `utf8` or `base64`.
Each file is capped independently by `max_bytes_per_file`; the response reports
per-file truncation plus aggregate byte and truncation counts. The call fails
deterministically if any path is missing, escapes the project, or is not a
regular file.

Arguments:

```json
{
  "paths": ["Package.swift", "README.md"],
  "encoding": "utf8",
  "max_bytes_per_file": 65536
}
```

## `file.read_window`

Available only when `[builtin].enabled` includes `file.read_window`. Reads a
bounded UTF-8 text byte window from a project-contained file. Use it when a
consumer already has a byte offset, for example after a previous
`file.read_window`, `file.hexdump`, or external offset-bearing diagnostic. This
tool does not search, infer structure, or treat the file as binary; use
`file.hexdump` for byte-level inspection.

Arguments:

```json
{
  "path": "logs/build.log",
  "offset_bytes": 1048576,
  "max_bytes": 65536
}
```

The payload includes `content`, `bytes_read`, `next_offset_bytes`, `eof`,
`truncated`, and `valid_utf8`. If `valid_utf8` is false, the decoded content may
contain replacement characters because the selected byte window splits a UTF-8
sequence or contains non-text bytes.

## `file.read_lines`

Available only when `[builtin].enabled` includes `file.read_lines`. Reads a
bounded one-based line range from a project-contained UTF-8 file. The tool
scans at most `max_bytes` from the start of the file and reports whether that
scan was truncated.

Arguments:

```json
{
  "path": "README.md",
  "start_line": 40,
  "max_lines": 80,
  "max_bytes": 1048576
}
```

## `file.read_context`

Available only when `[builtin].enabled` includes `file.read_context`. Reads a
bounded UTF-8 line window around a one-based target line from a
project-contained file. Use it after `file.search`, `git.grep`, compiler
diagnostics, or any result that already provides a line number. It does not
search for text, parse diagnostics, or infer semantics.

Arguments:

```json
{
  "path": "Sources/App.swift",
  "line": 120,
  "before": 5,
  "after": 5,
  "max_bytes": 1048576
}
```

Returned rows include `line`, `relative_line`, `is_target`, and `text`. The
payload also includes `start_line`, `end_line`, `target_line_returned`,
`file_truncated`, and `range_may_be_truncated` when the byte scan may not have
reached the requested line range.

## `file.head`

Available only when `[builtin].enabled` includes `file.head`. Reads the first
lines from a project-contained UTF-8 file using a bounded byte window. This
is the direct counterpart to `file.tail` for quick file orientation. When the
byte window ends in the middle of a line, the final returned line is flagged as
truncated.

Arguments:

```json
{
  "path": "README.md",
  "max_lines": 200,
  "max_bytes": 1048576
}
```

Returned line rows include `line`, `head_index`, `text`, and
`line_truncated`.

## `file.outline`

Available only when `[builtin].enabled` includes `file.outline`. Returns a
bounded mechanical outline for a project-contained UTF-8 file by extracting
Markdown headings and common source declaration lines. It does not summarize,
infer architecture, or build a semantic graph.

Arguments:

```json
{
  "path": "README.md",
  "include_imports": false,
  "max_results": 200,
  "max_bytes": 1048576
}
```

Returned items include `line`, `kind`, `level`, `name`, and raw `text`.
Supported markers are intentionally simple: Markdown headings, common source
declarations such as classes/functions/types/extensions, optional import-like
lines, and Makefile targets.

## `markdown.links`

Available only when `[builtin].enabled` includes `markdown.links`. Extracts a
bounded mechanical link inventory from a project-contained UTF-8 Markdown
file. It reports inline links, image links, reference-style links, reference
definitions, autolinks, local target path context, and truncation flags. It
does not follow links, fetch URLs, summarize documents, or infer document
semantics.

Arguments:

```json
{
  "path": "README.md",
  "include_images": true,
  "include_reference_definitions": true,
  "include_autolinks": true,
  "include_code_blocks": false,
  "max_links": 200,
  "max_bytes": 1048576
}
```

Returned links include `line`, `kind`, `label`, `reference_label`,
`destination`, `title`, raw source text, `is_image`, and a `target` object.
For relative or absolute local paths, `target` reports whether the destination
is project-contained and, when it is, the normalized
`target_project_relative_path` for follow-up `file.*` calls.

## `markdown.tables`

Available only when `[builtin].enabled` includes `markdown.tables`. Extracts
bounded GitHub-flavored pipe tables from a project-contained UTF-8 Markdown
file. A table is recognized mechanically as a header row followed immediately
by a delimiter row such as `| --- | ---: |`. Fenced code blocks are ignored by
default. The tool does not infer table semantics, summarize content, or execute
code blocks.

Arguments:

```json
{
  "path": "README.md",
  "include_code_blocks": false,
  "max_tables": 20,
  "max_rows_per_table": 100,
  "max_bytes": 1048576
}
```

Returned tables include `start_line`, `end_line`, `header_line`,
`delimiter_line`, `headers`, `alignments`, raw table text, `row_count`, and
bounded row data. Each row reports `raw_cells`, normalized `cells` padded or
truncated to the header column count, `missing_cell_count`, and `extra_cells`.
Escaped pipe characters such as `\\|` are treated as cell content.

## `markdown.section`

Available only when `[builtin].enabled` includes `markdown.section`. Extracts
one raw Markdown section by exact ATX heading text from a project-contained
UTF-8 Markdown file. Use `file.outline` first when the caller needs to discover
available heading text and line numbers. This tool does not search
semantically, summarize content, follow links, or parse arbitrary Markdown
blocks.

Arguments:

```json
{
  "path": "README.md",
  "heading": "Installation",
  "level": 2,
  "occurrence": 1,
  "include_heading": true,
  "max_bytes": 1048576,
  "max_section_bytes": 1048576
}
```

The section starts at the matched heading and ends before the next heading at
the same or higher level. Fenced code blocks are ignored when finding headings.
The result includes `matched`, `match_count`, `matched_heading`,
`following_heading`, line numbers, raw `content`, and truncation flags. Missing
headings return `matched = false` with `failure.reason = "missing_heading"`.

## `markdown.frontmatter`

Available only when `[builtin].enabled` includes `markdown.frontmatter`. Reads
leading YAML or TOML frontmatter from a project-contained UTF-8 Markdown file.
The opening delimiter must be the first line: exactly `---` for YAML or `+++`
for TOML. YAML closes with `---` or `...`; TOML closes with `+++`. The tool
does not infer skill semantics, summarize Markdown body content, or scan for
frontmatter later in the file.

Arguments:

```json
{
  "path": "SKILL.md",
  "format": "auto",
  "max_bytes": 1048576,
  "max_depth": 128
}
```

The result includes `found`, `format`, delimiter flags, raw frontmatter text,
line numbers, `body_start_line`, and a parsed `value` when the frontmatter is
valid YAML or TOML. Missing frontmatter returns `found = false` with
`failure.reason = "missing_frontmatter"`. Unterminated frontmatter returns
`found = false` with `failure.reason = "unterminated_frontmatter"`. Malformed
frontmatter returns `found = true`, `parsed = false`, `parse_error`, and
`value = null`.

## `markdown.link_check`

Available only when `[builtin].enabled` includes `markdown.link_check`. Checks
local Markdown links from one project-contained UTF-8 Markdown file. It
resolves reference definitions, checks whether project-contained local targets
exist, and optionally checks Markdown heading/id fragments. External URLs and
email links are reported as unchecked; the tool does not fetch URLs, crawl
documents, summarize content, or infer documentation semantics.

Arguments:

```json
{
  "path": "README.md",
  "include_images": true,
  "include_reference_definitions": true,
  "include_autolinks": true,
  "include_code_blocks": false,
  "check_fragments": true,
  "max_links": 200,
  "max_bytes": 1048576,
  "max_target_bytes": 1048576
}
```

Returned checks include source line, link kind, raw destination, resolved
destination for reference links, status, category, issue text when applicable,
and target existence/fragment metadata. Status values are mechanical:
`ok`, `missing_target`, `missing_fragment`, `missing_reference_definition`,
`outside_project`, `empty_destination`, `external_unchecked`, and
`fragment_unchecked`.

## `file.tail`

Available only when `[builtin].enabled` includes `file.tail`. Reads the last
lines from a project-contained UTF-8 file using a bounded tail window. When
the file is larger than `max_bytes`, returned line numbers are reported as
unknown instead of guessed, and a partial first line cut by the window is
dropped and flagged.

Arguments:

```json
{
  "path": "logs/build.log",
  "max_lines": 200,
  "max_bytes": 1048576
}
```

## `file.hexdump`

Available only when `[builtin].enabled` includes `file.hexdump`. Reads a
bounded byte window from a project-contained file and returns deterministic
hex/ascii rows. It is read-only and useful for inspecting binary headers,
encoding clues, and small non-UTF-8 snippets without reading the whole file.

Arguments:

```json
{
  "path": "image.png",
  "offset_bytes": 0,
  "max_bytes": 256
}
```

## `file.xattrs`

Available only when `[builtin].enabled` includes `file.xattrs`. Lists extended
attributes for a project-contained file or directory. By default it returns
only names and sizes; set `include_values` to return bounded base64 and UTF-8
value previews. Values larger than `max_value_bytes` are reported as truncated
without being read. It is read-only and useful for macOS metadata such as
quarantine flags, Finder tags, and downloaded-file diagnostics.

Arguments:

```json
{
  "path": "Downloads/example.zip",
  "include_values": false,
  "max_value_bytes": 1024
}
```

## `file.remove_xattr`

Available only when `[builtin].enabled` includes `file.remove_xattr`. Removes
one extended attribute from a project-contained file or directory using the
macOS xattr API. This is a non-recursive write operation. It is useful for
explicit metadata cleanup such as removing `com.apple.quarantine` after the
caller has inspected attributes with `file.xattrs`. Set `dry_run` to validate
that the attribute exists and return `would_attributes_after` without removing
it.

Arguments:

```json
{
  "path": "Downloads/example.zip",
  "name": "com.apple.quarantine",
  "dry_run": false
}
```

## `file.metadata`

Available only when `[builtin].enabled` includes `file.metadata`. Reads
Spotlight metadata for a project-contained file or directory using fixed
`/usr/bin/mdls -plist -` argv. This is read-only and macOS-specific. Optional
`attributes` filter returned keys after plist parsing; the runtime validates
attribute names but does not interpret metadata semantics.

Arguments:

```json
{
  "path": "Downloads/example.zip",
  "attributes": ["kMDItemDisplayName", "kMDItemContentType"],
  "timeout_ms": 10000,
  "max_output_bytes": 1048576
}
```

## `file.readlink`

Available only when `[builtin].enabled` includes `file.readlink`. Reads the raw
destination of a project-contained symbolic link without following the final
link. The link path itself must be inside the project, and symlinked parent
directories may not escape the project. The destination may point outside the
project; the response reports whether it is project-contained.

Arguments:

```json
{
  "path": "current"
}
```

## `file.resolve`

Available only when `[builtin].enabled` includes `file.resolve`. Resolves a
project-contained path mechanically without reading file contents or creating
missing paths. The response includes the lexical project path, existence,
final symlink destination when present, resolved path, and whether the resolved
destination remains inside the project.

Arguments:

```json
{
  "path": "current"
}
```

## `image.info`

Available only when `[builtin].enabled` includes `image.info`. Reads mechanical
metadata for a project-contained image file using ImageIO. It reports format,
MIME, dimensions, frame count, color metadata, orientation, DPI, and optional
bounded raw ImageIO property dictionaries. It does not decode pixels, OCR,
classify image contents, generate thumbnails, or infer visual semantics.

Arguments:

```json
{
  "path": "Resources/icon.png",
  "include_properties": false,
  "max_property_depth": 2
}
```

The result includes `type_identifier`, `mime_type`, `frame_count`,
`pixel_width`, `pixel_height`, `depth`, `orientation`, `dpi_width`,
`dpi_height`, `has_alpha`, `is_float`, `color_model`, `profile_name`,
`properties_included`, `properties_truncated`, and `truncated`. Raw
`properties` and `global_properties` are returned only when
`include_properties` is true.

## `pdf.info`

Available only when `[builtin].enabled` includes `pdf.info`. Reads mechanical
metadata for a project-contained PDF file using PDFKit. It reports page
count, encryption and permission flags, optional document attributes, and
bounded page box metadata. It does not extract text, OCR, render pages, inspect
embedded images, or summarize document contents.

Arguments:

```json
{
  "path": "Docs/report.pdf",
  "max_pages": 20,
  "include_page_boxes": true,
  "include_attributes": true
}
```

The result includes `page_count`, `returned_page_count`, `pages_truncated`,
`is_encrypted`, `is_locked`, `allows_copying`, `allows_printing`,
`attributes_included`, `attributes_truncated`, and `pages`. Page rows include
one-based `number`, optional `label`, `rotation`, and, when enabled, `boxes`
for media, crop, bleed, trim, and art boxes.

## `pdf.text`

Available only when `[builtin].enabled` includes `pdf.text`. Extracts bounded
searchable text from a project-contained PDF file using PDFKit
`PDFPage.string`. It is read-only, respects PDF locking and copying flags, and
does not OCR, render pages, inspect embedded images, or summarize document
contents.

Arguments:

```json
{
  "path": "Docs/report.pdf",
  "start_page": 1,
  "max_pages": 10,
  "max_characters": 100000
}
```

The result includes `page_count`, `start_page`, `returned_page_count`,
`page_range_truncated`, `text_truncated`, `total_extracted_character_count`,
and `pages`. Page rows include one-based `number`, optional `label`, extracted
`text`, raw `character_count`, bounded `extracted_character_count`, and
per-page `text_truncated`.

## `media.info`

Available only when `[builtin].enabled` includes `media.info`. Reads mechanical
metadata for a project-contained audio or video file using AVFoundation. It
reports duration, playability, protected-content state, available metadata
formats, track types, codecs, dimensions, frame rate, and data rate. It does not
decode samples, transcode, extract frames, play media, inspect visual/audio
content, or infer semantics.

Arguments:

```json
{
  "path": "Resources/demo.mov",
  "max_tracks": 20,
  "load_timeout_ms": 5000
}
```

The result includes `duration_seconds`, `is_playable`,
`has_protected_content`, `track_count`, `returned_track_count`,
`tracks_truncated`, `media_types`, `available_metadata_formats`, and `tracks`.
Track rows include `media_type`, optional `duration_seconds`, `natural_size`,
`nominal_frame_rate`, `estimated_data_rate`, `language_code`, and
`codec_types`.

## `json.read`

Available only when `[builtin].enabled` includes `json.read`. Reads and parses
a project-contained JSON file into a JSON value using the gateway JSON
decoder. This is read-only and does not execute a subprocess.

Arguments:

```json
{
  "path": "package.json",
  "max_bytes": 1048576
}
```

## `jsonl.read`

Available only when `[builtin].enabled` includes `jsonl.read`. Reads a bounded
preview of a project-contained JSON Lines / NDJSON UTF-8 file by parsing each
nonblank line as an independent JSON value. It reports parse errors separately;
it does not infer schemas, summarize records, execute subprocesses, or read past
the configured byte budget.

Arguments:

```json
{
  "path": "data/events.jsonl",
  "start_line": 1,
  "max_records": 100,
  "max_errors": 50,
  "skip_blank_lines": true,
  "include_partial_line": false,
  "max_bytes": 1048576
}
```

Returned data includes parsed `records` with source line numbers, parse
`errors` with bounded raw previews, record/error truncation flags,
`content_truncated`, and `partial_line_dropped` when the byte window cuts
through the final line.

## `json.write`

Available only when `[builtin].enabled` includes `json.write`. Serializes a
provided JSON value and writes it to a project-contained path. It defaults to
`dry_run = true`, pretty printed output, sorted keys, trailing newline, no
overwrite, and no parent directory creation. Real writes require
`dry_run = false` and `confirm_write = true`.

Arguments:

```json
{
  "path": "config/generated.json",
  "value": {"enabled": true, "names": ["computer-mcp"]},
  "create_directories": true,
  "overwrite": false,
  "dry_run": true,
  "confirm_write": false,
  "include_preview": true,
  "preview_max_bytes": 8192,
  "max_bytes": 1048576
}
```

The result reports whether the file already existed, whether it would create or
overwrite, byte counts before and after, and a bounded encoded preview when
requested.

## `toml.read`

Available only when `[builtin].enabled` includes `toml.read`. Reads and parses
a project-contained TOML file into a JSON value using the existing
`swift-toml` decoder. This is read-only and does not execute a subprocess.
TOML local date/time values are returned as typed JSON objects.

Arguments:

```json
{
  "path": "config.toml",
  "max_bytes": 1048576
}
```

## `yaml.read`

Available only when `[builtin].enabled` includes `yaml.read`. Reads and parses
a project-contained YAML file into JSON-compatible values using Yams. This is
read-only, supports multiple YAML documents, does not execute subprocesses, and
does not infer business semantics. YAML timestamps are returned as typed date
objects; non-finite numeric values are returned as typed objects instead of JSON
numbers.

Arguments:

```json
{
  "path": ".github/workflows/ci.yml",
  "max_bytes": 1048576,
  "max_documents": 50,
  "max_depth": 128
}
```

Returned data includes `document_count`, `returned_document_count`,
`document_count_truncated`, `documents`, and `value`. `documents` preserves
YAML document boundaries; `value` is the single document value, an array of
document values for multi-document files, or `null` for an empty stream.
`conversion` reports mechanical conversion counts such as non-string YAML keys,
key collisions after JSON key stringification, dates, unsupported values, and
non-finite numbers.

## `xml.read`

Available only when `[builtin].enabled` includes `xml.read`. Reads and parses a
project-contained XML file into a bounded element tree using Foundation
`XMLParser`. This is read-only, disables external entity resolution, does not
execute subprocesses, and does not validate schemas or infer business
semantics.

Arguments:

```json
{
  "path": "pom.xml",
  "max_bytes": 1048576,
  "max_nodes": 10000,
  "max_depth": 64,
  "max_text_bytes": 8192,
  "trim_text": true
}
```

Returned data includes `element_count`, `returned_element_count`,
`max_depth_observed`, truncation flags, and `root`. Each returned element
includes its `name`, optional namespace metadata, sorted `attributes`, bounded
direct `text`, `child_count`, `returned_child_count`, and returned `children`.

## `plist.read`

Available only when `[builtin].enabled` includes `plist.read`. Reads and parses
a project-contained macOS property list file into JSON using Foundation
`PropertyListSerialization`. This is read-only and does not execute a
subprocess. Property-list `date` and `data` values are returned as typed JSON
objects.

Arguments:

```json
{
  "path": "Info.plist",
  "max_bytes": 1048576
}
```

## `structured.get`

Available only when `[builtin].enabled` includes `structured.get`. Reads one
value at an explicit path from a project-contained JSON, YAML, TOML, or plist
file. This is read-only and deterministic: `query_path` is an array where
strings select object keys and non-negative integers select array indexes. It
does not implement JSONPath, JQ, filters, wildcards, schema inference, or field
semantics.

Arguments:

```json
{
  "path": "package.json",
  "format": "auto",
  "query_path": ["scripts", "test"],
  "max_bytes": 1048576,
  "max_documents": 50,
  "max_depth": 128
}
```

`format` may be `auto`, `json`, `yaml`, `toml`, or `plist`. `auto` uses the file
extension. YAML multi-document streams expose a single document as that value,
multiple documents as an array of document values, and an empty stream as
`null`. Missing keys, wrong container types, and out-of-range indexes return
`matched = false`, `value = null`, and a mechanical `failure` object naming the
failing segment.

## `plist.write`

Available only when `[builtin].enabled` includes `plist.write`. Serializes a
provided JSON value as a project-contained macOS property list using
Foundation `PropertyListSerialization`. It defaults to XML output,
`dry_run = true`, no overwrite, and no parent directory creation. Real writes
require `dry_run = false` and `confirm_write = true`.

Arguments:

```json
{
  "path": "Generated/Info.plist",
  "value": {
    "CFBundleIdentifier": "com.example.tool",
    "CreatedAt": {"type": "date", "iso8601": "2026-07-09T00:00:00Z"},
    "Payload": {"type": "data", "base64": "3q2+7w=="}
  },
  "format": "xml",
  "create_directories": true,
  "overwrite": false,
  "dry_run": true,
  "confirm_write": false,
  "include_preview": true,
  "preview_max_bytes": 8192,
  "max_bytes": 1048576
}
```

Supported values are objects, arrays, strings, finite numbers, booleans, and
typed date/data objects compatible with `plist.read` output. Property lists do
not support `null`; calls containing null values fail deterministically.

## `csv.read`

Available only when `[builtin].enabled` includes `csv.read`. Reads a bounded
preview of a project-contained CSV/TSV-style UTF-8 text file. It parses
delimiter characters, quoted fields, rows, and cells mechanically; it does not
infer column meaning, summarize data, execute subprocesses, or read outside the
configured byte budget.

Arguments:

```json
{
  "path": "data/export.csv",
  "delimiter": "auto",
  "has_header": true,
  "max_rows": 100,
  "max_columns": 200,
  "max_bytes": 1048576
}
```

`delimiter` may be `auto`, `comma`, `tab`, `semicolon`, `pipe`, or one literal
non-newline character. The result includes `headers`, row objects with
`record_number` and `cells`, delimiter metadata, `bytes_read`,
`content_truncated`, `row_count_truncated`, `column_count_truncated`, and
`parse_incomplete` flags.

## `sqlite.schema`

Available only when `[builtin].enabled` includes `sqlite.schema`. Inspects a
project-contained SQLite database schema using fixed
`/usr/bin/sqlite3 -batch -readonly -json` argv. It returns rows from
`sqlite_schema`; it does not execute user-provided SQL and does not read table
data.

The host must supply a SQLite CLI binding; the SQLite library alone does not
provide one. Without that binding, `sqlite.schema` and `sqlite.query` return
`GatewayToolError.disabled` without launching a command. Registered SQLite
commands run with `-init /dev/null -safe` and a private `HOME`.

Arguments:

```json
{
  "path": "data/app.db",
  "include_views": true,
  "include_indexes": true,
  "include_triggers": true,
  "include_internal": false,
  "include_sql": true,
  "max_entries": 500,
  "timeout_ms": 10000,
  "max_output_bytes": 1048576
}
```

Returned entries include SQLite `type`, `name`, `tbl_name`, and `sql` fields as
reported by the SQLite CLI. Output is bounded with `max_entries` and
`max_output_bytes`.

## `sqlite.query`

Available only when `[builtin].enabled` includes `sqlite.query`. Runs one
read-only SQLite statement against a project-contained database using fixed
`/usr/bin/sqlite3 -batch -readonly -json` argv. Accepted statements are
`SELECT`, `WITH`, and non-assigning `PRAGMA`; mutating SQL, DDL, attach/detach,
vacuum/reindex/analyze, and multiple statements are rejected before execution.

The SQLite CLI runs with `-init /dev/null -safe -readonly` and a fresh private
`HOME`, so it never reads `.sqliterc`. SQL functions such as `edit()` and
`writefile()` cannot launch programs or write files.

Arguments:

```json
{
  "path": "data/app.db",
  "query": "SELECT id, name FROM items ORDER BY id LIMIT 20",
  "max_rows": 100,
  "timeout_ms": 10000,
  "max_output_bytes": 1048576
}
```

`SELECT` and `WITH` statements are executed through an outer `LIMIT
max_rows+1`; returned rows are truncated to `max_rows` with `truncated=true`
when more rows are present. `PRAGMA` statements are forwarded without an outer
wrapper, but only read-only non-assignment forms are accepted. The gateway does
not infer schema semantics, rewrite column values, or execute shell
interpolation.

## `file.hash`

Available only when `[builtin].enabled` includes `file.hash`. Computes a
SHA-256 digest for a project-contained file without returning file content.

Arguments:

```json
{
  "path": "Package.swift",
  "algorithm": "sha256"
}
```

## `file.diff`

Available only when `[builtin].enabled` includes `file.diff`. Returns a bounded
unified diff between two project-contained files using fixed `/usr/bin/diff`
argv. This is read-only. Exit code `0` means no differences, exit code `1`
means files differ, and other nonzero values should be treated as command
errors in the returned `result`.

Arguments:

```json
{
  "source": "before.txt",
  "target": "after.txt",
  "context_lines": 3,
  "timeout_ms": 10000,
  "max_output_bytes": 1048576
}
```

## `file.compare_trees`

Available only when `[builtin].enabled` includes `file.compare_trees`. Compares
two project-contained directories by relative path using bounded
deterministic traversal. By default it compares only metadata: entry presence,
type, symlink destination, and file size. Set `compare_hashes=true` to SHA-256
compare same-size files within `max_hash_files` and `max_hash_file_bytes`.

The tool is read-only, does not run shell commands, and returns counts plus a
bounded `differences` array. Use `result_truncated` and `scan_truncated` to know
whether to rerun with narrower paths or higher limits.

Arguments:

```json
{
  "left": "before",
  "right": "after",
  "include_hidden": false,
  "max_depth": 8,
  "max_entries": 20000,
  "max_results": 200,
  "compare_hashes": false,
  "max_hash_files": 1000,
  "max_hash_file_bytes": 10485760
}
```

## `file.duplicates`

Available only when `[builtin].enabled` includes `file.duplicates`. Finds
duplicate regular files under one project-contained directory by first
grouping eligible files by size and then confirming duplicates with bounded
SHA-256 hashing. The tool is read-only, skips symlinks, does not delete files,
and does not decide which file should be kept.

Use `scan_truncated`, `result_truncated`, `hash_skipped_file_count`, and
`hash_skipped_size_bucket_count` to know whether to narrow the path or increase
limits. Each duplicate group includes the hash, file size, file count,
redundant byte estimate if one file per group were kept, and follow-up contexts
for `file.read`, `file.stat`, and `file.hash`.

Arguments:

```json
{
  "path": ".",
  "include_hidden": false,
  "min_size_bytes": 1,
  "max_depth": 8,
  "max_entries": 20000,
  "max_hash_files": 5000,
  "max_hash_file_bytes": 10485760,
  "max_groups": 100,
  "max_files_per_group": 20
}
```

## `archive.list`

Available only when `[builtin].enabled` includes `archive.list`. Lists entries
in a project-contained zip or tar archive using fixed read-only argv. Zip-like
archives use `/usr/bin/zipinfo -1`; tar-like archives use `/usr/bin/tar -tf`.
The tool does not extract files and does not run shell interpolation.

Supported suffixes:
`.zip`, `.jar`, `.war`, `.ear`, `.tar`, `.tar.gz`, `.tgz`, `.tar.bz2`,
`.tbz`, `.tbz2`, `.tar.xz`, and `.txz`.

Arguments:

```json
{
  "path": "dist/app.zip",
  "max_entries": 1000,
  "timeout_ms": 10000,
  "max_output_bytes": 1048576
}
```

## `archive.read_file`

Available only when `[builtin].enabled` includes `archive.read_file`. Reads one
file member from a project-contained zip or tar archive using fixed read-only
argv. Zip-like archives use `/usr/bin/unzip -p`; tar-like archives use
`/usr/bin/tar -xOf`. The tool streams only the selected member to stdout, does
not extract files, does not write to disk, and does not run shell interpolation.

Entry paths are normalized and must name one file-like member. Absolute paths,
parent-directory escapes, directory paths, option-like names, and archive
wildcard patterns are rejected so a single tool call cannot expand to multiple
members. `encoding` defaults to `utf8`; use `base64` for binary members or
`auto` to return UTF-8 text when valid and base64 otherwise.

Arguments:

```json
{
  "path": "dist/app.zip",
  "entry": "README.md",
  "encoding": "utf8",
  "max_bytes": 1048576,
  "timeout_ms": 10000
}
```

## `archive.extract`

Available only when `[builtin].enabled` includes `archive.extract`. Extracts a
project-contained zip or tar archive into a project-contained destination
directory using fixed argv. The tool defaults to `dry_run=true`, validates all
entry paths before extraction, refuses link entries, checks each destination
through directory handles, and requires
`confirm_extract=true` when `dry_run=false`.

On macOS the registered `tar` executable is BSD tar. On Linux, tar formats use
the registered GNU `tar`; ZIP formats (`.zip`, `.jar`, `.war`, `.ear`) require
a separate registered `bsdtar` executable, including for dry runs. GNU tar does
not read ZIP archives. If the required binding is absent, extraction returns
`GatewayToolError.disabled` before listing or creating the destination. Listing,
metadata and content passes all use the selected reader. ZIP extraction does
not require `zipinfo` or `unzip`; the list and read tools use those independently.
`archive.create` requires a registered `zip` for ZIP formats and a registered
`tar` for tar formats; a missing binding also fails before writing.

One `tar -tvf` listing validates paths, types, sizes and modes, refusing absolute
paths, `..`, Git metadata, links and special files. The host creates a private
staging directory with `mkdirat` inside the destination (on the same volume), opens
it with `O_DIRECTORY | O_NOFOLLOW`, and starts tar with
`posix_spawn_file_actions_addfchdir_np` on that descriptor. No staging pathname
is passed to tar. For both zip and tar, `tar -xOf -` reads the archive through
standard input and streams file contents once through a pipe to a host-opened
temporary descriptor. The same tar reader determines listing and content order
for ZIPs, including those with a reordered central directory. The pipe preserves
sparse holes as logical zero bytes. `--no-same-owner` and
`--no-same-permissions` are set; extraction does not use `-P`.
The host creates entries through anchored descriptors from the validated relative
names, checks byte counts, and records each created entry's identity immediately
from its anchored descriptor.
Listing escapes are decoded before path checks; member names must be valid UTF-8.
An additional read-only tar pass obtains exact modification times: BSD tar exports
`mtree` time metadata with `-P` to preserve original names during this read-only
conversion, while GNU tar uses `--full-time` in UTC. GNU timestamp padding is
removed separately from leading spaces in member names. Metadata must match
the validated member names and types; it does not determine content order or add
write targets. Modification times, including stored nanoseconds, are restored
through checked descriptors. Files receive their times before publication.
When reading GNU tar's standard input, the host selects `--gzip`, `--bzip2` or
`--xz` from the supported archive suffix; the corresponding decompressor must
be installed. BSD tar detects compression itself.
Directories in staging and at the destination are created with owner read, write
and search permission. After all contents are published and staging is cleaned,
explicit directory members receive their archive modes and modification times
through checked descriptors, deepest first. An existing destination keeps its own
mode, access time and modification time; an archive `.` entry, including equivalent
root paths, supplies metadata only when the tool creates the destination.
Implicit parent directories have no archive mode or timestamp to restore.
It compares the tree's paths and types, including implicit parent directories,
with the listing and rejects foreign inodes, symlinks and multiply linked files.
It then creates destination directories and publishes files with anchored
exclusive renames. Cleanup, on success or failure, requires a matching device and
inode and proof that the inode is the one created: APFS never reuses inode numbers
within a volume, and on Linux the `name_to_handle_at` file handle, which encodes the
inode generation, must match. Descriptors close when their active use ends.
On other filesystems, and Linux filesystems that cannot export handles, the host
retains a close-on-exec descriptor per created entry instead, so its inode cannot
be reused, up to 64 per file operation. Before retaining one it reserves 16
additional descriptor slots plus one per retained directory, and releases them
for cleanup, which holds one descriptor per directory level. When the
64-descriptor limit would be exceeded, creation stops, staging is cleaned, and the
operation fails with an error naming the limit. Identity-read or reserve
allocation errors also fail the operation. Processes that can write the
directories an operation works in are trusted not to race it: such a process can
replace a new directory or symbolic link before its first descriptor, and cleanup
then treats the replacement as created, restoring owner access to it and removing
it when empty.
It preserves unknown entries without descending into foreign directories, retains
their staging directory, and fails with the retained paths in the error.
Entries already published before a later failure remain in place;
extraction is not an all-or-nothing transaction. `result` is the extraction command
result.
The destination directory must already exist unless `create_directories=true`.
Existing destination paths are rejected unless `overwrite=true`.

Arguments:

```json
{
  "path": "dist/app.zip",
  "destination": "tmp/app",
  "create_directories": true,
  "overwrite": false,
  "dry_run": true,
  "confirm_extract": false,
  "max_entries": 100000,
  "max_preview_entries": 100,
  "timeout_ms": 30000,
  "max_output_bytes": 1048576
}
```

## `archive.create`

Available only when `[builtin].enabled` includes `archive.create`. Creates a zip
or tar archive from explicit project-contained source files/directories using
fixed argv. The tool defaults to `dry_run=true`, refuses symlink sources and
symlink entries, rejects unsupported source file types, prevents writing the
archive inside any source directory, and requires `confirm_create=true` when
`dry_run=false`.

Zip-like suffixes use `/usr/bin/zip -qry`. Tar-like suffixes use
`/usr/bin/tar` with the create flag selected from the output suffix. The archive
parent directory must already exist unless `create_directories=true`. Existing
archive files are rejected unless `overwrite=true`.

Arguments:

```json
{
  "path": "dist/app.zip",
  "sources": ["src", "README.md"],
  "format": "zip",
  "create_directories": true,
  "overwrite": false,
  "dry_run": true,
  "confirm_create": false,
  "max_entries": 100000,
  "max_preview_entries": 100,
  "timeout_ms": 30000,
  "max_output_bytes": 1048576
}
```

## `file.download`

Available only when `[builtin].enabled` includes `file.download`. Downloads an
absolute HTTP or HTTPS URL to a project-contained file using fixed
`/usr/bin/curl` argv. The tool defaults to `dry_run=true`, rejects URLs with
userinfo credentials, sends no custom headers, cookies, or request body, writes
through an exclusively created temporary descriptor in the destination directory, and requires
`confirm_download=true` when `dry_run=false`.

Sandboxed downloads use the project's network policy for the initial host and
each redirect. A missing host produces an original-call retry request; **Always**
adds it to the project's `custom` host list, while **Only this time** covers the
matching retry. DNS and route boundaries are checked on each connection. Full
access follows its execution mode, and Project write access remains required.

The destination parent directory must already exist unless
`create_directories=true`. Existing destination files are rejected unless
`overwrite=true`. Use `network.http_check` first when the caller only needs
HTTP status, content type, effective URL, or a bounded response-body prefix.

Arguments:

```json
{
  "url": "https://example.com/report.txt",
  "path": "downloads/report.txt",
  "create_directories": true,
  "overwrite": false,
  "dry_run": true,
  "confirm_download": false,
  "follow_redirects": false,
  "max_redirects": 5,
  "connect_timeout_seconds": 5,
  "timeout_ms": 30000,
  "max_download_bytes": 10485760,
  "max_output_bytes": 16384
}
```

## File mutation boundaries

File and structured-data writes walk project-relative paths with anchored directory
handles and `O_NOFOLLOW`. Every recursive member and extracted archive entry is
checked. Path walks refuse symlinks; content and metadata changes reject existing
regular files observed to have multiple hard links. This protects existing files
from writes through pre-existing hard links to files outside the project. A file
created by the operation can acquire a concurrent hard link while it is being
written. Creating that link outside the project requires a process that can
already create files there; a sandboxed principal cannot do so, and a process with
that access could read the archive directly. After a created file is complete,
`fstat` checks its descriptor's link count. Persistent multiple links fail the
operation; cleanup removes only entries the operation created.
The final check cannot retract bytes already exposed through a concurrent link or
detect a link removed before the check.

Writes, creation, moves, renames, deletion and archive extraction refuse any target
with a `.git` component at any depth, compared case-insensitively after Unicode
normalization. Moves and renames also refuse such a source. The rule covers `.git`
directories, gitfiles and paths beneath them. Git configuration paths are protected.
At file-access creation, the host checks the Git layout once using its isolated Git
invocation: `rev-parse --git-dir --git-common-dir`, resolving `core.worktree`
relative to the Git directory if set. If the project's root `.git` entry is a
symbolic link, or the resolved Git directory or common directory is inside the
project at a path without a `.git` component, every in-process write fails. The
error identifies the layout and says the project must use a standard Git layout
for these tools. Git directories outside the project cannot be reached by project
writes. A worktree whose gitfile points outside the project supports ordinary
writes, with `.git` still protected. Each host Git operation refuses local `include`
or `includeIf` configuration entries before running.
If the host cannot verify the Git layout, in-process writes fail.
`file.symlink` can replace an explicitly selected existing
link without following it. `file.trash` refuses the project root and recursively
checks all members before calling macOS Trash. It refuses Git metadata and
configuration, symlinks and special files, but allows multiply linked regular
files because it moves entries without writing their contents. Its platform call
uses a path and has no descriptor-based post-check or rollback; its destination
can be outside the project.

Downloads and archive output stream to host-opened temporary file descriptors;
the host rechecks the destination directory and file before publishing the result.
Directory entry creation, publication, rename and unlink check their parent
handles before and after successful syscalls, walking ancestors to the pinned
project root. On a failed post-check they attempt rollback. Removal and rename
during rollback compare device and inode immediately before their syscalls; an
observed mismatch leaves the entry in place and reports an error. `chmod`, `touch` and xattr removal record mode,
access/modification times and the affected xattr values through the opened
descriptor. After mutation they recheck the parent chain, path identity and link
count; failure restores those values through the same descriptor.
These are observations at check time: they do not lock out other processes or
detect changes made and reversed between checks, or changes after the final
check. An entry can also be replaced after the identity comparison but before its
syscall. Metadata restoration can overwrite another writer's intervening metadata
changes. Rollback failures are reported; this is not atomic isolation.
Copy uses descriptor-based `fcopyfile(COPYFILE_ALL)` on macOS, preserving data,
xattrs, resource forks, ACLs, mode and access/modification times. It checks the source again before
publishing the staged copy and cleans its staging entries with identity checks.
On glibc Linux, descriptor reads/writes preserve data; `fchmod`, `futimens` and
descriptor xattr calls preserve mode, nanosecond access/modification times and
visible xattrs, including POSIX ACLs. Destination-only inherited xattrs are
removed. Failure to copy a listed attribute fails publication. A source filesystem
without xattrs contributes none. New copies retain the destination's ownership;
macOS resource forks, creation times and BSD file flags have no Linux copy path.
Exclusive rename uses `renameat2(RENAME_NOREPLACE)` with pinned directories and
single-component names; unsupported kernels or filesystems fail without replacing
an existing entry. The descriptor working-directory spawn action requires glibc
2.29 or newer.
The identity record is populated at creation, not by scanning staging afterward.
A replaced copy temporary is unlinked only if it still names the inode written
by the copy operation; foreign entries and directories remain in staging, named in the
failure returned to the caller.
Archive extraction uses the staging and validation procedure above.

## `file.write`

Available only when `[builtin].enabled` includes `file.write`. Writes UTF-8 text
under the configured project. Set `dry_run` to true to validate parent
directory and overwrite behavior without creating directories or writing
content.

Arguments:

```json
{
  "path": "notes/debug.txt",
  "content": "ready",
  "create_directories": true,
  "overwrite": true,
  "dry_run": false,
  "include_preview": false,
  "preview_max_bytes": 8192
}
```

## `file.write_files`

Available only when `[builtin].enabled` includes `file.write_files`. Writes
multiple explicitly named UTF-8 files under the project. This is a batch form
for known output paths; it does not discover files, patch existing content, or
merge partial edits. Use `file.replace_text`, `file.replace_lines`, or
`file.insert_text` for targeted edits to existing files.

Unlike `file.write`, this tool defaults to `dry_run = true`. Real writes require
both `dry_run = false` and `confirm_write = true`. `overwrite` defaults to
false, and missing parent directories are created only when
`create_directories = true`. The call preflights every entry first and fails
deterministically for duplicate paths, project escapes, directories, missing
parents, existing files when overwrite is false, or content above the configured
policy limit.

Arguments:

```json
{
  "files": [
    { "path": "Sources/App/Feature.swift", "content": "..." },
    { "path": "Tests/AppTests/FeatureTests.swift", "content": "..." }
  ],
  "create_directories": true,
  "dry_run": true,
  "preview_max_bytes": 4096
}
```

## `file.append`

Available only when `[builtin].enabled` includes `file.append`. Appends UTF-8
text to a project-contained file without rewriting existing content. The file
is created by default when missing; parent directories are created only when
`create_directories` is true. Set `dry_run` to true to validate the append
without creating files/directories or writing content.

Arguments:

```json
{
  "path": "logs/session.txt",
  "content": "ready",
  "create_if_missing": true,
  "create_directories": false,
  "append_newline": true,
  "dry_run": false,
  "include_preview": false,
  "preview_max_bytes": 8192
}
```

## `file.replace_text`

Available only when `[builtin].enabled` includes `file.replace_text`. Performs
exact UTF-8 string replacement in a project-contained file. It does not parse
or semantically edit code. By default it replaces the first non-overlapping
match; set `replace_all` to replace all matches. Use `expected_replacements` to
turn the operation into an exact assertion. Set `dry_run` to true to validate
the match count and return bounded search/replacement previews without writing.

Arguments:

```json
{
  "path": "notes/debug.txt",
  "search": "old text",
  "replacement": "new text",
  "replace_all": false,
  "expected_replacements": 1,
  "dry_run": false,
  "include_preview": false,
  "preview_max_bytes": 8192,
  "max_bytes": 1048576
}
```

## `file.insert_text`

Available only when `[builtin].enabled` includes `file.insert_text`. Inserts
exact UTF-8 text before or after an existing one-based line in a
project-contained file. It does not parse or semantically edit content. Use
`expected_line` to assert the target line text before inserting. Set `dry_run`
to true to validate the target line and return bounded target/insert previews
without writing.

Arguments:

```json
{
  "path": "notes/debug.txt",
  "line": 3,
  "content": "inserted line",
  "position": "before",
  "expected_line": "old line 3",
  "append_newline": true,
  "dry_run": false,
  "include_preview": false,
  "preview_max_bytes": 8192,
  "max_bytes": 1048576
}
```

## `file.replace_lines`

Available only when `[builtin].enabled` includes `file.replace_lines`. Replaces
or deletes an exact one-based line range in a project-contained UTF-8 file. It
does not parse or semantically edit content. Use `expected_content` to assert
the selected line range before writing. Set `content` to an empty string to
delete the selected lines. Set `dry_run` to true to validate the selected range
and return bounded selected/replacement previews without writing.

Arguments:

```json
{
  "path": "notes/debug.txt",
  "start_line": 3,
  "end_line": 5,
  "content": "replacement line",
  "expected_content": "old line 3\nold line 4\nold line 5\n",
  "append_newline": true,
  "dry_run": false,
  "include_preview": false,
  "preview_max_bytes": 8192,
  "max_bytes": 1048576
}
```

## `file.mkdir`

Available only when `[builtin].enabled` includes `file.mkdir`. Creates a
project-contained directory. Missing parents are created by default. Set
`dry_run` to validate the create intent without creating directories.

Arguments:

```json
{
  "path": "notes/archive",
  "intermediate_directories": true,
  "dry_run": false
}
```

## `file.touch`

Available only when `[builtin].enabled` includes `file.touch`. Creates an empty
project-contained file if it is missing, or updates an existing file's
modification time. It does not write content, and it rejects directories. Set
`dry_run` to validate create/update intent without creating parent directories,
creating the file, or changing timestamps.

Arguments:

```json
{
  "path": "notes/debug.txt",
  "create_if_missing": true,
  "create_directories": false,
  "dry_run": false
}
```

## `file.copy`

Available only when `[builtin].enabled` includes `file.copy`. Copies a file or
directory between project-contained paths. Existing destinations are rejected
unless `overwrite` is true. Set `dry_run` to validate source, destination,
overwrite policy, and parent-directory creation intent without copying or
overwriting.

Arguments:

```json
{
  "source": "notes/source.txt",
  "destination": "notes/archive/source.txt",
  "overwrite": false,
  "create_directories": true,
  "dry_run": false
}
```

## `file.move`

Available only when `[builtin].enabled` includes `file.move`. Moves or renames a
file or directory between project-contained paths on the same volume, preserving
metadata with an exclusive, no-follow rename. Different device numbers on the
anchored source and destination descriptors cause an error before creating parent
directories or overwriting the destination: copy and then delete the source.
Existing destinations are rejected unless `overwrite` is true. Set `dry_run` to
validate source, destination, overwrite policy, and parent-directory creation
intent without moving the source or overwriting the destination.

Arguments:

```json
{
  "source": "notes/draft.txt",
  "destination": "notes/archive/draft.txt",
  "overwrite": false,
  "create_directories": true,
  "dry_run": false
}
```

## `file.symlink`

Available only when `[builtin].enabled` includes `file.symlink`. Creates a
symbolic link at a project-contained path. By default the raw destination must
resolve inside the project; set `allow_external_destination` only when an
external target is intentional. Existing link paths are rejected unless
`overwrite` is true, including broken symlinks. Set `dry_run` to validate link
path, destination containment, overwrite policy, and parent-directory creation
intent without creating the link.

Arguments:

```json
{
  "path": "current",
  "destination": "releases/v1",
  "overwrite": false,
  "create_directories": true,
  "allow_external_destination": false,
  "dry_run": false
}
```

## `file.trash`

Available only when `[builtin].enabled` includes `file.trash`. Refuses the project
root, checks every directory member for protected paths and unsafe types, and
allows multiply linked regular files. Moves a
project-contained file or directory to the macOS Trash. This is a write
operation, but it is preferred over permanent delete for gateway-level file
organization. Set `dry_run` to validate the path without moving it to Trash.

Arguments:

```json
{
  "path": "notes/obsolete.txt",
  "dry_run": false
}
```

## `project.open`

Available only when `[builtin].enabled` includes `project.open`. Opens the
project root or an in-project path with macOS `open`.

## `project.reveal`

Available only when `[builtin].enabled` includes `project.reveal`. Reveals a
project-contained path in Finder using macOS `open -R`.

Arguments:

```json
{
  "path": "Package.swift"
}
```

## Read-Only Git Atomics

Available only when listed in `[builtin].enabled`. These tools require a
registered CLI provider with `id = "git"` and execute that provider through argv,
not a shell. Path arguments are literal project-relative paths passed after
`--`; absolute paths, `..`, and Git pathspec magic are rejected. Use `cli.exec`
with the `git` provider when raw Git behavior is required.

### `git.root`

Runs fixed read-only `git rev-parse` repository identity checks through the
registered `git` CLI provider.

Arguments:

```json
{
  "timeout_ms": 30000
}
```

### `git.config`

Runs fixed read-only
`git config --list --show-origin --show-scope --null` through the registered
`git` CLI provider and returns structured config entries. Values are redacted
by default, sensitive-looking values stay redacted even when
`include_values = true`, and raw stdout is not returned.

Arguments:

```json
{
  "include_values": false,
  "scope": "all",
  "max_results": 200,
  "timeout_ms": 30000
}
```

`scope` may be `all`, `system`, `global`, `local`, `worktree`, or `command`.

### `git.remotes`

Runs fixed read-only `git remote --verbose` through the registered `git` CLI
provider. This reads local remote configuration and does not contact remotes.

Arguments:

```json
{
  "timeout_ms": 30000
}
```

### Git worktree lifecycle

These tools require durable host storage and use the host's pinned Git executable.
They inherit the source Project permission and do not run configured wrappers,
hooks, signing helpers or filters. Unavailable lifecycle services are omitted from
the catalog.

| Tool | Call location and arguments | Result |
| --- | --- | --- |
| `git.worktree_add` | Source project. Required `name`: `[a-z0-9]+(-[a-z0-9]+)*`, at most 48 characters. Optional new `branch` defaults to `worktree/<name>`; existing branches are refused. Optional `base` defaults to the main checkout's current branch and is required when detached. | `project_id`, `path`, `branch`, `base`, `warnings` (submodules stay uninitialized; LFS files stay pointers) |
| `git.worktree_list` | Source or derived project; no operation arguments. | `worktrees`, each with `path`, `project_id`, `branch`, `base`, `ahead`, `behind`, `dirty`, `unavailable`, `worktree_id`, and `owner`. The host ledger sets `owner` to `host` or `foreign`. The host lifecycle UUID in `worktree_id` is null for foreign or inaccessible checkouts. Inaccessible details and unavailable foreign metrics are null. |
| `git.merge` | Source project. Required `branch` selects a host worktree branch. Its recorded base must be checked out in the main checkout. | `project_id`, `branch`, `base`, `oid` |
| `git.worktree_remove` | Host worktree project. Optional `force=false` discards uncommitted content only. | `project_id`, `branch`, `oid`, `terminationWarnings` |

Creation registers the returned project only after verifying its detached checkout
and private object store. Use the returned `project_id` for subsequent calls.
Callback-enabled plugins reach the same lifecycle through
[project host services](HostServices.md#project-worktree-operations).
Its private repository's `origin` points to the source; integration rebases onto
`origin/<base>`. Submodules stay uninitialized and LFS files stay pointers.
Merge verifies a captured copy of committed objects, publishes the worktree's
committed HEAD to the managed branch with expected-value checks, and fast-forwards
the main checkout. It refuses non-fast-forward history and local changes it would overwrite.
Removal closes writer admission, terminates and reaps sandboxed writers, publishes
the worktree's committed HEAD to the managed branch, preserves committed history,
removes owned storage, and unregisters the project last. Full
access writers are terminated best-effort; `terminationWarnings` reports possible
detached survivors or unconfirmed termination. The branch remains after removal.
Committing after merge and then removing advances it; branch deletion is refused
until those new commits are merged into the recorded base.

### `git.stashes`

Runs fixed read-only `git stash list --date=iso-strict` through the registered
`git` CLI provider. This lists local stash entries and does not apply, pop, or
drop stashes.

Arguments:

```json
{
  "timeout_ms": 30000
}
```

### `git.stash_show`

Runs fixed read-only `git stash show` for one local stash through the registered
`git` CLI provider. The `stash` argument is constrained to `stash@{N}` syntax,
defaults to `stash@{0}`, and optional paths are literal project-relative
pathspecs passed after `--`. When paths are supplied, the gateway uses fixed
read-only `git diff <stash>^1 <stash> -- <paths...>` argv because local Git
does not accept pathspecs in `git stash show` consistently.

Arguments:

```json
{
  "stash": "stash@{0}",
  "stat": true,
  "patch": false,
  "context_lines": 3,
  "paths": ["Sources/ComputerMCP/GatewayToolRegistry.swift"],
  "timeout_ms": 30000
}
```

### `git.tags`

Runs fixed read-only `git tag --list --sort=-creatordate --format=...` through
the registered `git` CLI provider. Output is tab-separated tag metadata and does
not contact remotes.

Arguments:

```json
{
  "timeout_ms": 30000
}
```

### `git.tag_show`

Shows one local tag with fixed `git show --date=iso-strict` argv against
`refs/tags/<name>` through the registered `git` CLI provider. This does not
accept arbitrary revisions, contact remotes, or change the index or working
tree. By default it includes `--stat`; set `stat` to false to use `--no-patch`
for commit/tag metadata without a diffstat.

Before showing the tag, the gateway verifies that `refs/tags/<name>` exists
locally with:

- `git show-ref --verify --quiet refs/tags/<name>`

Arguments:

```json
{
  "name": "v1.0.0",
  "stat": true,
  "timeout_ms": 30000
}
```

### `git.tag_create`

Creates one lightweight local tag with fixed `git tag <name> <target>` argv
through the registered `git` CLI provider. This does not create annotated tags,
sign tags, force-replace existing tags, push tags, fetch remotes, or change the
index or working tree. Because `git tag` has no portable native dry-run for
creation, `dry_run` means gateway preflight only. The tool first runs
deterministic preflight checks:

- `git check-ref-format refs/tags/<name>`
- `git rev-parse --verify <target>^{object}`
- `git show-ref --verify --quiet refs/tags/<name>`

Set `confirm_create` to true and `dry_run` to false to create the lightweight
local tag after preflight checks pass.

Arguments:

```json
{
  "name": "v1.0.0",
  "target": "HEAD",
  "dry_run": true,
  "confirm_create": false,
  "timeout_ms": 30000
}
```

### `git.tag_delete`

Deletes one local tag with fixed `git tag -d <name>` argv through the
registered `git` CLI provider. This does not push remote tag deletion, fetch
remotes, force-delete anything else, or change the index or working tree.
Because `git tag -d` has no non-mutating native dry-run, `dry_run` means
gateway preflight only. The tool first runs deterministic preflight checks:

- `git show-ref --verify --quiet refs/tags/<name>`
- `git rev-parse --verify refs/tags/<name>^{object}`

Set `confirm_delete` to true and `dry_run` to false to delete the local tag
after preflight checks pass.

Arguments:

```json
{
  "name": "v1.0.0",
  "dry_run": true,
  "confirm_delete": false,
  "timeout_ms": 30000
}
```

### `git.ignored`

Runs fixed read-only `git check-ignore --verbose -- <paths...>` through the
registered `git` CLI provider. It requires explicit project-relative paths,
including literal names such as `:(glob)*`. `check-ignore` takes paths, so the host
does not add `--literal-pathspecs` and prefixes colon-leading names with `./`;
pathspec-taking commands receive the literal option.
Git uses its exit code to distinguish ignored from non-ignored paths.

Arguments:

```json
{
  "paths": ["build/output.log"],
  "timeout_ms": 30000
}
```

### `git.submodules`

Runs fixed read-only `git submodule status --recursive` through the registered
`git` CLI provider. This reads local submodule status and does not initialize,
update, sync, or fetch submodules.

Arguments:

```json
{
  "timeout_ms": 30000
}
```

### `git.files`

Runs fixed read-only `git ls-files --stage --eol` through the registered `git`
CLI provider. Optional paths are literal project-relative paths passed after
`--`. Output is Git's raw tracked-file index metadata.

Arguments:

```json
{
  "paths": ["Sources"],
  "timeout_ms": 30000
}
```

### `git.grep`

Runs bounded read-only fixed-string `git grep --line-number -I --null` through
the registered `git` CLI provider. Optional paths are literal
project-relative paths passed after `--`. It searches Git-tracked content and
does not run shell commands or interpret the query as a regular expression.

Arguments:

```json
{
  "query": "needle",
  "paths": ["Sources"],
  "case_sensitive": true,
  "max_results": 200,
  "timeout_ms": 30000
}
```

Returned match rows include `project_relative_path`, `line`, `text`,
`raw_record`, and `read_context` for a follow-up `file.read_lines` call through
the gateway.

### `git.blame`

Runs bounded read-only `git blame --line-porcelain -L <start>,+<count>` through
the registered `git` CLI provider. The path is a literal project-relative file
path passed after `--`. Output is Git's raw line porcelain blame data.

Arguments:

```json
{
  "path": "Sources/main.swift",
  "start_line": 1,
  "max_lines": 200,
  "timeout_ms": 30000
}
```

### `git.file_history`

Runs bounded read-only `git log` for one project-relative file through the
registered `git` CLI provider. It defaults to `--follow` so history can continue
across renames. It does not change refs, the index, or the working tree.

Arguments:

```json
{
  "path": "Sources/main.swift",
  "limit": 50,
  "max_results": 50,
  "follow": true,
  "include_merges": true,
  "timeout_ms": 30000
}
```

Returned entries include `commit`, `abbreviated_commit`, `committed_at`,
`author`, `subject`, and `raw_line`. The payload also includes bounded
`raw_lines` and command metadata.

### `git.file_at_revision`

Runs fixed read-only `git show <revision>:<path>` through the registered `git`
CLI provider and returns bounded UTF-8 content for one project-relative file
at a constrained revision. It does not change refs, the index, or the working
tree.

Arguments:

```json
{
  "revision": "HEAD",
  "path": "Sources/main.swift",
  "max_bytes": 65536,
  "timeout_ms": 30000
}
```

Returned data includes `content`, `bytes_returned`, `line_count`,
`content_truncated`, `stdout_truncated`, the Git `object_spec`, and command
metadata.

### `git.staged_file`

Runs fixed read-only `git show :<path>` through the registered `git` CLI
provider and returns bounded UTF-8 content for one project-relative file from
the Git index. It does not change refs, the index, or the working tree.

Arguments:

```json
{
  "path": "Sources/main.swift",
  "max_bytes": 65536,
  "timeout_ms": 30000
}
```

Returned data includes `content`, `bytes_returned`, `line_count`,
`content_truncated`, `stdout_truncated`, `source`, `index_stage`, the Git
`object_spec`, and command metadata.

### `git.conflicts`

Runs fixed read-only `git ls-files --unmerged` through the registered `git` CLI
provider. Optional paths are literal project-relative paths passed after `--`.
Output is Git's raw unmerged index entries for conflict inspection.

Arguments:

```json
{
  "paths": ["Sources"],
  "timeout_ms": 30000
}
```

### `git.status`

Runs `git status --short --branch --porcelain=v1`.

Arguments:

```json
{
  "paths": ["Sources"],
  "timeout_ms": 30000
}
```

### `git.tracking_status`

Runs read-only `git status --branch --porcelain=v1` through the registered
`git` CLI provider and parses the first branch header line into current
branch/upstream tracking metadata. It does not fetch, pull, push, or contact a
remote.

Arguments:

```json
{
  "timeout_ms": 30000
}
```

Returned status includes `branch`, `upstream`, `has_upstream`, `ahead`,
`behind`, `detached`, `unborn`, `flags`, `state`, and `raw_branch_line`.
Possible states include `up_to_date`, `ahead`, `behind`, `diverged`,
`no_upstream`, `detached`, `unborn`, and `gone`.

### `git.clean_preview`

Runs read-only `git clean --dry-run -d` through the registered `git` CLI
provider and parses the preview rows. It does not delete files. Use
`include_ignored` for `-x` or `ignored_only` for `-X`; they cannot be combined.

Arguments:

```json
{
  "include_ignored": false,
  "ignored_only": false,
  "paths": ["Sources"],
  "max_results": 200,
  "timeout_ms": 30000
}
```

Returned items include `action`, `project_relative_path`, `directory`, and
`raw_line`. The payload also includes bounded `raw_lines` and command metadata.

### `git.reflog`

Runs read-only `git reflog show --date=iso-strict` through the registered
`git` CLI provider and returns bounded local HEAD reflog entries. It does not
change refs, the index, or the working tree.

Arguments:

```json
{
  "limit": 50,
  "max_results": 50,
  "timeout_ms": 30000
}
```

Returned entries include `commit`, `abbreviated_commit`, `selector`, `action`,
`message`, `committed_at`, and `raw_line`. The payload also includes bounded
`raw_lines` and command metadata.

### `git.refs`

Runs read-only `git for-each-ref` through the registered `git` CLI provider and
returns a bounded inventory of local branches, remote-tracking branches, and
optionally tags. It does not change refs, the index, or the working tree.

Arguments:

```json
{
  "include_branches": true,
  "include_remotes": true,
  "include_tags": false,
  "limit": 200,
  "max_results": 200,
  "timeout_ms": 30000
}
```

Returned refs include `kind`, `refname`, `short_name`, `object`,
`abbreviated_object`, `object_type`, `committer_date`, `subject`, and
`raw_line`. The payload also includes the queried namespaces, bounded
`raw_lines`, and command metadata.

### `git.resolve_ref`

Runs fixed read-only `git rev-parse --verify <ref>^{object}` and
`git cat-file -t <object>` through the registered `git` CLI provider. It
returns the resolved object id and Git object type for one constrained ref,
branch, tag, `HEAD`, or commit hash. It does not fetch, push, merge, or change
refs.

Arguments:

```json
{
  "ref": "HEAD",
  "timeout_ms": 30000
}
```

Returned data includes `object_spec`, `object`, `object_type`, fixed `argv`,
and command metadata for each underlying Git command.

### `git.merge_base`

Runs fixed read-only `git merge-base` through the registered `git` CLI provider
for 2 to 16 constrained refs. It returns one or more merge-base object ids;
with `all=true`, it passes `--all`. Git exit code 1 is represented as
`has_merge_base=false` with an empty `merge_bases` array. Other nonzero exit
codes surface as deterministic errors. The tool does not fetch, push, merge, or
change refs.

Arguments:

```json
{
  "refs": ["main", "topic"],
  "all": false,
  "timeout_ms": 30000
}
```

Returned data includes `merge_base`, `merge_bases`, `merge_base_count`,
`has_merge_base`, fixed `argv`, and command metadata.

### `git.compare_refs`

Runs read-only `git rev-list --left-right --count`, `git merge-base`, and
bounded `git log --left-right` through the registered `git` CLI provider for a
constrained `base...head` range. It does not fetch, push, merge, or change refs.

Arguments:

```json
{
  "base": "main",
  "head": "origin/main",
  "limit": 20,
  "max_results": 20,
  "cherry_pick": false,
  "timeout_ms": 30000
}
```

Returned data includes `base_only_count`, `head_only_count`, `head_ahead`,
`head_behind`, `merge_base`, bounded left/right `commits`, bounded `raw_lines`,
and command metadata for each underlying Git command.

### `git.is_ancestor`

Runs fixed read-only `git merge-base --is-ancestor <ancestor> <descendant>`
through the registered `git` CLI provider and returns `is_ancestor` as a
boolean. Exit code 0 maps to true, exit code 1 maps to false, and other exit
codes surface as deterministic errors. Inputs are constrained Git ref tokens.
The tool does not fetch, push, merge, or change refs.

Arguments:

```json
{
  "ancestor": "main",
  "descendant": "origin/main",
  "timeout_ms": 30000
}
```

### `git.diff`

Runs a bounded read-only `git diff`.

Arguments:

```json
{
  "staged": false,
  "stat": false,
  "context_lines": 3,
  "paths": ["Sources"]
}
```

### `git.diff_summary`

Runs read-only `git diff --numstat -z` and `git diff --summary` through the
registered `git` CLI provider, then returns a structured file-level overview.
It does not return patch text or summarize intent. Use `git.diff` for raw patch
inspection after choosing files from this result.

Arguments:

```json
{
  "staged": false,
  "paths": ["Sources"],
  "max_results": 200,
  "timeout_ms": 30000
}
```

Returned rows include per-file `additions`, `deletions`, `binary`,
`project_relative_path`, optional `old_path` for renames/copies, and summary
events such as create, delete, rename, copy, and mode changes.

### `git.diff_check`

Runs read-only `git diff --check` through the registered `git` CLI provider and
returns structured issue rows plus bounded raw output lines. This reports the
same whitespace and leftover conflict-marker checks that Git reports; it does
not inspect patch intent or apply style rules.

Arguments:

```json
{
  "staged": false,
  "paths": ["Sources"],
  "max_results": 200,
  "timeout_ms": 30000
}
```

Returned issue rows include `project_relative_path`, `line`, `message`, and
`raw_line`. The payload also includes `passed`, the command `exit_code`, and
bounded `raw_lines` for the exact Git output context.

### `git.branch`

Runs read-only `git branch`.

Arguments:

```json
{
  "all": true,
  "verbose": true
}
```

### `git.log`

Runs read-only `git log` with a bounded commit limit and tab-separated fields:
full hash, short hash, ISO date, author name, and subject.

Arguments:

```json
{
  "limit": 20,
  "paths": ["Sources"]
}
```

### `git.commit_files`

Runs fixed read-only `git show -s` and
`git diff-tree --root --no-commit-id --name-status -M -r -z <revision>` through
the registered `git` CLI provider. It returns commit metadata and bounded file
change rows for one constrained revision, without returning patch text or
changing refs, the index, or the working tree.

Arguments:

```json
{
  "revision": "HEAD",
  "max_results": 200,
  "timeout_ms": 30000
}
```

Returned file rows include `status`, `kind`, `path`, `old_path`, `score`, and
`raw_record`. Rename and copy rows use the new path as `path` and preserve the
old path separately.

### `git.show`

Runs read-only `git show` for one revision or object. Defaults to `HEAD` and no
patch.

Arguments:

```json
{
  "revision": "HEAD",
  "stat": true,
  "patch": false,
  "context_lines": 3,
  "paths": ["Package.swift"]
}
```

## Git Write Atomics

Available only when listed in `[builtin].enabled`. These tools require a
registered CLI provider with `id = "git"` and execute that provider through argv,
not a shell. `git.add`, `git.unstage`, and `git.restore_worktree` accept only
explicit project-relative paths; they will not stage, unstage, or discard the
entire repository implicitly. `git.clean` requires explicit `paths` or
`all_paths=true` before deleting untracked files/directories.
`git.restore_worktree`, `git.clean`, and local branch write atomics default to
dry-run and require their matching confirmation flag when `dry_run` is false:
`confirm_discard=true`, `confirm_delete=true`, `confirm_create=true`, or
`confirm_rename=true`. `git.tag_create` creates lightweight local tags only and
requires `confirm_create=true` for mutation; `git.tag_delete` deletes local tags
only and requires `confirm_delete=true` for mutation. `git.branch_switch` uses
gateway preflight dry-run because `git switch` has no portable native dry-run
option; real switches require `confirm_switch=true`, and dirty working trees
additionally require `allow_dirty=true`. `git.stash_push`
requires explicit `paths` or `all_paths=true` before it can stash changes. Set
`dry_run` to use the preview argv shown by each tool without mutating the Git
index, creating a commit, creating a stash, creating or deleting local tags,
creating/deleting/renaming local branches, switching branches, discarding
working tree content, or deleting untracked files.

### `git.add`

Stages explicit project-relative paths with `git add -- <paths...>`. Set
`dry_run` to run `git add --dry-run` instead.

Arguments:

```json
{
  "paths": ["Sources/ComputerMCP/GatewayToolRegistry.swift"],
  "intent_to_add": false,
  "dry_run": false,
  "timeout_ms": 30000
}
```

### `git.unstage`

Unstages explicit project-relative paths with
`git restore --staged -- <paths...>`. This changes the Git index but does not
discard working tree file contents. Set `dry_run` to run
`git diff --cached --name-only -- <paths...>` and preview staged matches without
changing the index.

Arguments:

```json
{
  "paths": ["Sources/ComputerMCP/GatewayToolRegistry.swift"],
  "dry_run": false,
  "timeout_ms": 30000
}
```

### `git.restore_worktree`

Discards unstaged working-tree changes for explicit project-relative paths
with `git restore --worktree -- <paths...>`. This can destroy local file
content that is not staged, so `dry_run` defaults to true. Set
`confirm_discard` to true and `dry_run` to false to perform the restore.

Arguments:

```json
{
  "paths": ["Sources/ComputerMCP/GatewayToolRegistry.swift"],
  "dry_run": true,
  "confirm_discard": false,
  "timeout_ms": 30000
}
```

### `git.clean`

Removes untracked files/directories with `git clean -d -f` through the
registered `git` CLI provider. This is destructive, so `dry_run` defaults to
true and runs `git clean --dry-run -d` instead. The caller must pass explicit
`paths` or set `all_paths` to true; `paths` cannot be combined with
`all_paths=true`. Set `confirm_delete` to true and `dry_run` to false to delete
files.

Arguments:

```json
{
  "paths": ["build"],
  "all_paths": false,
  "include_ignored": false,
  "ignored_only": false,
  "dry_run": true,
  "confirm_delete": false,
  "timeout_ms": 30000
}
```

### `git.branch_create`

Creates a local branch ref with fixed
`git branch <name> <start_point>` argv through the registered `git` CLI
provider. This does not checkout or switch branches, fetch, push, set upstreams,
or change working-tree files. It defaults to dry-run and first runs deterministic
preflight checks:

- `git check-ref-format --branch <name>`
- `git show-ref --verify --quiet refs/heads/<name>`
- `git rev-parse --verify <start_point>^{commit}`

Set `confirm_create` to true and `dry_run` to false to create the branch after
those preflight checks pass.

Arguments:

```json
{
  "name": "feature/local-work",
  "start_point": "HEAD",
  "dry_run": true,
  "confirm_create": false,
  "timeout_ms": 30000
}
```

### `git.branch_delete`

Call in the source project with required `name`. The host checks the current
worktree inventory and retained branch history, then compares the expected branch
and base object IDs in a Git transaction. A live host or foreign worktree branch
cannot be deleted. Sandbox requires the branch tip to be reachable from its
recorded base. Deletion releases recovery references reachable from that base;
other recovery objects remain retained independently after the branch is gone.
Reachability compares original objects, so a tag is not released merely because
its target commit is integrated.

`dry_run` defaults to true; deletion requires `dry_run=false` and
`confirm_delete=true` in the same call. `force` defaults to false. Explicit Full
access force may discard that branch generation’s unmerged history and recovery references; it does not
bypass live-worktree, identity or expected-value checks. Results contain `name`,
`oid`, `deleted`, `dry_run` and `force`.

```json
{"name":"worktree/local-work","dry_run":false,"confirm_delete":true}
```

### `git.branch_rename`

Renames one local branch ref with fixed `git branch -m <old_name> <new_name>` or
`git branch -M <old_name> <new_name>` argv through the registered `git` CLI
provider. This does not checkout or switch branches, fetch, push, set upstreams,
delete remote branches, or change working-tree files. It defaults to dry-run and
first runs deterministic preflight checks:

- `git check-ref-format --branch <old_name>`
- `git check-ref-format --branch <new_name>`
- `git show-ref --verify --quiet refs/heads/<old_name>`
- `git show-ref --verify --quiet refs/heads/<new_name>`
- `git branch --show-current`

The tool allows renaming the currently checked-out branch because `git branch
-m/-M <old_name> <new_name>` preserves the checkout and only changes the local
branch ref. Set `confirm_rename` to true and `dry_run` to false to rename the
branch after preflight checks pass. Set `force` to true to use `git branch -M`;
otherwise the tool refuses to overwrite an existing local target branch.

Arguments:

```json
{
  "old_name": "feature/local-work",
  "new_name": "feature/local-work-renamed",
  "force": false,
  "dry_run": true,
  "confirm_rename": false,
  "timeout_ms": 30000
}
```

### `git.branch_switch`

Switches to one existing local branch with fixed
`git switch --no-guess <name>` argv through the registered `git` CLI provider.
This does not create branches, fetch, guess remote branches, detach HEAD, force
checkout, discard changes, merge, push, or set upstreams. Because `git switch`
does not provide a portable native dry-run option, `dry_run` means gateway
preflight only. The tool first runs deterministic preflight checks:

- `git check-ref-format --branch <name>`
- `git show-ref --verify --quiet refs/heads/<name>`
- `git branch --show-current`
- `git status --porcelain=v1 -z`

Set `confirm_switch` to true and `dry_run` to false to run the switch after
preflight checks pass. If the working tree has changes, the tool refuses a real
switch unless `allow_dirty` is true. Even with `allow_dirty`, the underlying
`git switch --no-guess` command may still reject conflicts; the gateway does not
force, merge, or discard changes.

Arguments:

```json
{
  "name": "feature/local-work",
  "dry_run": true,
  "confirm_switch": false,
  "allow_dirty": false,
  "timeout_ms": 30000
}
```

Host-owned Git commands use an empty private `HOME` and `XDG_CONFIG_HOME`,
`GIT_CONFIG_NOSYSTEM=1`, `GIT_CONFIG_GLOBAL=/dev/null` and `GIT_ATTR_NOSYSTEM=1`.
Inherited `GIT_*` variables are removed; author name and email are read as data
from the owner's configuration and passed explicitly when needed. Repository
configuration with `include` or `includeIf` entries is refused. Commands disable
filesystem and configured hooks, fsmonitor,
editors, pagers, credential/SSH helpers, signing programs, diff/merge drivers and
filters, reset `rebase.instructionFormat` to Git's default, and disable
`uploadpack.packObjectsHook`. Caller-supplied revisions are first resolved with
`rev-parse --verify --end-of-options` to validated object IDs; option-shaped
strings such as `--output=report` remain revision input. Path arguments use
literal pathspecs after `--`.

### `git.commit`

Creates a commit with `git commit --only -m <message> -- <paths>`. Both the
message (at most 10000 characters) and a nonempty `paths` list are required.
Only those paths are committed; other staged changes remain staged. Set
`dry_run` to preview the same path selection without creating a commit.

Arguments:

```json
{
  "message": "Update gateway atomics",
  "paths": ["README.md"],
  "allow_empty": false,
  "dry_run": false,
  "timeout_ms": 30000
}
```

### `git.stash_push`

Creates a stash with fixed `git stash push -m <message>` argv through the
registered `git` CLI provider. This changes the working tree and possibly the
index, so it is available only when explicitly enabled. The caller must pass
explicit `paths` or set `all_paths` to true; the tool will not silently stash
the whole project. Set `dry_run` to preview matching changes with read-only
`git status --porcelain=v1 -z` instead of creating a stash.

Arguments:

```json
{
  "message": "save focused work",
  "paths": ["Sources/ComputerMCP/GatewayToolRegistry.swift"],
  "all_paths": false,
  "include_untracked": false,
  "keep_index": false,
  "dry_run": false,
  "timeout_ms": 30000
}
```

## Computer Use

The Computer Use provider exposes generic macOS observation and input tools.
It requires the corresponding Screen Recording or Accessibility permission to
already belong to the signed app or active development executable; remote calls
never trigger permission prompts.

`computer.accessibility.action` rejects references whose process ID is the
Computer MCP host itself with `computer_use.self_target_forbidden`. Accepted AX
actions are dispatched on the main thread before entering macOS Accessibility
or AppKit behavior. Computer MCP administration belongs to the owner-only CLI,
not to Computer Use.

`computer.permissions`, `computer.displays`, and
`computer.pointer.position` do not request TCC access. The pointer tool returns
the current absolute point without moving it and is the intended source for a
subsequent read-only `computer.verify` call. Display discovery uses Core
Graphics when active-display metadata is available and falls back to AppKit
when a locked or background session reports an empty Core Graphics list.

Use `computer.windows` with narrow mechanical filters so an MCP client does not
need to consume a large unfiltered CoreGraphics window table:

```json
{
  "on_screen_only": true,
  "exclude_desktop_elements": true,
  "owner_name_contains": "Safari",
  "title_contains": "ChatGPT",
  "layer": 0,
  "minimum_alpha": 0.5,
  "case_sensitive": false,
  "max_results": 5
}
```

`owner_process_id` provides an exact PID filter. Owner and title matching is
case-insensitive by default. `max_results` defaults to 10 and is capped at 200;
filtering occurs before truncation.

## Shell policy and retention

Shell launches require the resolved permissions, an enforceable execution context
and `policy.shell_enabled = true`. Profile names and transport channels convey no
authority. Existing execution I/O and cancellation validate the original execution
and its live ledger evidence, including Only this time lifetime authority.

The plane supports explicit argv or shell-script mode, selected environment,
project/cwd binding, stdin, separate stdout/stderr cursors, timeout,
cancellation, exit status, signals, truncation metadata, and process-group
cleanup.

The App gateway listener and owner control service retain Shell and
registered-process sessions across runtime
configuration changes within the same authenticated principal, profile, caller,
project registration, and resolved folder identity. Reads, writes, cancellation,
and listing still require current permission. A task retains its original launch identity; permission revocation and tighter
resource limits reconcile its authority and output. Its runtime owns cleanup until
the process and output streams finish.

Completed results remain in memory for up to 24 hours. Each serving scope has a
budget of 64 completed sessions and 8 MiB of stdout/stderr, shared by its runtime
generations. The newest results that
fit these budgets are retained; running sessions are not evicted. Expired or
evicted results are omitted from lists and report an unknown session or process
id on lookup. Output already returned by `shell.run` is unaffected by retention.
Stopping a serving scope closes its launch admission, cancels its Shell and registered
process executions, waits for their process and output cleanup, and clears its
result store. Shutting down one runtime owns only the executions it started;
shared result storage does not transfer cancellation ownership. Save needed output
before the retention limits or the owning service stops. Stopping the gateway
listener preserves local-admin work; stopping the owner control service preserves
gateway work. App shutdown stops both scopes.

Full access is an execution mode requiring explicit local consent and does not
supply missing permissions. Unsupported execution contexts are refused before
launch. See [Shell executions](#shell-executions) for the current availability
boundary and the permission retry contract above.

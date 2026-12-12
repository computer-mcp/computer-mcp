# Privacy

Computer MCP is a local-first macOS App and CLI. It does not include analytics,
advertising, crash-reporting, or an App updater, and it does not operate a
publisher-controlled cloud service. Data leaves the Mac only when a capability
or transport configured by the user requires it.

## Local data

The App stores product state under:

- `~/Library/Application Support/Computer MCP` for the active TOML manifest,
  GRDB database, tunnel-client profiles, runtime sockets, and other App state;
- `~/Library/Logs/Computer MCP` for bounded, rotated JSONL App and tunnel logs;
- the macOS Data Protection Keychain service
  `com.showxu.computer-mcp.secrets`, restricted to access group
  `TEAM_ID.com.showxu.computer-mcp`, for OpenAI API keys, Cloudflare
  named-tunnel tokens and Computer MCP Access Tokens (opt-in development
  builds use the `com.showxu.computer-mcp.development.secrets` service
  and matching access group), and
- security-scoped bookmarks in the GRDB database for projects selected by
  the user.

The GRDB database records project and profile state, provider health,
manifest revisions, single-use operation tickets, desired transport state,
and redacted audit metadata. For named tunnels it also stores OAuth requests,
grants and digests of codes and tokens. Audit entries omit tool arguments
and output. Separate execution receipts can retain bounded downstream results.

App logs use owner-only permissions, rotate at 1 MiB, retain at most three
rotated files plus the active file, bound individual fields, and redact field
names that look like authorization, credential, key, password, secret, or
token data. Provider output can still contain sensitive information, so users
should review diagnostics before sharing them.

When recording tool activity, the App prunes audit entries older than 90 days
and keeps at most one million entries.

## Keychain and temporary credentials

Keychain values use `AfterFirstUnlockThisDeviceOnly` accessibility and do not
sync through iCloud Keychain. Removing an OpenAI or Cloudflare profile through
the App deletes its Computer MCP-managed Keychain values. Uninstalling only
the App bundle does not automatically remove product state or Keychain items.

For a named tunnel, the App writes the tunnel token to an owner-only file
for `cloudflared` and removes it during tunnel cleanup. Cloudflare Access
service tokens stay with the client.

Quick Tunnel keeps its static token and OAuth records in memory for one
run. Copying the secret header places it on the Mac's clipboard. Stopping
Quick invalidates these credentials. Redacted audit entries remain.

Guided setup uses a separate Cloudflare CLI profile for device sign-in.
The App requests its removal when setup closes. A private recovery file
records the account and zone IDs, hostname, local port, setup phase and
resource identifiers for unfinished work. It contains no credentials.

## Data sent to other systems

The connections and features you enable determine which systems receive data.

- MCP tool results and protocol metadata go to the connected local or remote
  MCP client.
- OpenAI Secure MCP Tunnel and a user-created ChatGPT Connector send selected
  MCP traffic through OpenAI's service.
- Quick and named tunnels route MCP traffic through Cloudflare at the
  temporary or user-managed hostname.
- Guided setup reads account, zone, tunnel and DNS data from Cloudflare.
  After confirmation it sends the tunnel, loopback route and DNS settings
  to the selected account. Removing a local profile leaves those resources
  in Cloudflare.
- On demand the App downloads private copies of `cloudflared` from GitHub,
  the Cloudflare CLI from npm and Node.js from nodejs.org.
- Opening the Claude connector link shares the connector name and MCP
  address. OAuth sign-in fetches client metadata from an allowed HTTPS host.
- Configured downstream MCP, CLI, Codex, network, or Computer Use providers
  receive the arguments required for the invoked capability.
- External commands may use credentials already owned by those tools.

Computer MCP does not control the retention or use of data by those clients,
providers, OpenAI, Cloudflare, Codex, or other configured services. Review
their privacy terms and enable the narrowest profile that meets the need.

## Permissions

Screen Recording and Accessibility access are requested only through local App
actions. Remote clients cannot grant those permissions. Revoking access in
System Settings stops the associated Computer Use capabilities.

## Access and deletion

The App can remove individual project grants and tunnel profiles. Removing a
project grant does not delete files in that project. To remove remaining
local state, quit Computer MCP, remove the two directories listed above, and
delete Computer MCP items from Keychain. This is destructive and cannot be
undone; preserve any configuration or audit material you need first.

Questions about this policy should use the support channel in `SUPPORT.md`.
Security-sensitive reports should use GitHub private vulnerability reporting
as described in `SECURITY.md`.

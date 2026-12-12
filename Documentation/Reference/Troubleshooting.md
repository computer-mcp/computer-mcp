# Troubleshooting

Start with the journey-specific readiness result:

```sh
computer-mcp doctor --journey local
computer-mcp doctor --journey chatgpt
computer-mcp doctor --journey cloudflare
computer-mcp doctor --journey chatgpt --json
```

The command exits 0 only for Ready or Verified. A blocked App connection still
returns parseable, redacted schema-1 JSON. The Cloudflare journey checks
named tunnels. For Quick, check the selected address on **Cloudflare**.

## App Does Not Start

Run the bundled executable directly to capture startup diagnostics:

```sh
"dist/Computer MCP.app/Contents/MacOS/Computer MCP"
```

Check:

```text
~/Library/Logs/Computer MCP/computer-mcp.jsonl
~/Library/Application Support/Computer MCP/
```

The App rejects symlinked or foreign-owned control-plane directories. Product
log files should be mode `0600`.

## Bridge Cannot Connect

Confirm the App is running and the socket shown in Diagnostics exists. Then:

```sh
"dist/Computer MCP.app/Contents/Resources/computer-mcp" bridge
```

A stale socket should be recovered on App startup. Normal Quit removes the
owned socket. Do not start a second product owner with `serve`.

Custom control-plane test directories must keep the Unix socket path within the
platform `sockaddr_un` limit. A deeply nested temporary home can fail with
`SocketAddressError`; the standard
`~/Library/Application Support/Computer MCP/Runtime/gateway.sock` path is
supported.

## No Project Tools

A fresh App intentionally exposes only onboarding-safe tools until a project
is registered. Add a folder in **Projects**, verify its bookmark is
Available, and retry `project.list`.

**Add** opens the native macOS folder panel on every supported release. Select
the folder itself, choose **Add**, and the existing Projects page refreshes
in place. If the panel is already inside the desired folder, go to its parent
first so the folder can be selected. A panel that does not appear is an App UI
presentation problem, not a network, anti-scraping, Shell, or Keychain denial.

When multiple projects are granted, include `project_id`; Computer MCP does
not maintain a global current project.

## Manifest Does Not Validate

Use the Diagnostics manifest editor or:

```sh
swift run computer-mcp config validate --config <path>
```

Typical failures include duplicate IDs, invalid project grants, a remote
`local-admin` binding, unknown capabilities, missing MCP transport fields,
and reexport prefix conflicts.

## An External Manifest Edit Does Not Take Effect

While the gateway is running, saving its manifest prepares a candidate before
changing active configuration. Existing connections and task owners remain
available. If syntax, provider startup, project access or persistence fails,
the gateway status reports a configuration reload error and keeps the previously
admitted configuration active. Your edited file remains unchanged.

Fix the reported cause and save the manifest again, or apply the corrected
configuration through the App or owner CLI. Saving the same text again retries
after an external cause, such as an unavailable provider, has been fixed.
Starting the gateway again in the same App process also rechecks edits made while
it was stopped. On a fresh App process launch, the startup manifest must validate;
the retained running configuration is not a fallback for an invalid startup file.

## Manifest Recovery Reports a Conflict

Managed activation records the previous file and proposed revision in a private
recovery file beside the manifest. After an interrupted write, recovery uses the
database's committed revision to finish the replacement or restore the previous
file. An unsuccessful transaction does not create an activated history entry.

If the manifest contains an unrecognized external edit, recovery preserves both
the edit and recovery record and reports a conflict. Preserve the manifest,
recovery record, and control-plane database together for diagnosis; do not delete
the record or discard the external edit to bypass the error. Treat these files as
private configuration and do not post their contents in a public issue.

Another active writer produces a retryable transaction-in-progress error. A
stale preview requires a fresh preview before applying the change.

## ChatGPT Cannot Connect

ChatGPT Web cannot connect directly to local stdio or `localhost`. Follow the
[ChatGPT Web Runbook](ChatGPTWebRunbook.md).

Verify:

- Developer mode and custom Apps are available for the account/project;
- the Tunnel is associated with the exact ChatGPT workspace;
- both runtime key and app creator have `Tunnels Read + Use`;
- the App Tunnel state is Running;
- `/healthz` and `/readyz` succeed;
- the local MCP subprocess remains alive.

Custom MCP Apps are web-configured. ChatGPT Pro is read/fetch only; eligible
Business, Enterprise, and Edu workspaces can expose write/modify tools.

## Tunnel Doctor Fails

Verify the installed client:

```sh
command -v tunnel-client
tunnel-client --version
```

The App uses a Keychain runtime key. Re-enter it if revoked. Platform Tunnel
creation/edit requires `Read + Manage`; running/selecting requires
`Read + Use`.

If ChatGPT reports an SSE probe failure and the Tunnel log contains an HTTP 403
before any Gateway request is recorded, compare Safari connectivity with the
App-launched Tunnel. Leave the Tunnel HTTP proxy field blank to follow the
fixed macOS HTTPS/HTTP proxy, or configure a credential-free `http://` or
`https://` proxy URL explicitly. Run Diagnostics validates the profile but
cannot prove that a later long-poll reached the OpenAI control plane; confirm
the live Tunnel log and a correlated Gateway request.

When the App already owns a running OpenAI Tunnel, Run Diagnostics keeps the
saved runtime health address unchanged and gives the diagnostic subprocess an
ephemeral loopback health listener. This prevents Doctor from reporting the
managed Tunnel's own listener as an unrelated port conflict. A stopped Tunnel
is still diagnosed against its saved health-listener configuration so a real
conflict is caught before launch.

If a rebuilt App leaves a Tunnel in Starting while no Tunnel process appears,
inspect its signature and provisioning before changing the profile. The live
App requires a non-ad-hoc Team ID, a matching environment/Bundle ID, an
embedded provisioning profile, and the exact private Data Protection Keychain
group `<TeamID>.<BundleID>`. Apple Development and Developer ID certificates
for the same Team and production Bundle share that group. The credential is not
owned by an individual App binary, so routine builds with the stable signed
identity do not require an owner prompt. An ad-hoc build fails the App control
plane closed rather than reading production secrets. Never copy a key into TOML
or logs. Run Diagnostics to verify credential availability; list views
intentionally do not query Keychain.

Use the official local admin UI and endpoints:

```text
/ui
/healthz
/readyz
/metrics
```

If ChatGPT asks for OAuth, recreate the integration as a Tunnel connection
instead of pasting the OpenAI-hosted Tunnel endpoint as a Server URL.

## Cloudflare connection problems

- **No address appears.** Open **Advanced → cloudflared**. If a custom
  executable moved, select it again or click **Reset path**. For a saved
  named tunnel, check its path under **Edit** and click **Run Diagnostics**.
  Check the public hostname route and local origin port.
- **401 from the MCP server.** Check the full URL including `/mcp`. After a
  Quick restart, replace the URL and sign in again or copy a fresh header
  value. For a named tunnel, use the Computer MCP Access Token in the
  [Authorization header](CloudflareRunbook.md#consumer-authentication).
  The Cloudflare tunnel token is for `cloudflared` only. If revoked, replace
  it in **Edit** and restart the tunnel.
- **405 on Quick.** A session GET for SSE is unsupported. Use a client that
  accepts JSON replies to POST or switch to a named tunnel.
- **No sign-in request.** Check [account availability](CloudflareRunbook.md#connect-a-client)
  and the connection's [OAuth settings](CloudflareRunbook.md#oauth-client-pairing).
  A named tunnel must forward discovery and OAuth routes with the public
  Host intact. Check any Cloudflare Access policy. Restart sign-in for an
  expired pairing code. Deny an unexpected request.
- **Address ready but waiting for a call.** Check the selected hostname and
  ask the client to run `system.time`. Inspect **Audit Log** for a completed
  call since this tunnel started. Review any pending request in
  **Privacy & Security** and ask the client to retry after approval.

### Domain setup stopped

If the Cloudflare device code expired, sign in again. If no domain appears,
check the selected account and its zone permissions. If sign-out needs
attention, review the device authorization in Cloudflare.

For a partial setup, [review the same route](CloudflareRunbook.md#use-your-own-domain)
and compare the saved IDs with Cloudflare before resuming. Leave existing
DNS records in place. If setup finished but startup failed, use the saved
connection under **Cloudflare named tunnel**.

## Provider Is Unavailable

Open **Tool Providers** and click **Run Diagnostics**. Optional providers
do not block the gateway.
Confirm the executable is available in the App launch environment, not only an
interactive shell.

For downstream MCP:

```sh
swift run computer-mcp config validate --connect --config <path>
```

Then use `mcp.servers.status`, `mcp.tools.list`, and provider events to separate
startup, protocol, authentication, and downstream tool failures.

## CLI Call Fails

Use `cli.describe` and `cli.help`, then execute the returned argv through
`cli.exec`. No shell expansion is performed. `cli.exec` is unavailable to a
caller without permission admission and an enforceable execution context.
Missing sandbox worktree/plugin contexts and unsupported Darwin durable Full
access execution are refused; granting a permission does not supply a backend.

## Plugin runtime failures

Run `computer-mcp plugins doctor <id>` to check the host registration and package
files. Runtime-specific diagnosis belongs to the plugin; see the [Codex plugin](https://github.com/computer-mcp/plugin-codex).

## Computer Use Is Denied

Open **Privacy & Security**. Review the calling principal’s **Screen** permission
for observation and **Desktop Control** permission for actions. A missing grant
creates an owner request; an explicit denial must be changed by the owner. Also
check **This Mac** on the same page. Click **Open System Settings** for
Accessibility or Screen Recording, grant access to the signed
`Computer MCP.app` and relaunch if macOS requires it. The
App automatically rechecks the permission while the guide is visible. Remote
calls never trigger TCC prompts.

Accessibility and Screen Recording block only enabled capabilities that need
them. Revoking either grant does not stop ordinary file, system, provider, or
non-Computer-Use paths. The grant must belong to the signed App bundle that
performs the protected action, not Terminal, Codex, or a copied executable.

For local builds, `Scripts/build-app.sh` automatically uses the only available
Apple Development identity and compatible provisioning profile. A stable signed
Bundle identity matters for TCC grants. Keychain access is separate: the modern
Data Protection Keychain uses the provisioned Team ID plus Bundle ID access
group, so Development and Developer ID builds of the production Bundle can
share credentials without per-build ACL prompts. If several identities or
profiles are installed, set `SIGNING_IDENTITY` and `PROVISIONING_PROFILE`
explicitly. Use `ADHOC_SIGNING=1` only for isolated packaging tests; the live
App rejects ad-hoc identity before opening the control plane.

## Release Artifact Is Rejected

Development and validation artifacts name their class and build identity. They
use Apple Development signing when exactly one identity is available;
otherwise they are ad-hoc signed. Neither path is notarized or allowed to use a
final-release-looking filename. For official distribution, push a signed
`vMAJOR.MINOR.PATCH` tag only after all local and real acceptance is complete.
Do not promote a local DMG. The protected release job must report successful
Developer ID signing, App and DMG notarization, stapling, Gatekeeper assessment,
checksum assembly, provenance verification, and uploaded-byte identity before
it publishes the Release.

For a downloaded draft candidate, run:

```sh
shasum -a 256 -c SHA256SUMS
spctl --assess --type open --context context:primary-signature --verbose=2 \
  Computer-MCP-<version>-universal.dmg
xcrun stapler validate Computer-MCP-<version>-universal.dmg
BUILD_IDENTITY_PATH="Computer MCP.app/Contents/Resources/ComputerMCPBuildIdentity.plist" \
  Scripts/verify-artifact-provenance.sh \
  Computer-MCP-<version>-PublishedArtifactProvenance.json \
  Computer-MCP-<version>-universal.dmg exact_published_release
```

Common workflow failures are intentionally fail-closed:

- A failure in `Verify trusted runner tooling` means the protected job cannot
  prove its system/Xcode tool boundary. GitHub jobs have isolated filesystems:
  a Homebrew tool installed by `verify` is not available to `release`. The
  formal build/sign/notarize path must remain free of Homebrew and ripgrep;
  `verify-protected-release-boundary.sh` and its negative regression enforce
  this before the protected candidate build.
- `Release ref verification failed` means the tag is unsigned, not annotated,
  does not match the App version, or is not reachable from `origin/master`.
- `Release readiness verification failed` means legal approval is incomplete
  or a release-record template has missing, obsolete, or unexpected render
  tokens.
- `Missing protected release value` means the GitHub `production` Environment
  variable or Secret set is incomplete.
- `No provisioning profile authorizes ...` means the embedded certificate,
  production App ID, and private Keychain group do not match the CI profile.
- `Invalid credentials` from `notarytool` means the Team API key, key ID, or
  issuer ID is wrong. Individual API keys cannot notarize.
- `Notarization record verification failed` means the receipt is rejected,
  missing, malformed, or bound to a different submission. Inspect the failed
  stage and its retained receipt. Changes to artifact bytes or signing inputs
  require a new candidate and acceptance. A checker-only correction may reuse
  unchanged candidate bytes through the authenticated recovery flow in
  [Release Reference](Release.md). Preserve existing formal tags and published
  artifacts.
- `source=no usable signature` for a DMG means the disk-image container was not
  Developer ID signed, even if Apple accepted and stapled its notarization
  ticket and the App inside is valid. The formal order is: create DMG, sign the
  exact DMG with `Developer ID Application` plus a secure timestamp, verify its
  authority, unique signing identifier, and Team ID, notarize, staple, then
  assess with Gatekeeper. Correct the signing inputs and build a new candidate
  through the protected workflow, then accept those exact bytes before tagging
  and publishing. If the defective artifact was already published, preserve
  that release and deliver the fix under the next compatible version.
- `SHA256SUMS` reports `No such file or directory` for an App or DMG
  notarization JSON when the release asset root is incomplete or inconsistent.
  An accepted Apple receipt does not excuse an incomplete Release. The
  root-level asset-layout gate rejects nested, external, missing, duplicate, or
  symlinked inputs and verifies the complete checksum file before draft
  creation.
- `Unnotarized Developer ID` from `spctl` means the artifact was assessed
  before Apple accepted and stapled the exact App/DMG, or a different artifact
  was substituted afterward.
- `development artifact has a final-release-looking name` means a local build
  was named like an official release. Repackage it with its generated
  `-development-<build-id>-` or `-validation-<build-id>-` name; do not rename it.
- `published byte identity was not proven` or a published checksum mismatch
  means the downloaded GitHub asset is not proven to be the verified candidate.
  Keep the Release non-public and investigate; never overwrite or repair the
  artifact in place.

See [Release](Release.md).

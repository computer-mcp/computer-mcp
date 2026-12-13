# Connect through Cloudflare

Use **Cloudflare** in Computer MCP on your Mac to try a temporary address or
set up a fixed one on your domain. Both expose an authenticated Streamable
HTTP endpoint. Tools run on the Mac. Keep the Mac online and the App running.
For ChatGPT, use [OpenAI Secure MCP Tunnel](ChatGPTWebRunbook.md).

## Try a Quick Tunnel

1. Click **Start** next to **Quick start**. No Cloudflare account
   or domain is required. The App installs `cloudflared` if missing.
2. Wait for **MCP address**. Use the full HTTPS URL ending in `/mcp` to
   [connect a client](#connect-a-client). The URL contains no credential.
3. When finished, click **Stop**. Stopping, quitting the App or losing the
   tunnel process invalidates this run's address, secret and OAuth grants.
   On restart, replace the URL and sign in again or copy the new header value.

Quick is for trials. MCP requests sent by POST receive JSON replies.
Quick has no SSE stream. An authenticated GET on `/mcp` with a valid session
returns 405. Refresh the tool list with `tools/list`. For live notifications or
production use, [set up a named tunnel](#use-your-own-domain).

## Connect a client

If several tunnels are running, select the intended hostname under
**Connection**. Choose one sign-in method for that address.

- **Claude** — Click **Add to Claude** on the Mac or open the QR code next to
  Claude and scan it with your phone. Both open Claude's add-connector form
  with the name Computer MCP and the MCP URL. Check both fields and continue
  in Claude. Keep the browser page open for pairing.
- **Gemini** — Click **Copy and Open** to copy the URL and open Gemini's apps
  page on the web. If your account offers custom apps, add one, paste the URL
  and sign in. Check [Google's availability requirements](https://support.google.com/gemini/answer/17209137?hl=en).
  They include a personal account in the US, age 18 or older, English and
  activity history turned on.
- **Antigravity** — Follow the [Setup Guide](https://antigravity.google/docs/mcp/)
  in your local app, CLI or IDE. Add the MCP URL as an HTTP server and sign
  in with OAuth. Clients that support custom headers can also use the
  [Authorization header](#consumer-authentication).
- **Other MCP clients** — Use **Copy URL** for the server address. For a
  Quick Tunnel, expand **Other MCP clients** and click
  **Copy Secret Header Value**. Paste directly into the `Authorization`
  value field. It already includes `Bearer` and a space. Anyone with this
  value can use the connection until it stops. Keep it out of URLs, chats
  and logs.
  For named tunnels, use the [saved access token](#consumer-authentication).

For OAuth, open **Client access → Sign-in requests** on the Mac. Match the
six-character pairing code, client host, return host and connection with the
browser request. Choose a profile with the required permissions and click
**Approve** only for a request you recognize. Return to the client to finish
signing in. If the client option is missing, check the
[connection's allowed hosts](#oauth-client-pairing).

### Verify a tool call

Ask the client to call `system.time` on this Mac and report the time zone.
This read-only call needs **Machine Information** and no project. Check the
returned result and go back to **Cloudflare**. The address can be ready
before a client has used it. **Connected** appears after a successful tool
call on that connection. The App can also show the host of a verified
OAuth client. A shared header identifies only the credential.

Search **Audit Log** by tool or request ID. Look for `cloudflare-tunnel`
and the expected profile. Verification requires a successful result since
this tunnel instance started, from the current access token or a live OAuth
grant with its matching profile.
Signing in, listing tools, granting permission and failed calls do not count.
Rotating a token or revoking a grant removes its evidence. Verify each
connection separately, including a named tunnel set up after a Quick trial.

### Choose permissions

Both paths enforce the same host policy. Header access defaults to
`cloudflare-observe` for Quick and tunnels created through guided setup.
Each OAuth grant uses the profile selected at pairing. In
**Privacy & Security**, review each project's read/write and network access.
Files and folders, plugins, MCP servers, screen and desktop control have
separate permissions. Permanent changes affect everyone sharing the
[profile](Config.md#callers-and-profiles).

Full access requires separate local consent and can run programs as the Mac
user. Quick supports **This Session** only and cannot restore terminal
sessions after a restart. Its credentials and OAuth grants stay in memory.
Redacted audit records and saved profile changes remain on the Mac.

## Use your own domain

Use a Cloudflare account with a domain you manage and an unused subdomain.

1. Under **Use your own domain**, click **Sign in to Cloudflare…**.
   The App prepares private copies of the [Cloudflare CLI](https://developers.cloudflare.com/cf/get-started/)
   and Node.js. Device sign-in uses a separate CLI profile for this setup.
2. Click **Open Cloudflare** or scan the sign-in QR code with your phone.
   Both open device authorization at `dash.cloudflare.com` with a short
   code. Keep this QR code private. Match the code on the Mac before it
   expires and review access to read accounts and zones, manage tunnels
   and edit DNS before approving.
3. Select **Account** and **Domain**, enter a subdomain such as `mcp`, and
   check **Origin port**. Click **Review changes…**. This checks for
   conflicts before making changes.
4. Check the account ID, hostname, tunnel name, loopback origin and proxied
   CNAME. Click **Create Tunnel and DNS Record** to create the remotely
   managed named tunnel, configure its route and publish DNS. The App
   refuses to overwrite an existing record.
5. The App saves the connection and starts the tunnel. If using a header,
   save the [access token](#consumer-authentication) when it appears.
   [Connect and verify](#connect-a-client) using the new address.

If interrupted, check **Unfinished Cloudflare setup** against the resources
in Cloudflare. Canceling leaves resources already created in your account.
Sign in again, review the same account, domain, subdomain and port, then
choose **Resume Setup** when offered. If a resource or ID conflicts, stop
and inspect it in Cloudflare. If the connection already appears under
**Cloudflare named tunnel**, run diagnostics there before starting it again.

## Choose a cloudflared executable

Expand **Advanced → cloudflared** and click **Choose path…** to select a
trusted executable. Quick and guided setup prefer this path, then the
App-managed copy, then a detected system installation.
An invalid path blocks setup. **Reset path** restores automatic selection.
**Install** and **Update** manage a private, verified copy. **Roll Back**
is available when a previous verified version exists. You maintain your own
executable. Edit an existing named tunnel to change its saved path.

## Manual setup

For an existing remotely managed named tunnel, configure a public hostname
in the Cloudflare dashboard that routes to `http://127.0.0.1:<origin-port>`.
Obtain the tunnel token and protect it as a credential that can run the
tunnel. Optionally add a Cloudflare Access application and Service Auth
policy. Install `cloudflared` 2025.4.0 or newer for `tunnel run --token-file`.
You can use **Install** under **Advanced** when the executable is missing.

1. Expand **Manual setup** and click **Add Cloudflare Connection**.
2. Enter a local profile ID, the named tunnel name, the public hostname
   without scheme or path, and the named-tunnel token. Choose
   **Cloudflare Observe** (`cloudflare-observe`) or **Cloudflare Control**
   (`cloudflare-operate`).
3. Under **Advanced**, set distinct loopback origin and metrics ports and
   optionally an absolute `cloudflared` path. Check the origin port against
   the dashboard route. Configure [OAuth](#oauth-client-pairing) if needed.
4. Save the connection and keep the access token if using a header.
   Under **Cloudflare named tunnel**, click **Run Diagnostics** before
   **Start**. The checks cover the executable, both Keychain entries,
   caller/profile alignment, named-tunnel mode and, while running,
   the local metrics endpoint.

## Consumer authentication

On a named tunnel the App generates a separate Computer MCP Access Token.
For header access, copy it once to the client's secret store. The sheet
shows the token alone. Prefix it with `Bearer` and a space for the
`Authorization` value. If lost, **Edit** the connection and select
**Generate a new Computer MCP Access Token**, then update your clients.
The named-tunnel token stays on the Mac. Both tokens are stored in Keychain
and omitted from the schema 1 manifest and configuration export.

```text
Authorization: Bearer <computer-mcp-access-token>
```

If Cloudflare Access requires a service token, the client supplies both headers below.

```text
CF-Access-Client-Id: <access-service-token-client-id>
CF-Access-Client-Secret: <access-service-token-client-secret>
```

This example uses placeholders for values supplied by the client's secret store.

```yaml
url: https://mcp.example.com/mcp
headers:
  Authorization: Bearer ${COMPUTER_MCP_ACCESS_TOKEN}
  CF-Access-Client-Id: ${CF_ACCESS_CLIENT_ID}
  CF-Access-Client-Secret: ${CF_ACCESS_CLIENT_SECRET}
```

Omit the two `CF-Access-*` headers only when Access is not configured. Computer
MCP never saves those consumer credentials.

## OAuth client pairing

Quick and guided setup enable OAuth for the exact client metadata
hosts `claude.ai`, `claude.com`, `accountlinking.google.com` (Gemini)
and `antigravity.google`. Existing connections keep their own settings.
Manual setup defaults to OAuth off with only the two Claude hosts listed.

If your network requires a proxy, open **General → Network** in the App.
Turn on **Use system proxy** and retry sign-in. The setting is off by default. It
applies only to new OAuth client metadata requests for the four hosts above
when allowed on a Quick or named tunnel (HTTPS port 443). Custom hosts and
other supported ports still connect directly to a verified public IP address.
Tunnel traffic and other connections are unchanged.

Use only a trusted proxy. It sees and resolves the hostname and controls
access to the site. The App cannot independently verify the final IP address.
The first macOS route must be direct, HTTP or HTTPS CONNECT, or SOCKS5.
Automatic proxy configuration and proxy authentication are unsupported.
If the proxy fails, the request fails without a direct retry.

To allow another client on a named tunnel, click **Edit**. Turn on
**Allow sign-in with OAuth** and add its exact host to **Allowed client hosts**.
Keep any existing hosts you still need, separated by commas. Use hostnames
without a scheme, port, path or wildcard. Listing a host permits metadata
checks. Each new sign-in still needs approval on the Mac.

For Gemini the gateway checks that the account identifier in the
client metadata URL matches the identifier after `/r/` or `/a/` on
`https://oauth-redirect.googleusercontent.com`. Antigravity uses
`https://antigravity.google/oauth/client-metadata.json` with
`https://antigravity.google/oauth-callback`. Both checks precede metadata
retrieval. The callback must also be registered in the client's document.

The owner CLI on the Mac can manage pairing and named tunnel settings.

```sh
computer-mcp tunnel cloudflare save partner --tunnel-name computer-mcp-release --public-hostname mcp.example.com --gateway-profile cloudflare-observe --oauth-enabled
computer-mcp clients authorizations
computer-mcp clients authorize <pairing-code> --profile cloudflare-observe
computer-mcp clients deny <pairing-code>
computer-mcp clients grants
computer-mcp clients revoke-grant <grant-id>
```

The save example updates a named tunnel and preserves its stored tokens.
Creating one also requires `--tunnel-token-stdin`. Repeat `--oauth-client-host`
to replace the entire allowlist. Omitting the OAuth flags preserves the
saved OAuth settings. Use `--no-oauth-enabled` to disable OAuth. Manifest keys
are `oauth_enabled` and `oauth_client_allowlist`. An empty manifest list
admits no new clients.
Changes apply to the running listener.

Preserve the public Host and route `/.well-known/…`, `/oauth/…` and `/mcp`
through the tunnel. Clients must support Client ID Metadata Documents
(CIMD) and S256 PKCE. The public page can only poll an opaque handle.
Only the local owner can approve or deny. Pairing expires in ten minutes.
The callback receives the original `state`, issuer `iss` and a 60-second
single-use code. Denial or expiry returns `access_denied`.

`authorizations` and `grants` accept `--id`, `--after-id`, `--limit` (default
100, maximum 200) and `--tunnel-id`. Approval and denial accept `--tunnel-id`
to disambiguate codes. Approval requires an explicit `--profile` that allows
`cloudflare-tunnel` and cannot be `local-admin`. The App checks the reviewed
profile digest again on approval. If permissions changed, review them again.
The grant acts as `oauth:<grant ID>` with the selected profile.

**Client access → Signed-in remote clients** shows each live grant's
connection, profile, approval time and last use. **Revoke** or
`clients revoke-grant` ends that grant and its active sessions and streams.
`clients revoke` manages saved Full access trust.

OAuth access tokens last one hour. Refresh tokens rotate on every use and
expire after 30 idle days. Reusing a rotated refresh token revokes the grant.
The gateway persists only SHA-256 digests of named tunnel OAuth tokens and
codes in GRDB. Quick grants end when the connection stops, even if a token
has time left. OAuth token and code values never enter Keychain, logs or audit.

Rotating a Computer MCP Access Token updates the running listener immediately.
Cloudflare Access policies must independently permit access to the routes.

| Method and path | Behavior and security checks |
| --- | --- |
| `GET /.well-known/oauth-protected-resource/mcp`, `GET /.well-known/oauth-protected-resource` | RFC 9728 resource `https://<hostname>/mcp`, one authorization server at the public origin, header Bearer and scope `mcp`. |
| `GET /.well-known/oauth-authorization-server` | RFC 8414 metadata advertises code/refresh grants, S256, public authentication `none`, CIMD and authorization response `iss`. |
| `GET /oauth/authorize` | Requires code response, state, exact resource, `mcp` scope and S256 challenge. HTTPS CIMD fetch is limited to eight seconds/64 KiB, with no redirects or ambient credentials. Direct requests pin a public destination. The gateway checks the document's client ID and registered redirect, ignoring loopback ports only during registration matching. |
| `GET /oauth/authorize/status` | Requires the opaque polling handle. Returns pending or a callback after local decision/expiry. Approval cannot be submitted here. |
| `POST /oauth/token` | Form encoding, public `client_id` and exact resource. Code exchange binds exact authorized redirect and PKCE verifier, atomically consuming the unexpired code. Refresh binds client/grant/resource, rotates atomically and detects reuse. |
| `POST /oauth/revoke` | RFC 7009 form encoding with `client_id` and `token`. Unknown or foreign-client tokens return 200. Access-token revocation invalidates that token; refresh-token revocation invalidates the grant. |

Every OAuth route requires enabled OAuth and the exact public Host; other Hosts
receive 404. Pairing and status responses are `no-store` with CSP
`frame-ancestors 'none'`; token and revocation responses are also `no-store`.
An unauthenticated public `/mcp` request receives 401 with
`WWW-Authenticate: Bearer resource_metadata="https://<hostname>/.well-known/oauth-protected-resource/mcp", scope="mcp"`.
At the request head, `/mcp` authentication pauses body reads and OAuth routes
consume the address rate allowance. A failed credential gets the 401 challenge
and a closed connection. OAuth-disabled listeners use synchronous Bearer
authentication at the head. Headers and OAuth bodies are limited to 16 KiB;
authenticated MCP bodies to 8 MiB. Declared or streamed overflow returns 413 and
closes. The body deadline is 15 seconds from the head; the initial head has the
same deadline. Timeout returns 408 and closes. Each listener caps connections
awaiting authentication at 32, returning 503 and closing excess sockets. Public
OAuth connections keep their slot until MCP authentication or disconnect and
have a 15-second idle deadline.

Each tunnel allows 128 pending or approved pairings, at most three per client
address. CIMD admission is reserved before fetching: one fetch per address, four
per tunnel. Exceeding either quota returns 429 `temporarily_unavailable` without
a fetch; failures and cancellations free the reservation.

Token errors return 400: `invalid_request` for missing, empty or duplicate
parameters or unsupported content types; `unsupported_grant_type` for an unknown
grant; `invalid_scope` for scopes other than `mcp`; `invalid_grant` for wrong,
expired, reused or mismatched codes, refresh tokens, client IDs, redirect URIs,
PKCE verifiers or resources. Unsupported client authentication returns 401
`invalid_client`, with a `WWW-Authenticate` challenge matching the attempted
Authorization scheme (`Basic` for Basic requests). Authorization redirects with
`unsupported_response_type` or `invalid_scope` only after validating the registered
callback. Callback values preserve literal `+` as `%2B` and spaces as `%20`,
retaining the existing query.

Address buckets allow burst 60, refill one/second; grant buckets allow burst
30, refill one/two seconds. Rate rejection returns 429 with `Retry-After`.
At most 4,096 limiter keys are retained per listener. Failed Bearer audit emits
at most one summary per minute. Audit also records authorization requests,
approvals, denials, expiry, token issuance/refresh/revocation, refresh reuse and
grant revocation and completion of session/stream termination
(`oauth.sessions_ended`). Refresh-token reuse and refresh-token revocation also
terminate the grant's sessions and streams.

## Lifecycle and verification

**Named tunnel diagnostics → Check for Request** refreshes the named
tunnel readiness result. Like `computer-mcp doctor --journey cloudflare`,
it checks the first running named tunnel or the first configured one if
none is running. **Ready** indicates transport readiness. **Verified** also
requires a matching successful call. Use the connection picker for individual
results. Manage a specific profile in **Manage Tunnels** or the owner CLI.

```sh
computer-mcp tunnel cloudflare list
computer-mcp tunnel cloudflare doctor <profile-id>
computer-mcp tunnel cloudflare start <profile-id>
computer-mcp tunnel cloudflare logs <profile-id>
computer-mcp tunnel cloudflare stop <profile-id>
```

Verify the external consumer can initialize MCP, list the expected profile
surface, and call a read-only tool. Correlate its result with the Cloudflare
transport instance, gateway request id, caller/profile audit row, and
independent result evidence. This is a deployment acceptance check for the
user-owned account, domain, hostname, and runtime token. It is supported and
recommended before relying on a named deployment, but it is not a publisher
release gate and never requires Computer MCP CI to own a Cloudflare domain or
production credential.

Stopping a named tunnel removes the temporary `0600` token file and stops
`cloudflared` and the loopback origin. The Cloudflare tunnel, DNS record
and any client-owned Access service token remain in place.
See [Troubleshooting](Troubleshooting.md#cloudflare-connection-problems) for recovery.

## Cloudflare references

- [Quick Tunnels](https://developers.cloudflare.com/cloudflare-one/networks/connectors/cloudflare-tunnel/do-more-with-tunnels/trycloudflare/)
- [Run parameters](https://developers.cloudflare.com/tunnel/advanced/run-parameters/)
- [Monitoring](https://developers.cloudflare.com/tunnel/monitoring/)
- [Service tokens](https://developers.cloudflare.com/cloudflare-one/access-controls/service-credentials/service-tokens/)

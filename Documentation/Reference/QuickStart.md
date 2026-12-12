# Quick Start

Install the signed release in `/Applications`, open it from Finder, and choose
a connection on Welcome. Normal App use does not require TOML.

**Overview** shows the gateway and connections. Use the sidebar search to
find a setting, or the toolbar arrows to return to a previous page.
**Overview → Gateway Details** includes the socket, version, command line
tool and **Show Welcome**.

## Try a remote client

1. Choose **Connect through Cloudflare** on Welcome or open **Cloudflare**
   in the sidebar. Click **Start** next to **Quick start**. No Cloudflare
   account or domain is required.
2. For Claude, scan the QR code next to **Add to Claude** with your phone
   or click the button on the Mac. Check the connector name and URL in
   Claude. For other clients, follow the [client instructions](CloudflareRunbook.md#connect-a-client).
3. When signing in, compare the pairing code and hosts with those under
   **Client access → Sign-in requests** on your Mac. Select a profile and
   approve the matching request.
4. Ask the client to call `system.time` on your Mac. Check the result and
   look for **Connected** on the Cloudflare page. Click **Stop** when done.
   Each run has a new URL and credentials.

For a fixed address, [sign in to Cloudflare and review the DNS changes](CloudflareRunbook.md#use-your-own-domain).
For ChatGPT, choose **ChatGPT** and follow the [Secure MCP Tunnel guide](ChatGPTWebRunbook.md).

## Connect a local MCP client

1. Open **Local Clients** and start the gateway if needed.
2. Choose **Connect…** next to Codex, Claude Code or Claude Desktop.
   Review the settings file and command. Quit Claude Desktop before
   confirming its change. **Update…** replaces a different entry with the
   same name and **Remove…** removes it, each after the same review.
3. Start a new Codex or Claude Code session, or reopen Claude Desktop.
4. **Connected** here means the client is registered. Ask it to call
   `project.list` and check **Audit Log** for a successful `local-mcp` request.

For any other client, **Other MCP clients** shows the stdio command to copy. The
same registrations are available from the embedded CLI with `computer-mcp
install <client> --app --dry-run` and `computer-mcp uninstall <client>`. See
[local client registration](CLI.md#local-client-registration).

## Check readiness

The App remembers the onboarding version and checks live gateway,
dependency, transport, Keychain and audit state. For a scriptable check,
choose **Install Command Line Tool** in **Local Clients** and run Doctor.

```sh
computer-mcp doctor --journey local
computer-mcp doctor --journey local --json
```

Doctor returns 0 only for Ready or Verified. Its schema-1 JSON remains
parseable when the App is unavailable and contains no credential values.

See [Troubleshooting](Troubleshooting.md) if a connection fails.

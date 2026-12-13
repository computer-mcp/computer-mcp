# Changelog

All notable user-visible changes to Computer MCP are documented here.

## Unreleased

## 0.2.0 — 2026-12-13

### Breaking changes

- The Computer MCP app and embedded CLI now require macOS 15 or later for the
  updated Swift MCP SDK. Macs running macOS 14 can continue to use 0.1.1.

### Added

- Build 52 brings connections, projects, providers, plugins and permissions
  together in a searchable settings window with back and forward navigation.
- In **General → Network**, you can now use the system proxy to fetch OAuth
  client metadata from allowed built-in hosts. This option is off by default.
- Start a temporary Cloudflare connection without an account or domain. Connect
  a client from its setup page and approve access on the Mac. Stopping the
  connection invalidates its credentials.
- Sign in to Cloudflare by browser or phone, choose a domain and review the
  tunnel and DNS changes before applying them. You can also use an existing
  tunnel or select your own `cloudflared` executable.

### Fixed

- A changed tunnel address now requires a restart before the app can mark it
  as connected. Verification requires a successful tool call at the active address.
- Reconnecting to an MCP server negotiates fresh capabilities. Shutting down
  a gateway waits for its own tool discovery processes to finish.

## 0.1.1 — 2026-12-04

### Fixed

- Build 51 uses Xcode 27.0 to package the new Computer MCP app icon in the
  downloadable macOS app and updates the repository’s localized READMEs and
  social preview.

## 0.1.0 — 2026-11-30

### Added

- Use the macOS app to select projects and manage access in Privacy & Security. Each project has its own read, write and network settings.
- Create isolated Git worktrees for edits and builds through the Host. Choose which plugins a client can use and which projects their commands can access.
- Build 46 bundles the Computer Use 0.1.0 archive verified by the plugin’s CI.

### Fixed

- Build 47 prevents managed worktree operations from blocking registered MCP calls and Host shutdown.
- Build 48 recovers tool catalog reads when the metadata process reaches its time limit and keeps follow-up calls responsive when a provider finishes many background tasks at once.
- Build 49 updates the bundled Computer Use release instructions to explain how maintainers can replace a published download.

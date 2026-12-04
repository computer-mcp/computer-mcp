# Changelog

All notable user-visible changes to Computer MCP are documented here.

## Unreleased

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

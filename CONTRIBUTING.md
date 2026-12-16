# Contributing

This repository builds a macOS App and embedded CLI with SwiftPM. Keep changes
focused, buildable, and covered by tests when behavior changes.

## Development Setup

```sh
/usr/bin/swift build
python3 Scripts/run-swift-tests.py
swift run computer-mcp --help
swift run computer-mcp serve http --help
Scripts/build-app.sh
```

Use macOS 15 or newer with Swift 6.2.3 or newer. Standalone development modes run
from SwiftPM; production lifecycle is owned by the App bundle.

The local macOS runner starts the macOS Debug integration product and the
single Release capacity case in separate SwiftPM scratch directories. The
macOS Debug worker runs Worktrees in its existing scratch directory once macOS
Debug passes. Most Debug products start after the capacity case on the other
worker. File tools, Darwin platform tests, and serial XCTest run after both
workers finish.

Apply `.nativeIntegration` to suites or functions that launch native
subprocesses or exercise their ownership receipts. Up to four of these
functions run concurrently in each test process. Each function acquires a
permit before its cases start, then runs its cases sequentially so admission
doesn't consume their deadlines. Existing suite serialization and concurrency
within each case still apply.

Synchronize concurrent tests on the event that makes the assertion meaningful.
Have a failure mock signal when the code under test observes the injected error,
and assert both the blocked behavior and recovery. Use deadlines to bound waits.
Give native fixtures their own resources, await shutdown before teardown, and
verify cleanup on the real filesystem. Surface cleanup errors alongside any
test-body failure.

## Contribution Expectations

- Keep the two executable products and internal implementation targets
  explicit in `Package.swift`; do not add a public library for test
  convenience.
- Add tests for config loading, gateway tool dispatch, CLI argv execution, MCP
  proxying, process lifecycle, and pure model behavior.
- Keep `cli.exec` input as an executable identifier plus `argv`; never convert
  it into shell string templating.
- Document source, profile, project, token, Tunnel, Codex, and provider
  behavior in both architecture and reference documentation.
- Keep root `README.md` concise and move exhaustive details to
  `Documentation/Reference/`.
- Do not check in generated `.doccarchive` files.

## Pull Requests

Before opening a pull request, run:

```sh
swift-format format --in-place --recursive --configuration .swift-format Package.swift Sources Tests
swift-format lint --strict --recursive --configuration .swift-format Package.swift Sources Tests
/usr/bin/swift build
python3 Scripts/run-swift-tests.py
swift run computer-mcp config validate --config Examples/computer-mcp.toml
```

Pull request and merge queue CI classify the committed diff against the event's
base before scheduling Swift work. Changes limited to edits of the cloud
recovery script, its Python tests, this guide, or the release reference run the
recovery tests and protected workflow checks on Linux. For changes affecting
root Swift targets, Linux and macOS select the affected suites. Shared test
support changes select consuming test targets through the SwiftPM dependency
graph. Mixed diffs also run the shared checks, and uncertain impact runs the
full suite.

Preview early classification without building with
`python3 Scripts/select-swift-tests.py --base <base-commit> --classify-ci "$(git rev-parse HEAD)"`.
For Swift changes, preview suite selection with
`python3 Scripts/select-swift-tests.py --base <base-commit> --list-only`.
This command uses SwiftPM test discovery. Omit `--list-only` to run the tests.

When Swift checks are required, CI distributes macOS tests across three runners.
One runner also runs the shared release checks, and `validate` joins the results.
Reproduce the macOS checks used on `master` with
`python3 Scripts/release.py run --run ci --profile ci`. Add
`--pr-base <base-commit>` to apply a PR test selection. These checks need
`actionlint`, `jq`, and `ripgrep`.

For version rules, read [Versioning](VERSIONING.md). The
[Release Reference](Documentation/Reference/Release.md) owns version sources,
release procedure and checks.

If your change affects a CLI command, include the command output or a concise
summary in the pull request.

If your change affects a stable CLI, MCP, configuration, evidence, or release
contract, update the corresponding reference and DocC material. If it affects
packaging or the release workflow, also run `Scripts/build-app.sh` and confirm
that release credentials stay limited to CI.

Changes to command execution, Shell enablement, downstream MCP proxying, HTTP
transport or bearer authentication, token handling, coding-provider execution,
and Secure MCP Tunnel launch receive the closest review; state their security
impact in the pull request.

## License

Contributions are licensed under this repository's [LICENSE](LICENSE),
FSL-1.1-ALv2.

## Plugin archive smoke tests

Plugin repositories can use the [isolated Host smoke fixture](Documentation/Reference/PluginPackages.md#isolated-host-smoke-fixture)
for their ordinary local and PR checks. Provision it from the pinned Host
checkout separately from the plugin's timed check.

Host CI runs the pinned plugin suites when a diff touches the plugin interfaces,
worktree or execution boundaries listed in `.github/workflows/plugin-contracts.yml`.
Each plugin owns its exact-pair test command. From the plugin checkout, run
`bash scripts/test-interop.sh HOST_CHECKOUT HOST_COMMIT EVIDENCE_DIRECTORY` with
absolute paths. The Host release workflow requires all pinned pairs to pass.

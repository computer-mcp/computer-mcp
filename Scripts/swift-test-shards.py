#!/usr/bin/env python3
"""Run and verify the serial macOS Swift test partitions used by hosted CI."""

import argparse
import hashlib
import io
import json
import os
from pathlib import Path
import re
import runpy
import shlex
import subprocess
import sys
import xml.etree.ElementTree as ET
import zipfile


SCRIPTS = Path(__file__).resolve().parent
DRIVER = runpy.run_path(str(SCRIPTS / "run-swift-tests.py"))
OPTIMIZED_TEST = DRIVER["OPTIMIZED_TEST"]
OPTIMIZED_PATTERN = DRIVER["OPTIMIZED_PATTERN"]
SELECTOR = runpy.run_path(str(SCRIPTS / "select-swift-tests.py"))
MACOS = r"ComputerMCPMacOSTests\."
MACOS_A = r"(?:GatewayGenerationDispatchTests/|GatewayWorktree[^/]*/)"
SERVICES = "MCPBoundHostServicesTests/"
SELECTORS = {
    "A": rf"^(?:ComputerMCPWorktreesTests\.|{MACOS}{MACOS_A})",
    "B": rf"^{MACOS}(?!(?:{MACOS_A}|{SERVICES}))",
    "C": rf"^(?:{MACOS}{SERVICES}|(?!(?:ComputerMCPWorktreesTests|ComputerMCPMacOSTests)\.).+)",
}
DEBUG = ("--configuration", "debug", "--build-system", "native")
XCTEST_RESULT = re.compile(r"Test Case '-\[([^ ]+) ([^ ]+)\]' (passed|skipped|failed) \([0-9.]+ seconds?\)\.")
XCTEST_TOTAL = re.compile(
    r"^Test Suite 'All tests' passed at [^\n]+\n\s+Executed (\d+) tests?, with "
    r"(?:(\d+) tests? skipped and )?0 failures? \(0 unexpected\)", re.MULTILINE
)
SHARD_FILES = {
    "started.txt", "build.log", "identity.json", "swift-list.txt", "xctest-list.txt",
    "swift.log", "swift.xml", "xctest.log", "optimized.log", "optimized.xml",
}
CHECK_FILE = re.compile(r"checks/(?:history|logs)/[A-Za-z0-9][A-Za-z0-9._-]*")


def verify_coverage(label, expected, observed):
    missing = expected - set(observed)
    unexpected = set(observed) - expected
    if missing or unexpected or len(observed) != len(set(observed)):
        raise ValueError(f"{label}: missing={sorted(missing)}, unexpected={sorted(unexpected)}, "
                         f"duplicate results={len(observed) - len(set(observed))}")


def inventory(report, pattern):
    identifiers = report.read_text().splitlines()
    if any(not re.fullmatch(pattern, identifier) for identifier in identifiers):
        raise ValueError(f"Unexpected SwiftPM discovery output in {report}")
    verify_coverage(report.name, set(identifiers), identifiers)
    return set(identifiers)


def checkout():
    sha = subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip()
    if sha != os.environ["GITHUB_SHA"]:
        raise ValueError("Shard checkout differs from the workflow SHA")
    return sha


def toolchain():
    return {tool: subprocess.check_output([f"/usr/bin/{tool}", flag], text=True).strip()
            for tool, flag in (("xcodebuild", "-version"), ("swift", "--version"))}


def run_logged(arguments, log, *, stderr=None):
    command = ["/usr/bin/swift", "test", *arguments]
    print(shlex.join(command), flush=True)
    with log.open("w") as output:
        subprocess.run(command, stdout=output, stderr=stderr, check=True)


def latest_jobs(run_id, attempt):
    by_slot = {}
    carried_executions = {}
    execution_fields = ("head_sha", "status", "conclusion", "started_at", "completed_at", "runner_id", "steps")
    for producing_attempt in range(attempt, 0, -1):
        pages = json.loads(workflow_api(f"runs/{run_id}/attempts/{producing_attempt}/jobs?per_page=100",
                                        "--paginate", "--slurp"))
        seen = set()
        for page in pages:
            for job in page["jobs"]:
                match = re.fullmatch(r"macOS shard \(([ABC])\)", job["name"])
                if not match:
                    continue
                slot = match[1]
                if job["run_id"] != run_id or job["run_attempt"] != producing_attempt or slot in seen:
                    raise ValueError(f"Invalid or duplicate job for shard {slot} attempt {producing_attempt}")
                seen.add(slot)
                if slot in by_slot:
                    continue

                # A partial rerun can create a new check row for a completed job. GitHub
                # preserves the original execution times, runner, and step results.
                carried = (job["status"] == "completed" and job["conclusion"] == "success"
                           and job["completed_at"] < job["created_at"])
                if carried or slot in carried_executions:
                    execution = [job[field] for field in execution_fields]
                    if carried_executions.setdefault(slot, execution) != execution:
                        raise ValueError(f"Reused shard {slot} differs from its execution in attempt {producing_attempt}")
                if not carried:
                    by_slot[slot] = (producing_attempt, job)
        if len(by_slot) == len(SELECTORS):
            break
    return by_slot


def workflow_api(path, *options):
    repository = os.environ["GITHUB_REPOSITORY"]
    return subprocess.check_output(["gh", "api", f"repos/{repository}/actions/{path}", *options], timeout=120)


def test_inventories(directory):
    swift = inventory(directory / "swift-list.txt", r"[^\s/]+/[^/]+\(.*\)")
    xctest = inventory(directory / "xctest-list.txt", r"[^\s/]+/[^\s/]+")
    return swift, xctest


def partition(swift, xctest, pattern):
    if OPTIMIZED_TEST not in swift:
        raise ValueError("SwiftPM discovery is missing the optimized test")
    debug = swift - {OPTIMIZED_TEST}
    assignments = {slot: {test for test in debug if re.search(selector, test)}
                   for slot, selector in SELECTORS.items()}
    if not all(assignments.values()):
        raise ValueError("Every full Swift Testing shard must select at least one test")
    verify_coverage("Swift Testing partition", debug, [test for group in assignments.values() for test in group])

    if pattern is None:
        return assignments, xctest, True

    selected = {test for test in swift | xctest if re.search(pattern, test)}
    if not selected:
        raise ValueError("The pull request selector matches no discovered tests")
    return ({slot: group & selected for slot, group in assignments.items()}, xctest & selected,
            OPTIMIZED_TEST in selected)


def selection_pattern(base, swift, xctest):
    try:
        reason, pattern, *_ = SELECTOR["selected_pattern"](base, swift | xctest)
        print(f"Selected tests for changed paths: {reason}", flush=True)
        return pattern
    except SELECTOR["FullRun"] as error:
        print(f"Full test suite: {error}", flush=True)
    except (subprocess.CalledProcessError, OSError, ValueError, KeyError, StopIteration):
        print("Full test suite: could not resolve the diff, package graph, or test inventory", flush=True)
    return None


def swift_filter(slot, pattern):
    # Swift Testing includes descendants of matched suites. Match function IDs so
    # a suite cannot admit tests assigned to another runner.
    function_id = r"(?=[^(]+\([^/]*\)(?:/|$))"
    scope = f"(?={pattern})" if pattern is not None else ""
    return function_id + scope + SELECTORS[slot]


def verify_xctest(path, expected):
    log = path.read_text()
    total = XCTEST_TOTAL.search(log)
    if not total:
        raise ValueError("Missing successful serial XCTest suite result")
    results = [match.groups() for line in log.splitlines() if (match := XCTEST_RESULT.fullmatch(line))]
    if (int(total[1]) != len(results) or int(total[2] or 0) != sum(row[2] == "skipped" for row in results)
            or any(row[2] == "failed" for row in results)):
        raise ValueError("Serial XCTest case results disagree with the successful suite count")
    verify_coverage("XCTest", expected, [f"{suite}/{method}" for suite, method, _ in results])


def verify_report(slot, directory, swift, xctest, pattern):
    assignments, xctest_selection, optimized = partition(swift, xctest, pattern)
    swift_report = directory / "swift.xml"
    cases = []
    if assignments[slot] or swift_report.exists():
        # Swift Testing owns parameter cases and known issues, and emits one xUnit row per function.
        report = ET.parse(swift_report)
        if report.getroot().tag not in ("testsuites", "testsuite"):
            raise ValueError(f"Shard {slot} did not produce a Swift Testing xUnit report")
        if any(report.find(f".//{tag}") is not None for tag in ("failure", "error")):
            raise ValueError(f"Shard {slot} reported a Swift Testing failure")
        cases = report.findall(".//testcase")
    verify_coverage(f"Shard {slot} Swift Testing", assignments[slot],
                    [f"{case.get('classname')}/{case.get('name')}" for case in cases])
    print(f"Shard {slot}: {len(cases)} Swift Testing results, "
          f"{sum(case.find('skipped') is not None for case in cases)} skipped", flush=True)
    if slot == "C" and (pattern is None or xctest_selection):
        verify_xctest(directory / "xctest.log", xctest_selection)
        print(f"Shard C: {len(xctest_selection)} XCTest results", flush=True)
    if slot == "B" and optimized:
        DRIVER["verify_optimized"](directory / "optimized.xml")
        print("Shard B: one passing optimized capacity test", flush=True)


def run_shard(slot, directory):
    identity = {"slot": slot, "sha": checkout(), "toolchain": toolchain(),
                "run_id": int(os.environ["GITHUB_RUN_ID"]), "attempt": int(os.environ["GITHUB_RUN_ATTEMPT"]),
                "pr_base": os.environ.get("PR_BASE", "")}
    run_logged((*DEBUG, "list", "--disable-xctest"), directory / "swift-list.txt")
    run_logged((*DEBUG, "list", "--skip-build", "--disable-swift-testing"), directory / "xctest-list.txt")
    swift, xctest = test_inventories(directory)
    pattern = None
    if identity["pr_base"] and os.environ.get("CI_SCOPE") != "full":
        pattern = selection_pattern(identity["pr_base"], swift, xctest)
    (directory / "identity.json").write_text(json.dumps({**identity, "pattern": pattern}) + "\n")

    assignments, xctest_selection, optimized = partition(swift, xctest, pattern)
    serial = (*DEBUG, "--skip-build", "--no-parallel")
    if assignments[slot]:
        run_logged((*serial, "--disable-xctest", "--filter", swift_filter(slot, pattern),
                    "--skip", OPTIMIZED_PATTERN, "--xunit-output", str(directory / "swift.xml")),
                   directory / "swift.log", stderr=subprocess.STDOUT)
    if slot == "C" and (pattern is None or xctest_selection):
        filter_args = ("--filter", pattern) if pattern is not None else ()
        run_logged((*serial, "--disable-swift-testing", *filter_args), directory / "xctest.log",
                   stderr=subprocess.STDOUT)
    if slot == "B" and optimized:
        run_logged(("--no-parallel", *DRIVER["optimized_arguments"](directory / "optimized.xml")),
                   directory / "optimized.log", stderr=subprocess.STDOUT)
    verify_report(slot, directory, swift, xctest, pattern)


def download_report(artifacts, name, destination):
    matches = [artifact for artifact in artifacts if artifact["name"] == name]
    if len(matches) != 1 or matches[0]["expired"]:
        raise ValueError(f"Expected one current artifact named {name}")
    artifact = matches[0]
    archive = workflow_api(f"artifacts/{int(artifact['id'])}/zip")
    if "sha256:" + hashlib.sha256(archive).hexdigest() != artifact.get("digest"):
        raise ValueError(f"Immutable artifact digest mismatch for {name}")
    with zipfile.ZipFile(io.BytesIO(archive)) as bundle:
        names = bundle.namelist()
        if len(set(names)) != len(names) or any(name not in SHARD_FILES and not CHECK_FILE.fullmatch(name) for name in names):
            raise ValueError(f"Unexpected files in {name}")
        destination.mkdir()
        for filename in names:
            path = destination / filename
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(bundle.read(filename))


def collect_reports(directory):
    sha = checkout()
    run_id = int(os.environ["GITHUB_RUN_ID"])
    attempt = int(os.environ["GITHUB_RUN_ATTEMPT"])
    pr_base = os.environ.get("PR_BASE", "")
    full_suite = not pr_base or os.environ.get("CI_SCOPE") == "full"
    jobs = latest_jobs(run_id, attempt)
    artifact_pages = json.loads(workflow_api(f"runs/{run_id}/artifacts?per_page=100", "--paginate", "--slurp"))
    artifacts = [artifact for page in artifact_pages for artifact in page["artifacts"]]
    reports = []
    failures = []
    for slot in SELECTORS:
        if slot not in jobs:
            failures.append(f"Shard {slot}: no job execution found")
            continue
        producing_attempt, job = jobs[slot]
        name = f"swift-shard-{slot}-{run_id}-{producing_attempt}"
        print(f"Shard {slot} attempt {producing_attempt}: job {job['id']} {job['status']}/{job['conclusion']}",
              flush=True)
        try:
            destination = directory / name
            download_report(artifacts, name, destination)
            if job["status"] != "completed" or job["conclusion"] != "success":
                raise ValueError("Producing job did not succeed")
            identity = json.loads((destination / "identity.json").read_text())
            pattern = identity.pop("pattern")
            toolchain = identity.pop("toolchain")
            if identity != {"slot": slot, "sha": sha, "run_id": run_id, "attempt": producing_attempt,
                            "pr_base": pr_base} or (pattern is not None and full_suite) or not toolchain:
                raise ValueError("Report identity differs from its producing job or the validator")
            swift, xctest = test_inventories(destination)
            verify_report(slot, destination, swift, xctest, pattern)
            if not (destination / "build.log").is_file():
                raise ValueError("Missing root build log")
            if slot == "C" and not all(any((destination / "checks" / path).glob("*")) for path in ("history", "logs")):
                raise ValueError("Missing shared release check history or logs")
            reports.append((swift, xctest, pattern, toolchain))
        except (OSError, ValueError, KeyError, TypeError, re.error, ET.ParseError,
                subprocess.SubprocessError, zipfile.BadZipFile) as error:
            failures.append(f"Shard {slot} attempt {producing_attempt}: {error}")
    if failures:
        raise ValueError("\n".join(failures))
    if any(report != reports[0] for report in reports[1:]):
        raise ValueError("Shard discovery inventories, selections or toolchains differ")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    operations = parser.add_subparsers(dest="operation", required=True)
    shard = operations.add_parser("run")
    shard.add_argument("slot", choices=SELECTORS)
    shard.add_argument("directory", type=Path)
    collect = operations.add_parser("collect")
    collect.add_argument("directory", type=Path)
    args = parser.parse_args()
    if args.operation == "run":
        run_shard(args.slot, args.directory.resolve())
    else:
        collect_reports(args.directory)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, TypeError, re.error, subprocess.SubprocessError, ET.ParseError, zipfile.BadZipFile) as error:
        sys.exit(f"Swift test partition failed: {error}")

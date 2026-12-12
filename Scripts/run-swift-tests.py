#!/usr/bin/env python3
"""Run the full macOS Swift test suite with the capacity case optimized."""

import argparse
from concurrent.futures import FIRST_COMPLETED, ThreadPoolExecutor, wait
import os
from pathlib import Path
import re
import shlex
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET


MACOS_PRODUCT = "ComputerMCPMacOSTests"
WORKTREES_PRODUCT = "ComputerMCPWorktreesTests"
DEFERRED_DEBUG_PRODUCTS = (
    "ComputerMCPToolsFilesTests", "ComputerMCPPlatformDarwinTests",
)
OPTIMIZED_TEST = (
    f"{MACOS_PRODUCT}.MCPHostInvocationTests/"
    "backgroundWorkKeepsExactContextThroughDerivedWorkAndReleasesItAtCompletion()"
)
# Swift Testing can append a source location to the test identifier.
OPTIMIZED_PATTERN = "^" + re.escape(OPTIMIZED_TEST) + r"(?:/|$)"
DEBUG_BUILD = ("--configuration", "debug", "--build-system", "swiftbuild")
MACOS_SCRATCH = Path(".build") / "macos-integration-tests"
RELEASE_SCRATCH = Path(".build") / "capacity-tests"


def run_tests(*arguments):
    command = ["/usr/bin/swift", "test", *arguments]
    print(shlex.join(command), flush=True)
    subprocess.run(command, check=True)


def main(optimized_only=False, *, serial=False):
    with tempfile.TemporaryDirectory(prefix="swift-test-", dir=os.environ.get("RELEASE_WORK_DIR")) as temporary:
        report = Path(temporary) / "optimized.xml"
        if serial:
            debug = ("--configuration", "debug", "--build-system", "native", "--no-parallel")
            run_tests(*debug, "--disable-xctest", "--skip", OPTIMIZED_PATTERN)
            run_tests(*debug, "--skip-build", "--disable-swift-testing")
            run_optimized(report)
            return
        if optimized_only:
            run_optimized(report)
            return

        with ThreadPoolExecutor(max_workers=2) as workers:
            macos_worker = workers.submit(run_macos_debug)
            capacity_worker = workers.submit(run_optimized, report)

            # The remaining Debug products use the root scratch directory and can
            # start in either free slot, even during a cold Release build.
            wait((macos_worker, capacity_worker), return_when=FIRST_COMPLETED)
            if capacity_worker.done():
                capacity_worker.result()
            excluded = "|".join((MACOS_PRODUCT, WORKTREES_PRODUCT, *DEFERRED_DEBUG_PRODUCTS))
            debug_worker = workers.submit(
                run_tests, *DEBUG_BUILD, "--disable-xctest", "--skip", rf"^(?:{excluded})(?:[./]|$)",
            )
            capacity_worker.result()
            debug_worker.result()
            macos_worker.result()

        # Isolate the archive scaling and process ownership checks from both workers.
        for product in DEFERRED_DEBUG_PRODUCTS:
            run_tests(*DEBUG_BUILD, "--test-product", product, "--disable-xctest")
        run_tests(*DEBUG_BUILD, "--no-parallel", "--disable-swift-testing")


def run_macos_debug():
    arguments = (*DEBUG_BUILD, "--scratch-path", str(MACOS_SCRATCH), "--disable-xctest")
    run_tests(*arguments, "--test-product", MACOS_PRODUCT, "--skip", OPTIMIZED_PATTERN)
    run_tests(*arguments, "--test-product", WORKTREES_PRODUCT)


def run_optimized(report):
    run_tests("--no-parallel", *optimized_arguments(report))
    verify_optimized(report)


def optimized_arguments(report):
    # Swift Build exposes individual test products for the optimized run.
    return (
        "--configuration", "release", "--build-system", "swiftbuild", "--scratch-path", str(RELEASE_SCRATCH),
        "--test-product", MACOS_PRODUCT,
        "--disable-xctest", "--filter", OPTIMIZED_PATTERN, "--xunit-output", str(report),
    )


def verify_optimized(report):
    cases = ET.parse(report).findall(".//testcase")
    identifiers = [f"{case.get('classname')}/{case.get('name')}" for case in cases]
    if identifiers != [OPTIMIZED_TEST] or any(cases[0].find(tag) is not None for tag in ("skipped", "failure", "error")):
        raise ValueError(f"Expected exactly one passing optimized test ({OPTIMIZED_TEST}), got {identifiers}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--optimized-only", action="store_true", help="run and verify the release capacity test")
    mode.add_argument("--serial", action="store_true", help="run the full suite and build each configuration in sequence")
    arguments = parser.parse_args()
    try:
        main(arguments.optimized_only, serial=arguments.serial)
    except (OSError, ValueError, subprocess.CalledProcessError, ET.ParseError) as error:
        sys.exit(f"Swift test partition failed: {error}")

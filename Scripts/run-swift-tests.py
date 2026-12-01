#!/usr/bin/env python3
"""Run the full macOS Swift test suite with the capacity case optimized."""

import argparse
from concurrent.futures import ThreadPoolExecutor
import os
from pathlib import Path
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET


MACOS_PRODUCT = "ComputerMCPMacOSTests"
BUILD_DIRECTORY = Path(".build")
OPTIMIZED_TEST = (
    f"{MACOS_PRODUCT}.MCPHostInvocationTests/"
    "backgroundWorkKeepsExactContextThroughDerivedWorkAndReleasesItAtCompletion()"
)
# Swift Testing can append a source location to the test identifier.
OPTIMIZED_PATTERN = "^" + re.escape(OPTIMIZED_TEST) + r"(?:/|$)"
DEBUG_BUILD = ("--configuration", "debug", "--build-system", "swiftbuild")
DEBUG_TEST = (*DEBUG_BUILD, "--skip-build")


def run_swift(subcommand, *arguments, capture_output=False):
    command = ["/usr/bin/swift", subcommand, *arguments]
    print(shlex.join(command), flush=True)
    return subprocess.run(command, check=True, stdout=subprocess.PIPE if capture_output else None, text=True)


def run_tests(*arguments):
    run_swift("test", *arguments)


def main(optimized_only=False):
    with tempfile.TemporaryDirectory(prefix="swift-test-", dir=os.environ.get("RELEASE_WORK_DIR")) as temporary:
        runner_directory = Path(temporary).absolute()
        report = runner_directory / "optimized.xml"
        if optimized_only:
            run_optimized(report)
            return

        build = BUILD_DIRECTORY.absolute()
        run_swift("build", *DEBUG_BUILD, "--build-tests")
        run_tests(*DEBUG_TEST, "--disable-swift-testing")
        products = Path(run_swift("build", *DEBUG_BUILD, "--show-bin-path", capture_output=True).stdout.strip())
        prepare_debug_runner(runner_directory, build, products)
        with ThreadPoolExecutor(max_workers=1) as workers:
            macos = workers.submit(
                run_tests, *DEBUG_TEST, "--scratch-path", str(runner_directory),
                "--disable-automatic-resolution", "--disable-xctest",
                "--test-product", MACOS_PRODUCT, "--skip", OPTIMIZED_PATTERN,
            )
            run_tests(*DEBUG_TEST, "--disable-xctest", "--skip", rf"^{MACOS_PRODUCT}(?:[./]|$)")
            if macos.done():
                macos.result()
            run_optimized(report)
            macos.result()


def prepare_debug_runner(runner_directory, build, products):
    # SwiftPM holds its scratch lock while running tests, even with --skip-build.
    # The second runner has its own metadata and only references already built products and checkouts.
    swiftpm_products = runner_directory / products.relative_to(build)
    swiftpm_products.parent.mkdir(parents=True)
    swiftpm_products.symlink_to(products, target_is_directory=True)
    (runner_directory / "checkouts").symlink_to(build / "checkouts", target_is_directory=True)
    shutil.copyfile(build / "workspace-state.json", runner_directory / "workspace-state.json")


def run_optimized(report):
    run_tests("--no-parallel", *optimized_arguments(report))
    verify_optimized(report)


def optimized_arguments(report):
    # Swift Build exposes individual test products for the optimized run.
    return (
        "--configuration", "release", "--build-system", "swiftbuild", "--test-product", MACOS_PRODUCT,
        "--disable-xctest", "--filter", OPTIMIZED_PATTERN, "--xunit-output", str(report),
    )


def verify_optimized(report):
    cases = ET.parse(report).findall(".//testcase")
    identifiers = [f"{case.get('classname')}/{case.get('name')}" for case in cases]
    if identifiers != [OPTIMIZED_TEST] or any(cases[0].find(tag) is not None for tag in ("skipped", "failure", "error")):
        raise ValueError(f"Expected exactly one passing optimized test ({OPTIMIZED_TEST}), got {identifiers}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--optimized-only", action="store_true", help="run and verify the release capacity test")
    try:
        main(parser.parse_args().optimized_only)
    except (OSError, ValueError, subprocess.CalledProcessError, ET.ParseError) as error:
        sys.exit(f"Swift test partition failed: {error}")

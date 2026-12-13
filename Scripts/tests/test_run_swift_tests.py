import importlib.util
from pathlib import Path
import re
import tempfile
from threading import Event
import unittest
from unittest.mock import patch
import xml.etree.ElementTree as ET


SPEC = importlib.util.spec_from_file_location("run_swift_tests", Path(__file__).parents[1] / "run-swift-tests.py")
swift_tests = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(swift_tests)


class SwiftTestPartition(unittest.TestCase):
    def test_serial_run_finishes_debug_and_xctest_before_building_the_capacity_test(self):
        module_suite, method = swift_tests.OPTIMIZED_TEST.split("/")
        with tempfile.TemporaryDirectory() as work, patch.dict("os.environ", {"RELEASE_WORK_DIR": work}):
            def swift(command, *, check):
                self.assertTrue(check)
                if "--xunit-output" in command:
                    suite = ET.Element("testsuite")
                    ET.SubElement(suite, "testcase", classname=module_suite, name=method)
                    ET.ElementTree(suite).write(command[-1])

            with patch.object(swift_tests.subprocess, "run", side_effect=swift) as invoke:
                swift_tests.main(serial=True)
            commands = [call.args[0] for call in invoke.call_args_list]
            debug = ["/usr/bin/swift", "test", "--configuration", "debug", "--build-system", "native", "--no-parallel"]
            self.assertEqual(commands[:2], [
                [*debug, "--disable-xctest", "--skip", swift_tests.OPTIMIZED_PATTERN],
                [*debug, "--skip-build", "--disable-swift-testing"],
            ])
            self.assertEqual(len(commands), 3)
            report = Path(commands[2][-1])
            self.assertTrue(report.is_relative_to(work))
            self.assertEqual(commands[2], ["/usr/bin/swift", "test", "--no-parallel", *swift_tests.optimized_arguments(report)])
            self.assertEqual(list(Path(work).iterdir()), [])

    def test_parallel_debug_and_serial_release_share_one_exact_selector(self):
        module_suite, method = swift_tests.OPTIMIZED_TEST.split("/")
        debug_started = Event()
        worktrees_started = Event()
        with tempfile.TemporaryDirectory() as work, patch.dict("os.environ", {"RELEASE_WORK_DIR": work}):
            def swift(command, *, check):
                self.assertTrue(check)
                if "--xunit-output" in command:
                    report = Path(command[-1])
                    self.assertTrue(report.is_relative_to(work))
                    suite = ET.Element("testsuite")
                    ET.SubElement(suite, "testcase", classname=module_suite, name=method)
                    ET.ElementTree(suite).write(report)
                elif swift_tests.WORKTREES_PRODUCT in command:
                    self.assertTrue(debug_started.wait(timeout=5))
                    worktrees_started.set()
                elif "--skip" in command and "--test-product" not in command:
                    debug_started.set()
                    self.assertTrue(worktrees_started.wait(timeout=5))

            with patch.object(swift_tests.subprocess, "run", side_effect=swift) as invoke:
                swift_tests.main()
            commands = [call.args[0] for call in invoke.call_args_list]
            self.assertEqual(len(commands), 7)
            macos = next(command for command in commands if swift_tests.MACOS_PRODUCT in command and "debug" in command)
            worktrees = next(command for command in commands if swift_tests.WORKTREES_PRODUCT in command)
            debug = next(command for command in commands if "--skip" in command and command != macos)
            xctest = next(command for command in commands if "--disable-swift-testing" in command)
            optimized = next(command for command in commands if "release" in command)
            prefix = ["/usr/bin/swift", "test", "--configuration", "debug", "--build-system", "swiftbuild"]
            deferred = ("ComputerMCPToolsFilesTests", "ComputerMCPPlatformDarwinTests")
            excluded = "|".join((swift_tests.MACOS_PRODUCT, "ComputerMCPWorktreesTests", *deferred))
            self.assertEqual(debug, [
                *prefix, "--disable-xctest", "--skip", rf"^(?:{excluded})(?:[./]|$)",
            ])
            self.assertEqual(commands[-3:-1], [
                [*prefix, "--test-product", product, "--disable-xctest"] for product in deferred
            ])
            self.assertEqual(xctest, [*prefix, "--no-parallel", "--disable-swift-testing"])
            selector = macos[-1]
            macos_worker = [*prefix, "--scratch-path", str(Path(".build") / "macos-integration-tests"), "--disable-xctest"]
            self.assertEqual(macos, [
                *macos_worker, "--test-product", swift_tests.MACOS_PRODUCT, "--skip", selector,
            ])
            self.assertEqual(worktrees, [
                *macos_worker, "--test-product", "ComputerMCPWorktreesTests",
            ])
            self.assertLess(commands.index(macos), commands.index(worktrees))
            self.assertEqual(optimized[:-1], [
                "/usr/bin/swift", "test", "--no-parallel", "--configuration", "release", "--build-system", "swiftbuild",
                "--scratch-path", str(Path(".build") / "capacity-tests"),
                "--test-product", module_suite.split(".")[0], "--disable-xctest", "--filter", selector, "--xunit-output",
            ])
            self.assertRegex(swift_tests.OPTIMIZED_TEST, selector)
            self.assertRegex(swift_tests.OPTIMIZED_TEST + "/Source.swift:1:1", selector)
            self.assertIsNone(re.search(selector, f"{module_suite}/{method[:-2]}Suffix()"))
            self.assertEqual(list(Path(work).iterdir()), [])

    def test_debug_failure_joins_both_macos_worker_products(self):
        debug_failed = Event()
        macos_finished = Event()
        worktrees_finished = Event()

        def debug(*arguments):
            if swift_tests.MACOS_PRODUCT in arguments:
                self.assertTrue(debug_failed.wait(timeout=5))
                macos_finished.set()
                return
            if swift_tests.WORKTREES_PRODUCT in arguments:
                self.assertTrue(macos_finished.is_set())
                worktrees_finished.set()
                return
            self.assertNotIn("--test-product", arguments)
            self.assertNotIn("--disable-swift-testing", arguments)
            debug_failed.set()
            raise swift_tests.subprocess.CalledProcessError(1, ["swift", "test"])

        with patch.object(swift_tests, "run_optimized") as optimized, patch.object(
            swift_tests, "run_tests", side_effect=debug,
        ):
            with self.assertRaises(swift_tests.subprocess.CalledProcessError):
                swift_tests.main()
            self.assertTrue(worktrees_finished.is_set())
            optimized.assert_called_once()

    def test_macos_worker_failure_blocks_later_products(self):
        products = (swift_tests.MACOS_PRODUCT, swift_tests.WORKTREES_PRODUCT)
        for failing in products:
            with self.subTest(failing=failing):
                def debug(*arguments):
                    if failing in arguments:
                        raise swift_tests.subprocess.CalledProcessError(1, ["swift", "test", failing])

                with patch.object(swift_tests, "run_optimized"), patch.object(
                    swift_tests, "run_tests", side_effect=debug,
                ) as invoke:
                    with self.assertRaises(swift_tests.subprocess.CalledProcessError):
                        swift_tests.main()
                expected_products = list(products[:products.index(failing) + 1])
                actual_products = [
                    args[args.index("--test-product") + 1]
                    for args, _ in invoke.call_args_list if "--test-product" in args
                ]
                self.assertEqual(actual_products, expected_products)
                self.assertEqual(invoke.call_count, len(expected_products) + 1)

    def test_remaining_debug_starts_when_either_initial_lane_finishes(self):
        for first in ("macos", "capacity"):
            with self.subTest(first=first):
                debug_started = Event()
                macos_finished = Event()
                capacity_finished = Event()
                deferred = []

                def run(*arguments):
                    if swift_tests.MACOS_PRODUCT in arguments:
                        if first == "capacity":
                            self.assertTrue(debug_started.wait(5))
                    elif swift_tests.WORKTREES_PRODUCT in arguments:
                        macos_finished.set()
                    elif "--test-product" in arguments or "--disable-swift-testing" in arguments:
                        self.assertTrue(macos_finished.is_set())
                        self.assertTrue(capacity_finished.is_set())
                        deferred.append(arguments)
                    else:
                        debug_started.set()

                def optimized(report):
                    if first == "macos":
                        self.assertTrue(debug_started.wait(5))
                    capacity_finished.set()

                with patch.object(swift_tests, "run_tests", side_effect=run), patch.object(
                    swift_tests, "run_optimized", side_effect=optimized,
                ):
                    swift_tests.main()
                self.assertTrue(debug_started.is_set())
                self.assertEqual(len(deferred), len(swift_tests.DEFERRED_DEBUG_PRODUCTS) + 1)

    def test_first_finished_worker_failure_propagates_and_prevents_deferred_runs(self):
        for failing in ("macos", "capacity"):
            with self.subTest(failing=failing):
                first_completed = Event()
                calls = []
                wait_for_workers = swift_tests.wait

                def wait_and_release(*args, **kwargs):
                    result = wait_for_workers(*args, **kwargs)
                    first_completed.set()
                    return result

                def run(*arguments):
                    calls.append(arguments)
                    if swift_tests.MACOS_PRODUCT in arguments:
                        if failing == "macos":
                            raise swift_tests.subprocess.CalledProcessError(1, ["macos"])
                        self.assertTrue(first_completed.wait(5))
                    elif "--test-product" not in arguments and "--disable-swift-testing" not in arguments:
                        self.assertTrue(first_completed.wait(5))

                def optimized(report):
                    if failing == "capacity":
                        raise swift_tests.subprocess.CalledProcessError(2, ["capacity"])
                    self.assertTrue(first_completed.wait(5))

                with patch.object(swift_tests, "run_tests", side_effect=run), patch.object(
                    swift_tests, "run_optimized", side_effect=optimized,
                ), patch.object(swift_tests, "wait", side_effect=wait_and_release):
                    with self.assertRaises(swift_tests.subprocess.CalledProcessError) as error:
                        swift_tests.main()
                self.assertEqual(error.exception.cmd, [failing])
                self.assertFalse(any(
                    any(product in args for product in swift_tests.DEFERRED_DEBUG_PRODUCTS)
                    or "--disable-swift-testing" in args for args in calls
                ))

    def test_optimized_report_accepts_only_one_successful_exact_case(self):
        suite_name, method = swift_tests.OPTIMIZED_TEST.split("/")
        with tempfile.TemporaryDirectory() as work:
            report = Path(work) / "report.xml"
            for outcome in (None, "skipped", "failure", "error"):
                with self.subTest(outcome=outcome):
                    suite = ET.Element("testsuite")
                    case = ET.SubElement(suite, "testcase", classname=suite_name, name=method)
                    if outcome:
                        ET.SubElement(case, outcome)
                    ET.ElementTree(suite).write(report)
                    if outcome:
                        with self.assertRaises(ValueError):
                            swift_tests.verify_optimized(report)
                    else:
                        swift_tests.verify_optimized(report)

    def test_optimized_only_runs_and_verifies_capacity_without_debug(self):
        suite_name, method = swift_tests.OPTIMIZED_TEST.split("/")

        def run(*arguments):
            suite = ET.Element("testsuite")
            ET.SubElement(suite, "testcase", classname=suite_name, name=method)
            ET.ElementTree(suite).write(arguments[-1])

        with patch.object(swift_tests, "run_tests", side_effect=run) as invoke:
            swift_tests.main(optimized_only=True)
        self.assertEqual(invoke.call_count, 1)
        arguments = invoke.call_args.args
        self.assertEqual(arguments[:-1], ("--no-parallel", *swift_tests.optimized_arguments(Path(arguments[-1]))[:-1]))

    def test_optimized_only_run_requires_exactly_one_passing_case(self):
        module_suite, method = swift_tests.OPTIMIZED_TEST.split("/")
        for cases in ([], ["wrong()"], [method, "other()"], [method, method], [method, "skipped"]):
            with self.subTest(cases=cases):
                def run(*arguments):
                    self.assertIn("--xunit-output", arguments)
                    self.assertIn("release", arguments)
                    suite = ET.Element("testsuite")
                    for name in cases:
                        if name == "skipped":
                            ET.SubElement(suite[0], "skipped")
                        else:
                            ET.SubElement(suite, "testcase", classname=module_suite, name=name)
                    ET.ElementTree(suite).write(arguments[-1])

                with patch.object(swift_tests, "run_tests", side_effect=run):
                    with self.assertRaisesRegex(ValueError, "exactly one passing optimized test"):
                        swift_tests.main(optimized_only=True)

import importlib.util
from pathlib import Path
import re
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch
import xml.etree.ElementTree as ET


SPEC = importlib.util.spec_from_file_location("run_swift_tests", Path(__file__).parents[1] / "run-swift-tests.py")
swift_tests = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(swift_tests)


class SwiftTestPartition(unittest.TestCase):
    def test_parallel_debug_and_serial_release_share_one_exact_selector(self):
        module_suite, method = swift_tests.OPTIMIZED_TEST.split("/")
        with tempfile.TemporaryDirectory() as cache, tempfile.TemporaryDirectory() as work, patch.dict(
            "os.environ", {"RELEASE_WORK_DIR": work}
        ):
            build = Path(cache) / ".build"
            products = build / "out" / "Products" / "Debug"
            products.mkdir(parents=True)
            (build / "checkouts").mkdir()
            state = build / "workspace-state.json"
            state.write_text("{}")

            def swift(command, *, check, stdout, text):
                self.assertTrue(check)
                self.assertTrue(text)
                if "--show-bin-path" in command:
                    return SimpleNamespace(stdout=str(products) + "\n")
                if "--scratch-path" in command:
                    scratch = Path(command[command.index("--scratch-path") + 1])
                    self.assertTrue(scratch.is_relative_to(work))
                    self.assertEqual((scratch / products.relative_to(build)).readlink(), products)
                    self.assertEqual((scratch / "checkouts").readlink(), build / "checkouts")
                    self.assertFalse((scratch / state.name).is_symlink())
                    self.assertEqual((scratch / state.name).read_text(), "{}")
                if "--xunit-output" in command:
                    report = Path(command[-1])
                    self.assertTrue(report.is_relative_to(work))
                    suite = ET.Element("testsuite")
                    ET.SubElement(suite, "testcase", classname=module_suite, name=method)
                    ET.ElementTree(suite).write(report)

            with patch.object(swift_tests.subprocess, "run", side_effect=swift) as invoke, patch.object(
                swift_tests, "BUILD_DIRECTORY", build,
            ):
                swift_tests.main()
            build_debug, xctest, locate_debug, *tests = (call.args[0] for call in invoke.call_args_list)
            self.assertEqual(build_debug, ["/usr/bin/swift", "build", *swift_tests.DEBUG_BUILD, "--build-tests"])
            self.assertEqual(xctest, ["/usr/bin/swift", "test", *swift_tests.DEBUG_TEST, "--disable-swift-testing"])
            self.assertEqual(locate_debug, ["/usr/bin/swift", "build", *swift_tests.DEBUG_BUILD, "--show-bin-path"])
            macos = next(command for command in tests if "--scratch-path" in command)
            debug = next(command for command in tests if "--test-product" not in command)
            optimized = tests[-1]
            self.assertEqual(
                debug,
                ["/usr/bin/swift", "test", *swift_tests.DEBUG_TEST, "--disable-xctest", "--skip",
                 rf"^{swift_tests.MACOS_PRODUCT}(?:[./]|$)"],
            )
            self.assertEqual(
                macos,
                ["/usr/bin/swift", "test", *swift_tests.DEBUG_TEST,
                 "--scratch-path", macos[macos.index("--scratch-path") + 1],
                 "--disable-automatic-resolution", "--disable-xctest", "--test-product", swift_tests.MACOS_PRODUCT,
                 "--skip", swift_tests.OPTIMIZED_PATTERN],
            )
            selector = macos[-1]
            self.assertEqual(optimized[:-1], [
                "/usr/bin/swift", "test", "--no-parallel", "--configuration", "release", "--build-system", "swiftbuild",
                "--test-product", module_suite.split(".")[0], "--disable-xctest", "--filter", selector, "--xunit-output",
            ])
            self.assertRegex(swift_tests.OPTIMIZED_TEST, selector)
            self.assertRegex(swift_tests.OPTIMIZED_TEST + "/Source.swift:1:1", selector)
            self.assertIsNone(re.search(selector, f"{module_suite}/{method[:-2]}Suffix()"))
            self.assertEqual(list(Path(work).iterdir()), [])

    def test_build_failure_stops_before_running_tests(self):
        error = swift_tests.subprocess.CalledProcessError(1, ["swift", "test"])
        with patch.object(swift_tests, "run_swift", side_effect=error), patch.object(swift_tests, "run_tests") as run:
            with self.assertRaises(swift_tests.subprocess.CalledProcessError):
                swift_tests.main()
        run.assert_not_called()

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

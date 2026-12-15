import hashlib
import importlib.util
import io
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import xml.etree.ElementTree as ET
import zipfile


SPEC = importlib.util.spec_from_file_location("swift_test_shards", Path(__file__).parents[1] / "swift-test-shards.py")
shards = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(shards)


class ShardReports(unittest.TestCase):
    sha = "a" * 40
    tests = {
        "A": "ComputerMCPWorktreesTests.Fixture/worktree()",
        "B": "ComputerMCPMacOSTests.PluginPlatformCompatibilityTests/parameters(_:)",
        "C": "ComputerMCPPluginsDarwinTests.PluginPlatformCompatibilityTests/parameters(_:)",
    }
    swift = set(tests.values()) | {shards.OPTIMIZED_TEST}
    xctest_log = (
        "Test Suite 'All tests' passed at 2026-11-28 12:00:00.\n"
        "\t Executed 0 tests, with 0 failures (0 unexpected) in 0.000 (0.001) seconds\n"
    )

    def test_full_and_narrow_partitions_preserve_all_test_kinds(self):
        xctest = {"ExampleTests.Legacy/testPass"}
        worktree = "ComputerMCPMacOSTests.GatewayWorktreeBuildTests/coldNativePackageBuildAndFilteredTests()"
        gateway = ("ComputerMCPGatewayTests.AuthorizedOutputRecoveryTests/"
                   "epochRetiredResultIsRemovedWithoutBlockingStoreRestoration()")
        dispatch = ("ComputerMCPMacOSTests.GatewayGenerationDispatchTests/"
                    "controlPlaneCatalogTracksPersistentPluginRevision()")
        services = "ComputerMCPMacOSTests.MCPBoundHostServicesTests/invocationEndsOnBothSuccessAndError()"
        swift = self.swift | {worktree, gateway, dispatch, services}
        self.assertEqual(shards.partition(swift, xctest, None), (
            {"A": {self.tests["A"], worktree, dispatch}, "B": {self.tests["B"]},
             "C": {self.tests["C"], gateway, services}}, xctest, True,
        ))
        assignments, legacy, optimized = shards.partition(
            swift, xctest,
            r"^(?:ComputerMCPGatewayTests|ComputerMCPMacOSTests\.GatewayWorktreeBuildTests|ExampleTests\.Legacy)[./]",
        )
        self.assertEqual(assignments, {"A": {worktree}, "B": set(), "C": {gateway}})
        self.assertEqual(legacy, xctest)
        self.assertFalse(optimized)
        assignments, legacy, optimized = shards.partition(
            self.swift, xctest, r"^ComputerMCPMacOSTests\.MCPHostInvocationTests[./]",
        )
        self.assertFalse(any(assignments.values()))
        self.assertFalse(legacy)
        self.assertTrue(optimized)

    @staticmethod
    def xunit(identifier, status=None):
        suite = ET.Element("testsuite")
        classname, name = identifier.split("/")
        case = ET.SubElement(suite, "testcase", classname=classname, name=name)
        if status:
            ET.SubElement(case, status)
        return ET.tostring(suite)

    def archive(self, slot, attempt, *, base="", pattern=None):
        identity = {"slot": slot, "sha": self.sha, "toolchain": {"swift": "Swift 6.3.1"},
                    "run_id": 12, "attempt": attempt, "pr_base": base, "pattern": pattern}
        files = {"identity.json": json.dumps(identity), "build.log": "success",
                 "swift-list.txt": "\n".join(sorted(self.swift)), "xctest-list.txt": "",
                 "swift.xml": self.xunit(self.tests[slot], "skipped" if slot == "C" else None)}
        if slot == "B":
            files["optimized.xml"] = self.xunit(shards.OPTIMIZED_TEST)
        if slot == "C":
            files.update({"xctest.log": self.xctest_log, "checks/history/file.json": "{}", "checks/logs/file.log": ""})
        output = io.BytesIO()
        with zipfile.ZipFile(output, "w") as bundle:
            for name, data in files.items():
                bundle.writestr(name, data)
        return output.getvalue()

    def collect(self, directory, *, second_status=None, missing=False, corrupt=False, duplicate=False,
                altered_reuse=False, report_base="", validator_base="", scope="", pattern=None):
        def job(slot, attempt, conclusion):
            minute = attempt * 10
            return {
                "name": f"macOS shard ({slot})", "run_id": 12, "run_attempt": attempt, "id": f"{slot}{attempt}",
                "head_sha": self.sha, "status": "completed", "conclusion": conclusion,
                "created_at": f"2026-11-29T00:{minute}:00Z", "started_at": f"2026-11-29T00:{minute}:01Z",
                "completed_at": f"2026-11-29T00:{minute}:02Z", "runner_id": attempt, "steps": [],
            }

        first_attempt = [job(slot, 1, "success") for slot in "ABC"]
        second_attempt = []
        for previous in first_attempt:
            slot = previous["id"][0]
            if slot == "B" and second_status:
                second_attempt.append(job(slot, 2, second_status))
            else:
                second_attempt.append({**previous, "id": f"{slot}2", "run_attempt": 2,
                                       "created_at": "2026-11-29T00:20:00Z"})
        if altered_reuse:
            second_attempt[0]["runner_id"] = 2
        if duplicate:
            second_attempt.append(second_attempt[1])
        responses = {
            "runs/12/attempts/1/jobs?per_page=100": json.dumps([{"jobs": first_attempt}]),
            "runs/12/attempts/2/jobs?per_page=100": json.dumps([{"jobs": second_attempt}]),
        }
        artifacts = []
        executions = [(slot, 1) for slot in "ABC"]
        if second_status and not missing:
            executions.append(("B", 2))
        for index, (slot, attempt) in enumerate(executions):
            archive = self.archive(slot, attempt, base=report_base, pattern=pattern)
            digest = hashlib.sha256(archive).hexdigest() if not (corrupt and attempt == 2) else "0" * 64
            artifacts.append({"name": f"swift-shard-{slot}-12-{attempt}", "id": index, "expired": False,
                              "digest": f"sha256:{digest}"})
            responses[f"artifacts/{index}/zip"] = archive
        responses["runs/12/artifacts?per_page=100"] = json.dumps([{"artifacts": artifacts}])
        with (
            patch.object(shards, "checkout", return_value=self.sha),
            patch.object(shards, "workflow_api", side_effect=lambda path, *_: responses[path]),
            patch.dict("os.environ", {"GITHUB_RUN_ID": "12", "GITHUB_RUN_ATTEMPT": "2",
                                      "PR_BASE": validator_base, "CI_SCOPE": scope}),
        ):
            shards.collect_reports(directory)

    def test_collection_binds_base_and_rejects_filtered_full_reports(self):
        base = "b" * 40
        for options in (
            {"report_base": base, "validator_base": "c" * 40, "scope": "swift"},
            {"report_base": base, "validator_base": base, "scope": "full", "pattern": ".*"},
            {"pattern": ".*"},
        ):
            with self.subTest(options=options), tempfile.TemporaryDirectory() as tmp:
                with self.assertRaisesRegex(ValueError, "Report identity"):
                    self.collect(Path(tmp), **options)
        with tempfile.TemporaryDirectory() as tmp:
            self.collect(Path(tmp), report_base=base, validator_base=base, scope="full")

    def test_partial_and_upstream_only_reruns_use_latest_producing_attempt(self):
        for status, attempt in (("success", 2), (None, 1)):
            with self.subTest(status=status), tempfile.TemporaryDirectory() as tmp:
                directory = Path(tmp)
                self.collect(directory, second_status=status)
                self.assertEqual({path.name for path in directory.iterdir()},
                                 {"swift-shard-A-12-1", f"swift-shard-B-12-{attempt}", "swift-shard-C-12-1"})

    def test_retry_rejects_ineligible_newest_evidence(self):
        for options, message in (
            ({"second_status": "failure"}, "did not succeed"),
            ({"second_status": "cancelled"}, "did not succeed"),
            ({"second_status": "success", "missing": True}, "Expected one current artifact"),
            ({"second_status": "success", "corrupt": True}, "digest mismatch"),
            ({"second_status": "success", "duplicate": True}, "duplicate job"),
            ({"altered_reuse": True}, "Reused shard A differs from its execution"),
        ):
            with self.subTest(options=options), tempfile.TemporaryDirectory() as tmp:
                directory = Path(tmp)
                with self.assertRaisesRegex(ValueError, message):
                    self.collect(directory, **options)
                self.assertFalse((directory / "swift-shard-B-12-1").exists())

    def test_shard_requires_exact_terminal_inventory(self):
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            report = directory / "swift.xml"
            for result, error in (
                (self.xunit(self.tests["C"]), "missing="),
                (self.xunit(self.tests["B"], "failure"), "Swift Testing failure"),
            ):
                report.write_bytes(result)
                with self.assertRaisesRegex(ValueError, error):
                    shards.verify_report("B", directory, self.swift, set(), None)

import os
from pathlib import Path
import re
import subprocess
import textwrap
import unittest


WORKFLOW = Path(__file__).resolve().parents[2] / ".github/workflows/ci.yml"


class CIScopeGate(unittest.TestCase):
    def test_prerequisite_gate_fails_closed(self):
        workflow = WORKFLOW.read_text()
        match = re.search(
            r"(?ms)^      - name: Require successful prerequisites\n.*?^        run: \|\n"
            r"((?:^          [^\n]*\n)+)", workflow)
        self.assertIsNotNone(match)
        script = textwrap.dedent(match.group(1))
        good = {
            "CONTRACT_RESULT": "success", "LINUX_RESULT": "success", "BRAND_RESULT": "success",
            "DEPENDENCY_RESULT": "success", "SHARD_RESULT": "success", "REPORT_RESULT": "success",
            "LIGHTWEIGHT_PASSED": "", "SHARDED": "true", "CI_SCOPE": "swift",
        }

        def passes(**changes):
            return subprocess.run(["bash", "-e", "-c", script],
                                  env={**os.environ, **good, **changes},
                                  capture_output=True).returncode == 0

        self.assertTrue(passes())
        self.assertTrue(passes(CI_SCOPE="full"))
        self.assertTrue(passes(CI_SCOPE="lightweight", LIGHTWEIGHT_PASSED="true",
                               SHARD_RESULT="skipped", REPORT_RESULT="skipped"))
        self.assertTrue(passes(SHARDED="false", CI_SCOPE="", SHARD_RESULT="skipped"))
        for field in ("CONTRACT_RESULT", "LINUX_RESULT", "BRAND_RESULT", "DEPENDENCY_RESULT",
                      "SHARD_RESULT", "REPORT_RESULT"):
            with self.subTest(field=field):
                self.assertFalse(passes(**{field: "failure"}))
        for changes in (
            {"CI_SCOPE": ""}, {"CI_SCOPE": "unknown"},
            {"CI_SCOPE": "lightweight", "SHARD_RESULT": "skipped", "REPORT_RESULT": "skipped"},
            {"CI_SCOPE": "lightweight", "LIGHTWEIGHT_PASSED": "true",
             "SHARD_RESULT": "failure", "REPORT_RESULT": "skipped"},
            {"CI_SCOPE": "lightweight", "LIGHTWEIGHT_PASSED": "true",
             "SHARD_RESULT": "skipped", "REPORT_RESULT": "failure"},
        ):
            with self.subTest(changes=changes):
                self.assertFalse(passes(**changes))

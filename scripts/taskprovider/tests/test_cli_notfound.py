import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPTS_DIR = Path(__file__).resolve().parents[2]
MISSING_REF = "00000000-0000-0000-0000-000000000000"


class CliNotFoundTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.mem = Path(tempfile.mkdtemp())
        (cls.mem / "projects" / "alpha").mkdir(parents=True)

    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(str(cls.mem))

    def run_cli(self, *argv):
        env = dict(os.environ)
        env.update({
            "MEMORY_DIR": str(self.mem),
            "MEMORY_TASK_PROVIDER": "local",
            "PYTHONPATH": str(SCRIPTS_DIR),
        })
        env.pop("NOTION_TOKEN", None)
        env.pop("MEMORY_PROJECT", None)
        return subprocess.run(
            [sys.executable, "-m", "taskprovider", *argv],
            capture_output=True,
            text=True,
            env=env,
        )

    def test_get_unknown_ref_exits_4_with_not_found_code(self):
        result = self.run_cli("get", MISSING_REF)

        self.assertEqual(4, result.returncode)
        payload = json.loads(result.stdout)
        self.assertEqual("not_found", payload["code"])
        self.assertIn(MISSING_REF, payload["error"])
        self.assertNotIn("task", payload)

    def test_missing_ref_on_other_verbs_keeps_generic_error(self):
        result = self.run_cli("set-status", MISSING_REF, "done")

        self.assertEqual(1, result.returncode)
        payload = json.loads(result.stdout)
        self.assertNotIn("code", payload)


if __name__ == "__main__":
    unittest.main()

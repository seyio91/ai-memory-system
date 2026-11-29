import contextlib
import io
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
import urllib.error
from pathlib import Path
from unittest import mock

SCRIPTS_DIR = Path(__file__).resolve().parents[2]
MISSING_REF = "00000000-0000-0000-0000-000000000000"
NOTION_404_BODY = (
    '{"object": "error", "status": 404, "code": "object_not_found", "message": "Could not find page."}'
)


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


class CliNotionNotFoundTests(unittest.TestCase):
    """Notion 404 object_not_found: only get is not_found (exit 4); others exit 1, no code."""

    def run_notion_cli(self, *argv):
        from taskprovider import __main__ as cli

        def raise_404(request, *args, **kwargs):
            raise urllib.error.HTTPError(
                request.full_url, 404, "err", {}, io.BytesIO(NOTION_404_BODY.encode())
            )

        env = dict(os.environ)
        env.update({
            "MEMORY_TASK_PROVIDER": "notion",
            "NOTION_TOKEN": "token",
            "NOTION_DATA_SOURCE_ID": "data-source-123",
        })
        env.pop("NOTION_STATUS_KIND", None)
        stdout = io.StringIO()
        with mock.patch("urllib.request.urlopen", side_effect=raise_404), \
                mock.patch.dict(os.environ, env, clear=True), \
                contextlib.redirect_stdout(stdout):
            code = cli.run(list(argv))
        return code, stdout.getvalue()

    def test_get_missing_page_exits_4_with_not_found_code(self):
        code, out = self.run_notion_cli("get", MISSING_REF)

        self.assertEqual(4, code)
        self.assertEqual("not_found", json.loads(out)["code"])

    def test_set_status_and_list_on_missing_page_exit_1_without_code(self):
        for argv in (
            ["set-status", MISSING_REF, "done"],
            ["list", "alpha", "backlog"],
        ):
            with self.subTest(verb=argv[0]):
                code, out = self.run_notion_cli(*argv)

                self.assertEqual(1, code)
                payload = json.loads(out)
                self.assertIn("error", payload)
                self.assertNotIn("code", payload)


if __name__ == "__main__":
    unittest.main()

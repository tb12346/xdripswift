"""End-to-end CLI checks with invented observations in disposable local repositories."""
import json
from pathlib import Path
import subprocess
import tempfile
import unittest


CLI = Path(__file__).resolve().parent / ".build/debug/attention-replay"


class CLITests(unittest.TestCase):
    def setUp(self):
        self.assertTrue(CLI.exists(), "Build the Swift package before CLI tests")
        self.temp = tempfile.TemporaryDirectory(prefix="attention-replay-test-")
        self.addCleanup(self.temp.cleanup)
        self.repo = Path(self.temp.name)
        subprocess.run(["git", "init", "--quiet", str(self.repo)], check=True, capture_output=True)
        (self.repo / ".gitignore").write_text("PrivateHealthData/\n")
        self.private = self.repo / "PrivateHealthData"
        self.private.mkdir()
        self.input = self.private / "synthetic.json"
        self.input.write_text(json.dumps({
            "schemaVersion": 1, "contexts": [],
            "readings": [{"observedAt": t, "receivedAt": t, "glucose": 200} for t in range(0, 10801, 300)]
        }))

    def run_cli(self, *args):
        return subprocess.run([str(CLI), *map(str, args)], text=True, capture_output=True)

    def test_history_report_is_private_and_stdout_has_no_readings(self):
        output = self.private / "comparison.md"
        result = self.run_cli("history", self.input, output)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("Timing trade-offs", output.read_text())
        self.assertEqual(output.stat().st_mode & 0o777, 0o600)
        self.assertNotIn("200", result.stdout + result.stderr)
        self.assertNotIn(str(self.input), result.stdout + result.stderr)

    def test_existing_output_is_not_overwritten(self):
        output = self.private / "existing.md"
        output.write_text("preserve this")
        self.assertNotEqual(self.run_cli("history", self.input, output).returncode, 0)
        self.assertEqual(output.read_text(), "preserve this")

    def test_private_audit_uses_same_engine_and_does_not_print_health_data(self):
        output = self.private / "audit.json"
        result = self.run_cli("audit", self.input, output)
        self.assertEqual(result.returncode, 0, result.stderr)
        audit = json.loads(output.read_text())
        self.assertEqual(set(audit), {"fixed-baseline", "A-shorter-wait", "B-longer-wait"})
        self.assertEqual(sum(r["decision"] in ("notify", "escalate") for r in audit["A-shorter-wait"]["rows"]), 2)
        self.assertNotIn("200", result.stdout)
        self.assertEqual(output.stat().st_mode & 0o777, 0o600)
        self.assertNotEqual(self.run_cli("audit", self.input, self.repo / "public.json").returncode, 0)

    def test_public_output_is_refused(self):
        output = self.repo / "public.md"
        self.assertNotEqual(self.run_cli("history", self.input, output).returncode, 0)
        self.assertFalse(output.exists())

    def test_reassessment_audit_preserves_controls_and_private_boundary(self):
        output = self.private / "revision.json"
        self.assertEqual(self.run_cli("audit-reassessment", self.input, output).returncode, 0)
        audit = json.loads(output.read_text())
        self.assertEqual(len(audit), 5)
        self.assertFalse(audit["A-shorter-wait"]["policy"]["automaticReassessment"])
        self.assertTrue(audit["C-bounded-reassessment"]["policy"]["automaticReassessment"])
        self.assertNotEqual(self.run_cli("audit-reassessment", self.input, self.repo / "public.json").returncode, 0)
        self.assertNotEqual(self.run_cli("audit-reassessment", self.input, output).returncode, 0)

    def test_private_name_without_git_exclusion_is_refused(self):
        (self.repo / ".gitignore").write_text("")
        output = self.private / "unsafe.md"
        self.assertNotEqual(self.run_cli("history", self.input, output).returncode, 0)
        self.assertFalse(output.exists())

    def test_malformed_input_has_no_partial_report_or_raw_error(self):
        self.input.write_text('{"private-marker": "sensitive-synthetic-string"}')
        output = self.private / "failed.md"
        result = self.run_cli("history", self.input, output)
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn("sensitive-synthetic-string", result.stdout + result.stderr)
        self.assertFalse(output.exists())

    def test_report_generation_is_reproducible(self):
        one, two = self.repo / "one.md", self.repo / "two.md"
        self.assertEqual(self.run_cli("synthetic", one).returncode, 0)
        self.assertEqual(self.run_cli("synthetic", two).returncode, 0)
        self.assertEqual(one.read_bytes(), two.read_bytes())


if __name__ == "__main__":
    unittest.main()

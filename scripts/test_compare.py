"""Check error accounting and timing suppression with captured-style Wasm rows."""
import contextlib
import io
import json
from pathlib import Path
import subprocess
import unittest
from unittest.mock import patch

import compare


class WasmRunner(unittest.TestCase):
    def replay(self, bad=None):
        def run(args, **kwargs):
            role, _, path, _, engine = args[:5]
            if role == "before" and path == "bad.json" and bad is not None:
                return subprocess.CompletedProcess(args, 0, bad, "")
            row = dict(mode="cold", engine=engine, status="ok", workload=Path(path).stem,
                       success=False, gas_used=12, output_hex="0xff", samples=3, sample_count=3, median_ns=20)
            return subprocess.CompletedProcess(args, 0, json.dumps(row), "")

        with patch.dict(compare.os.environ, BASELINE="before", SAMPLES="3"), \
                patch.object(subprocess, "run", run), contextlib.redirect_stdout(io.StringIO()) as report:
            failed = compare.compare([Path("bad.json"), Path("good.json")], "cold")
        return failed, report.getvalue()

    def test_reverted_calls_match(self):
        failed, report = self.replay()
        self.assertEqual(failed, 0)
        self.assertIn("median speedup over baseline", report)

    def test_invalid_baseline_fails_one_pair_but_preserves_next_case(self):
        row = dict(mode="cold", engine="guillotine-wasm", status="ok", workload="bad",
                   success=False, gas_used=12, output_hex="0xff", samples=3, median_ns=20)
        invalid = ["{", "null", "{}"] + [json.dumps({**row, **change}) for change in (
            dict(status="failed"), dict(mode="warm"), dict(samples=1), dict(success=0),
            dict(median_ns=True), dict(output_hex="0x00"))]
        for bad in invalid:
            with self.subTest(bad=bad):
                failed, report = self.replay(bad)
                self.assertEqual(failed, 1)
                self.assertIn("good 12 12", report)
                self.assertNotIn("median speed", report)


if __name__ == "__main__":
    unittest.main()

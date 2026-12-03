"""Exercise the Member 2 CSV command with synthetic Member 3 logs."""

import csv
from decimal import Decimal
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest


SCRIPT = Path(__file__).resolve().with_name("build_csv.py")
CHECKSUM = "09284bcb8d0d3932"
PAIRS = [(p, t) for p in (1, 2, 4) for t in (1, 2, 4, 8)]
HEADER = (
    "vcpus,threads,elapsed_s_run1,elapsed_s_run2,elapsed_s_run3,median_elapsed_s,"
    "median_cpu_s,median_voluntary_switches,median_involuntary_switches,speedup,checksum"
)


class BuildCsvTests(unittest.TestCase):
    def setUp(self):
        scratch = TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.root = Path(scratch.name)
        self.output = self.root / "results.csv"
        self.logs = self.root / "raw_data"
        self.logs.mkdir()
        for p, t in PAIRS:
            middle = Decimal(p + 1) / t
            times = (middle + Decimal("0.1"), middle - Decimal("0.1"), middle)
            blocks = []
            for trial, elapsed in enumerate(times, 1):
                blocks.append(
                    f"=== trial {trial} ===\n"
                    f"matrix_size=65\nthreads={t}\nchecksum={CHECKSUM}\n"
                    f"elapsed_s={elapsed}\ncpu_s={p + trial / 4}\n"
                    f"voluntary_switches={t + trial}\ninvoluntary_switches={p + trial}\n"
                )
            (self.logs / f"cpu{p}_thr{t}.txt").write_text("".join(blocks), encoding="utf-8")

    def invoke(self, expected=CHECKSUM):
        return subprocess.run(
            [sys.executable, str(SCRIPT), "--logs", str(self.logs), "--n", "65",
             "--expected-checksum", expected, "--out", str(self.output)],
            capture_output=True, text=True, check=False, timeout=15,
        )

    def assert_rejected(self, message, *, expected=CHECKSUM):
        self.output.write_text("existing validated results\n", encoding="utf-8")
        process = self.invoke(expected)
        self.assertNotEqual(process.returncode, 0, process.stdout)
        self.assertIn(message, process.stderr)
        self.assertEqual(self.output.read_text(encoding="utf-8"), "existing validated results\n")

    def change_trial(self, old, new):
        path = self.logs / "cpu2_thr4.txt"
        text = path.read_text(encoding="utf-8")
        self.assertIn(old, text)
        path.write_text(text.replace(old, new, 1), encoding="utf-8")

    def test_schema_trial_order_medians_and_speedup(self):
        result = self.invoke()
        self.assertEqual(result.returncode, 0, result.stderr)
        with self.output.open(encoding="utf-8", newline="") as handle:
            reader = csv.DictReader(handle)
            self.assertEqual(reader.fieldnames, HEADER.split(","))
            rows = list(reader)
        self.assertEqual([(int(r["vcpus"]), int(r["threads"])) for r in rows], PAIRS)
        for row, (p, t) in zip(rows, PAIRS):
            with self.subTest(vcpus=p, threads=t):
                middle = Decimal(p + 1) / t
                self.assertEqual(row["checksum"], CHECKSUM)
                self.assertEqual(Decimal(row["median_elapsed_s"]), middle)
                self.assertEqual(Decimal(row["median_cpu_s"]), Decimal(p) + Decimal("0.5"))
                self.assertEqual(int(row["median_voluntary_switches"]), t + 2)
                self.assertEqual(int(row["median_involuntary_switches"]), p + 2)
                self.assertEqual(Decimal(row["speedup"]), t)
                self.assertEqual(
                    [Decimal(row[f"elapsed_s_run{i}"]) for i in (1, 2, 3)],
                    [middle + Decimal("0.1"), middle - Decimal("0.1"), middle],
                )

    def test_missing_configuration(self):
        (self.logs / "cpu4_thr8.txt").unlink()
        self.assert_rejected("missing files ['cpu4_thr8.txt']")

    def test_unexpected_configuration(self):
        (self.logs / "cpu4_thr16.txt").touch()
        self.assert_rejected("unexpected files ['cpu4_thr16.txt']")

    def test_duplicate_trial_number(self):
        self.change_trial("=== trial 3 ===", "=== trial 2 ===")
        self.assert_rejected("expected trial 3")

    def test_missing_trial(self):
        path = self.logs / "cpu2_thr4.txt"
        first_trials = path.read_text(encoding="utf-8").split("=== trial 3 ===", 1)[0]
        path.write_text(first_trials, encoding="utf-8")
        self.assert_rejected("expected 3 trials")

    def test_wrong_size(self):
        self.change_trial("matrix_size=65", "matrix_size=66")
        self.assert_rejected("expected matrix_size=65")

    def test_wrong_threads(self):
        self.change_trial("threads=4", "threads=8")
        self.assert_rejected("expected threads=4")

    def test_duplicate_metric(self):
        self.change_trial("cpu_s=2.25", "cpu_s=2.25\ncpu_s=2.25")
        self.assert_rejected("duplicate field cpu_s")

    def test_missing_metric(self):
        self.change_trial("cpu_s=2.25\n", "")
        self.assert_rejected("missing fields: cpu_s")

    def test_invalid_metric(self):
        self.change_trial("cpu_s=2.25", "cpu_s=nan")
        self.assert_rejected("invalid cpu_s")

    def test_negative_counter(self):
        self.change_trial("voluntary_switches=5", "voluntary_switches=-1")
        self.assert_rejected("invalid voluntary_switches")

    def test_wrong_checksum_in_one_trial(self):
        self.change_trial(CHECKSUM, "ffffffffffffffff")
        self.assert_rejected(f"expected checksum={CHECKSUM}")

    def test_consistent_but_wrong_checksum(self):
        self.assert_rejected("expected checksum=ffffffffffffffff", expected="ffffffffffffffff")


if __name__ == "__main__":
    unittest.main()

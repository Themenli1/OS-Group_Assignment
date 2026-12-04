#!/usr/bin/env python3
"""Validate Lab 4 benchmark logs and generate the group's results CSV."""

import argparse
import csv
from dataclasses import dataclass
from decimal import Decimal
import os
from pathlib import Path
import re
from statistics import median
from tempfile import NamedTemporaryFile


VCPUS = (1, 2, 4)
THREADS = (1, 2, 4, 8)
HEADER = (
    "vcpus", "threads", "elapsed_s_run1", "elapsed_s_run2", "elapsed_s_run3",
    "median_elapsed_s", "median_cpu_s", "median_voluntary_switches",
    "median_involuntary_switches", "speedup", "checksum",
)
REQUIRED = {
    "matrix_size", "threads", "checksum", "elapsed_s", "cpu_s",
    "voluntary_switches", "involuntary_switches",
}
UNSIGNED_INT = re.compile(r"[0-9]+")
DECIMAL_SECONDS = re.compile(r"[0-9]+(?:\.[0-9]+)?")
CHECKSUM = re.compile(r"[0-9a-fA-F]{16}")
TRIAL_HEADER = re.compile(r"=== trial ([1-3]) ===")


@dataclass(frozen=True)
class Trial:
    elapsed_s: Decimal
    cpu_s: Decimal
    voluntary_switches: int
    involuntary_switches: int


def read_trial(fields, n, threads, expected_checksum):
    missing = REQUIRED - fields.keys()
    if missing:
        raise ValueError(f"missing fields: {', '.join(sorted(missing))}")

    for key, expected in (("matrix_size", n), ("threads", threads)):
        if not UNSIGNED_INT.fullmatch(fields[key]) or int(fields[key]) != expected:
            raise ValueError(f"expected {key}={expected}, got {fields[key]!r}")

    checksum = fields["checksum"]
    if not CHECKSUM.fullmatch(checksum) or checksum.lower() != expected_checksum:
        raise ValueError(f"expected checksum={expected_checksum}, got {checksum!r}")

    for key in ("elapsed_s", "cpu_s"):
        if not DECIMAL_SECONDS.fullmatch(fields[key]):
            raise ValueError(f"invalid {key}: {fields[key]!r}")

    elapsed_s = Decimal(fields["elapsed_s"])
    if elapsed_s <= 0:
        raise ValueError("elapsed_s must be positive")

    for key in ("voluntary_switches", "involuntary_switches"):
        if not UNSIGNED_INT.fullmatch(fields[key]):
            raise ValueError(f"invalid {key}: {fields[key]!r}")

    return Trial(
        elapsed_s, Decimal(fields["cpu_s"]),
        int(fields["voluntary_switches"]), int(fields["involuntary_switches"]),
    )


def read_trials(path, n, threads, expected_checksum):
    records = []
    for line_number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        if not line.strip():
            continue
        header = TRIAL_HEADER.fullmatch(line)
        if header:
            if int(header[1]) != len(records) + 1:
                raise ValueError(f"{path}:{line_number}: expected trial {len(records) + 1}")
            records.append({})
            continue

        key, separator, value = line.partition("=")
        if not records or not separator or key not in REQUIRED:
            raise ValueError(f"{path}:{line_number}: unexpected line {line!r}")
        if key in records[-1]:
            raise ValueError(f"{path}:{line_number}: duplicate field {key}")
        records[-1][key] = value

    if len(records) != 3:
        raise ValueError(f"{path}: expected 3 trials, got {len(records)}")

    trials = []
    for number, record in enumerate(records, 1):
        try:
            trials.append(read_trial(record, n, threads, expected_checksum))
        except ValueError as error:
            raise ValueError(f"{path}, trial {number}: {error}") from error
    return trials


def build_rows(logs, n, expected_checksum):
    expected_names = {f"cpu{p}_thr{t}.txt" for p in VCPUS for t in THREADS}
    actual_names = {path.name for path in logs.glob("cpu*_thr*.txt") if path.is_file()}
    missing = sorted(expected_names - actual_names)
    extra = sorted(actual_names - expected_names)
    if missing or extra:
        raise ValueError(f"{logs}: missing files {missing}; unexpected files {extra}")

    rows = []
    for p in VCPUS:
        for t in THREADS:
            trials = read_trials(logs / f"cpu{p}_thr{t}.txt", n, t, expected_checksum)
            times = [trial.elapsed_s for trial in trials]
            elapsed = median(times)
            if t == 1:
                baseline = elapsed
            rows.append((
                p, t, *times, elapsed, median(trial.cpu_s for trial in trials),
                median(trial.voluntary_switches for trial in trials),
                median(trial.involuntary_switches for trial in trials),
                f"{baseline / elapsed:.6f}", expected_checksum,
            ))
    return rows


def write_csv(path, rows):
    with NamedTemporaryFile(
        mode="w", encoding="utf-8", newline="", dir=path.parent, delete=False,
    ) as handle:
        temporary = Path(handle.name)
        try:
            writer = csv.writer(handle, lineterminator="\n")
            writer.writerow(HEADER)
            writer.writerows(rows)
            handle.close()
            os.replace(temporary, path)
        finally:
            handle.close()
            temporary.unlink(missing_ok=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--logs", type=Path, required=True, help="Member 3 raw_data directory")
    parser.add_argument("--n", type=int, required=True, help="Expected matrix size")
    parser.add_argument("--expected-checksum", required=True, help="Checksum from a one-thread run")
    parser.add_argument("--out", type=Path, required=True, help="Output CSV path")
    args = parser.parse_args()
    if not 8 <= args.n <= 4096:
        parser.error("--n must be between 8 and 4096 for the 1/2/4/8-thread matrix")
    if not CHECKSUM.fullmatch(args.expected_checksum):
        parser.error("--expected-checksum must be 16 hexadecimal digits")
    if not args.logs.is_dir():
        parser.error(f"log directory does not exist: {args.logs}")
    if args.out.suffix.lower() != ".csv":
        parser.error("--out must have a .csv extension")

    try:
        rows = build_rows(args.logs, args.n, args.expected_checksum.lower())
        write_csv(args.out, rows)
    except (OSError, ValueError) as error:
        parser.exit(1, f"ERROR: {error}\n")
    print(f"PASS: {len(rows)} configurations, {len(rows) * 3} trials -> {args.out}")


if __name__ == "__main__":
    main()

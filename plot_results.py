"""Validate the group's completed Lab 4 CSV and plot its median wall times."""
import argparse
import csv
import math
import re
from pathlib import Path
from statistics import median

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt

CPUS = (1, 2, 4)
THREADS = (1, 2, 4, 8)
RUNS = ("elapsed_s_run1", "elapsed_s_run2", "elapsed_s_run3")
SWITCHES = ("median_voluntary_switches", "median_involuntary_switches")
FIELDS = {"vcpus", "threads", *RUNS, "median_elapsed_s", "median_cpu_s",
          *SWITCHES, "speedup", "checksum"}


def number(row, field):
    try:
        value = float(row[field])
    except (ValueError, TypeError):
        raise ValueError(f"{field} needs a number") from None
    if not math.isfinite(value) or value < 0 or (field not in SWITCHES and value == 0):
        raise ValueError(f"invalid {field}: {value}")
    if field in SWITCHES and not value.is_integer():
        raise ValueError(f"{field} must be a whole count")
    return value


def read_results(path):
    rows = {}
    checksums = set()
    with path.open(encoding="utf-8-sig", newline="") as stream:
        reader = csv.DictReader(stream)
        missing = FIELDS.difference(reader.fieldnames or [])
        if missing:
            raise ValueError(f"missing columns: {', '.join(sorted(missing))}")
        for row in reader:
            try:
                p, t = int(row["vcpus"]), int(row["threads"])
                if p not in CPUS or t not in THREADS or (p, t) in rows:
                    raise ValueError(f"unexpected or repeated configuration {(p, t)}")
                values = {k: number(row, k) for k in (*RUNS, "median_elapsed_s",
                          "median_cpu_s", *SWITCHES, "speedup")}
                observed = median(values[k] for k in RUNS)
                if not math.isclose(values["median_elapsed_s"], observed,
                                    rel_tol=0, abs_tol=0.00000051):
                    raise ValueError("median_elapsed_s differs from the three runs")
                checksum = (row["checksum"] or "").strip().lower()
                if not re.fullmatch(r"[0-9a-f]{16}", checksum):
                    raise ValueError("checksum must be 16 hex digits")
                checksums.add(checksum)
                rows[p, t] = values
            except (TypeError, ValueError) as error:
                raise ValueError(f"CSV line {reader.line_num}: {error}") from None
    if len(rows) != 12 or len(checksums) != 1:
        raise ValueError("expected all 12 configurations with one common checksum")
    for (p, t), row in rows.items():
        expected = rows[p, 1]["median_elapsed_s"] / row["median_elapsed_s"]
        if not math.isclose(expected, row["speedup"], rel_tol=0, abs_tol=0.00500001):
            raise ValueError(f"speedup for {(p, t)} should be {expected:.4f}")
    return rows


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("csv", type=Path)
    parser.add_argument("--size", type=int, required=True, help="N recorded in raw logs")
    parser.add_argument("--output", type=Path, default=Path("performance.png"))
    parser.add_argument("--example", action="store_true", help="label synthetic data")
    args = parser.parse_args()
    if not 8 <= args.size <= 4096:
        parser.error("N must support all eight threads and be at most 4096")
    try:
        rows = read_results(args.csv)
    except (OSError, ValueError) as error:
        parser.exit(1, f"{error}\n")
    fig, ax = plt.subplots(figsize=(8, 4.8), layout="constrained")
    for p, marker, style in zip(CPUS, ("o", "s", "^"), ("-", "--", "-.")):
        times = [rows[p, t]["median_elapsed_s"] for t in THREADS]
        ax.plot(THREADS, times, style, marker=marker, linewidth=2,
                label=f"{p} vCPU" + ("s" if p > 1 else ""))
    prefix = "Synthetic example | " if args.example else ""
    ax.set(title=f"{prefix}Matrix multiplication (N = {args.size})",
           xlabel="Computing threads", ylabel="Median elapsed time (s)", xticks=THREADS)
    ax.set_ylim(bottom=0)
    ax.grid(axis="y", alpha=0.25)
    ax.legend()
    fig.savefig(args.output, dpi=300)
    plt.close(fig)


if __name__ == "__main__":
    main()

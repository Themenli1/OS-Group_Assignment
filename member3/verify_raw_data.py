#!/usr/bin/env python3
"""Validate Member 3's raw benchmark logs for Lab 4 and print a summary table."""

from __future__ import annotations

import argparse
import re
import statistics
import sys
from pathlib import Path

EXPECTED_VCPUS = (1, 2, 4)
EXPECTED_THREADS = (1, 2, 4, 8)
EXPECTED_TRIALS = 3
REQUIRED_KEYS = (
    "matrix_size",
    "threads",
    "checksum",
    "elapsed_s",
    "cpu_s",
    "voluntary_switches",
    "involuntary_switches",
)


def parse_env_nproc(env_path: Path) -> int | None:
    lines = env_path.read_text(encoding="utf-8").splitlines()
    for idx, line in enumerate(lines):
        if line.strip() == "=== nproc ===" and idx + 1 < len(lines):
            val = lines[idx + 1].strip()
            if val.isdigit():
                return int(val)
    return None


def parse_trials(raw_path: Path) -> list[dict[str, str]]:
    text = raw_path.read_text(encoding="utf-8")
    trials: list[dict[str, str]] = []
    current: dict[str, str] | None = None
    trial_header_re = re.compile(r"^===\s*trial\s+\d+\s*===$")

    for raw_line in text.splitlines():
        line = raw_line.strip()
        if not line:
            continue
        if trial_header_re.match(line):
            if current is not None:
                trials.append(current)
            current = {}
            continue
        if current is None:
            continue
        if "=" in line:
            k, v = line.split("=", 1)
            current[k.strip()] = v.strip()

    if current is not None:
        trials.append(current)
    return trials


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Validate Lab 4 Member 3 raw_data logs without modifying results_template.csv."
    )
    default_dir = Path(__file__).resolve().parent / "raw_data"
    parser.add_argument(
        "raw_data_dir",
        nargs="?",
        default=str(default_dir),
        help=f"Directory containing env_cpu*.txt and cpu*_thr*.txt (default: {default_dir})",
    )
    args = parser.parse_args()
    raw_dir = Path(args.raw_data_dir)

    if not raw_dir.is_dir():
        print(f"[ERROR] Raw data directory does not exist: {raw_dir}", file=sys.stderr)
        return 1

    hard_errors: list[str] = []
    soft_warnings: list[str] = []

    # 1. Check env_cpu{1,2,4}.txt
    for p in EXPECTED_VCPUS:
        env_file = raw_dir / f"env_cpu{p}.txt"
        if not env_file.is_file():
            hard_errors.append(f"Missing environment log: {env_file.name}")
            continue
        detected = parse_env_nproc(env_file)
        if detected != p:
            hard_errors.append(
                f"{env_file.name}: expected nproc={p} after '=== nproc ===', got {detected!r}"
            )

    # 2. Check all 12 cpu{1,2,4}_thr{1,2,4,8}.txt files
    all_matrix_sizes: set[int] = set()
    all_checksums: set[str] = set()
    summary_rows: list[dict[str, object]] = []

    for p in EXPECTED_VCPUS:
        t1_median: float | None = None
        for t in EXPECTED_THREADS:
            raw_file = raw_dir / f"cpu{p}_thr{t}.txt"
            if not raw_file.is_file():
                hard_errors.append(f"Missing benchmark output: {raw_file.name}")
                continue

            trials = parse_trials(raw_file)
            if len(trials) != EXPECTED_TRIALS:
                hard_errors.append(
                    f"{raw_file.name}: expected {EXPECTED_TRIALS} trials, found {len(trials)}"
                )
                continue

            el_vals: list[float] = []
            cp_vals: list[float] = []
            vc_vals: list[int] = []
            iv_vals: list[int] = []
            file_ok = True

            for idx, tr in enumerate(trials, start=1):
                missing = [k for k in REQUIRED_KEYS if k not in tr]
                if missing:
                    hard_errors.append(
                        f"{raw_file.name} trial {idx}: missing keys {', '.join(missing)}"
                    )
                    file_ok = False
                    continue

                try:
                    n_val = int(tr["matrix_size"])
                    t_val = int(tr["threads"])
                    el = float(tr["elapsed_s"])
                    cp = float(tr["cpu_s"])
                    vc = int(tr["voluntary_switches"])
                    iv = int(tr["involuntary_switches"])
                except ValueError as exc:
                    hard_errors.append(
                        f"{raw_file.name} trial {idx}: numeric parse error ({exc})"
                    )
                    file_ok = False
                    continue

                if t_val != t:
                    hard_errors.append(
                        f"{raw_file.name} trial {idx}: threads={t_val} does not match filename thr{t}"
                    )
                    file_ok = False

                all_matrix_sizes.add(n_val)
                all_checksums.add(tr["checksum"])
                el_vals.append(el)
                cp_vals.append(cp)
                vc_vals.append(vc)
                iv_vals.append(iv)

            if not file_ok or len(el_vals) != EXPECTED_TRIALS:
                continue

            med_el = statistics.median(el_vals)
            med_cp = statistics.median(cp_vals)
            med_vc = statistics.median(vc_vals)
            med_iv = statistics.median(iv_vals)

            if t == 1:
                t1_median = med_el
            speedup = (t1_median / med_el) if (t1_median and med_el > 0) else 0.0
            ratio = (med_cp / med_el) if med_el > 0 else 0.0
            spread_pct = (
                ((max(el_vals) - min(el_vals)) / med_el) * 100.0 if med_el > 0 else 0.0
            )

            # Soft quality checks
            if p == 1 and t == 1 and med_el < 0.5:
                soft_warnings.append(
                    f"(1 vCPU, 1 thread) median_elapsed_s={med_el:.6f}s < 0.50s; consider a larger N."
                )
            if spread_pct > 15.0:
                soft_warnings.append(
                    f"{raw_file.name}: trial spread is {spread_pct:.1f}% (> 15%), possible background load."
                )
            if ratio > p * 1.15:
                soft_warnings.append(
                    f"{raw_file.name}: cpu_s/elapsed_s={ratio:.2f} exceeds {p}*1.15 ({p*1.15:.2f})."
                )
            elif p == 1 and ratio < 0.85:
                soft_warnings.append(
                    f"{raw_file.name}: cpu_s/elapsed_s={ratio:.2f} < 0.85 on 1 vCPU (possible host CPU contention)."
                )

            summary_rows.append(
                {
                    "vcpus": p,
                    "threads": t,
                    "med_el": med_el,
                    "med_cp": med_cp,
                    "ratio": ratio,
                    "med_vc": med_vc,
                    "med_iv": med_iv,
                    "speedup": speedup,
                    "spread_pct": spread_pct,
                    "checksum": trials[0]["checksum"],
                }
            )

    if len(all_matrix_sizes) > 1:
        hard_errors.append(
            f"Inconsistent matrix_size across trials: {sorted(all_matrix_sizes)}"
        )
    if len(all_checksums) > 1:
        hard_errors.append(
            f"Checksum mismatch across trials: {sorted(all_checksums)}"
        )

    if summary_rows:
        n_display = next(iter(all_matrix_sizes)) if len(all_matrix_sizes) == 1 else "MIXED"
        print(f"### Lab 4 Raw Data Summary (N={n_display})\n")
        print(
            "| vcpus | threads | median_elapsed_s | median_cpu_s | cpu/elapsed | median_vcsw | median_nivcsw | speedup | spread% | checksum |"
        )
        print("| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | :--- |")
        for row in summary_rows:
            print(
                f"| {row['vcpus']} | {row['threads']} | "
                f"{row['med_el']:.6f} | {row['med_cp']:.6f} | {row['ratio']:.2f} | "
                f"{row['med_vc']:.0f} | {row['med_iv']:.0f} | "
                f"{row['speedup']:.3f} | {row['spread_pct']:.1f}% | `{row['checksum']}` |"
            )
        print()

    if soft_warnings:
        print("WARNINGS:")
        for w in soft_warnings:
            print(f"  - [WARN] {w}")
        print()

    if hard_errors:
        print("VALIDATION FAILED:", file=sys.stderr)
        for err in hard_errors:
            print(f"  - [ERROR] {err}", file=sys.stderr)
        return 1

    print("[PASS] All 3 env logs and 12 benchmark files (36 trials) passed validation.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

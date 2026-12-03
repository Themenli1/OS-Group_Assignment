#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

usage() {
    echo "Usage:" >&2
    echo "  $0 env                # Show nproc and key lscpu lines" >&2
    echo "  $0 check              # Verify N=65 checksum (1 vs 4 threads)" >&2
    echo "  $0 run <N> <THREADS>  # Pause for prediction, then run matmul and compute cpu_s/elapsed_s" >&2
}

if [[ $# -lt 1 ]]; then
    usage
    exit 1
fi

if [[ ! -x "$ROOT_DIR/matmul" ]]; then
    echo "[INFO] Building matmul..."
    make -C "$ROOT_DIR"
fi

cmd="$1"
case "$cmd" in
    env)
        echo "=== VM CPU Configuration ==="
        echo "nproc: $(nproc)"
        lscpu | grep -E 'Architecture|Model name|CPU\(s\)|Thread|Core|Socket|Hypervisor|Virtualization' || lscpu
        ;;
    check)
        echo "=== Live Correctness Check (N=65: 1 thread vs 4 threads) ==="
        out1="$("$ROOT_DIR/matmul" 65 1)"
        out4="$("$ROOT_DIR/matmul" 65 4)"
        echo "--- ./matmul 65 1 ---"
        echo "$out1"
        echo "--- ./matmul 65 4 ---"
        echo "$out4"
        cs1="$(echo "$out1" | awk -F= '$1=="checksum"{print $2}')"
        cs4="$(echo "$out4" | awk -F= '$1=="checksum"{print $2}')"
        if [[ "$cs1" == "$cs4" && "$cs1" == "09284bcb8d0d3932" ]]; then
            echo "[PASS] Checksums match exactly: $cs1"
        else
            echo "[FAIL] Checksum mismatch: thr1=$cs1 thr4=$cs4 (expected 09284bcb8d0d3932)"
            exit 1
        fi
        ;;
    run)
        if [[ $# -ne 3 ]]; then
            usage
            exit 1
        fi
        n="$2"
        t="$3"
        echo "Current VM vCPUs (nproc): $(nproc)"
        echo "Target command          : ./matmul $n $t"
        echo ""
        echo "--- HAY DU DOAN TRUOC (elapsed_s, cpu_s, switches, checksum) roi nhan Enter de chay ---"
        read -r _
        out="$("$ROOT_DIR/matmul" "$n" "$t")"
        echo "$out"
        el="$(echo "$out" | awk -F= '$1=="elapsed_s"{print $2}')"
        cp="$(echo "$out" | awk -F= '$1=="cpu_s"{print $2}')"
        ratio="$(awk -v c="$cp" -v e="$el" 'BEGIN { if (e > 0) printf "%.2f", c/e; else print "N/A" }')"
        echo "parallelism_ratio (cpu_s / elapsed_s) = ${ratio}x"
        ;;
    *)
        usage
        exit 1
        ;;
esac

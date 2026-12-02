#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="$ROOT_DIR/member3/raw_data"

usage() {
    echo "Usage: $0 <MATRIX_SIZE> [TRIALS] [--force]" >&2
    echo "Example: $0 1536" >&2
    echo "         $0 2048 3" >&2
}

if [[ $# -lt 1 ]]; then
    usage
    exit 1
fi

N=""
TRIALS="3"
FORCE=0

for arg in "$@"; do
    case "$arg" in
        --force)
            FORCE=1
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            if [[ -z "$N" ]]; then
                N="$arg"
            elif [[ "$TRIALS" == "3" ]]; then
                TRIALS="$arg"
            else
                echo "[ERROR] Unexpected argument: $arg" >&2
                usage
                exit 1
            fi
            ;;
    esac
done

if ! [[ "$N" =~ ^[0-9]+$ ]] || (( N < 1 || N > 4096 )); then
    echo "[ERROR] MATRIX_SIZE must be an integer in [1, 4096], got: '$N'" >&2
    exit 1
fi

if ! [[ "$TRIALS" =~ ^[0-9]+$ ]] || (( TRIALS < 1 )); then
    echo "[ERROR] TRIALS must be a positive integer, got: '$TRIALS'" >&2
    exit 1
fi

if [[ ! -x "$ROOT_DIR/matmul" ]]; then
    echo "[INFO] $ROOT_DIR/matmul not found. Building with make..."
    make -C "$ROOT_DIR"
fi

P="$(nproc)"
if [[ "$P" != "1" && "$P" != "2" && "$P" != "4" && "$FORCE" -ne 1 ]]; then
    echo "[ERROR] Detected nproc=$P. Lab 4 requires vCPUs in {1, 2, 4}." >&2
    echo "Shut down the VM, set vCPU count to 1, 2, or 4, boot again, and retry." >&2
    echo "(Pass --force only for non-standard local testing.)" >&2
    exit 1
fi

mkdir -p "$OUT_DIR"

ENV_FILE="$OUT_DIR/env_cpu${P}.txt"
{
    echo "timestamp=$(date -Is)"
    echo "hostname=$(hostname)"
    echo "uname=$(uname -a)"
    if [[ -r /etc/os-release ]]; then
        echo "=== /etc/os-release ==="
        cat /etc/os-release
    fi
    echo "matrix_size=$N"
    echo "trials=$TRIALS"
    echo "=== nproc ==="
    nproc
    echo "=== lscpu ==="
    lscpu
    echo "=== free -h ==="
    free -h
    echo "=== uptime ==="
    uptime
    echo "=== gcc --version ==="
    gcc --version
    echo "=== sha256sum ==="
    sha256sum "$ROOT_DIR/matmul.c" "$ROOT_DIR/Makefile" "$ROOT_DIR/matmul"
} > "$ENV_FILE"

echo "============================================================"
echo "Lab 4 Benchmark Run: vCPUs=$P | N=$N | Trials=$TRIALS"
echo "Environment saved to: $ENV_FILE"
echo "============================================================"

extract_field() {
    local output="$1"
    local key="$2"
    echo "$output" | awk -F= -v k="$key" '$1 == k { print $2; exit }'
}

EXPECTED_CHECKSUM=""

for T in 1 2 4 8; do
    RAW_FILE="$OUT_DIR/cpu${P}_thr${T}.txt"
    : > "$RAW_FILE"

    for trial in $(seq 1 "$TRIALS"); do
        output="$("$ROOT_DIR/matmul" "$N" "$T")"

        {
            echo "=== trial ${trial} ==="
            echo "$output"
        } >> "$RAW_FILE"

        cs="$(extract_field "$output" "checksum")"
        el="$(extract_field "$output" "elapsed_s")"
        cp="$(extract_field "$output" "cpu_s")"
        vs="$(extract_field "$output" "voluntary_switches")"
        ivs="$(extract_field "$output" "involuntary_switches")"

        if [[ -z "$cs" || -z "$el" || -z "$cp" ]]; then
            echo "[ERROR] Malformed matmul output on cpu${P}_thr${T} trial ${trial}" >&2
            exit 1
        fi

        if [[ -z "$EXPECTED_CHECKSUM" ]]; then
            EXPECTED_CHECKSUM="$cs"
        elif [[ "$cs" != "$EXPECTED_CHECKSUM" ]]; then
            echo "[ERROR] Checksum mismatch on cpu${P}_thr${T} trial ${trial}: got $cs, expected $EXPECTED_CHECKSUM" >&2
            exit 1
        fi

        echo "[cpu${P} thr${T} trial ${trial}/${TRIALS}] elapsed_s=${el} cpu_s=${cp} vcsw=${vs} nivcsw=${ivs} checksum=${cs}"

        if (( trial < TRIALS )); then
            sleep 1
        fi
    done
    sleep 1
done

echo ""
echo "=== Boot Summary (vCPUs=$P, N=$N, checksum=$EXPECTED_CHECKSUM) ==="
if command -v python3 >/dev/null 2>&1; then
    python3 - "$OUT_DIR" "$P" <<'PY'
import statistics
import sys
from pathlib import Path

out_dir = Path(sys.argv[1])
p = int(sys.argv[2])
t1_med = None
print(f"{'vcpus':>5} {'threads':>7} {'med_elapsed_s':>13} {'med_cpu_s':>10} {'cpu/el':>7} {'med_vcsw':>8} {'med_nivcsw':>10} {'speedup':>8}")
for t in (1, 2, 4, 8):
    text = (out_dir / f"cpu{p}_thr{t}.txt").read_text(encoding="utf-8")
    el, cp, vc, iv = [], [], [], []
    for line in text.splitlines():
        if "=" in line and not line.startswith("==="):
            k, v = line.split("=", 1)
            if k == "elapsed_s": el.append(float(v))
            elif k == "cpu_s": cp.append(float(v))
            elif k == "voluntary_switches": vc.append(int(v))
            elif k == "involuntary_switches": iv.append(int(v))
    med_el = statistics.median(el)
    med_cp = statistics.median(cp)
    med_vc = statistics.median(vc)
    med_iv = statistics.median(iv)
    if t == 1:
        t1_med = med_el
    sp = t1_med / med_el if med_el > 0 else 0.0
    ratio = med_cp / med_el if med_el > 0 else 0.0
    print(f"{p:>5} {t:>7} {med_el:>13.6f} {med_cp:>10.6f} {ratio:>7.2f} {med_vc:>8.1f} {med_iv:>10.1f} {sp:>8.3f}")
PY
fi

echo ""
echo "[DONE] Completed 12 trials for vCPUs=$P."
if [[ "$P" == "1" || "$P" == "2" ]]; then
    echo "Next step: Run 'sudo poweroff' (do NOT suspend), switch VM vCPUs to the next setting, boot, and re-run."
else
    echo "Next step: Run 'python3 ./member3/verify_raw_data.py' to validate all 36 trials across 1, 2, 4 vCPUs."
fi

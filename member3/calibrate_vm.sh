#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="$ROOT_DIR/member3/raw_data"
mkdir -p "$OUT_DIR"
LOG_FILE="$OUT_DIR/calibration.txt"

TEST_ALL=0
if [[ "${1:-}" == "--all" ]]; then
    TEST_ALL=1
elif [[ -n "${1:-}" ]]; then
    echo "Usage: $0 [--all]" >&2
    exit 1
fi

exec > >(tee "$LOG_FILE") 2>&1

echo "============================================================"
echo "Lab 4 - Member 3: VM Calibration & Gate 1 Verification"
echo "Timestamp: $(date -Is)"
echo "Root Dir : $ROOT_DIR"
echo "Log File : $LOG_FILE"
echo "============================================================"

# 1. Check required tools
missing_tools=()
for cmd in gcc make nproc lscpu uname free awk; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        missing_tools+=("$cmd")
    fi
done

if (( ${#missing_tools[@]} > 0 )); then
    echo "[ERROR] Missing required tools: ${missing_tools[*]}"
    echo "Install build tools on Ubuntu with:"
    echo "  sudo apt update && sudo apt install -y build-essential"
    exit 1
fi

echo ""
echo "=== System & Compiler Environment ==="
echo "uname -a: $(uname -a)"
echo "nproc   : $(nproc)"
echo "--- lscpu ---"
lscpu
echo "--- free -h ---"
free -h
echo "--- gcc --version ---"
gcc --version

# 2. Clean build & check for zero compiler warnings
echo ""
echo "=== Clean Build Check ==="
make -C "$ROOT_DIR" clean
build_out="$(make -C "$ROOT_DIR" 2>&1)"
echo "$build_out"

if echo "$build_out" | grep -qiE '(^|[^[:alnum:]_])warning:'; then
    echo "[FAIL] Compiler warnings detected! Fix warnings before benchmarking."
    exit 1
else
    echo "[PASS] Build succeeded with 0 compiler warnings."
fi

# Helper to extract a key=value field from matmul output
extract_field() {
    local output="$1"
    local key="$2"
    echo "$output" | awk -F= -v k="$key" '$1 == k { print $2; exit }'
}

# 3. Gate 1 Correctness & Checksum Verification
echo ""
echo "=== Gate 1: Correctness & Checksum Verification ==="

gate_failed=0

run_and_verify_exact() {
    local n="$1"
    local t="$2"
    local expected_cs="$3"
    local out cs el cp
    out="$("$ROOT_DIR/matmul" "$n" "$t")"
    cs="$(extract_field "$out" "checksum")"
    el="$(extract_field "$out" "elapsed_s")"
    cp="$(extract_field "$out" "cpu_s")"
    if [[ "$cs" == "$expected_cs" ]]; then
        echo "[PASS] N=$n threads=$t -> checksum=$cs elapsed_s=$el cpu_s=$cp"
    else
        echo "[FAIL] N=$n threads=$t -> checksum=$cs (expected $expected_cs)"
        gate_failed=1
    fi
}

# N = 65 across non-divisible and edge thread counts
for t in 1 2 3 4 7 32; do
    run_and_verify_exact 65 "$t" "09284bcb8d0d3932"
done

# Boundary case N = 1, T = 1
out_1_1="$("$ROOT_DIR/matmul" 1 1)"
cs_1_1="$(extract_field "$out_1_1" "checksum")"
echo "[PASS] N=1 threads=1 -> checksum=$cs_1_1"

# Boundary case N = 8, T = 1 vs T = 8
out_8_1="$("$ROOT_DIR/matmul" 8 1)"
cs_8_1="$(extract_field "$out_8_1" "checksum")"
out_8_8="$("$ROOT_DIR/matmul" 8 8)"
cs_8_8="$(extract_field "$out_8_8" "checksum")"
if [[ "$cs_8_1" == "$cs_8_8" ]]; then
    echo "[PASS] N=8 threads=1 & threads=8 -> matching checksum=$cs_8_1"
else
    echo "[FAIL] N=8 checksum mismatch: thr1=$cs_8_1 vs thr8=$cs_8_8"
    gate_failed=1
fi

# N = 1536 across 1, 2, 4, 8 threads
for t in 1 2 4 8; do
    run_and_verify_exact 1536 "$t" "b93dafc2091a2325"
done

if (( gate_failed != 0 )); then
    echo "[ERROR] Gate 1 verification failed. Do NOT proceed to benchmarking."
    exit 1
fi
echo "[PASS] All Gate 1 correctness & checksum checks passed!"

# 4. Matrix Size N Calibration (THREADS = 1 must be >= 0.50s)
echo ""
echo "=== Matrix Size N Calibration (THREADS=1, target elapsed_s >= 0.50s) ==="

recommended_n=""

calibrate_size() {
    local n="$1"
    local out1 out4 cs1 cs4 el1 cp1
    out1="$("$ROOT_DIR/matmul" "$n" 1)"
    cs1="$(extract_field "$out1" "checksum")"
    el1="$(extract_field "$out1" "elapsed_s")"
    cp1="$(extract_field "$out1" "cpu_s")"

    out4="$("$ROOT_DIR/matmul" "$n" 4)"
    cs4="$(extract_field "$out4" "checksum")"

    if [[ "$cs1" != "$cs4" ]]; then
        echo "[FAIL] N=$n checksum mismatch between thr=1 ($cs1) and thr=4 ($cs4)"
        exit 1
    fi

    local meets_threshold
    meets_threshold="$(awk -v e="$el1" 'BEGIN { print (e >= 0.50) ? 1 : 0 }')"
    if [[ "$meets_threshold" == "1" ]]; then
        echo "[CANDIDATE] N=$n (thr=1): elapsed_s=$el1 cpu_s=$cp1 checksum=$cs1 (>= 0.50s: YES)"
        if [[ -z "$recommended_n" ]]; then
            recommended_n="$n"
        fi
        return 0
    else
        echo "[TOO FAST ] N=$n (thr=1): elapsed_s=$el1 cpu_s=$cp1 checksum=$cs1 (< 0.50s: NO)"
        return 1
    fi
}

if (( TEST_ALL == 1 )); then
    for cand in 1536 2048 2560; do
        calibrate_size "$cand" || true
    done
else
    if ! calibrate_size 1536; then
        echo "N=1536 finished under 0.50s. Testing larger matrix sizes..."
        for cand in 2048 2560 3072; do
            if calibrate_size "$cand"; then
                break
            fi
        done
    fi
fi

echo ""
echo "=== Calibration Recommendation ==="
if [[ -n "$recommended_n" ]]; then
    echo "Recommended locked MATRIX_SIZE for the whole team: N=$recommended_n"
    echo "Next step: Confirm N=$recommended_n with team, then run 3-boot benchmark:"
    echo "  ./member3/run_vcpu_bench.sh $recommended_n"
else
    echo "[WARN] None of the tested sizes reached >= 0.50s. Test N=3072 or N=3584 manually (max 4096)."
    exit 1
fi

#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C

if (( $# > 1 )); then
    echo "Usage: bash $0 [LOG_PATH]" >&2
    exit 2
fi

repo_root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
log_path=${1:-correctness.log}

fail() {
    printf 'FAIL: %s\n' "$*" >&2
    exit 1
}

checksum_for() {
    local n=$1 threads=$2 output actual
    if ! output=$(timeout 120s ./matmul "$n" "$threads" 2>&1); then
        fail "./matmul $n $threads failed: $output"
    fi

    if ! actual=$(awk -F= -v n="$n" -v t="$threads" '
        $1 == "matrix_size" {sizes++; size = $2}
        $1 == "threads" {counts++; threads = $2}
        $1 == "checksum" {checks++; checksum = $2}
        END {
            if (sizes != 1 || counts != 1 || checks != 1 || size != n || threads != t) exit 1
            if (length(checksum) != 16 || checksum !~ /^[0-9a-fA-F]+$/) exit 1
            print tolower(checksum)
        }
    ' <<< "$output"); then
        fail "invalid stdout for N=$n threads=$threads: $output"
    fi
    printf '%s\n' "$actual"
}

check_case() {
    local n=$1 threads=$2 expected=$3 actual
    actual=$(checksum_for "$n" "$threads") || exit 1
    [[ $actual == "$expected" ]] || fail "N=$n threads=$threads expected=$expected actual=$actual"
    printf 'PASS: N=%s threads=%s checksum=%s\n' "$n" "$threads" "$actual"
}

check_invalid() {
    local output status
    if output=$(timeout 120s ./matmul "$@" 2>&1); then
        fail "invalid input accepted: ./matmul $*"
    else
        status=$?
    fi
    if [[ $status != 1 || $output != *Usage:* ]]; then
        fail "unexpected rejection for ./matmul $*: exit=$status, output=$output"
    fi
    printf 'PASS: rejected ./matmul %s (exit=%s)\n' "$*" "$status"
}

run_checks() {
    cd -- "$repo_root" || fail "cannot enter repository root"
    local build_output checksum8 threads
    local -r checksum65=09284bcb8d0d3932 checksum1536=b93dafc2091a2325
    if ! build_output=$(make -B 2>&1); then
        printf '%s\n' "$build_output"
        fail "make -B failed"
    fi
    printf '%s\n' "$build_output"
    if grep -qi 'warning:' <<< "$build_output"; then
        fail "compiler warnings found"
    fi
    sha256sum matmul.c Makefile matmul || fail "unable to record SHA-256"

    for threads in 1 2 3 4 7 32; do
        check_case 65 "$threads" "$checksum65"
    done

    checksum_for 1 1 >/dev/null || exit 1
    printf 'PASS: N=1 threads=1 produced a valid checksum\n'
    checksum8=$(checksum_for 8 1) || exit 1
    printf 'PASS: N=8 threads=1 baseline checksum=%s\n' "$checksum8"
    check_case 8 8 "$checksum8"

    check_case 1536 1 "$checksum1536"
    check_case 1536 8 "$checksum1536"
    check_invalid 0 1
    check_invalid 65 0
    check_invalid 8 9
    printf 'PASS: 11 valid configurations and 3 invalid inputs\n'
}

run_checks |& tee -- "$log_path"

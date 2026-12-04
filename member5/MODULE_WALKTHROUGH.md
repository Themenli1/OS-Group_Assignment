# Complete Repository & Module Walkthrough (Team Revision Guide)

This document walks through **every module in the repository** so all 5 team members can review how the C implementation, verification suite, VM runner, CSV parser, and plotting pipeline fit together before the in-class demonstration.

---

## 1. End-to-End Architecture & Data Flow

```mermaid
flowchart LR
    subgraph M1["Module 1: Core C & Build"]
        MC["matmul.c + Makefile"]
        BIN["./matmul binary"]
        MC -->|make| BIN
    end

    subgraph M2A["Module 2A: Gate 1"]
        TC["member2/test_correctness.sh"]
    end

    subgraph M3["Module 3: VM & Benchmark Suite"]
        CAL["member3/calibrate_vm.sh"]
        SW["member3/switch_vcpu.ps1"]
        RUN["member3/run_vcpu_bench.sh"]
        RAW["member3/raw_data/*.txt\n(3 env + 12×3 trial logs)"]
        VER["member3/verify_raw_data.py"]
    end

    subgraph M2B["Module 2B: CSV Synthesis"]
        BCSV["member2/build_csv.py\n(+ 13 unit tests)"]
        CSV["results_template.csv"]
    end

    subgraph M4["Module 4: Visualization"]
        PLT["plot_results.py"]
        PNG["performance.png"]
    end

    BIN --> TC
    BIN --> CAL
    SW -->|1, 2, 4 vCPUs| RUN
    BIN --> RUN
    RUN --> RAW
    RAW --> VER
    RAW --> BCSV
    BCSV --> CSV
    CSV --> PLT
    PLT --> PNG
```

### Repository Directory Map

```text
OS-Group_Assignment/
├── matmul.c                      # [Member 1] Multi-threaded POSIX threads matrix multiplication
├── Makefile                      # [Starter / M1] GCC C11 build rules (-O2 -Wall -Wextra -Wpedantic -pthread)
├── results_template.csv          # [Member 4 / M2] Final 12-configuration medians, speedups & checksums
├── plot_results.py               # [Member 4] CSV validator + 3-line matplotlib graph generator
├── performance.png               # [Member 4] High-res (300 DPI) elapsed_s vs. threads chart
├── member2/                      # [Member 2] Correctness gate, CSV builder & regression test suite
│   ├── test_correctness.sh       #   Rebuilds & tests 11 valid edge cases + 3 invalid inputs
│   ├── build_csv.py              #   Parses raw trial logs -> validated CSV with Decimal medians
│   ├── test_build_csv.py         #   13 unittest cases testing malformed/corrupted log rejection
│   └── README.md                 #   Usage guide for Member 2 tools
├── member3/                      # [Member 3] Single-VM calibration, vCPU switching, raw data & live demo
│   ├── capture_host_info.ps1     #   Windows host CPU, RAM, AC power & VMware baseline logger
│   ├── switch_vcpu.ps1           #   Safe VMware .vmx vCPU switcher (blocks running/suspended VMs)
│   ├── calibrate_vm.sh           #   Gate 1 check + calibrates N so 1-thread elapsed_s >= 0.50s
│   ├── run_vcpu_bench.sh         #   Per-boot runner: logs env_cpuP.txt + 3 trials × {1,2,4,8} threads
│   ├── verify_raw_data.py        #   Audits all 36 trials, nproc, spread%, and cpu_s/elapsed_s ratios
│   ├── demo_live.sh              #   Interactive classroom demo helper (pauses for live prediction)
│   └── raw_data/                 #   Captured ground-truth logs (host_specs, calibration, env_cpu*, cpu*_thr*)
└── member5/                      # [Member 5] Predictions, Q1–Q4 answers, study guide, replication & walkthrough
    ├── README.md                 #   Quick index of Member 5 documents
    ├── predictions_and_discussion.md # Pre-run hypotheses vs. data + Q1–Q4 answers
    ├── study_guide_and_demo.md   #   OS internals cheat sheet, live prediction rules & 15-min demo script
    ├── REPLICATION_GUIDE.md      #   Copy-paste replication steps (30s fast check or 3-boot full run)
    └── MODULE_WALKTHROUGH.md     #   This complete codebase revision guide
```

---

## 2. Module 1 — Core C Implementation & Build (`matmul.c`, `Makefile`)

### 2.1 Build Configuration ([Makefile](../Makefile))
- `CFLAGS = -std=c11 -O2 -Wall -Wextra -Wpedantic` compiled with `-pthread`:
  - `-std=c11` + `_POSIX_C_SOURCE 200809L` ([matmul.c](../matmul.c#L1)) exposes POSIX `clock_gettime()`, `CLOCK_MONOTONIC`, `CLOCK_PROCESS_CPUTIME_ID`, and `pthread_*` APIs cleanly under strict ISO C11.
  - `-O2` enables realistic compiler optimizations (loop unrolling/auto-vectorization) without changing determinism.
  - `-pthread` links `libpthread` and defines `_REENTRANT` for thread-safe C library errno/headers.

### 2.2 Data Structures & Cache-Friendly Kernel ([matmul.c](../matmul.c#L14-L33))
- **`problem_t` (lines 14–19)**: Holds `n`, read-only pointers `const uint32_t *a` and `const uint32_t *bt`, and writable output `uint32_t *c`.
- **Why `bt` stores $B^T$ (lines 28–30 & 145)**:
  - During initialization (`main`, line 145), $B_{i,j}$ is written into `bt[j*n + i]`.
  - Inside `multiply_rows()` (line 29):
    ```c
    for (size_t k = 0; k < n; ++k)
        sum += p->a[i*n + k] * p->bt[j*n + k];
    ```
  - Both `a` and `bt` advance sequentially (`+1` index = `+4` bytes) as `k` increments, achieving **unit-stride row-major reads** instead of jumping across rows of $B$.
  - Arithmetic uses unsigned 32-bit `uint32_t` modular wrap-around, which is well-defined and deterministic in C regardless of thread scheduling order.

### 2.3 Thread Worker & `run_work()` ([matmul.c](../matmul.c#L42-L93)) — *Must Know Line-by-Line!*
1. **Worker argument & entry (`lines 42–53`)**:
   - `worker_arg_t` packs `{ const problem_t *p; size_t first; size_t last; }`.
   - `worker_fn(void *arg)` casts `arg` back to `const worker_arg_t *`, calls `multiply_rows(w->p, w->first, w->last)`, and returns `NULL`.
2. **Sequential fast path (`lines 57–60`)**:
   - When `workers == 1`, `main` calls `multiply_rows(p, 0, p->n)` directly and returns `0`—zero `malloc` or `pthread_create` overhead, matching the starter baseline.
3. **Heap allocation & guard (`lines 61–67`)**:
   - Allocates `threads` (`pthread_t[workers]`) and `args` (`worker_arg_t[workers]`).
   - If either `malloc` returns `NULL`, calls `free()` on both (`free(NULL)` is safe in C) and returns `-1`.
4. **Remainder-aware row partitioning (`lines 68–78`)**:
   ```c
   const size_t base = p->n / workers;
   const size_t rem = p->n % workers;
   size_t start = 0;
   for (size_t i = 0; i < workers; ++i) {
       const size_t rows = base + (i < rem ? 1 : 0);
       args[i].p = p;
       args[i].first = start;
       args[i].last = start + rows;
       start += rows;
       ...
   ```
   - Distributes any leftover `rem` rows `1` per thread across the first `rem` threads (`0 .. rem-1`), so max load imbalance between any two threads is **at most 1 row**, and `start` ends at `p->n` with zero gaps or overlaps.
   - Because `main` guarantees `workers <= n` (line 126), `base >= 1`, so every thread receives at least 1 row.
5. **Safe thread creation & join barrier (`lines 79–92`)**:
   - Tracks `created` count. If `pthread_create` fails on thread `i`, sets `err = -1` and `break`s out of the creation loop, then **still joins `0 .. created-1`** (`lines 85–89`) before calling `free(threads); free(args);`! *(Crucial safety detail: freeing `args` while earlier threads are still running would cause a use-after-free bug.)*
   - When all threads succeed, the `pthread_join` loop waits until every worker finishes writing `c` before `main` stops the timers.

### 2.4 CLI Validation, Timing & Checksum ([matmul.c](../matmul.c#L96-L178))
- **`parse_size()` & `main()` (`lines 101–129`)**: Enforces `1 <= MATRIX_SIZE <= 4096`, `1 <= THREADS <= 32`, and `THREADS <= MATRIX_SIZE`. Rejects negative/non-numeric strings.
- **Measurement window (`lines 153–165`)**:
  - **Before `run_work()`**: `getrusage(RUSAGE_SELF, &r0)` $\rightarrow$ `clock_gettime(CLOCK_PROCESS_CPUTIME_ID, &cpu0)` $\rightarrow$ `clock_gettime(CLOCK_MONOTONIC, &wall0)`.
  - **After `run_work()`**: `wall1` $\rightarrow$ `cpu1` $\rightarrow$ `r1` (mirror order so `wall` tightly brackets `run_work()`).
- **`checksum()` (`lines 112–120`)**: Computes a 64-bit **FNV-1a hash** (`offset_basis = 14695981039346656037`, `prime = 1099511628211`) across all $N^2$ cells of `c`. Even a single wrong cell or off-by-one row boundary completely scrambles the 16-hex-digit digest.

---

## 3. Module 2 — Verification & CSV Automation (`member2/`)

### 3.1 Gate 1 Correctness Script ([member2/test_correctness.sh](../member2/test_correctness.sh))
- Runs `make -B` (forced clean rebuild) and **fails immediately** if `gcc` emits any `warning:`.
- Records `sha256sum` of `matmul.c`, `Makefile`, and `matmul` for auditability.
- Runs **11 valid test cases** (each guarded by `timeout 120s`):
  - Non-divisible row counts: `N=65` with `1, 2, 3, 4, 7, 32` threads $\rightarrow$ asserts checksum `09284bcb8d0d3932`.
  - Boundary sizes: `N=1, T=1` (minimum valid) and `N=8, T=1` vs `T=8` (1 row per thread).
  - Full benchmark size: `N=1536` with `1` and `8` threads $\rightarrow$ asserts checksum `b93dafc2091a2325`.
- Runs **3 invalid CLI checks** (`0 1`, `65 0`, `8 9`) and asserts exit code `1` plus `Usage:` message on stderr.

### 3.2 Log-to-CSV Median Builder ([member2/build_csv.py](../member2/build_csv.py))
- Expects the exact set of 12 files `cpu{1,2,4}_thr{1,2,4,8}.txt` (rejects both missing and unexpected extra `cpu*_thr*.txt` files).
- Validates every file has ordered `=== trial 1 ===`, `=== trial 2 ===`, `=== trial 3 ===` headers, no duplicate or missing keys, matching `matrix_size`, `threads`, and `checksum`, positive `elapsed_s`, and non-negative integer switch counts.
- Uses Python's `decimal.Decimal` so decimal values from `matmul` (`%.6f`) never suffer binary floating-point rounding drift.
- Computes the **median independently** for `elapsed_s`, `cpu_s`, `voluntary_switches`, and `involuntary_switches`, plus `speedup = baseline / elapsed` (`%.6f`) where `baseline` is that same vCPU's `threads=1` median `elapsed_s`.
- **Atomic output (`write_csv`, lines 113–126)**: Writes to a `NamedTemporaryFile` in the target directory and calls `os.replace()` only after every row succeeds—preventing half-written CSVs on error.

### 3.3 Regression Test Suite ([member2/test_build_csv.py](../member2/test_build_csv.py))
- `13` `unittest` cases generating synthetic 12-file datasets in a temp directory to verify:
  - Happy-path schema, trial order preservation (`run1, run2, run3`), medians, and speedups.
  - Rejection (and preservation of any pre-existing output file!) on missing/extra files, duplicate/missing trials, wrong `N` or `threads`, duplicate/missing/`NaN`/negative metrics, single-trial checksum corruption, or wrong reference checksum.

---

## 4. Module 3 — VM Calibration, Single-Host Runner & Live Demo (`member3/`)

### 4.1 Host PowerShell Utilities (Windows + VMware)
- **[capture_host_info.ps1](../member3/capture_host_info.ps1)**: Queries `Win32_Processor`, `Win32_OperatingSystem`, `Win32_Battery`, `powercfg`, VMware version, and key `.vmx` fields into [host_specs.txt](../member3/raw_data/host_specs.txt) to prove single-host & AC-power compliance.
- **[switch_vcpu.ps1](../member3/switch_vcpu.ps1)**: Edits `numvcpus = "1|2|4"` and `cpuid.coresPerSocket = "1"` in the VMware `.vmx` file **only after verifying**:
  1. The VM is not listed in `vmrun.exe list` (not running).
  2. No `*.lck` lock directory exists.
  3. `checkpoint.vmState` is empty (not suspended!).
  4. `memsize` is still `"6144"` (warns if RAM changed).

### 4.2 Guest Ubuntu Benchmark Scripts
- **[calibrate_vm.sh](../member3/calibrate_vm.sh)**: Checks installed Linux tools, runs a clean `make` zero-warning check, executes Gate 1 checksum tests, and tests `N=1536` (and larger candidates if `< 0.50s`) to lock a single `N` for the team ([calibration.txt](../member3/raw_data/calibration.txt)).
- **[run_vcpu_bench.sh](../member3/run_vcpu_bench.sh)**:
  1. Reads `P = $(nproc)` and refuses to run unless `P` is `1`, `2`, or `4` (unless `--force` is passed).
  2. Writes `member3/raw_data/env_cpu${P}.txt` (`uname`, `/etc/os-release`, `nproc`, `lscpu`, `free -h`, `uptime`, `gcc --version`, and `sha256sum` of source, `Makefile`, and binary).
  3. Runs `3` trials for each `T in 1 2 4 8` (with `sleep 1` cooldown between runs), verifying identical checksums live and printing an instant per-boot summary table.
- **[demo_live.sh](../member3/demo_live.sh)**: Provides 3 subcommands for demo day:
  - `env`: Displays `nproc` and filtered `lscpu`.
  - `check`: Runs `./matmul 65 1` vs `./matmul 65 4` and verifies `09284bcb8d0d3932`.
  - `run <N> <THREADS>`: Prints current `nproc` and **pauses on `read -r _`** so presenters state their live prediction *before* `./matmul` runs, then prints `parallelism_ratio (cpu_s / elapsed_s)`.

### 4.3 Raw Data Quality Auditor ([member3/verify_raw_data.py](../member3/verify_raw_data.py))
- Independently parses `env_cpu{1,2,4}.txt` and `cpu{1,2,4}_thr{1,2,4,8}.txt` without touching `results_template.csv`.
- **Hard errors**: Missing files, `nproc != P`, trial count $\ne 3$, malformed keys, mixed `matrix_size`, or mismatched `checksum`.
- **Soft quality warnings**: `T(1,1) < 0.50s`, trial spread `(max - min) / median > 15%` (catches background host load), `cpu_s / elapsed_s > P * 1.15`, or `< 0.85` on 1 vCPU.

---

## 5. Module 4 — CSV Validation & Performance Plotting (`plot_results.py`)

- **[plot_results.py](../plot_results.py)** acts as a **second independent validator** before drawing [performance.png](../performance.png):
  - `read_results()` (lines 32–61) verifies all 11 required columns exist, all 12 `(vcpus, threads)` pairs appear once, switch medians are whole numbers, `median_elapsed_s` matches `median(run1, run2, run3)` within `5.1e-7`, all 12 rows share one 16-hex-digit checksum, and `speedup` matches `T(p, 1) / T(p, t)` within `0.005`.
  - Renders an `8 × 4.8 in` figure at `300 DPI` using distinct colors, markers (`o`, `s`, `^`), and line styles (`-`, `--`, `-.`) so the `1 vCPU`, `2 vCPUs`, and `4 vCPUs` curves remain distinguishable even on a low-contrast classroom projector, with `xticks = [1, 2, 4, 8]` and `ylim(bottom=0)` so visual proportions are never distorted.

---

## 6. 5-Minute Pre-Demo Revision Table (All Members)

| Topic | Exact File & Lines | Key Takeaway to Remember |
| :--- | :--- | :--- |
| **Sequential fast path** | [matmul.c](../matmul.c#L57-L60) | `workers == 1` runs `multiply_rows(p, 0, p->n)` directly in `main` (0 threads spawned). |
| **Remainder row split** | [matmul.c](../matmul.c#L68-L78) | `base = n / workers`, `rem = n % workers`; threads `0..rem-1` get `base + 1` rows, rest get `base`. |
| **Error-safe join loop** | [matmul.c](../matmul.c#L79-L91) | Joins `0..created-1` *before* `free(args)` even if `pthread_create` fails mid-loop. |
| **Transposed $B^T$** | [matmul.c](../matmul.c#L29), [L145](../matmul.c#L145) | `bt[j*n + k]` turns column reads of $B$ into contiguous row-major reads (L1/L2 cache locality). |
| **Timers & rusage** | [matmul.c](../matmul.c#L153-L165) | `CLOCK_MONOTONIC` = wall time; `CLOCK_PROCESS_CPUTIME_ID` = sum of all threads' CPU time; `RUSAGE_SELF` = process-wide switches. |
| **Key benchmark numbers** | [results_template.csv](../results_template.csv) | `N=1536`, checksum `b93dafc2091a2325`; `T(1,1)=1.11s`, `T(2,2)=0.56s (S=2.03×)`, `T(4,4)=0.289s (S=3.88×, cpu/el=3.83×)`, `T(4,8)=0.292s (nivcsw 51→311)`. |

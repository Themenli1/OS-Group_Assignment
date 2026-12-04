# Pre-Experiment Predictions & Discussion Answers (Q1–Q4)

## Experimental Baseline Summary

All 12 required configurations (`{1, 2, 4} vCPUs × {1, 2, 4, 8} threads`, 3 trials each = 36 runs) were executed on a **single identical host and Ubuntu VM**:
- **Host**: Intel Core i7-14650HX (16 cores / 24 logical processors), Windows 11 Pro, AC power connected ([host_specs.txt](../member3/raw_data/host_specs.txt))
- **Guest VM**: VMware Workstation 26, Ubuntu 26.04.1 LTS (Linux `7.0.0-44-generic`), fixed `6144 MB` VMware RAM (`5.2 GiB` usable in guest), clean `sudo poweroff` between vCPU changes ([env_cpu1.txt](../member3/raw_data/env_cpu1.txt), [env_cpu2.txt](../member3/raw_data/env_cpu2.txt), [env_cpu4.txt](../member3/raw_data/env_cpu4.txt))
- **Workload**: Locked `N = 1536` (`1536 × 1536` matrix multiplication), deterministic checksum `b93dafc2091a2325` verified across all 36 trials ([results_template.csv](../results_template.csv))

### Measured Medians Reference Table (`N = 1536`)

| vCPUs ($p$) | Threads ($t$) | Median `elapsed_s` $T(p,t)$ | Median `cpu_s` | `cpu_s / elapsed_s` | Median `voluntary_switches` | Median `involuntary_switches` | Speedup $S(p,t)$ |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **1** | **1** | 1.108992 | 1.098453 | 0.99× | 0 | 105 | 1.000 |
| **1** | **2** | 1.133483 | 1.129350 | 1.00× | 2 | 1136 | 0.978 |
| **1** | **4** | 1.140076 | 1.133876 | 0.99× | 1 | 1148 | 0.973 |
| **1** | **8** | 1.163536 | 1.156482 | 0.99× | 4 | 1167 | 0.953 |
| **2** | **1** | 1.143459 | 1.136400 | 0.99× | 0 | 72 | 1.000 |
| **2** | **2** | 0.562493 | 1.112281 | 1.98× | 1 | 44 | 2.033 |
| **2** | **4** | 0.563249 | 1.114542 | 1.98× | 2 | 580 | 2.030 |
| **2** | **8** | 0.564380 | 1.121195 | 1.99× | 3 | 586 | 2.026 |
| **4** | **1** | 1.122919 | 1.121713 | 1.00× | 0 | 53 | 1.000 |
| **4** | **2** | 0.580134 | 1.151768 | 1.99× | 2 | 39 | 1.936 |
| **4** | **4** | 0.289207 | 1.108654 | 3.83× | 3 | 51 | 3.883 |
| **4** | **8** | 0.292251 | 1.129381 | 3.86× | 4 | 311 | 3.842 |

---

## Part 1: Pre-Experiment Predictions vs. Measured Reality

Before running the benchmark suite (Section 6 of the lab handout), our group formulated three concrete hypotheses based on POSIX threading and Linux Completely Fair Scheduler (CFS/EEVDF) behavior:

### Hypothesis 1 — Single vCPU (`p = 1`) as threads increase `1 → 2 → 4 → 8`
- **Prediction**: Because the guest OS exposes only 1 logical CPU, worker threads cannot execute in parallel. Total CPU work (`cpu_s`) is fixed ($\approx 1.1\text{ s}$), so `elapsed_s` will stay roughly flat or slightly *increase* due to thread creation/join and time-slicing overhead (`S(1, t) <= 1.0`). `cpu_s / elapsed_s` will stay $\approx 1.0$, while `involuntary_switches` will rise sharply as the Linux scheduler preempts competing runnable threads.
- **Measured Outcome (Confirmed, with an interesting scheduler nuance)**:
  - `elapsed_s` rose slightly from `1.109s` (`t=1`) $\rightarrow$ `1.133s` (`t=2`) $\rightarrow$ `1.140s` (`t=4`) $\rightarrow$ `1.164s` (`t=8`), giving `S(1, 8) = 0.953` (~4.7% slowdown).
  - `cpu_s` tracked `elapsed_s` almost 1:1 (`0.99× – 1.00×`).
  - `involuntary_switches` jumped 10× from `105` (`t=1`) to `1136` (`t=2`), then plateaued at `1148` (`t=4`) and `1167` (`t=8`) because Linux's scheduler targets a roughly constant preemption rate (tick/slice cadence) over the same ~1.14s wall-clock duration rather than scaling switches linearly with thread count.

### Hypothesis 2 — Single computing thread (`t = 1`) as vCPUs increase `1 → 2 → 4`
- **Prediction**: When `workers == 1`, `run_work()` runs sequentially in `main` without spawning worker threads. A single thread of execution can occupy at most one vCPU at any instant, leaving extra vCPUs idle. Thus `T(1,1) ≈ T(2,1) ≈ T(4,1)` and `cpu_s / elapsed_s ≈ 1.0`.
- **Measured Outcome (Confirmed)**:
  - `T(1,1) = 1.109s`, `T(2,1) = 1.143s`, `T(4,1) = 1.123s` (all within ~3% run-to-run host variance), `voluntary_switches = 0` across all three, and `cpu_s / elapsed_s = 0.99× – 1.00×`.
  - Slight decrease in `involuntary_switches` (`105 → 72 → 53`) occurred because background guest daemons could be scheduled onto the spare vCPUs instead of preempting `./matmul`.

### Hypothesis 3 — Multi-vCPU scaling ($t \le p$) vs. Oversubscription ($t > p$)
- **Prediction**:
  - When $t \le p$, Linux schedules each worker thread onto a distinct vCPU concurrently, reducing `elapsed_s` by roughly $1/t$ ($S(p,t) \approx t$) while total `cpu_s` stays constant ($\approx 1.1\text{ s}$), making `cpu_s / elapsed_s ≈ t`.
  - When $t > p$ (e.g., `4` or `8` threads on `2 vCPUs`, or `8` threads on `4 vCPUs`), speedup will hit a ceiling at $p$ ($S(p,t) \lesssim p$), `involuntary_switches` will spike due to time-sharing, and `elapsed_s` will stagnate or degrade slightly.
- **Measured Outcome (Confirmed)**:
  - For $t \le p$: `S(2,2) = 2.033×` (slight >2.0 artifact because baseline `T(2,1)=1.143s` was ~3% slower than `T(1,1)=1.109s`), `S(4,2) = 1.936×`, and `S(4,4) = 3.883×` (`0.289s`, `cpu_s / elapsed_s = 3.83×`).
  - For $t > p$: On `2 vCPUs`, `elapsed_s` plateaued (`0.562s → 0.563s → 0.564s` for `t = 2, 4, 8`) while `involuntary_switches` jumped `44 → 580 → 586`. On `4 vCPUs`, moving `t = 4 → 8` slightly worsened median `elapsed_s` (`0.2892s → 0.2923s`, `S = 3.883 → 3.842`) while `involuntary_switches` jumped 6× (`51 → 311`).

---

## Part 2: Concise Answers to Discussion Questions (Q1–Q4)

### Q1. On a VM with one vCPU, what happens when the number of threads increases from one to four? Can these four threads execute simultaneously? Explain the observed performance using Linux time-sharing and context switches.

- **No simultaneous execution**: A 1-vCPU VM exposes only **one logical processor** (`nproc = 1`) to the guest Linux kernel. Four threads cannot execute instructions at the same physical instant inside the guest; they can only achieve **concurrency via interleaved time-sharing**, not hardware parallelism.
- **Observed performance**: As threads increased `1 → 2 → 4`, median `elapsed_s` did not improve—it slightly worsened from `1.108992s` (`t=1`) to `1.133483s` (`t=2`, `S = 0.978`) and `1.140076s` (`t=4`, `S = 0.973`). Meanwhile, `cpu_s` remained nearly equal to `elapsed_s` (`1.098s → 1.134s`, ratio `0.99×`), confirming only one thread progressed at a time.
- **Time-sharing & context switches**: When `t = 1`, the main thread ran directly with `0` voluntary switches and only `105` involuntary switches (routine timer/daemon preemptions). With `t = 4`, all four CPU-bound worker threads competed for the single vCPU runqueue. The Linux scheduler multiplexed them via periodic timer-tick preemption, causing `involuntary_switches` to jump **11×** (`105 → 1148`), while `main` incurred small `voluntary_switches` (`1–2`) when sleeping inside `pthread_join()`. Thread creation/join overhead plus preemption/cache-warming costs explain the ~2.8% wall-clock increase (`1.109s → 1.140s`).

---

### Q2. When the program uses one thread, what happens when the VM changes from one to four vCPUs? Why does giving a sequential program more CPUs not necessarily make it faster?

- **Observed performance**: With `threads = 1`, median `elapsed_s` remained essentially unchanged across VM allocations:
  - `1 vCPU`: `T(1,1) = 1.108992s` (`cpu_s = 1.098453s`, `cpu_s / elapsed_s = 0.99×`)
  - `2 vCPUs`: `T(2,1) = 1.143459s` (`cpu_s = 1.136400s`, `cpu_s / elapsed_s = 0.99×`)
  - `4 vCPUs`: `T(4,1) = 1.122919s` (`cpu_s = 1.121713s`, `cpu_s / elapsed_s = 1.00×`)
- **Why more vCPUs do not speed up sequential code**: When `workers == 1`, `run_work()` executes `multiply_rows(p, 0, p->n)` as a **single sequential instruction stream** in `main`. The OS scheduler can dispatch a single runnable thread onto **at most one vCPU at any given moment**; it cannot automatically split a single-threaded loop across idle cores. The remaining 1 or 3 vCPUs sit idle (aside from handling minor guest OS background tasks, which explains why `involuntary_switches` dipped slightly from `105` on 1 vCPU to `72` on 2 vCPUs and `53` on 4 vCPUs).

---

### Q3. Compare the two-thread and four-thread executions on the two-vCPU and four-vCPU VMs. Which configurations allow actual parallel computation within the guest? How does CPU time help support this explanation?

- **Comparison of measured results**:
  - **`2 vCPUs, 2 threads`**: `elapsed_s = 0.562493s`, `cpu_s = 1.112281s` (`cpu_s / elapsed_s = 1.98×`, `S = 2.033×`, `nivcsw = 44`)
  - **`2 vCPUs, 4 threads`**: `elapsed_s = 0.563249s`, `cpu_s = 1.114542s` (`cpu_s / elapsed_s = 1.98×`, `S = 2.030×`, `nivcsw = 580`)
  - **`4 vCPUs, 2 threads`**: `elapsed_s = 0.580134s`, `cpu_s = 1.151768s` (`cpu_s / elapsed_s = 1.99×`, `S = 1.936×`, `nivcsw = 39`)
  - **`4 vCPUs, 4 threads`**: `elapsed_s = 0.289207s`, `cpu_s = 1.108654s` (`cpu_s / elapsed_s = 3.83×`, `S = 3.883×`, `nivcsw = 51`)
- **Which configurations execute in parallel within the guest**:
  - **All four** achieve parallel computation across multiple guest vCPUs, **up to $\min(p, t)$ simultaneous threads**:
    - `(2 vCPUs, 2 threads)` and `(4 vCPUs, 2 threads)` run **2 threads truly in parallel** (`nivcsw` stays low at `44` and `39`).
    - `(4 vCPUs, 4 threads)` is the **only** configuration among these four where **all 4 threads execute simultaneously in parallel**, halving wall-clock time again (`0.580s → 0.289s`) with minimal preemption (`nivcsw = 51`).
    - `(2 vCPUs, 4 threads)` achieves **2-way hardware parallelism combined with 2-way time-sharing** per vCPU: at most 2 of the 4 threads run at once, so `elapsed_s` (`0.563s`) does not improve over 2 threads (`0.562s`), while `involuntary_switches` spikes **13×** (`44 → 580`).
- **How `cpu_s` supports this**: `CLOCK_PROCESS_CPUTIME_ID` sums active CPU time across *all* threads in the process. Total work `cpu_s` stayed constant around `1.11s – 1.15s` in every configuration, while `elapsed_s` dropped far below `cpu_s`. A ratio $\text{cpu\_s} / \text{elapsed\_s} \approx 1.98\times$ proves ~2 vCPUs worked concurrently per wall-clock second, and $\text{cpu\_s} / \text{elapsed\_s} = 3.83\times$ (`1.109s / 0.289s`) proves nearly all 4 vCPUs executed simultaneously throughout the phase.

---

### Q4. On a four-vCPU VM, compare four computing threads with eight. Does adding threads always improve performance? Use the execution times and context-switch measurements to explain your observation.

- **Adding threads beyond available vCPUs does NOT improve performance**:
  - **`4 vCPUs, 4 threads`**: `elapsed_s = 0.289207s` (runs: `0.2825s, 0.2892s, 0.3078s`), `cpu_s = 1.108654s`, `voluntary_switches = 3`, `involuntary_switches = 51`, `S(4,4) = 3.883×`.
  - **`4 vCPUs, 8 threads`**: `elapsed_s = 0.292251s` (runs: `0.2819s, 0.2923s, 0.3117s`), `cpu_s = 1.129381s`, `voluntary_switches = 4`, `involuntary_switches = 311`, `S(4,8) = 3.842×`.
  - Doubling threads from `4` to `8` yielded **zero speedup** and slightly increased both median `elapsed_s` (+1.05%, `+3.0 ms`) and `cpu_s` (+1.87%, `+20.7 ms`).
- **Explanation from guest measurements**: Because matrix multiplication is purely CPU-bound (zero I/O blocking), 4 threads already saturate all 4 guest vCPUs (`cpu_s / elapsed_s = 3.83×`). Creating 8 threads **oversubscribes** the 4 vCPUs (2 runnable threads per vCPU), forcing the guest scheduler to preempt threads mid-computation (`involuntary_switches` rose **6×**, from `51` to `311`) and paying extra `pthread_create`/`pthread_join` overhead without adding CPU capacity.
- **Distinguishing verified evidence from unverified causes**:
  - **What our measurements prove**: Guest CPU saturation at `t = 4`, 6× more guest involuntary preemptions at `t = 8`, and no wall-clock gain (slight degradation within the ~9–10% trial spread).
  - **Why context switches alone do not prove the cause**: `260` extra context switches over `0.29s` directly cost only microseconds to low milliseconds in register/kernel state saves. Any performance difference or trial variance can also stem from **unverified host/architecture factors** outside `getrusage()`:
    1. **Hybrid host CPU topology**: Our host (`Intel Core i7-14650HX`) mixes high-frequency P-cores (with SMT/Hyper-Threading) and lower-frequency E-cores; Windows 11 + VMware may map guest vCPUs onto P-cores, SMT siblings, or E-cores dynamically, and boost clocks vary thermally.
    2. **Cache footprint contention**: 8 concurrent threads working on 8 disjoint row regions compete more aggressively for L1/L2/L3 cache lines of `A`, `BT`, and `C` than 4 threads.
    3. **Hypervisor vCPU scheduling**: VMware schedules guest vCPU threads alongside Windows host processes; host-level vCPU preemptions are invisible to guest `ru_nivcsw`.

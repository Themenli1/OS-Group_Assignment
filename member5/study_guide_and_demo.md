# OS Concepts Study Sheet & 12–15 Min Live Demo Guide

> [!IMPORTANT]
> **Individual Understanding is 40% of the total grade (40 / 100 pts).** During the demo, the instructor can ask **any of the 5 members** about `matmul.c`, OS timers, context switches, cache layout, or live thread-count predictions. Every member must read this sheet before class.

---

## Part 1: Core OS & Code Internals Cheat Sheet

### 1. Why is matrix $B$ stored transposed in `bt` (`B^T`)?
- **Where in code**: `bt[j*n + i] = ...` in `main()` ([matmul.c](../matmul.c#L145)) and `sum += p->a[i*n + k] * p->bt[j*n + k];` in `multiply_rows()` ([matmul.c](../matmul.c#L29)).
- **Why**: C stores 2D arrays in **row-major order**. Standard $C[i][j] = \sum_k A[i][k] \cdot B[k][j]$ steps through $B$ by column (`k*n + j`, jumping `4 * n` bytes = `6144` bytes per step when `N=1536`), causing a CPU cache miss on nearly every inner-loop iteration.
- Storing $B^T$ places column $j$ of $B$ into **contiguous row $j$ of `bt`**. As `k` increments `0 .. n-1`, both `p->a[i*n + k]` and `p->bt[j*n + k]` read **sequential 4-byte `uint32_t` elements** (`stride = 1`), maximizing L1/L2 hardware prefetcher efficiency and spatial cache locality (16 elements per 64-byte cache line).
- **Thread safety**: Both `a` and `bt` are `const uint32_t *` (read-only during `run_work()`), so all threads safely read them without locks. Each thread writes to disjoint rows `[first, last)` of `c`, avoiding data races and minimizing false sharing across row boundaries (`1536 * 4 = 6144` bytes per row = `96` cache lines).

### 2. `CLOCK_MONOTONIC` (`elapsed_s`) vs. `CLOCK_PROCESS_CPUTIME_ID` (`cpu_s`)
| Metric | Linux Clock / Source | What It Measures | Behavior with $p$ vCPUs & $t$ Threads |
| :--- | :--- | :--- | :--- |
| **`elapsed_s`** | `CLOCK_MONOTONIC` | Real **wall-clock time** from start to end of `run_work()` (immune to NTP/system clock jumps). | Drops by $\approx \min(p, t)$ as parallel vCPUs share the work (`1.12s → 0.58s → 0.29s` on 4 vCPUs). |
| **`cpu_s`** | `CLOCK_PROCESS_CPUTIME_ID` | **Sum of user + kernel CPU time consumed across ALL threads** in the process. | Stays roughly constant ($\approx 1.10\text{–}1.15\text{ s}$ for `N=1536`) because total arithmetic operations ($N^3$) do not change. |

- **Key Proof of Parallelism**:
  - On `1 vCPU`, `cpu_s / elapsed_s ≈ 1.0` (`1.134s / 1.140s = 0.99×`) $\rightarrow$ time-sharing only.
  - On `4 vCPUs, 4 threads`, `cpu_s / elapsed_s = 3.83×` (`1.109s / 0.289s`) $\rightarrow$ proves almost 4 logical CPUs executed instructions simultaneously per wall-clock second.

### 3. `getrusage(RUSAGE_SELF)` Context-Switch Counters
- **Scope**: Process-wide (`RUSAGE_SELF` aggregates over all threads of `./matmul`, **not** system-wide across other Ubuntu processes).
- **`voluntary_switches` (`ru_nvcsw`)**: Incremented when a thread **voluntarily yields the CPU** because it awaits a resource/event (e.g., `main` blocking in `pthread_join()` waiting for workers to exit). Because `multiply_rows()` does zero I/O, mutex locking, or `sleep()`, voluntary switches are `0` for `t=1` and tiny (`1–4`) for `t > 1`.
- **`involuntary_switches` (`ru_nivcsw`)**: Incremented when the Linux kernel scheduler **forcibly preempts a runnable thread** (its scheduler time slice/quantum expired, or a higher-priority task woke up).
  - When $t \le p$ (`t=4` on `4 vCPUs`), each thread has its own vCPU $\rightarrow$ low `nivcsw` (`39–53`).
  - When $t > p$ (`t=4` on `1 vCPU` or `t=8` on `4 vCPUs`), multiple runnable workers compete on the same vCPU runqueue $\rightarrow$ `nivcsw` jumps sharply (`1148` on 1 vCPU; `311` on 4 vCPUs).

### 4. Why Measurement Boundaries Include Thread Lifecycle & Exclude Setup/Checksum
- **Inside timed window** ([matmul.c](../matmul.c#L153-L165)): `run_work(&p, workers)` — includes `malloc`/`free` of thread descriptors, `pthread_create()`, `multiply_rows()`, and `pthread_join()`.
  - *Why*: Creating, scheduling, and synchronizing threads is real parallelization overhead (`Amdahl's Law` serial/overhead component). Omitting it would artificially inflate speedup—especially noticeable at tiny sizes like `N=65` (`t=1` takes `63 µs`, while `t=32` takes `774 µs` because spawning 32 threads costs more than $65^3$ multiplies!).
- **Outside timed window**: Matrix `malloc`/`calloc`, deterministic initialization (`a`, `bt`), `checksum(c, count)`, and `printf()`.
  - *Why*: Those represent data loading/input preparation and post-run verification; keeping them outside isolates the parallelized computation phase cleanly.

---

## Part 2: Instant Formula for Live In-Class Predictions

During the demo, the instructor will name a `vCPU` / `THREADS` (and possibly `N`) change and ask you to **predict the output BEFORE pressing Enter**. Use these 5 rules out loud:

1. **Checksum**: Always **identical** for the same `N`, regardless of `THREADS` or `vCPUs`:
   - `N = 65` $\rightarrow$ `09284bcb8d0d3932`
   - `N = 1536` $\rightarrow$ `b93dafc2091a2325`
2. **Active Parallelism Factor**: $k = \min(p, t)$ where $p = \text{nproc}$ (guest vCPUs) and $t = \text{THREADS}$.
3. **CPU Time (`cpu_s`)**: Scales as $O(N^3)$ and stays **roughly constant** as `THREADS` changes for fixed `N`:
   - For `N = 1536`: `cpu_s ≈ 1.10 – 1.16 s`
   - If the instructor changes `N` to $N_{\text{new}}$: $\text{cpu\_s} \approx 1.12 \times (N_{\text{new}} / 1536)^3$ (e.g., `N = 768` $\rightarrow \frac{1}{8} \times 1.12 \approx 0.14\text{ s}$; `N = 2048` $\rightarrow 2.37 \times 1.12 \approx 2.65\text{ s}$).
4. **Wall-Clock Time (`elapsed_s`)**:
   - $\text{elapsed\_s} \approx \frac{\text{cpu\_s}}{\min(p, t)}$ (plus a few milliseconds of thread/preemption overhead if $t > p$).
   - Examples on a **4-vCPU VM (`N=1536`)**:
     - `t = 1` $\rightarrow$ `~1.12 s` (`cpu/elapsed ≈ 1.0×`)
     - `t = 2` $\rightarrow$ `~0.57 s` (`cpu/elapsed ≈ 2.0×`, ~2× speedup)
     - `t = 3` $\rightarrow$ `~0.38 s` (`cpu/elapsed ≈ 3.0×`, ~3× speedup)
     - `t = 4` $\rightarrow$ `~0.29 s` (`cpu/elapsed ≈ 3.8–3.9×`, ~3.9× speedup)
     - `t = 8` or `16` $\rightarrow$ **stays ~0.29–0.31 s** (no faster than `t=4` because all 4 vCPUs are already saturated!).
5. **Context Switches**:
   - `voluntary_switches`: `0` if `t = 1`; small (`1` to `~t`) if `t > 1` (`main` waiting in `pthread_join`).
   - `involuntary_switches`: **Low (`~30–80`)** when $t \le p$; **High (`~300–1200+`)** when $t > p$ due to CFS time-slice preemption.

---

## Part 3: 12–15 Minute 5-Speaker Live Demo Script

| Time | Speaker | What to Show on Screen | Key Talking Points |
| :--- | :--- | :--- | :--- |
| **0:00 – 2:30** | **Member 1** | Open [matmul.c](../matmul.c#L42-L93) in editor | 1. Briefly state 5-member role split & single-VM rule.<br>2. Walk through `worker_arg_t`, `worker_fn()`, and `run_work()`.<br>3. Point to **lines 57–60** (`workers == 1` runs directly in `main`, 0 pthread overhead).<br>4. Point to **lines 68–78** (`base = n / workers`, `rem = n % workers`: first `rem` threads get `base + 1` rows, rest get `base` rows; disjoint `c` writes, read-only `a` and transposed `bt`).<br>5. Point to **lines 79–89** (`pthread_create` failure cleanup + `pthread_join` barrier before `wall1`). |
| **2:30 – 5:00** | **Member 3 & Member 2** | Ubuntu VM terminal at repo root | 1. **Member 3**: Run `./member3/demo_live.sh env` to show `nproc` (booted at `4 vCPUs`) and `lscpu`.<br>2. **Member 2**: Run `./member3/demo_live.sh check` to show `N=65` with `1` vs `4` threads (`65 = 17 + 16 + 16 + 16` rows) producing identical checksum `09284bcb8d0d3932`.<br>3. **Live Instructor Prompt**: Ask instructor for a thread count $T$ on `N=1536`. Run `./member3/demo_live.sh run 1536 <T>` — **STOP at the prompt**, state predicted `checksum`, `elapsed_s`, `cpu_s`, `cpu_s/elapsed_s`, and `involuntary_switches` out loud, then press **Enter** and compare live numbers! |
| **5:00 – 7:30** | **Member 4** | Show [results_template.csv](../results_template.csv) & [performance.png](../performance.png) | 1. Highlight experimental controls: 1 host (`i7-14650HX` on AC), 1 VM (fixed 6 GB RAM, full `poweroff` between `1, 2, 4` vCPUs, identical binary SHA-256 across all 36 runs, `N=1536`).<br>2. Walk through [performance.png](../performance.png):<br>   • **Blue (`1 vCPU`)**: Flat/slightly rising (`1.11s → 1.16s`), `S ≤ 1.0`.<br>   • **Orange (`2 vCPUs`)**: Halves at `t=2` (`0.562s`, `S=2.03×`), then flat at `t=4, 8`.<br>   • **Green (`4 vCPUs`)**: Drops to `0.580s` (`t=2`) and `0.289s` (`t=4`, `S=3.88×`), then plateaus at `t=8` (`0.292s`). |
| **7:30 – 10:30** | **Member 5** | Show summary table in [predictions_and_discussion.md](predictions_and_discussion.md) | 1. Contrast pre-run predictions vs. reality across **Q1–Q4**:<br>   • **Q1**: 1 vCPU cannot parallelize; `nivcsw` jumps `105 → 1148` due to Linux time-sharing.<br>   • **Q2**: 1 thread uses 1 logical CPU regardless of `1, 2, 4` vCPUs (`~1.11–1.14s`).<br>   • **Q3**: `cpu_s / elapsed_s` (`1.98×` on 2 vCPUs, `3.83×` on 4 vCPUs) proves simultaneous multi-vCPU execution.<br>   • **Q4**: `4 vs 8` threads on 4 vCPUs (`0.289s` vs `0.292s`, `nivcsw` `51 → 311`); explicitly emphasize that **context switches alone do not prove the slowdown** and separate verified guest metrics from unverified host P/E-core & cache effects. |
| **10:30 – 15:00** | **All 5 Members** | Terminal + Editor open | Individual Q&A from instructor. |

---

## Part 4: High-Probability Instructor Q&A Drill

1. **"If `N = 65` and `THREADS = 4`, which exact rows does each thread compute?"**
   - `base = 65 / 4 = 16`, `rem = 65 % 4 = 1`.
   - Thread 0 (`i < 1`): `[0, 17)` (17 rows).
   - Thread 1: `[17, 33)` (16 rows).
   - Thread 2: `[33, 49)` (16 rows).
   - Thread 3: `[49, 65)` (16 rows). Total = `17 + 16 + 16 + 16 = 65` rows.

2. **"Why didn't you need a `pthread_mutex_t` around matrix `C`?"**
   - Every element `c[i*n + j]` belongs to row `i`, and row ranges `[first, last)` are strictly disjoint across threads. Since `a` and `bt` are only read and never modified during `run_work()`, no two threads write to the same memory location (and `pthread_join()` provides the memory-visibility barrier before `main` computes `checksum()`).

3. **"How could `S(2, 2) = 2.033` exceed `2.0` (super-linear speedup)?"**
   - It is baseline measurement noise, not magic hardware scaling: `T(2, 1)` happened to have a median of `1.1435s` (about 3% slower than `T(1, 1) = 1.1090s` due to host boost/scheduling variance), whereas `T(2, 2)` ran in `0.5625s` (`1.1435 / 0.5625 = 2.033`). Notice `cpu_s / elapsed_s` on `(2, 2)` is `1.98×` ($\le 2.0$), confirming at most 2 vCPUs ran concurrently.

4. **"What happens if `N = 65` and we increase threads from `1` to `32`?"**
   - It gets **much slower**! In [calibration.txt](../member3/raw_data/calibration.txt#L76-L81), `N=65, t=1` took `0.000063s` (`63 µs`), whereas `N=65, t=32` took `0.000774s` (`774 µs`, **12× slower**). Kernel `clone()`/`pthread_create()` + `pthread_join()` overhead for 32 threads completely dwarfs a tiny $65^3$ loop.

5. **"Why did `involuntary_switches` stay around ~1140–1167 on `1 vCPU` for `2, 4, and 8` threads instead of doubling each time?"**
   - Linux's scheduler preempts based on **elapsed CPU time slices / timer ticks**, not thread count directly. Since total CPU work on 1 vCPU always lasts `~1.13–1.16s`, the number of time-slice expirations across that fixed `1.15s` window stays roughly constant (`~1000 switches/sec`), regardless of whether 2, 4, or 8 threads are rotating through the runqueue.

---

## Part 5: Pre-Demo Readiness Checklist

- [ ] Laptop plugged into **AC wall power** (High Performance / Balanced on AC; battery saver off).
- [ ] Unnecessary host apps (games, heavy browser tabs, background updates) closed.
- [ ] Ubuntu VM booted with **4 vCPUs** (`nproc` returns `4`), terminal open at repo root, `./matmul` compiled.
- [ ] Editor open to [matmul.c](../matmul.c), image viewer open to [performance.png](../performance.png), and [results_template.csv](../results_template.csv) + [predictions_and_discussion.md](predictions_and_discussion.md) open in tabs.
- [ ] Every member has practiced answering all 5 Q&A drill items above without reading off slides.

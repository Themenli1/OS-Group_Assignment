# Lab 4 — Member 5: OS Theory, Discussion, Replication & Team Revision

This directory contains Member 5's deliverables from `team_plan.md` along with the team-wide replication guide and codebase walkthrough:

1. **[predictions_and_discussion.md](predictions_and_discussion.md)**
   - Summary table of all 12 measured configurations (`N = 1536`, checksum `b93dafc2091a2325`).
   - Pre-experiment hypotheses vs. measured outcomes (`1 vCPU` scaling, `1 thread` scaling, and $t \le p$ vs. $t > p$ oversubscription).
   - Concise, data-backed answers to **Discussion Questions Q1–Q4** (including verified guest evidence vs. unverified host/hypervisor caveats).

2. **[study_guide_and_demo.md](study_guide_and_demo.md)**
   - 1-page OS & C internals cheat sheet (`bt` cache locality, `CLOCK_MONOTONIC` vs. `CLOCK_PROCESS_CPUTIME_ID`, `voluntary` vs. `involuntary` switches, measurement boundaries).
   - Instant formula & lookup rules for **live classroom predictions**.
   - **12–15 minute 5-speaker demo script**, high-probability instructor Q&A drill, and pre-demo readiness checklist.

3. **[REPLICATION_GUIDE.md](REPLICATION_GUIDE.md)**
   - **Option A (~30 seconds)**: Verify logs, run unit tests, and regenerate `results_template.csv` + `performance.png` without rebooting a VM.
   - **Option B (Full 3-boot VM run)**: Copy-paste commands to calibrate, switch `1 → 2 → 4` vCPUs safely, capture 36 trials, build the CSV/plot, and run the live demo helper.

4. **[MODULE_WALKTHROUGH.md](MODULE_WALKTHROUGH.md)**
   - End-to-end architecture diagram and module-by-module revision guide covering **Members 1–5** (`matmul.c`, `Makefile`, `member2/`, `member3/`, and `plot_results.py`) so every member is ready for the 40-point Individual Understanding Q&A.

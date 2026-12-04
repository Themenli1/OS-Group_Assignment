# Easy End-to-End Replication Guide

This guide shows how to reproduce **every part of Lab 4** with minimal effort—either **regenerating & verifying all results in 30 seconds** from the committed VM logs, or **re-running all 36 benchmark trials from scratch** on an Ubuntu VM.

---

## Prerequisites

### Inside Ubuntu VM (for building & running `matmul` + CSV/plotting)
```bash
sudo apt update
sudo apt install -y build-essential python3 python3-matplotlib
```

### Clone the Repository
```bash
git clone https://github.com/Themenli1/OS-Group_Assignment.git
cd OS-Group_Assignment
```

---

## Option A: Fast Verification & Regeneration (~30 Seconds, No VM Reboot)

If you want to verify the existing 36-trial dataset in `member3/raw_data/`, run the automated regression suite, rebuild `results_template.csv`, and regenerate `performance.png` (works on Ubuntu, macOS, or Windows with Python 3 + `matplotlib`):

```bash
# 1. Run Member 2's 13 unit tests for the CSV parser
python3 member2/test_build_csv.py -v

# 2. Validate Member 3's 3 env logs + 12 raw benchmark files (36 trials)
python3 member3/verify_raw_data.py

# 3. Rebuild results_template.csv from raw logs & verify exact N=1536 checksum
python3 member2/build_csv.py \
  --logs member3/raw_data \
  --n 1536 \
  --expected-checksum b93dafc2091a2325 \
  --out results_template.csv

# 4. Validate CSV medians/speedups and render performance.png (300 DPI)
python3 plot_results.py results_template.csv --size 1536 --output performance.png
```

---

## Option B: Full Benchmark Replication from Scratch (Single Host + Ubuntu VM)

> [!IMPORTANT]
> **Golden Rule (15 pts):** Run all 3 boots (`1`, `2`, `4` vCPUs) on the **same physical host and Ubuntu VM**, keep VM RAM fixed (e.g., `6144 MB`), plug into **AC power**, close heavy host/guest apps, and always use **`sudo poweroff`** (never VMware/VirtualBox *Suspend*) before changing vCPUs.

### Step 1 — Compile, Verify Checksums (Gate 1) & Calibrate `N`

Boot your Ubuntu VM (any vCPU count, e.g., `2` or `4` vCPUs) and run from the repo root:

```bash
# 1. Clean build + test 11 valid edge cases (N=65, 1, 8, 1536) & 3 invalid inputs
bash member2/test_correctness.sh correctness.log

# 2. Confirm 1-thread runtime >= 0.50s and lock matrix size N (logs to member3/raw_data/calibration.txt)
bash member3/calibrate_vm.sh
```

- Check the recommendation at the bottom of `calibrate_vm.sh`:
  - If `N=1536` runs in `>= 0.50s` (ours was `~1.12s`), keep **`N=1536`** (`checksum = b93dafc2091a2325`).
  - If your CPU is so fast that `N=1536` finishes under `0.50s`, use the larger `N` recommended by the script (e.g., `2048`) consistently across **all** commands below.

*(Optional on Windows Host with VMware Workstation)*: Record host hardware/VMware baseline specs once from PowerShell:
```powershell
powershell -ExecutionPolicy Bypass -File .\member3\capture_host_info.ps1 -VmxPath "C:\path\to\your\Ubuntu.vmx"
```

---

### Step 2 — Run the 3-Boot vCPU Benchmark Loop (`1 → 2 → 4` vCPUs)

Repeat the sequence **Power Off $\rightarrow$ Set vCPUs $\rightarrow$ Boot $\rightarrow$ Run One Script** for `1`, `2`, and `4` vCPUs.

#### Boot 1: `1 vCPU`
1. Shut down the Ubuntu guest cleanly:
   ```bash
   sudo poweroff
   ```
2. Set the VM to **1 vCPU** (keep RAM unchanged!):
   - **GUI**: VMware / VirtualBox Settings $\rightarrow$ Processors = `1`
   - **Or PowerShell (VMware Workstation)**:
     ```powershell
     powershell -ExecutionPolicy Bypass -File .\member3\switch_vcpu.ps1 -Vcpus 1 -VmxPath "C:\path\to\your\Ubuntu.vmx"
     ```
3. Boot Ubuntu, wait ~30 seconds for desktop/boot services to settle, and run:
   ```bash
   cd ~/OS-Group_Assignment
   bash member3/run_vcpu_bench.sh 1536
   ```
   *(Automatically verifies `nproc == 1`, logs `env_cpu1.txt` + SHA-256 hashes, and runs 3 trials each for `1, 2, 4, 8` threads into `cpu1_thr{1,2,4,8}.txt`.)*

#### Boot 2: `2 vCPUs`
1. `sudo poweroff` inside Ubuntu.
2. Change VM processors to **2 vCPUs** (via GUI or `switch_vcpu.ps1 -Vcpus 2`).
3. Boot Ubuntu and run:
   ```bash
   cd ~/OS-Group_Assignment
   bash member3/run_vcpu_bench.sh 1536
   ```

#### Boot 3: `4 vCPUs`
1. `sudo poweroff` inside Ubuntu.
2. Change VM processors to **4 vCPUs** (via GUI or `switch_vcpu.ps1 -Vcpus 4`).
3. Boot Ubuntu and run:
   ```bash
   cd ~/OS-Group_Assignment
   bash member3/run_vcpu_bench.sh 1536
   ```

---

### Step 3 — Validate Logs, Build CSV & Generate Graph

Still inside the `4 vCPU` Ubuntu VM, run:

```bash
# 1. Verify all 3 env_cpu*.txt and 12 cpu*_thr*.txt files (checks spread%, ratios & checksums)
python3 member3/verify_raw_data.py

# 2. Populate results_template.csv with exact medians and S(p, t) = T(p, 1) / T(p, t)
python3 member2/build_csv.py \
  --logs member3/raw_data \
  --n 1536 \
  --expected-checksum b93dafc2091a2325 \
  --out results_template.csv

# 3. Cross-check CSV invariants and generate performance.png
python3 plot_results.py results_template.csv --size 1536 --output performance.png
```

---

### Step 4 — Live Classroom Demo Commands

Keep the VM booted at **4 vCPUs** before your group is called up, then run:

```bash
# Show guest vCPU count (nproc) and CPU topology (lscpu)
bash member3/demo_live.sh env

# Verify non-divisible correctness (N=65: 1 thread vs 4 threads -> 09284bcb8d0d3932)
bash member3/demo_live.sh check

# Run any instructor-requested configuration (pauses so you state your prediction FIRST!)
bash member3/demo_live.sh run 1536 4
bash member3/demo_live.sh run 1536 8
```

---

## Troubleshooting & Common Pitfalls

| Symptom | Cause | Fix |
| :--- | :--- | :--- |
| `bash: $'\r': command not found` | Repo cloned on Windows with CRLF line endings and shared into Ubuntu | Run `git config core.autocrlf input` inside Ubuntu or convert scripts with `sed -i 's/\r$//' member2/*.sh member3/*.sh`. |
| `nproc` still shows old vCPU count | VM was **Suspended** instead of powered off before editing vCPUs | Resume VM, run `sudo poweroff`, adjust vCPU count, and cold-boot. |
| `verify_raw_data.py` warns `spread% > 15%` | Host thermal throttling, battery saver, or background browser/IDE spike | Plug laptop into AC power, close heavy host apps, wait 30s after boot, and re-run `bash member3/run_vcpu_bench.sh 1536` for that vCPU boot. |
| `No module named 'matplotlib'` | System Python lacks `matplotlib` | Run `sudo apt install -y python3-matplotlib` (Ubuntu) or `pip install matplotlib`. |

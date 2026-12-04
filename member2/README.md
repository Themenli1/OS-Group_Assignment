# Lab 4 — Member 2 verification and CSV automation

Run the commands below from the repository root on Ubuntu. The C program builds with the root `Makefile`. The CSV tool and its tests use Python 3.8 or later and the standard library.

## 1. Check correctness before timing

```bash
bash member2/test_correctness.sh correctness.log
```

The script forces a rebuild, checks compiler warnings, records SHA-256 for source, Makefile and binary, then tests 11 valid configurations and three invalid inputs. The default output is `correctness.log` in the current directory. Every matrix-multiplication run has a 120-second timeout. A failed build, warning, bad exit code or checksum mismatch makes the script exit with an error.

| Matrix size | Computing threads | Checksum reference |
| ---: | --- | --- |
| 65 | 1, 2, 3, 4, 7, 32 | `09284bcb8d0d3932` |
| 1536 | 1, 8 | `b93dafc2091a2325` |
| 8 | 1, 8 | Checksum from `./matmul 8 1` |
| 1 | 1 | Successful execution and one well-formed checksum |

The invalid inputs are `0 1`, `65 0` and `8 9`. Each must exit with status 1 and print the usage diagnostic. For a new benchmark size, obtain the checksum from `./matmul N 1` with the same matrix inputs and kernel.

## 2. Use the existing Member 3 capture

The `member3` branch contains the Ubuntu VM runner at `member3/run_vcpu_bench.sh` and the captured logs at `member3/raw_data`. The existing dataset has `N=1536` and all 36 trials. Check out its files in a separate worktree from this repository root:

```bash
git fetch origin member3
git worktree add --detach ../os-lab4-member3 FETCH_HEAD
python3 ../os-lab4-member3/member3/verify_raw_data.py
```

For a new dataset, Member 3 can run `bash member3/run_vcpu_bench.sh 1536` on the benchmark VM with 1, then 2, then 4 vCPUs, setting the vCPU count between boots. Use the same VM and binary for all three boots. The runner and logs are on [member3](https://github.com/Themenli1/OS-Group_Assignment/tree/member3/member3).

## 3. Generate and check the CSV

```bash
python3 member2/test_build_csv.py -v
python3 member2/build_csv.py \
  --logs ../os-lab4-member3/member3/raw_data \
  --n 1536 \
  --expected-checksum b93dafc2091a2325 \
  --out results_member2.csv
```

`build_csv.py` requires the 12 `cpuP_thrT.txt` files and three ordered `=== trial N ===` blocks per file. It checks the recorded matrix size, thread count, checksum and metric values. Output uses the header in the root `results_template.csv`, retains the three original elapsed measurements, and calculates each median independently. Speedup is the one-thread median elapsed time divided by the row's median elapsed time for the same vCPU count. The output is replaced only after all inputs pass validation.

For example, the recorded 4-vCPU, 4-thread trials give a median elapsed time of `0.289207` seconds, and the 4-vCPU, 1-thread baseline is `1.122919` seconds, giving speedup `3.882752`. Compare the output against the checked-in [Member 4 CSV](https://github.com/Themenli1/OS-Group_Assignment/blob/member4/results_template.csv).

# Hướng dẫn thực thi cho Member 3 — VM & Benchmark Execution Lead

> [!IMPORTANT]
> **Nguyên tắc sống còn (15 điểm):** Toàn bộ 12 cấu hình (`{1, 2, 4} vCPUs × {1, 2, 4, 8} threads`, mỗi cấu hình 3 lần = 36 runs) **bắt buộc phải chạy trên DUY NHẤT 1 máy host và 1 Ubuntu VM cố định**. Tuyệt đối không chia cấu hình sang laptop khác, không đổi RAM hoặc các thiết lập VM khác giữa các lượt đo.

---

## 1. Tổng quan vai trò & Deliverables của Member 3

Theo [team_plan.md](file:///C:/Users/PC/Desktop/OS-Group_Assignment-main/team_plan.md), anh (**Member 3**) phụ trách hạ tầng VM, hiệu chuẩn kích thước ma trận `N`, chạy thu thập toàn bộ dữ liệu thô trên cả 3 mức vCPU và cùng Member 2 trình bày phần Live Demo (`2:30 – 5:00`).

**Bộ deliverables anh cần bàn giao trong `member3/raw_data/` (tổng cộng 17 file):**
1. `calibration.txt` — Log kiểm tra compiler (0 warning), Gate 1 checksum, và kết quả chốt kích thước `N`.
2. `host_specs.txt` — Thông số máy host Windows & cấu hình VM tại thời điểm đo.
3. `env_cpu1.txt`, `env_cpu2.txt`, `env_cpu4.txt` — Thông tin `nproc`, `lscpu`, `free -h`, `uptime`, `gcc --version`, `sha256sum` của từng lượt boot.
4. **12 file kết quả đo thô (3 trials/file):**
   - `cpu1_thr1.txt`, `cpu1_thr2.txt`, `cpu1_thr4.txt`, `cpu1_thr8.txt`
   - `cpu2_thr1.txt`, `cpu2_thr2.txt`, `cpu2_thr4.txt`, `cpu2_thr8.txt`
   - `cpu4_thr1.txt`, `cpu4_thr2.txt`, `cpu4_thr4.txt`, `cpu4_thr8.txt`

---

## 2. Hồ sơ máy Host & Ubuntu VM hiện tại

Qua kiểm tra thực tế trên máy của anh:
- **CPU Host:** `Intel(R) Core(TM) i7-14650HX` (16 Cores / 24 Logical Processors) — đủ mạnh để cấp tối đa 4 vCPUs ổn định.
- **RAM Host:** `15.78 GB` (trước khi mở VM cần dọn RAM trống ít nhất `~8 GB` vì VM đang cấp `6144 MB = 6 GB`).
- **VMware Workstation VM:** [OS.vmx](file:///D:/Nguyen%20Hoang%20Son/Documents/Virtual%20Machines/OS/OS.vmx)
  - `displayName = "OS"`
  - Guest OS: `Ubuntu 26.04.1 LTS` (`kernelVersion='7.0.0-44-generic'`)
  - RAM cố định: `memsize = "6144"` (giữ nguyên xuyên suốt 3 lượt boot)
  - Hiện tại `numvcpus = "2"`, `cpuid.coresPerSocket = "1"`
- **Trạng thái mã nguồn:** [matmul.c](file:///C:/Users/PC/Desktop/OS-Group_Assignment-main/matmul.c) **đã hoàn thiện phần đa luồng (`pthread_create` / `pthread_join`) trong `run_work()`** (dòng 42–93). Không cần sửa `matmul.c` hay `Makefile`.
- **Lưu ý hiệu năng i7-14650HX:** CPU này xung nhịp đơn nhân rất cao, nên ở Phase 2 anh **phải chạy `calibrate_vm.sh` để kiểm tra `N=1536` với `THREADS=1`**. Nếu `elapsed_s < 0.50` giây, script sẽ tự động thử `N=2048`, `2560`, `3072` để chọn ra 1 giá trị `N` duy nhất (`>= 0.50s`, lý tưởng `1–3s`) rồi báo cho cả nhóm cùng chốt.

---

## 3. Checklist kiểm soát môi trường trước khi đo

Thực hiện **trên Windows Host** trước khi bật VM:
- [ ] **Cắm sạc nguồn AC** cho laptop (tránh tụt xung khi chạy pin).
- [ ] Chuyển Power Mode Windows sang **Best Performance** (Settings → System → Power & battery).
- [ ] Đóng hết ứng dụng ngốn CPU/RAM: Chrome/Edge (nhiều tab), Discord, IDE nặng, Docker Desktop, game, Windows Update. Kiểm tra Task Manager thấy RAM trống > 8 GB và CPU nền < 5%.
- [ ] Tắt chế độ Sleep / Screen off trong lúc đo.
- [ ] Ghi lại thông số host bằng PowerShell:
  ```powershell
  powershell -ExecutionPolicy Bypass -File .\member3\capture_host_info.ps1
  ```

---

## 4. Quy trình thực hiện 4 bước

### Bước 0: Copy project vào Ubuntu VM & cấp quyền thực thi
Copy toàn bộ thư mục `OS-Group_Assignment-main` vào trong Ubuntu VM (ví dụ `~/OS-Group_Assignment-main` qua Shared Folder, `scp`, hoặc kéo thả vào VMware — **nên copy vào ổ ext4 nội bộ như `~/OS-Group_Assignment-main` thay vì chạy trực tiếp trên `/mnt/hgfs` để tránh chậm I/O**).

Mở terminal trong Ubuntu VM:
```bash
cd ~/OS-Group_Assignment-main
chmod +x member3/*.sh
```

---

### Bước 1 (Phase 2): Hiệu chuẩn VM & Kiểm tra Gate 1

Chạy script kiểm tra compiler, Gate 1 checksum, và đo thời gian `N` chuẩn:
```bash
./member3/calibrate_vm.sh
```
*(Muốn test đủ cả `1536`, `2048`, `2560` để tham khảo thêm thì chạy `./member3/calibrate_vm.sh --all`)*

**Kiểm tra đầu ra:**
- Nếu báo thiếu `gcc` hoặc `make`: cài bằng `sudo apt update && sudo apt install -y build-essential` rồi chạy lại.
- Xác nhận dòng `[PASS] Build succeeded with 0 compiler warnings.`
- Xác nhận dòng `[PASS] All Gate 1 correctness & checksum checks passed!` (khớp `09284bcb8d0d3932` cho `N=65` và `b93dafc2091a2325` cho `N=1536`).
- Đọc dòng `Recommended locked MATRIX_SIZE for the whole team: N=<VALUE>` và **chốt cứng `N` này với Member 1, 2, 4, 5** (giả sử là `N_LOCKED`).

---

### Bước 2 (Phase 3): Chạy Benchmark 3 lượt Boot (`1 -> 2 -> 4` vCPUs)

> [!WARNING]
> Giữa các lượt đổi vCPU, **bắt buộc dùng `sudo poweroff`** (tắt hẳn máy ảo), **TUYỆT ĐỐI KHÔNG dùng Suspend** vì VM sẽ giữ trạng thái phần cứng cũ và có thể hỏng/khóa file `.vmx`.

#### Lượt 1: `1 vCPU`
1. Trên **Windows Host** (khi VM đang tắt hẳn):
   - Cách A (PowerShell): `powershell -ExecutionPolicy Bypass -File .\member3\switch_vcpu.ps1 -Vcpus 1` *(có thể thêm `-DryRun` để xem trước)*.
   - Cách B (VMware UI): VM → Settings → Processors → Number of processors = `1`, Number of cores per processor = `1` → OK. *(Giữ nguyên Memory = 6144 MB)*.
2. Bật Ubuntu VM, chờ 15–20 giây cho hệ thống ổn định, không mở thêm app GUI nặng trong VM.
3. Trong terminal Ubuntu:
   ```bash
   cd ~/OS-Group_Assignment-main
   ./member3/run_vcpu_bench.sh <N_LOCKED>
   ```
4. Đợi chạy xong 12 trials (`threads = 1, 2, 4, 8` × 3 lần), kiểm tra bảng tóm tắt in ra không có lỗi checksum, rồi tắt VM:
   ```bash
   sudo poweroff
   ```

#### Lượt 2: `2 vCPUs`
1. Trên **Windows Host** (sau khi VM đã tắt hẳn và biến mất cửa sổ lock):
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\member3\switch_vcpu.ps1 -Vcpus 2
   ```
2. Bật Ubuntu VM, mở terminal và chạy:
   ```bash
   cd ~/OS-Group_Assignment-main
   ./member3/run_vcpu_bench.sh <N_LOCKED>
   ```
3. Kiểm tra xong, tắt hẳn VM:
   ```bash
   sudo poweroff
   ```

#### Lượt 3: `4 vCPUs`
1. Trên **Windows Host**:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\member3\switch_vcpu.ps1 -Vcpus 4
   ```
2. Bật Ubuntu VM, mở terminal và chạy:
   ```bash
   cd ~/OS-Group_Assignment-main
   ./member3/run_vcpu_bench.sh <N_LOCKED>
   ```
*(Khuyên để VM ở mức `4 vCPUs` này luôn để chuẩn bị cho buổi Demo trên lớp nếu GV yêu cầu test đa luồng!)*

---

### Bước 3: Kiểm định toàn vẹn dữ liệu & Bàn giao

Ngay trong Ubuntu VM (hoặc sau khi copy `member3/raw_data/` về máy Windows):
```bash
python3 ./member3/verify_raw_data.py
```

Kiểm tra:
- Phải hiện `[PASS] All 3 env logs and 12 benchmark files (36 trials) passed validation.`
- Xem cột `spread%`: nếu cấu hình nào có `[WARN] ... > 15%`, cân nhắc boot đúng cấu hình vCPU đó và chạy lại `./member3/run_vcpu_bench.sh <N_LOCKED>` trong trạng thái host yên tĩnh hơn.
- Chạy lại `powershell -ExecutionPolicy Bypass -File .\member3\capture_host_info.ps1` trên Windows nếu chưa chạy.
- Gửi toàn bộ thư mục `member3/raw_data/` (17 file) cho **Member 2** (chạy `build_csv.py`) và **Member 4** (điền `results_template.csv` & vẽ đồ thị).

---

## 5. Xử lý sự cố thường gặp

| Triệu chứng | Nguyên nhân | Cách khắc phục |
| :--- | :--- | :--- |
| `gcc: command not found` hoặc `make: command not found` | Ubuntu mới cài chưa có bộ build C | Chạy `sudo apt update && sudo apt install -y build-essential` |
| `switch_vcpu.ps1` báo lỗi `*.lck` hoặc `VM is currently RUNNING/SUSPENDED` | VM chưa tắt hoàn toàn | Vào VM chạy `sudo poweroff`, đợi 5 giây rồi chạy lại script |
| `run_vcpu_bench.sh` báo `Detected nproc=2` dù vừa chỉnh thành `4` | Chỉnh nhầm thành `Suspend` hoặc chưa Save Settings | Power off VM hoàn toàn, kiểm tra lại `numvcpus` trong `OS.vmx` |
| `Permission denied` khi chạy `.sh` | Thiếu quyền `+x` hoặc chạy trên mount không hỗ trợ exec | Chạy `chmod +x member3/*.sh`; copy repo vào `~/` trên ổ ext4 |
| `verify_raw_data.py` cảnh báo `spread% > 15%` | Windows Update / antivirus / tab trình duyệt host chạy ngầm lúc đo | Đóng app nền trên Windows, cắm sạc, chạy lại riêng lượt vCPU đó |

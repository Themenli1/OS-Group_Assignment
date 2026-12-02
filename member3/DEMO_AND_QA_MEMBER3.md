# Kịch bản Live Demo (2:30 – 5:00) & Ôn tập Vấn đáp 40 điểm — Member 3

> [!TIP]
> **Mục tiêu kép:** Giảng viên chấm **40/100 điểm** vào khả năng hiểu mã nguồn và dự đoán hành vi thực nghiệm trực tiếp trên VM. Trước khi bấm Enter chạy bất kỳ lệnh nào trong Demo, **luôn nói ra dự đoán trước**, rồi mới đối chiếu kết quả thật.

---

## Phần 1: Kịch bản thao tác Live Demo (Khung 2:30 – 5:00)

**Chuẩn bị trước giờ bảo vệ:**
- Laptop cắm sạc AC, chế độ **Best Performance**, đóng app nền nặng.
- VM Ubuntu (`4 vCPUs`, `6144 MB RAM`) đã boot sẵn, terminal đang mở tại `~/OS-Group_Assignment-main`, đã `make` sạch không warning.

**Trình tự thực hiện trên máy chiếu (Member 3 gõ lệnh & đọc thông số VM, phối hợp với Member 2):**

1. **Chứng minh môi trường phần cứng ảo hóa (`~30s`):**
   ```bash
   ./member3/demo_live.sh env
   ```
   - *Lời nói mẫu:* "Đây là Ubuntu VM của nhóm em chạy trên VMware Workstation với `nproc = 4` vCPUs, toàn bộ 12 cấu hình thực nghiệm đều đo cố định trên duy nhất VM này."

2. **Kiểm tra tính đúng đắn trên kích thước không chia hết (`~45s`):**
   ```bash
   ./member3/demo_live.sh check
   ```
   - *Lời nói mẫu:* "Với `N = 65` và `4` threads (`65 % 4 = 1`), thread 0 xử lý `17` dòng `[0, 17)`, 3 thread còn lại mỗi thread `16` dòng. Checksum thu được `09284bcb8d0d3932`, khớp tuyệt đối với bản tuần tự 1 thread."

3. **Thử thách từ Giảng viên — Dự đoán tại chỗ trước khi chạy (`~1m15s`):**
   Khi giảng viên yêu cầu đổi `N` hoặc `THREADS` (ví dụ `./matmul <N> <T>`):
   ```bash
   ./member3/demo_live.sh run <N> <T>
   ```
   Script sẽ dừng ở dòng `--- HAY DU DOAN TRUOC ... ---` để anh **nêu dự đoán thành tiếng** theo mẫu 4 ý:
   1. **Checksum:** Không đổi (vì phân hoạch các hàng rời nhau `[first, last)` nên không race condition).
   2. **`elapsed_s` (wall-clock):** Giảm gần tỉ lệ với `min(T, p)` khi `T <= p`; không giảm thêm (hoặc chậm nhẹ) khi `T > p` (oversubscription).
   3. **`cpu_s` (process CPU time):** Trên `p = 4` vCPUs, nếu `T = 4` thì `cpu_s ≈ 3.5–4.0 × elapsed_s`; nếu `T = 1` thì `cpu_s ≈ 1.0 × elapsed_s`.
   4. **Context switches:** `voluntary_switches` tăng nhẹ khi chờ `pthread_join` / kết thúc thread; `involuntary_switches` tăng mạnh nhất khi `T > p` (ví dụ `T = 8` trên `4` vCPUs hoặc `T = 4` trên `1` vCPU) do hết time quantum bị Linux CFS preempt.

---

## Phần 2: Bảng tra cứu Dự đoán Tại chỗ (`vCPUs × Threads`)

Dùng để phản xạ nhanh trong 3 giây khi giảng viên hỏi bất kỳ cặp `(p, T)` nào:

| `vCPUs (p)` | `Threads (T)` | `elapsed_s` (so với `T=1`) | `cpu_s / elapsed_s` | `voluntary_switches` | `involuntary_switches` | Checksum |
| :---: | :---: | :--- | :--- | :--- | :--- | :--- |
| **1** | **1** | Baseline `T(1,1)` | `~1.00x` | Rất thấp (~0–5) | Thấp (chỉ ngắt nền) | Cố định |
| **1** | **2, 4, 8** | Không nhanh hơn (~bằng hoặc chậm hơn nhẹ) | `~1.00x` (chạy tuần tự luân phiên trên 1 vCPU) | Tăng nhẹ theo số thread | **Tăng mạnh** theo `T` (CFS chia time-slice trên 1 vCPU) | Cố định |
| **2** | **1** | `≈ T(1,1)` (1 thread chỉ dùng tối đa 1 vCPU) | `~1.00x` | Rất thấp | Thấp | Cố định |
| **2** | **2** | Giảm gần `2x` (`S ≈ 1.8–2.0`) | `~1.8–2.0x` | Thấp (tạo/join 2 threads) | Thấp–Trung bình | Cố định |
| **2** | **4, 8** | Giảm tương đương `T=2` (bão hòa ở 2 vCPUs) | `~1.9–2.0x` | Tăng nhẹ | **Tăng rõ** (4–8 threads tranh 2 vCPUs) | Cố định |
| **4** | **1** | `≈ T(1,1)` | `~1.00x` | Rất thấp | Thấp | Cố định |
| **4** | **2** | Giảm gần `2x` (`S ≈ 1.8–2.0`) | `~1.8–2.0x` | Thấp | Thấp | Cố định |
| **4** | **4** | Giảm mạnh nhất (`S ≈ 3.2–3.9` tùy cache/host) | `~3.4–4.0x` | Thấp | Thấp–Trung bình | Cố định |
| **4** | **8** | Tương đương `T=4` hoặc chậm hơn nhẹ | `~3.6–4.0x` | Tăng nhẹ | **Tăng rõ rệt** so với `T=4` | Cố định |

> [!WARNING]
> **Bẫy học thuật cần tránh khi giải thích `T=8` trên `4 vCPUs`:**
> - **Không được khẳng định `involuntary_switches` tăng là bằng chứng duy nhất gây chậm!** Context switches tăng chỉ cho thấy scheduler phải luân phiên nhiều thread hơn (tương quan), không tự chứng minh đó là nguyên nhân chính.
> - **Phải tách bạch dữ liệu đo trong Guest và yếu tố Host chưa đo trực tiếp:** Trong VM ta chỉ đo được `elapsed_s`, `cpu_s`, `ru_nvcsw`, `ru_nivcsw` của tiến trình guest. Các yếu tố như **SMT/Hyper-Threading**, **kiến trúc lai P-core/E-core trên i7-14650HX**, **tranh chấp L3 cache / băng thông bộ nhớ**, và **bộ lập lịch của Windows host** là các yếu tố phần cứng/hypervisor nền không được counter trong guest đo trực tiếp.

---

## Phần 3: Giải thích code `matmul.c` theo số dòng chính xác

Nếu giảng viên chỉ vào màn hình hỏi từng đoạn trong [matmul.c](file:///C:/Users/PC/Desktop/OS-Group_Assignment-main/matmul.c):

- **Dòng 14–19 (`problem_t`):** Gom kích thước `n`, con trỏ đọc-chỉ `a`, `bt` và con trỏ ghi kết quả `c`.
- **Dòng 22–33 (`multiply_rows`):** Nhân ma trận cho dải hàng `[first, last)`. Đọc `p->bt[j*n + k]` thay cho `B[k][j]` vì `B` đã được chuyển vị (`bt[j*n+i]` ở dòng 145) giúp truy cập bộ nhớ liên tiếp theo hàng (**row-major spatial locality**), giảm cache miss.
- **Dòng 42–53 (`worker_arg_t`, `worker_fn`):** Mỗi thread nhận đúng 1 phần tử `args[i]` riêng chứa `(p, first, last)`, gọi `multiply_rows(w->p, w->first, w->last)` rồi trả `NULL`.
- **Dòng 55–60 (Nhánh `workers == 1`):** Chạy thẳng `multiply_rows(p, 0, p->n)` trên main thread, không cấp phát/tạo `pthread` — giữ nguyên baseline tuần tự.
- **Dòng 68–78 (Chia hàng không chia hết):**
  - `base = p->n / workers`, `rem = p->n % workers`.
  - Dòng 74: `rows = base + (i < rem ? 1 : 0)`.
  - Ví dụ `N = 65, workers = 4`: `base = 16, rem = 1` → Thread 0 tính `17` hàng `[0, 17)`, Thread 1 `[17, 33)`, Thread 2 `[33, 49)`, Thread 3 `[49, 65)`. Tổng = 65 hàng, **hoàn toàn rời nhau (disjoint)** nên không cần mutex khi ghi `p->c[i*n + j]`.
- **Dòng 79–89 (Tạo & Thu hồi thread an toàn):** Đếm `created++` sau mỗi `pthread_create` thành công. Nếu tạo lỗi ở giữa vòng lặp, `break` và vòng `for` thứ 2 vẫn `pthread_join` đúng `0 .. created-1` thread đã tạo trước khi `free(threads); free(args);` (dòng 90–91).
- **Dòng 112–120 (`checksum`):** Thuật toán hash FNV-1a 64-bit duyệt toàn bộ `c[0 .. n*n-1]`, đảm bảo chỉ cần sai 1 phần tử hoặc 1 hàng chưa kịp tính là checksum đổi ngay.
- **Dòng 152–172 (Đo lường):**
  - `CLOCK_MONOTONIC` (`wall0 -> wall1`): Thời gian thực (wall-clock `elapsed_s`), đơn điệu, không bị nhảy nếu đồng hồ hệ thống đổi.
  - `CLOCK_PROCESS_CPUTIME_ID` (`cpu0 -> cpu1`): Tổng CPU time mà **tất cả các thread trong process** tiêu thụ cộng lại (`cpu_s`).
  - `getrusage(RUSAGE_SELF, ...)`: Đọc `ru_nvcsw` (`voluntary_switches`) và `ru_nivcsw` (`involuntary_switches`) cho toàn tiến trình trong pha tính toán (bao gồm `pthread_create` và `pthread_join`, loại trừ phần khởi tạo ma trận và tính `checksum`).

---

## Phần 4: 10 câu hỏi Vấn đáp cá nhân trọng tâm (40 điểm)

1. **Tại sao phải giữ tất cả 12 cấu hình trên cùng 1 máy host và 1 VM cố định?**
   → Vì phần cứng host (IPC, xung nhịp, kích thước cache, băng thông RAM) khác nhau giữa các laptop. Nếu chia máy đo thì `T(1,1)` và `T(4,4)` không còn cùng mẫu quy chiếu, làm sai lệch hoàn toàn Speedup $S(p,t) = T(p,1)/T(p,t)$.
2. **Tại sao không dùng `Suspend` khi đổi vCPU giữa 1, 2, 4?**
   → `Suspend` lưu trạng thái bộ nhớ và cấu hình CPU ảo hiện tại ra đĩa; VMware không cho đổi `numvcpus` an toàn trên VM đang suspended, phải `poweroff` hẳn để kernel Ubuntu boot lại và nhận đúng số vCPU (`nproc`) mới.
3. **Tại sao chọn `N` sao cho `1 thread` chạy tối thiểu `>= 0.5s`?**
   → Nếu quá nhanh (vài mili-giây), sai số khởi tạo thread (`pthread_create`/`pthread_join`), nhiễu timer và dao động từ host sẽ chiếm tỷ trọng lớn, khiến Speedup bị méo.
4. **Tại sao dùng giá trị trung vị (median) của 3 lần chạy thay vì trung bình (mean)?**
   → Median chống nhiễu ngoại lai (outlier) tốt hơn nếu có 1 lần chạy bị hệ điều hành host hoặc tiến trình nền xen ngang làm tăng vọt thời gian.
5. **Tại sao không cần `pthread_mutex_t` trong `multiply_rows()`?**
   → Ma trận `a` và `bt` chỉ đọc (`const`), còn ma trận kết quả `c` được phân hoạch theo các khoảng hàng `[first, last)` rời nhau hoàn toàn giữa các thread — không có ghi đè hay chia sẻ ô nhớ ghi.
6. **Chuyện gì xảy ra nếu chỉ truyền 1 biến `worker_arg_t arg;` dùng chung và ghi đè trong vòng lặp `for` khi gọi `pthread_create`?**
   → Lỗi **data race**: thread con có thể đọc `arg.first`/`arg.last` sau khi main thread đã ghi đè cho vòng lặp `i+1`. Do đó ở dòng 62 và 75–79 ta cấp phát mảng `args[workers]` để mỗi thread sở hữu `&args[i]` riêng.
7. **Giải thích tại sao `cpu_s > elapsed_s` khi chạy 4 threads trên 4 vCPUs, nhưng `cpu_s ≈ elapsed_s` trên 1 vCPU?**
   → `CLOCK_PROCESS_CPUTIME_ID` cộng dồn thời gian chạy trên mọi CPU của tất cả các thread trong process. Trên 4 vCPUs, 4 thread chạy đồng thời trong 1 giây wall-clock sẽ tích lũy gần 4 giây CPU time. Trên 1 vCPU, tại mỗi thời điểm chỉ có tối đa 1 thread chạy được trên CPU đó nên tổng CPU time $\le$ wall-clock time.
8. **Phân biệt `voluntary_switches` (`ru_nvcsw`) và `involuntary_switches` (`ru_nivcsw`)?**
   → `voluntary`: thread tự nhường CPU vì chờ sự kiện/đồng bộ (như `pthread_join`, sleep, I/O). `involuntary`: thread đang muốn chạy (runnable) nhưng bị kernel thu hồi CPU (preempt) do hết time-slice hoặc có thread ưu tiên cao hơn thức dậy.
9. **Tại sao `1 thread` trên `4 vCPUs` chạy gần như không nhanh hơn `1 thread` trên `1 vCPU`?**
   → Chương trình chỉ có 1 luồng tính toán duy nhất, nên tại mọi thời điểm chỉ dùng được tối đa 1 lõi ảo; 3 vCPU còn lại nhàn rỗi đối với bài toán này.
10. **Khi chạy `8 threads` trên `4 vCPUs`, nếu thấy chậm hơn `4 threads` thì có kết luận ngay do context switches không?**
    → **Không.** `involuntary_switches` tăng là dấu hiệu oversubscription (8 runnable threads tranh 4 vCPUs), nhưng nguyên nhân làm chậm thực tế còn có thể đến từ tranh chấp cache (cache thrashing), băng thông bộ nhớ, chi phí tạo/join thêm thread, hoặc lập lịch trên host (SMT / P-core vs E-core) mà các bộ đếm của guest không tách riêng được.

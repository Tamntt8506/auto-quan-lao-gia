# TLQLG Cloud — Hệ Thống Điều Khiển & Tự Động Hóa Ta Là Quan Lão Gia 24/7

Hệ thống **TLQLG Cloud** gồm 2 phần phối hợp chặt chẽ:
1. **TLQLG Cloud Server & Dark Mode Web Dashboard** (thư mục này): quản lý nhiều người dùng, chia nhóm tài khoản chăm sóc (**kế thừa cấu hình 3 tầng**: `Cài riêng từng acc > Cài riêng nhóm > Nhiệm vụ mặc định`), lịch chạy theo chu kỳ (reset `00:06` giờ Việt Nam, khung Giờ Vàng Boss), Dò Kinh Thành, Nhật ký chi tiết từng bước (`✓ / • / ✕`), 6 công cụ Tra cứu & Tính toán, và hàng đợi lệnh cho Cloud Phone.
2. **App Android TLQLG v1.0.68+** (cài trên **Cloud Phone** như LDCloud / Redfinger / UGPhone hoặc điện thoại phụ): tự động kết nối về `TLQLG Cloud Server` qua `Runner Token`, đồng bộ danh sách tài khoản + cấu hình 3 tầng, nhận lệnh chạy/dừng/dò Kinh Thành, và đẩy tiến độ + log chi tiết về Web Dashboard theo thời gian thực.

> **Cam kết bảo mật:** TLQLG Cloud **KHÔNG** lưu mật khẩu game và **KHÔNG** can thiệp gói tin máy chủ game. Khi nhập tệp Excel/text 4 cột, cột mật khẩu luôn tự động bị bỏ qua.

---

## 1. Chạy nhanh trên máy tính Windows (Local)

Nhấn đúp vào tệp `start_tlqlg_cloud.bat`, hoặc chạy trong PowerShell:

```powershell
cd C:\Users\ADMIN\teamwork_projects\tlqlg_cloud
& "C:\src\flutter\bin\dart.bat" run bin/server.dart --host=0.0.0.0 --port=8787
```

Sau đó mở trình duyệt tại: **http://localhost:8787**
- Tài khoản Quản trị mặc định: `admin@tlqlg.local` / `admin123456` (nên đổi mật khẩu ngay trong mục **Đổi mật khẩu**).

---

## 2. Triển khai 24/7 trên VPS (Docker — không cần mở máy tính)

Trên VPS Ubuntu/Debian (1 vCPU, 512MB–1GB RAM là đủ chạy mượt):

```bash
# Cài Docker & Docker Compose (nếu chưa có)
curl -fsSL https://get.docker.com | sh

# Copy thư mục tlqlg_cloud lên VPS rồi chạy:
cd tlqlg_cloud
docker compose up -d --build
```

Mở cổng `8787` (hoặc cấu hình Nginx + HTTPS/SSL trỏ về `127.0.0.1:8787`), sau đó bạn có thể truy cập bảng điều khiển bằng **điện thoại hoặc máy tính ở bất cứ đâu**.
Dữ liệu tài khoản, nhóm, cấu hình và log được lưu bền vững tại `./data/tlqlg_cloud.json`.

---

## 3. Ghép nối Cloud Phone (LDCloud / Redfinger / UGPhone) với TLQLG Cloud

1. Trên Web Dashboard `TLQLG Cloud`, mở tab **Thiết bị Runner** -> nhấn **+ Tạo Runner Token** -> đặt tên (ví dụ: `LDCloud S552 #1`) -> nhấn **Copy Token**.
2. Trên Cloud Phone Android:
   - Cài đặt game **Ta Là Quan Lão Gia** và đăng nhập sẵn các tài khoản/server cần chăm.
   - Cài đặt **TLQLG v1.0.68 APK** (`TLQLG-v1.0.68-arm64.apk` hoặc `-armv7.apk`).
   - Bật quyền **Trợ năng (Accessibility)** và **Hiển thị trên ứng dụng khác (Overlay)** cho TLQLG.
   - Mở tab **Cài đặt** trong app TLQLG -> mục **Kết nối TLQLG Cloud (Cloud Phone / Remote)**:
     - Nhập **URL máy chủ Cloud** (ví dụ `http://IP_VPS:8787` hoặc `https://tenmien.com`).
     - Dán **Runner Token** vừa tạo.
     - Bật **Tự động kết nối Runner** -> nhấn **Lưu & Kiểm tra kết nối**.
3. Quay lại Web Dashboard: thiết bị sẽ chuyển sang trạng thái **Trực tuyến (xanh lá)** và tự động nhận lệnh chạy theo nhóm, chạy ngay, hoặc dò Kinh Thành 24/7.

---

## 4. Chạy bộ kiểm thử tự động

```powershell
cd C:\Users\ADMIN\teamwork_projects\tlqlg_cloud
& "C:\src\flutter\bin\dart.bat" analyze
& "C:\src\flutter\bin\dart.bat" run test/tlqlg_cloud_test.dart
```

# Hướng dẫn triển khai TLQLG Cloud Free (Ẩn màn hình, chạy song song 5 máy, 0đ)

Hệ thống **TLQLG Cloud Free** cho phép bạn và nhóm bạn treo game *Ta Là Quan Lão Gia* 24/7 **hoàn toàn miễn phí (0đ)**, chạy song song tối đa **5 máy Android ReDroid ẩn màn hình**, điều khiển trực tiếp từ điện thoại qua HTTPS và **tuyệt đối không ai lưu mật khẩu game của nhau**.

---

## Kiến trúc hệ thống

- **`tlqlg-cloud` (cổng nội bộ `8787`)**: Web Dashboard + Scheduler tự chạy chu kỳ, giờ vàng Boss, khóa chặt acc theo từng máy (`strictRunnerBinding`).
- **`android-runner-1` → `android-runner-5`**: 5 container Android 12 headless (`720x1600`, `320dpi`, `10fps`, `gpu_mode=guest`). Cổng ADB `5555..5559` **chỉ bind nội bộ `127.0.0.1` & mạng Docker**, tuyệt đối không mở ra Internet.
- **`ws-scrcpy` (cổng nội bộ `8000`)**: Xem & chạm trực tiếp màn hình 5 máy Android ngay trên trình duyệt điện thoại để mỗi người tự gõ pass đăng nhập game 1 lần duy nhất.
- **`cloudflared`**: Tạo đường hầm HTTPS an toàn ra Internet mà **không phải mở bất kỳ port nào trên VPS hay Router nhà**.

---

## Cách 1: Triển khai trên Oracle Cloud Always Free (0đ trọn đời — Khuyên dùng)

Oracle Cloud tặng miễn phí vĩnh viễn máy ảo **ARM64 Ampere A1: 4 OCPU + 24GB RAM + 200GB ổ cứng** — dư sức chạy mượt **5 container Android song song 24/7**.

### Bước 1: Tạo VM miễn phí trên Oracle Cloud
1. Đăng nhập [cloud.oracle.com](https://cloud.oracle.com) → **Compute → Instances → Create Instance**.
2. Chọn cấu hình:
   - **Image**: `Canonical Ubuntu 22.04` hoặc `Ubuntu 24.04` (kiến trúc ARM64 / aarch64).
   - **Shape**: `VM.Standard.A1.Flex` → chỉnh **4 OCPUs** và **24 GB RAM** (có nhãn *Always Free-eligible*).
   - **Boot Volume**: nâng lên `100 GB` hoặc `200 GB` (vẫn miễn phí trong hạn mức 200GB).
3. Tải SSH Key về máy và bấm **Create**.
4. **Không cần mở port 5555 hay 8787** trên Firewall/Security List nếu dùng Cloudflare Tunnel!

### Bước 2: Copy mã nguồn & APK game lên VPS
```bash
# Kết nối SSH vào VPS Oracle
ssh -i <ssh_key> ubuntu@<IP_VPS>

# Copy thư mục tlqlg_cloud lên VPS (hoặc git clone), rồi đi vào thư mục:
cd ~/tlqlg_cloud
mkdir -p apks
```
- Chép file APK game **Ta Là Quan Lão Gia** (`com.szckhd.jwgly.azvn`) vào `./apks/game_tlqlg.apk`.
- *Riêng APK **TLQLG** sẽ được script tự tải bản mới nhất từ GitHub `codex-apk/latest.json`, không cần tải tay!*

### Bước 3: Cấu hình Cloudflare Tunnel (0đ, HTTPS cố định)
1. Vào [one.dash.cloudflare.com](https://one.dash.cloudflare.com) → **Networks → Tunnels → Create a tunnel (Cloudflared)**.
2. Copy `CLOUDFLARE_TUNNEL_TOKEN`.
3. Thêm 2 **Public Hostname**:
   - `cloud.tenmien.com` → `HTTP` → `tlqlg-cloud:8787`
   - `screen.tenmien.com` → `HTTP` → `ws-scrcpy:8000` *(khuyên bật Cloudflare Access / OTP Email bảo vệ link này!)*
4. Tạo file `.env` trong `~/tlqlg_cloud/`:
   ```env
   REDROID_IMAGE=redroid/redroid:12.0.0-latest
   RUNNER_COUNT=5
   TLQLG_BIND_IP=127.0.0.1
   WS_SCRCPY_BIND_IP=127.0.0.1
   TLQLG_WS_SCRCPY_URL=https://screen.tenmien.com
   CLOUDFLARE_TUNNEL_TOKEN=eyJhIjoi...DAN_TOKEN_CUA_BAN...
   ```
   *(Không có tên miền riêng? Bỏ dòng `CLOUDFLARE_TUNNEL_TOKEN`, thêm `USE_QUICK_TUNNEL=1` để dùng link miễn phí `*.trycloudflare.com`!)*

### Bước 4: Chạy 1 lệnh cài đặt toàn bộ
```bash
chmod +x deploy_redroid_vps.sh
sudo ./deploy_redroid_vps.sh
```
Script sẽ tự động:
1. Nạp kernel module `binder_linux` (và tự nạp lại khi reboot).
2. Cài Docker, tải APK TLQLG bản mới nhất từ GitHub.
3. Khởi chạy `tlqlg-cloud`, 5 máy `android-runner-1..5`, `ws-scrcpy` và `cloudflared`.
4. Chờ từng máy Android boot xong, cài đồng loạt APK game + TLQLG, bật sẵn `AutoAccessibilityService`, quyền Overlay/Thông báo, chống tắt màn hình/Doze cho cả game & app.
5. Cài cron tự động backup `./data/tlqlg_cloud.json` hằng ngày lúc 03:30 (lưu 14 bản tại `./data/backups/`).

---

## Cách 2: Home Cloud Linux (0đ, KHÔNG cần thẻ ngân hàng)

Tận dụng máy tính cũ, Mini PC (N100 / ThinkCentre / Dell Wyse), laptop hỏng màn hình hoặc Raspberry Pi 5 cài **Ubuntu Server 22.04/24.04** hoặc **Debian 12**.

1. Chuẩn bị tài nguyên khuyên dùng:
   - **8GB RAM**: chạy 2–3 máy Android (`RUNNER_COUNT=3`).
   - **16GB–24GB RAM**: chạy mượt 5 máy Android (`RUNNER_COUNT=5`).
2. Copy thư mục `tlqlg_cloud` + file APK game vào `./apks/`.
3. Tạo file `.env`:
   - Nếu chỉ điều khiển trong Wi-Fi nhà (hoặc có Cloudflare Tunnel để đi làm vẫn mở được bằng 4G/5G):
     ```env
     REDROID_IMAGE=redroid/redroid:12.0.0-latest
     RUNNER_COUNT=3
     TLQLG_BIND_IP=0.0.0.0
     WS_SCRCPY_BIND_IP=0.0.0.0
     # Bật 1 trong 2 dòng dưới để truy cập HTTPS từ bên ngoài bằng 4G/5G:
     # CLOUDFLARE_TUNNEL_TOKEN=eyJhIjoi...
     USE_QUICK_TUNNEL=1
     ```
4. Chạy triển khai:
   ```bash
   chmod +x deploy_redroid_vps.sh
   sudo ./deploy_redroid_vps.sh
   ```

---

## Quy trình 3 bước sử dụng hằng ngày (cho bạn & nhóm bạn)

1. **Đăng nhập Web Dashboard & tạo Runner Token**:
   - Mở `https://cloud.tenmien.com` (hoặc `http://IP_LAN:8787`) trên điện thoại.
   - Tài khoản Admin lần đầu: `admin@tlqlg.local` / `admin123456` → **đổi mật khẩu ngay** ở góc trên phải.
   - Bạn bè tự bấm **Đăng ký mới** để có không gian tài khoản tách biệt hoàn toàn.
   - Vào tab **📱 Thiết bị Runner** → tạo các máy (VD: `ReDroid #1` → `ReDroid #5`) → nhấn **Copy Token**.

2. **Tự đăng nhập game 1 lần duy nhất qua `ws-scrcpy` (0 lưu mật khẩu)**:
   - Ngay trong tab **📱 Thiết bị Runner**, bấm **📺 Mở màn hình đăng nhập game**.
   - Chọn đúng container (`android-runner-1:5555` … `android-runner-5:5555`) để xem màn hình trực tiếp trên trình duyệt.
   - Mở game *Ta Là Quan Lão Gia* → tự gõ tài khoản/mật khẩu đăng nhập 1 lần để game lưu phiên.
   - Mở app **TLQLG** trên container đó → vào **Cài đặt → Kết nối TLQLG Cloud** → dán URL server (`http://tlqlg-cloud:8787` dùng mạng nội bộ cực nhanh hoặc `https://cloud.tenmien.com`) + dán **Runner Token** → bật **Tự động kết nối Runner**.
   - Đóng tab màn hình `ws-scrcpy`: container vẫn chạy ngầm 24/7!

3. **Gán cố định máy Runner cho từng acc / nhóm (`strictRunnerBinding`)**:
   - Vào tab **Tài khoản game**:
     - Gán **Máy Runner phụ trách** ngay trên từng dòng tài khoản, hoặc chọn **Runner nhóm** trên thanh nhóm tab, hoặc tích nhiều acc rồi bấm **Gán Runner**.
   - Khi đã gán cố định (mặc định bật `strictRunnerBinding`), hệ thống **CHỈ đẩy acc đó cho đúng container đã đăng nhập sẵn**, tuyệt đối không tự đẩy nhầm sang container khác khi máy đó đang bảo trì/tắt.

---

## Lệnh vận hành & xử lý sự cố nhanh

```bash
# Xem trạng thái tất cả container
docker compose -f docker-compose.redroid.yml ps

# Đổi sang ảnh Android 64-bit thuần (nếu game/app chạy ARM64 thuần nhẹ RAM hơn)
REDROID_IMAGE=redroid/redroid:12.0.0_64only-latest sudo -E ./deploy_redroid_vps.sh

# Cập nhật APK TLQLG bản mới nhất từ GitHub cho cả 5 máy
FORCE_UPDATE_APK=1 sudo -E ./deploy_redroid_vps.sh

# Kết nối lại ADB trong ws-scrcpy nếu vừa restart container Android
for i in 1 2 3 4 5; do docker exec tlqlg-ws-scrcpy adb connect android-runner-$i:5555; done

# Xem link Quick Tunnel (nếu dùng USE_QUICK_TUNNEL=1)
docker logs tlqlg-cloudflared-quick 2>&1 | grep trycloudflare
docker logs tlqlg-cloudflared-screen-quick 2>&1 | grep trycloudflare

# Khôi phục dữ liệu từ bản backup hằng ngày
ls -lh ./data/backups/
cp ./data/backups/tlqlg_cloud_YYYYMMDD_HHMMSS.json ./data/tlqlg_cloud.json
docker restart tlqlg-cloud
```

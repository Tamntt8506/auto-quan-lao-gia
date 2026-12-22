#!/usr/bin/env bash
set -euo pipefail

echo "============================================================"
echo "  TLQLG Cloud + Cụm 3 máy Android ReDroid song song 24/7"
echo "============================================================"

# 1. Nạp kernel module binder cho ReDroid (Ubuntu/Debian)
if ! lsmod | grep -q binder_linux; then
  echo "[1/4] Cài đặt & nạp kernel module binder_linux..."
  apt-get update -qq
  apt-get install -y -qq linux-modules-extra-$(uname -r) android-tools-adb || true
  modprobe binder_linux devices="binder,hwbinder,vndbinder" || true
fi

# 2. Cài Docker nếu chưa có
if ! command -v docker >/dev/null 2>&1; then
  echo "[2/4] Cài đặt Docker..."
  curl -fsSL https://get.docker.com | sh
fi

# 3. Khởi động TLQLG Cloud Server + 3 máy Android song song
echo "[3/4] Khởi chạy TLQLG Cloud & 3 container ReDroid..."
mkdir -p data redroid-data/runner1 redroid-data/runner2 redroid-data/runner3
docker compose -f docker-compose.redroid.yml up -d --build

echo "[4/4] Đợi máy Android khởi động (20 giây)..."
sleep 20

# Nếu có sẵn file APK TLQLG & game trong thư mục ./apks/, tự động cài vào cả 3 máy
if [ -d "./apks" ]; then
  for port in 5555 5556 5557; do
    echo "-> Kết nối ADB 127.0.0.1:$port"
    adb connect 127.0.0.1:$port || true
    for apk in ./apks/*.apk; do
      [ -f "$apk" ] && adb -s 127.0.0.1:$port install -r "$apk" || true
    done
    # Bật sẵn Trợ năng TLQLG trên container ReDroid
    adb -s 127.0.0.1:$port shell settings put secure enabled_accessibility_services com.example.auto_quan/com.example.auto_quan.AutoAccessibilityService || true
    adb -s 127.0.0.1:$port shell settings put secure accessibility_enabled 1 || true
    adb -s 127.0.0.1:$port shell appops set com.example.auto_quan SYSTEM_ALERT_WINDOW allow || true
  done
fi

echo "============================================================"
echo " HOÀN TẤT!"
echo " - Web Dashboard miễn phí cho bạn bè: http://$(hostname -I | awk '{print $1}'):8787"
echo " - Tài khoản Quản trị mặc định: admin@tlqlg.local / admin123456"
echo " - Kết nối xem màn hình 3 máy Android bằng scrcpy qua SSH tunnel:"
echo "   ssh -L 5555:127.0.0.1:5555 -L 5556:127.0.0.1:5556 -L 5557:127.0.0.1:5557 root@IP_VPS"
echo "   scrcpy -s 127.0.0.1:5555   (đăng nhập game 1 lần & dán Runner Token)"
echo "============================================================"

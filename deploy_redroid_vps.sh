#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# TLQLG Cloud Free — Script triển khai tự động cụm Android ReDroid 24/7 (0đ)
# Hỗ trợ: Oracle Cloud Always Free (ARM64 4 OCPU / 24GB RAM) & Home Cloud Linux
# ==============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

# Cho phép đọc biến cấu hình từ file .env nếu có
if [ -f ".env" ]; then
  set -a
  # shellcheck disable=SC1091
  source ".env"
  set +a
fi

RUNNER_COUNT="${RUNNER_COUNT:-5}"
if ! [[ "$RUNNER_COUNT" =~ ^[1-5]$ ]]; then
  echo "  ⚠ RUNNER_COUNT phải nằm trong khoảng 1..5 (nhận được: '${RUNNER_COUNT}')."
  exit 1
fi
REDROID_IMAGE="${REDROID_IMAGE:-redroid/redroid:12.0.0-latest}"
TLQLG_MANIFEST_URL="${TLQLG_MANIFEST_URL:-https://raw.githubusercontent.com/Tamntt8506/auto-quan-lao-gia/codex-apk/latest.json}"
GAME_PKG="com.szckhd.jwgly.azvn"
AUTO_PKG="com.example.auto_quan"
AUTO_SERVICE="${AUTO_PKG}/${AUTO_PKG}.AutoAccessibilityService"
ARCH="$(uname -m)"
case "$ARCH" in
  aarch64|arm64)
    APK_ARCH_PREF="arm64"
    ARCH_NOTE="ARM64 native (tương thích trực tiếp APK ARM64 & ReDroid ARM64)"
    ;;
  armv7l|armhf)
    APK_ARCH_PREF="armv7"
    ARCH_NOTE="ARMv7 (chỉ dùng APK armeabi-v7a)"
    ;;
  x86_64|amd64)
    APK_ARCH_PREF="arm64"
    ARCH_NOTE="x86_64 (lưu ý: APK game ARM cần image ReDroid có libhoudini/ndk_translation để chạy ổn định)"
    ;;
  *)
    APK_ARCH_PREF="arm64"
    ARCH_NOTE="Kiến trúc ${ARCH} (kiểm tra lại tương thích ReDroid & APK)"
    ;;
esac

echo "============================================================"
echo "  TLQLG Cloud Free — Triển khai ${RUNNER_COUNT} máy Android ReDroid 24/7"
echo "  Kiến trúc CPU: ${ARCH} — ${ARCH_NOTE}"
echo "  Image: ${REDROID_IMAGE}"
echo "============================================================"

# 1. Kiểm tra & nạp kernel module binder_linux (bắt buộc cho ReDroid)
echo "[1/7] Kiểm tra kernel module binder_linux & công cụ hệ thống..."
if ! command -v curl >/dev/null 2>&1 || ! command -v adb >/dev/null 2>&1; then
  apt-get update -qq
  apt-get install -y -qq curl ca-certificates android-tools-adb python3 cron || true
fi

if [ ! -e /dev/binder ] && [ ! -e /dev/binderfs/binder-control ]; then
  if ! lsmod | grep -q binder_linux; then
    echo "  -> Chưa nạp binder_linux, tiến hành cài linux-modules-extra & modprobe..."
    apt-get update -qq
    apt-get install -y -qq "linux-modules-extra-$(uname -r)" || true
    modprobe binder_linux devices="binder,hwbinder,vndbinder" || true
    modprobe ashmem_linux || true
  fi
fi

# Tự nạp binder_linux sau mỗi lần reboot VPS/PC Linux
if [ -d /etc/modules-load.d ]; then
  echo "binder_linux" > /etc/modules-load.d/redroid-binder.conf
  echo 'options binder_linux devices="binder,hwbinder,vndbinder"' > /etc/modprobe.d/redroid-binder.conf
fi

if lsmod | grep -q binder_linux || [ -e /dev/binder ] || [ -d /dev/binderfs ]; then
  echo "  ✓ binder_linux đã sẵn sàng."
else
  echo "  ⚠ CẢNH BÁO: Không thấy binder_linux. Nếu đang dùng kernel cloud tùy chỉnh,"
  echo "    hãy cài gói linux-modules-extra-\$(uname -r) hoặc chuyển sang Ubuntu kernel chuẩn."
fi

# 2. Cài đặt Docker & Docker Compose plugin nếu chưa có
echo "[2/7] Kiểm tra Docker..."
if ! command -v docker >/dev/null 2>&1; then
  echo "  -> Đang cài Docker..."
  curl -fsSL https://get.docker.com | sh
  systemctl enable --now docker || true
fi

# 3. Chuẩn bị thư mục dữ liệu & tự tải APK TLQLG mới nhất từ GitHub codex-apk
echo "[3/7] Chuẩn bị thư mục & tải APK TLQLG bản mới nhất..."
mkdir -p data data/backups apks
for i in $(seq 1 "$RUNNER_COUNT"); do
  mkdir -p "redroid-data/runner${i}"
done

# Tự tải TLQLG APK từ latest.json nếu thư mục ./apks/ chưa có file TLQLG*.apk (hoặc FORCE_UPDATE_APK=1)
HAS_TLQLG_APK=0
for f in ./apks/*TLQLG*.apk ./apks/*auto_quan*.apk; do
  if [ -f "$f" ]; then
    HAS_TLQLG_APK=1
    break
  fi
done

if [ "$HAS_TLQLG_APK" -eq 0 ] || [ "${FORCE_UPDATE_APK:-0}" = "1" ]; then
  echo "  -> Đang kiểm tra bản TLQLG mới nhất tại ${TLQLG_MANIFEST_URL}..."
  MANIFEST_JSON="$(curl -fsSL --max-time 20 "$TLQLG_MANIFEST_URL" || true)"
  if [ -n "$MANIFEST_JSON" ]; then
    APK_URL="$(APK_ARCH_PREF="$APK_ARCH_PREF" python3 -c '
import json, os, sys
try:
    d = json.loads(sys.stdin.read())
    pref = os.environ.get("APK_ARCH_PREF", "arm64")
    if pref == "armv7":
        url = (d.get("armv7Url") or d.get("arm64Url") or "").strip()
    else:
        url = (d.get("arm64Url") or d.get("armv7Url") or "").strip()
    ver = (d.get("versionName") or "latest").strip()
    print(f"{ver}|{url}")
except Exception:
    print("|")
' <<< "$MANIFEST_JSON" 2>/dev/null || echo "|")"
    APK_VER="${APK_URL%%|*}"
    APK_DL="${APK_URL#*|}"
    if [ -n "$APK_DL" ]; then
      TARGET_APK="./apks/TLQLG-v${APK_VER}-latest.apk"
      echo "  -> Đang tải TLQLG v${APK_VER} từ GitHub..."
      if curl -fSL --max-time 180 -o "${TARGET_APK}.tmp" "$APK_DL"; then
        mv "${TARGET_APK}.tmp" "$TARGET_APK"
        echo "  ✓ Đã tải xong: ${TARGET_APK}"
      else
        rm -f "${TARGET_APK}.tmp"
        echo "  ⚠ Tải TLQLG APK thất bại, sẽ bỏ qua nếu chưa có file cục bộ."
      fi
    else
      echo "  ⚠ Không đọc được arm64Url từ latest.json."
    fi
  else
    echo "  ⚠ Không kết nối được GitHub để lấy latest.json (có thể đặt sẵn APK vào ./apks/)."
  fi
else
  echo "  ✓ Đã có sẵn file TLQLG APK cục bộ trong ./apks/ (đặt FORCE_UPDATE_APK=1 để tải bản mới)."
fi

# 4. Khởi động Docker Compose (tlqlg-cloud + android-runner-1..N + ws-scrcpy + cloudflared tùy chọn)
echo "[4/7] Khởi chạy cụm Docker Compose..."
COMPOSE_ARGS=(-f docker-compose.redroid.yml)
if [ -n "${CLOUDFLARE_TUNNEL_TOKEN:-}" ]; then
  echo "  -> Kích hoạt Cloudflare Named Tunnel (--profile tunnel)"
  COMPOSE_ARGS+=(--profile tunnel)
elif [ "${USE_QUICK_TUNNEL:-0}" = "1" ]; then
  echo "  -> Kích hoạt Cloudflare Quick Tunnel (--profile quick-tunnel, chỉ mở Web Dashboard)"
  COMPOSE_ARGS+=(--profile quick-tunnel)
  if [ "${USE_QUICK_SCREEN_UNSAFE:-0}" = "1" ]; then
    echo "  ⚠ CẢNH BÁO: Đang bật quick-screen-unsafe (ws-scrcpy không mật khẩu)!"
    COMPOSE_ARGS+=(--profile quick-screen-unsafe)
  fi
fi

SERVICES=(tlqlg-cloud ws-scrcpy)
ADB_CONNECT_LIST=""
for i in $(seq 1 "$RUNNER_COUNT"); do
  SERVICES+=("android-runner-${i}")
  if [ -n "$ADB_CONNECT_LIST" ]; then
    ADB_CONNECT_LIST="${ADB_CONNECT_LIST},android-runner-${i}:5555"
  else
    ADB_CONNECT_LIST="android-runner-${i}:5555"
  fi
done
if [ -n "${CLOUDFLARE_TUNNEL_TOKEN:-}" ]; then
  SERVICES+=(cloudflared)
elif [ "${USE_QUICK_TUNNEL:-0}" = "1" ]; then
  SERVICES+=(cloudflared-quick)
  if [ "${USE_QUICK_SCREEN_UNSAFE:-0}" = "1" ]; then
    SERVICES+=(cloudflared-screen-quick)
  fi
fi

REDROID_IMAGE="$REDROID_IMAGE" WS_SCRCPY_ADB_CONNECT="$ADB_CONNECT_LIST" \
  docker compose "${COMPOSE_ARGS[@]}" up -d --build "${SERVICES[@]}"

# 5. Tự chờ ADB từng container boot xong, cài APK + bật quyền + chống khóa màn hình
echo "[5/7] Chờ ${RUNNER_COUNT} container Android boot xong & cấu hình tự động..."

wait_for_android_boot() {
  local target="$1"
  local max_wait="${2:-90}"
  local elapsed=0
  while [ "$elapsed" -lt "$max_wait" ]; do
    adb connect "$target" >/dev/null 2>&1 || true
    local boot
    boot="$(adb -s "$target" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r\n' || true)"
    if [ "$boot" = "1" ]; then
      return 0
    fi
    sleep 3
    elapsed=$((elapsed + 3))
  done
  return 1
}

for i in $(seq 1 "$RUNNER_COUNT"); do
  port=$((5554 + i))
  target="127.0.0.1:${port}"
  echo "  -> Container #${i} (${target}): đang chờ Android khởi động..."
  if ! wait_for_android_boot "$target" 90; then
    echo "     ⚠ Quá thời gian chờ boot cho ${target}, tiếp tục thử cấu hình..."
  else
    echo "     ✓ ${target} đã boot hoàn tất."
  fi

  # Cài toàn bộ APK trong ./apks/ (game Ta Là Quan Lão Gia + App TLQLG)
  shopt -s nullglob
  for apk in ./apks/*.apk; do
    echo "     -> Cài đặt $(basename "$apk") vào ${target}..."
    adb -s "$target" install -r -g "$apk" >/dev/null 2>&1 || \
      adb -s "$target" install -r "$apk" || true
  done
  shopt -u nullglob

  # Bật sẵn AutoAccessibilityService & quyền Overlay & POST_NOTIFICATIONS
  echo "     -> Bật Trợ năng, Overlay, Thông báo & chống khóa màn hình..."
  adb -s "$target" shell settings put secure enabled_accessibility_services "$AUTO_SERVICE" || true
  adb -s "$target" shell settings put secure accessibility_enabled 1 || true
  adb -s "$target" shell appops set "$AUTO_PKG" SYSTEM_ALERT_WINDOW allow || true
  adb -s "$target" shell pm grant "$AUTO_PKG" android.permission.POST_NOTIFICATIONS >/dev/null 2>&1 || true
  adb -s "$target" shell appops set "$AUTO_PKG" POST_NOTIFICATIONS allow >/dev/null 2>&1 || true

  # Chống khóa màn hình / chống Doze / chống tiết kiệm pin (chạy nền 24/7 ổn định)
  adb -s "$target" shell svc power stayon true || true
  adb -s "$target" shell settings put system screen_off_timeout 2147483647 || true
  adb -s "$target" shell settings put secure lockscreen.disabled 1 || true
  adb -s "$target" shell wm dismiss-keyguard || true
  adb -s "$target" shell dumpsys deviceidle whitelist "+${AUTO_PKG}" >/dev/null 2>&1 || true
  adb -s "$target" shell dumpsys deviceidle whitelist "+${GAME_PKG}" >/dev/null 2>&1 || true
  adb -s "$target" shell cmd appops set "$AUTO_PKG" RUN_IN_BACKGROUND allow >/dev/null 2>&1 || true
  adb -s "$target" shell cmd appops set "$AUTO_PKG" RUN_ANY_IN_BACKGROUND allow >/dev/null 2>&1 || true
  adb -s "$target" shell cmd appops set "$GAME_PKG" RUN_IN_BACKGROUND allow >/dev/null 2>&1 || true
  adb -s "$target" shell cmd appops set "$GAME_PKG" RUN_ANY_IN_BACKGROUND allow >/dev/null 2>&1 || true
done

# 6. Kết nối ws-scrcpy nội bộ tới android-runner-1..N:5555
echo "[6/7] Kết nối ws-scrcpy tới ${RUNNER_COUNT} máy Android nội bộ..."
sleep 3
for i in $(seq 1 "$RUNNER_COUNT"); do
  docker exec tlqlg-ws-scrcpy adb connect "android-runner-${i}:5555" >/dev/null 2>&1 || true
done
echo "  ✓ ws-scrcpy đã nối nội bộ tới android-runner-1..${RUNNER_COUNT}:5555"

# 7. Thiết lập cron backup hằng ngày cho ./data/tlqlg_cloud.json (giữ 14 ngày)
echo "[7/7] Cài đặt cron backup tự động ./data/tlqlg_cloud.json lúc 03:30 hằng ngày..."
BACKUP_SCRIPT="${SCRIPT_DIR}/backup_tlqlg_data.sh"
cat > "$BACKUP_SCRIPT" <<EOF
#!/usr/bin/env bash
set -euo pipefail
mkdir -p "${SCRIPT_DIR}/data/backups"
if [ -f "${SCRIPT_DIR}/data/tlqlg_cloud.json" ]; then
  cp "${SCRIPT_DIR}/data/tlqlg_cloud.json" "${SCRIPT_DIR}/data/backups/tlqlg_cloud_\$(date +%Y%m%d_%H%M%S).json"
  find "${SCRIPT_DIR}/data/backups" -name "tlqlg_cloud_*.json" -mtime +14 -delete
fi
EOF
chmod +x "$BACKUP_SCRIPT"

CRON_LINE="30 3 * * * ${BACKUP_SCRIPT} >/dev/null 2>&1 # tlqlg-cloud-daily-backup"
if command -v crontab >/dev/null 2>&1; then
  ((crontab -l 2>/dev/null | grep -v "tlqlg-cloud-daily-backup" || true); echo "$CRON_LINE") | crontab -
  echo "  ✓ Đã đăng ký cron backup hằng ngày (lưu tại ./data/backups/)."
else
  echo "  ⚠ Không tìm thấy lệnh crontab; bạn có thể chạy tay ${BACKUP_SCRIPT}."
fi

LOCAL_IP="$(hostname -I 2>/dev/null | awk '{print $1}' || echo '127.0.0.1')"
echo "============================================================"
echo " HOÀN TẤT TRIỂN KHAI TLQLG CLOUD FREE!"
echo " - Số máy Android ReDroid song song: ${RUNNER_COUNT} (ADB nội bộ 127.0.0.1:5555..$((5554 + RUNNER_COUNT)))"
echo " - Web Dashboard nội bộ:  http://${LOCAL_IP}:${TLQLG_PORT:-8787}"
echo " - ws-scrcpy nội bộ:      http://${LOCAL_IP}:${WS_SCRCPY_PORT:-8000}"
echo " - Tài khoản Admin gốc:   admin@tlqlg.local / admin123456 (hãy đổi ngay!)"
if [ "${USE_QUICK_TUNNEL:-0}" = "1" ]; then
  echo " - Xem link HTTPS Quick Tunnel:"
  echo "     docker logs tlqlg-cloudflared-quick 2>&1 | grep trycloudflare"
  echo "     docker logs tlqlg-cloudflared-screen-quick 2>&1 | grep trycloudflare"
fi
echo " - Nhớ đặt file APK game Ta Là Quan Lão Gia (${GAME_PKG}) vào ./apks/ nếu chưa có,"
echo "   rồi chạy lại ./deploy_redroid_vps.sh để tự cài đồng loạt lên cả ${RUNNER_COUNT} máy."
echo "============================================================"

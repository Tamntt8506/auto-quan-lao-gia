import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'account_profile.dart';
import 'app_updater.dart';
import 'auto_scheduler.dart';
import 'calculators_page.dart';
import 'cloud_transport.dart';
import 'task_preset.dart';

/// Implement this interface with an authenticated transport before enabling remote commands.
abstract class RemoteTransport {
  Stream<RemoteSnapshot> watch();
  Future<void> command(String deviceId, String action);
}

class RemoteSnapshot {
  final String deviceId, name, status;
  final DateTime lastSeen;
  final List<String> progress;
  const RemoteSnapshot({
    required this.deviceId,
    required this.name,
    required this.status,
    required this.lastSeen,
    this.progress = const [],
  });
}

/// Wrap the existing home screen, preserving its profile editor and accessibility controls.
class AutoModeShell extends StatefulWidget {
  final Widget executor;
  final RemoteTransport? transport;
  const AutoModeShell({super.key, required this.executor, this.transport});
  @override
  State<AutoModeShell> createState() => _AutoModeShellState();
}

class _AutoModeShellState extends State<AutoModeShell> {
  static const _channel = MethodChannel('auto_quan/accessibility');

  String? mode;
  bool loaded = false;
  int tab = 0;
  final tasks = <String>[
    'Phủ trạch',
    'Binh khố',
    'Hoàng cung',
    'Lưu đày',
    'Thông thương',
    'Nhà lao',
    'Ngân hiệu',
    'Thăm hỏi',
    'Tàng Kinh Các',
    'Thư viện',
    'Thảo phạt',
    'Bảng xếp hạng',
    'Hòm thư',
    'Trưng thu quan phủ',
    'Tự ngồi phủ',
    'Tự ngồi quan/thư/thương',
    'Liên minh',
    'Nha môn',
    'Diễn võ',
    'Mỏ tài nguyên',
    'Boss Mông Cổ (12h-14h)',
    'Boss Cát Nhĩ Đan (20h-21h)',
    'Nhất kỵ đương thiên',
    'Phúc lợi',
    'NV Ngày & Thành tựu',
    'Thưởng sự kiện',
    'Ghép thư miễn phí',
  ];
  List<AccountProfile> profiles = [];
  AutoScheduler? scheduler;
  String? _logFilterUsername;
  bool loadingProgress = false;
  bool progressLoadFailed = false;
  bool busy = false;

  CloudConnectionConfig _cloudConfig = const CloudConnectionConfig();
  HttpCloudTransport? _cloudTransport;
  final _cloudUrlCtrl = TextEditingController();
  final _cloudTokenCtrl = TextEditingController();
  final _cloudDeviceCtrl = TextEditingController();
  final _runsPerDayCtrl = TextEditingController(text: '10');
  bool _cloudAutoConnect = false;
  bool _cloudTesting = false;
  String? _cloudStatusMessage;
  LocalAppInfo? _localAppInfo;
  AppUpdateRelease? _availableUpdate;
  bool _checkingUpdate = false;

  RemoteTransport? get _effectiveTransport =>
      widget.transport ?? _cloudTransport;

  @override
  void initState() {
    super.initState();
    restore();
  }

  @override
  void dispose() {
    _cloudUrlCtrl.dispose();
    _cloudTokenCtrl.dispose();
    _cloudDeviceCtrl.dispose();
    _runsPerDayCtrl.dispose();
    super.dispose();
  }

  Future<void> restore() async {
    final p = await SharedPreferences.getInstance();
    var savedMode = p.getString('auto_quan_mode');
    final cloudCfg = await CloudConnectionConfig.load();
    final activeCloudTransport =
        cloudCfg.isConfigured ? HttpCloudTransport(cloudCfg) : null;
    final hasTransport =
        widget.transport != null || activeCloudTransport != null;
    // When no RemoteTransport backend is configured, always launch directly into
    // executor mode so users (and friends installing the APK) are never trapped
    // on a dead "Chưa liên kết thiết bị" remote screen.
    if (!hasTransport && savedMode != 'executor') {
      savedMode = 'executor';
      await p.setString('auto_quan_mode', 'executor');
    }
    final savedScheduler = AutoScheduler();
    try {
      await savedScheduler.load();
    } catch (_) {}
    if (!mounted) return;
    _cloudUrlCtrl.text = cloudCfg.serverUrl;
    _cloudTokenCtrl.text = cloudCfg.runnerToken;
    _cloudDeviceCtrl.text = cloudCfg.deviceName;
    _runsPerDayCtrl.text = savedScheduler.globalRunsPerDay.toString();
    setState(() {
      _cloudConfig = cloudCfg;
      _cloudTransport = activeCloudTransport;
      _cloudAutoConnect = cloudCfg.autoConnect;
      mode = savedMode;
      scheduler = savedScheduler;
      loaded = true;
    });
    _checkUpdateSilently();
  }

  Future<void> _checkUpdateSilently() async {
    final res = await AppUpdater.checkForUpdate();
    if (!mounted || res == null) return;
    setState(() {
      _localAppInfo = res.local;
      _availableUpdate = res.hasUpdate ? res.remote : null;
    });
  }

  Future<void> _showUpdateDialog() async {
    if (_checkingUpdate) return;
    setState(() => _checkingUpdate = true);
    final res = await AppUpdater.checkForUpdate();
    if (!mounted) return;
    setState(() {
      _checkingUpdate = false;
      if (res != null) {
        _localAppInfo = res.local;
        _availableUpdate = res.hasUpdate ? res.remote : null;
      }
    });
    if (res == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Không kiểm tra được phiên bản mới (kiểm tra kết nối mạng).'),
        ),
      );
      return;
    }
    var downloading = false;
    double progress = 0;
    String? errorMsg;
    await showDialog<void>(
      context: context,
      barrierDismissible: !downloading,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: Text(
            res.hasUpdate
                ? 'Có bản mới TLQLG v${res.remote.versionName}'
                : 'TLQLG đã là bản mới nhất',
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Đang cài: v${res.local.versionName} (${res.local.abi})\n'
                'Mới nhất trên GitHub: v${res.remote.versionName}',
                style: const TextStyle(fontSize: 13),
              ),
              if (res.remote.notes.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  res.remote.notes,
                  style: const TextStyle(fontSize: 12.5, color: Color(0xFFCBD5E1)),
                ),
              ],
              if (res.hasUpdate) ...[
                const SizedBox(height: 10),
                const Text(
                  'Lưu ý: Sau khi cài đè bản mới, Android sẽ yêu cầu bật lại quyền Trợ năng (TLQLG) 1 lần.',
                  style: TextStyle(fontSize: 11.5, color: Color(0xFF94A3B8)),
                ),
              ],
              if (downloading) ...[
                const SizedBox(height: 12),
                LinearProgressIndicator(value: progress > 0 ? progress : null),
                const SizedBox(height: 6),
                Text(
                  'Đang tải APK (${res.local.abi}): ${(progress * 100).round()}%',
                  style: const TextStyle(fontSize: 12),
                ),
              ],
              if (errorMsg != null) ...[
                const SizedBox(height: 10),
                Text(
                  errorMsg!,
                  style: const TextStyle(fontSize: 12, color: Color(0xFFF87171)),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: downloading ? null : () => Navigator.pop(dialogCtx),
              child: const Text('Đóng'),
            ),
            if (res.hasUpdate)
              FilledButton.icon(
                onPressed: downloading
                    ? null
                    : () async {
                        setDlgState(() {
                          downloading = true;
                          progress = 0;
                          errorMsg = null;
                        });
                        final err = await AppUpdater.downloadAndInstall(
                          res.remote,
                          res.local,
                          onProgress: (p) {
                            if (ctx.mounted) {
                              setDlgState(() => progress = p);
                            }
                          },
                        );
                        if (!ctx.mounted) return;
                        setDlgState(() {
                          downloading = false;
                          errorMsg = err;
                        });
                        if (err == null && dialogCtx.mounted) {
                          Navigator.pop(dialogCtx);
                        }
                      },
                icon: const Icon(Icons.system_update, size: 18),
                label: const Text('Tải & Cài đặt ngay'),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _saveAndTestCloud({bool testNow = true}) async {
    final next = CloudConnectionConfig(
      serverUrl: _cloudUrlCtrl.text.trim(),
      runnerToken: _cloudTokenCtrl.text.trim(),
      deviceName: _cloudDeviceCtrl.text.trim().isEmpty
          ? 'Cloud Phone TLQLG'
          : _cloudDeviceCtrl.text.trim(),
      autoConnect: _cloudAutoConnect,
    );
    await next.save();
    final nextTransport = next.isConfigured ? HttpCloudTransport(next) : null;
    if (!mounted) return;
    setState(() {
      _cloudConfig = next;
      _cloudTransport = nextTransport;
      _cloudTesting = testNow && next.isConfigured;
      _cloudStatusMessage = next.isConfigured
          ? (testNow ? 'Đang kiểm tra kết nối tới TLQLG Cloud...' : 'Đã lưu cấu hình Cloud.')
          : 'Đã xóa cấu hình Cloud (chạy chế độ trực tiếp).';
    });
    if (!testNow || !next.isConfigured) return;
    if (next.isLoopbackUrl) {
      setState(() {
        _cloudTesting = false;
        _cloudStatusMessage =
            '✕ Trên điện thoại không dùng localhost được — hãy nhập IP LAN máy tính (VD: http://192.168.1.x:8787) hoặc IP VPS!';
      });
      return;
    }
    try {
      bool a11y = false;
      try {
        a11y = await _channel.invokeMethod<bool>('isAccessibilityEnabled') ?? false;
      } catch (_) {}
      final bridge = CloudRunnerBridge(next);
      final ok = await bridge.sendHeartbeat(
        status: 'Đã kết nối',
        accessibilityEnabled: a11y,
      );
      if (!mounted) return;
      setState(() {
        _cloudStatusMessage = ok
            ? '✓ Kết nối thành công tới ${next.normalizedBaseUrl}!'
            : '✕ Máy chủ từ chối kết nối (kiểm tra lại Runner Token).';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _cloudStatusMessage =
            '✕ Không kết nối được ($e). Kiểm tra cùng mạng Wi-Fi, IP máy chủ và Tường lửa cổng 8787.';
      });
    } finally {
      if (mounted) setState(() => _cloudTesting = false);
    }
  }

  Future<void> _syncFromCloudNow() async {
    if (!_cloudConfig.isConfigured) return;
    setState(() {
      _cloudTesting = true;
      _cloudStatusMessage = 'Đang đồng bộ danh sách tài khoản & cấu hình 3 tầng...';
    });
    try {
      final bridge = CloudRunnerBridge(_cloudConfig);
      final bundle = await bridge.syncFromCloud();
      final existing = await ProfileStorage.load();
      final merged = <AccountProfile>[...existing];
      var added = 0;
      for (final item in bundle.accounts) {
        final idx = merged.indexWhere(
          (p) =>
              p.username.toLowerCase() == item.profile.username.toLowerCase() &&
              p.server == item.profile.server,
        );
        if (idx >= 0) {
          merged[idx] = item.profile;
        } else {
          merged.add(item.profile);
          added++;
        }
      }
      await ProfileStorage.save(merged);
      final allGroups = {
        ...await ProfileStorage.loadGroups(),
        ...bundle.groups,
      }.toList();
      await ProfileStorage.saveGroups(allGroups);
      if (bundle.groupPresets.isNotEmpty) {
        final mergedGrpPresets = {
          ...await TaskPresetStorage.loadGroupPresets(),
          ...bundle.groupPresets,
        };
        await TaskPresetStorage.saveGroupPresets(mergedGrpPresets);
      }
      if (bundle.accountPresets.isNotEmpty) {
        final mergedAccPresets = {
          ...await TaskPresetStorage.loadAccountPresets(),
          ...bundle.accountPresets,
        };
        await TaskPresetStorage.saveAccountPresets(mergedAccPresets);
      }
      final sched = scheduler ?? AutoScheduler();
      await sched.load();
      CloudRunnerBridge.applyConfigToScheduler(bundle.defaultConfig, sched);
      await sched.save();
      cloudConfigRevision.value++;
      if (!mounted) return;
      setState(() {
        profiles = merged;
        scheduler = sched;
        _cloudStatusMessage =
            '✓ Đã đồng bộ ${bundle.accounts.length} tài khoản ($added mới) & ${bundle.groups.length} nhóm từ Cloud.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _cloudStatusMessage = '✕ Đồng bộ thất bại: $e';
      });
    } finally {
      if (mounted) setState(() => _cloudTesting = false);
    }
  }

  Future<void> choose(String value) async {
    if (_effectiveTransport == null && value == 'remote') return;
    final p = await SharedPreferences.getInstance();
    if (!await p.setString('auto_quan_mode', value)) return;
    if (!mounted) return;
    setState(() {
      mode = value;
      tab = 0;
    });
  }

  Future<void> refreshLocal() async {
    if (loadingProgress) return;
    setState(() {
      loadingProgress = true;
      progressLoadFailed = false;
    });
    try {
      final data = await ProfileStorage.load();
      final saved = AutoScheduler();
      await saved.load();
      if (!mounted) return;
      setState(() {
        profiles = data;
        scheduler = saved;
      });
    } catch (_) {
      if (mounted) setState(() => progressLoadFailed = true);
    } finally {
      if (mounted) setState(() => loadingProgress = false);
    }
  }

  Future<void> _updateConflictSettings({
    LoginConflictMode? conflictMode,
    int? waitMinutes,
  }) async {
    final current = scheduler ?? AutoScheduler();
    await current.load();
    if (conflictMode != null) current.loginConflictMode = conflictMode;
    if (waitMinutes != null) current.conflictWaitMinutes = waitMinutes;
    await current.save();
    cloudConfigRevision.value++;
    if (!mounted) return;
    setState(() => scheduler = current);
  }

  Future<void> _updateSchedule247({
    bool? enabled,
    int? runsPerDay,
    bool resetTimers = false,
  }) async {
    final current = scheduler ?? AutoScheduler();
    await current.load();
    if (enabled != null) current.autoScheduleEnabled = enabled;
    if (runsPerDay != null) {
      current.globalRunsPerDay = runsPerDay.clamp(1, 96);
      _runsPerDayCtrl.text = current.globalRunsPerDay.toString();
    }
    if (resetTimers) {
      await current.resetCycleTimers();
    } else {
      await current.save();
    }
    cloudConfigRevision.value++;
    if (!mounted) return;
    setState(() => scheduler = current);
  }

  Future<void> _invokeSystemSetting(String method) async {
    try {
      await _channel.invokeMethod(method);
    } catch (_) {}
  }

  String _formatTime(int ms) {
    if (ms <= 0) return '--:--';
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    final dd = dt.day.toString().padLeft(2, '0');
    final mm = dt.month.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    return '$dd/$mm $hh:$min';
  }

  void _showLogDetail(RunLogEntry log) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          '${log.username} (${log.serverCode})',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${_formatTime(log.timestampMs)} · ${log.status}',
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF94A3B8),
                  ),
                ),
                const Divider(),
                if (log.steps.isEmpty)
                  const Text('Không có bước chi tiết.')
                else
                  for (final step in log.steps)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            step.outcome == 'completed'
                                ? '✓ '
                                : step.outcome == 'noFreeAttempts'
                                    ? '• '
                                    : '✕ ',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: step.outcome == 'completed'
                                  ? const Color(0xFF10B981)
                                  : step.outcome == 'noFreeAttempts'
                                      ? const Color(0xFF94A3B8)
                                      : const Color(0xFFEF4444),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              '${step.task}'
                              '${step.confirmedAttempts > 0 ? ' (${step.confirmedAttempts} lượt)' : ''}'
                              '${step.outcome == 'noFreeAttempts' ? ' — Hết lượt / bỏ qua' : ''}'
                              '${step.outcome == 'duplicateLogin' ? ' — Đăng nhập trùng' : ''}'
                              '${step.outcome == 'uncertain' ? ' — Chưa xác nhận' : ''}'
                              '${step.note.isNotEmpty ? ' · ${step.note}' : ''}',
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                        ],
                      ),
                    ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Đóng'),
          ),
        ],
      ),
    );
  }

  Widget panel(Widget child) => Card(
        margin: const EdgeInsets.only(bottom: 12),
        child: Padding(padding: const EdgeInsets.all(14), child: child),
      );

  Widget settings() {
    final current = scheduler;
    final conflictMode =
        current?.loginConflictMode ?? LoginConflictMode.yieldPlayer;
    final waitMinutes = current?.conflictWaitMinutes ?? 60;
    final auto247 = current?.autoScheduleEnabled ?? false;
    final runsPerDay = current?.globalRunsPerDay ?? 10;

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        panel(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.schedule, color: Color(0xFF10B981), size: 20),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Lịch tự chạy 24/7 (Chia lượt theo ngày)',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Bật tự động lặp lịch 24/7'),
                subtitle: const Text(
                  'Tự quay lại chạy đúng chu kỳ trên Cloud Phone / máy treo 24/7',
                ),
                value: auto247,
                onChanged: (v) => _updateSchedule247(enabled: v),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  SizedBox(
                    width: 112,
                    child: TextField(
                      controller: _runsPerDayCtrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(
                        labelText: 'Số lượt / ngày',
                        hintText: '1 - 96',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: (val) {
                        final n = int.tryParse(val.trim());
                        if (n != null && n >= 1) {
                          _updateSchedule247(runsPerDay: n.clamp(1, 96));
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF131D33),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: const Color(0xFF10B981).withValues(alpha: 0.45),
                        ),
                      ),
                      child: Text(
                        '$runsPerDay lượt/ngày → mỗi ${AutoScheduler.formatInterval(runsPerDay)} quay lại chạy 1 lượt',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF10B981),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final preset in const [4, 6, 8, 10, 12, 24, 48])
                    ChoiceChip(
                      label: Text(
                        '$preset lượt (${AutoScheduler.intervalMinutesForRuns(preset)}p)',
                        style: const TextStyle(fontSize: 12),
                      ),
                      selected: runsPerDay == preset,
                      onSelected: (_) => _updateSchedule247(runsPerDay: preset),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              const Text(
                '• Reset số lượt hằng ngày lúc 00:06 giờ Việt Nam.\n'
                '• Nhóm hoặc acc có cài riêng số lượt/ngày sẽ tự chạy theo chu kỳ riêng của nhóm/acc đó.',
                style: TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
              ),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () async {
                    await _updateSchedule247(resetTimers: true);
                    if (!mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Đã đặt lại bộ đếm lượt 24/7 hôm nay.'),
                      ),
                    );
                  },
                  icon: const Icon(Icons.restart_alt, size: 17),
                  label: const Text('Đặt lại bộ đếm hôm nay'),
                ),
              ),
            ],
          ),
        ),
        panel(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.timer, color: Color(0xFFDDB66B), size: 20),
                  SizedBox(width: 8),
                  Text(
                    'Xử lý khi đăng nhập trùng',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              RadioListTile<LoginConflictMode>(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(LoginConflictMode.yieldPlayer.label),
                subtitle: Text('Đợi $waitMinutes phút rồi tự thử lại'),
                value: LoginConflictMode.yieldPlayer,
                groupValue: conflictMode,
                onChanged: (v) {
                  if (v != null) _updateConflictSettings(conflictMode: v);
                },
              ),
              if (conflictMode == LoginConflictMode.yieldPlayer)
                Padding(
                  padding: const EdgeInsets.only(left: 12, bottom: 6),
                  child: Wrap(
                    spacing: 8,
                    children: [
                      for (final m in const [5, 15, 30, 60])
                        ChoiceChip(
                          label: Text('$m phút'),
                          selected: waitMinutes == m,
                          onSelected: (_) =>
                              _updateConflictSettings(waitMinutes: m),
                        ),
                    ],
                  ),
                ),
              RadioListTile<LoginConflictMode>(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(LoginConflictMode.compete.label),
                subtitle: const Text('Tự thử đăng nhập lại nhanh khi bị đá'),
                value: LoginConflictMode.compete,
                groupValue: conflictMode,
                onChanged: (v) {
                  if (v != null) _updateConflictSettings(conflictMode: v);
                },
              ),
            ],
          ),
        ),
        panel(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.build_circle_outlined,
                      color: Color(0xFF818CF8), size: 20),
                  SizedBox(width: 8),
                  Text(
                    'Hướng dẫn cài APK & giữ Trợ năng ổn định',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Text(
                '• Android 13/14/15 (cài ngoài CH Play): Nếu công tắc Trợ năng bị mờ, bấm "Mở chi tiết ứng dụng" → biểu tượng 3 chấm góc trên phải → "Cho phép cài đặt bị hạn chế", rồi quay lại bật Trợ năng TLQLG.\n'
                '• HONOR / Xiaomi / Oppo: Bấm "Tối ưu pin" → chọn Không hạn chế / Tự khởi chạy để hệ thống không tự tắt dịch vụ Trợ năng khi để nền.',
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.45,
                  color: Color(0xFFCBD5E1),
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () =>
                        _invokeSystemSetting('openAppDetailsSettings'),
                    icon: const Icon(Icons.app_settings_alt, size: 18),
                    label: const Text('Mở chi tiết ứng dụng'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () =>
                        _invokeSystemSetting('openAccessibilitySettings'),
                    icon: const Icon(Icons.accessibility_new, size: 18),
                    label: const Text('Cài đặt Trợ năng'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () =>
                        _invokeSystemSetting('openBatteryOptimizationSettings'),
                    icon: const Icon(Icons.battery_saver, size: 18),
                    label: const Text('Tối ưu pin'),
                  ),
                ],
              ),
            ],
          ),
        ),
        panel(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.cloud_sync, color: Color(0xFF818CF8), size: 20),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Kết nối TLQLG Cloud (Cloud Phone / Remote)',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              const Text(
                'Nhập URL máy chủ TLQLG Cloud và Runner Token để máy Cloud Phone tự nhận lệnh chạy 24/7, đồng bộ nhóm acc & đẩy log về Web Dashboard.',
                style: TextStyle(fontSize: 12.5, color: Color(0xFF94A3B8)),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _cloudUrlCtrl,
                decoration: const InputDecoration(
                  labelText: 'URL máy chủ Cloud',
                  hintText: 'http://IP_VPS:8787',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _cloudTokenCtrl,
                decoration: const InputDecoration(
                  labelText: 'Runner Token',
                  hintText: 'tlqlg_run_...',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _cloudDeviceCtrl,
                decoration: const InputDecoration(
                  labelText: 'Tên thiết bị Runner',
                  hintText: 'LDCloud S552 #1',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Tự động kết nối Runner 24/7'),
                subtitle: const Text(
                  'Tự gửi nhịp tim & nhận lệnh chạy/dò Kinh Thành từ Web Dashboard',
                ),
                value: _cloudAutoConnect,
                onChanged: (v) => setState(() => _cloudAutoConnect = v),
              ),
              if (_cloudStatusMessage != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    _cloudStatusMessage!,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: _cloudStatusMessage!.startsWith('✓')
                          ? const Color(0xFF10B981)
                          : _cloudStatusMessage!.startsWith('✕')
                              ? const Color(0xFFEF4444)
                              : const Color(0xFFDDB66B),
                    ),
                  ),
                ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: _cloudTesting ? null : () => _saveAndTestCloud(),
                    icon: const Icon(Icons.link, size: 18),
                    label: const Text('Lưu & Kiểm tra kết nối'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _cloudTesting || !_cloudConfig.isConfigured
                        ? null
                        : _syncFromCloudNow,
                    icon: const Icon(Icons.sync, size: 18),
                    label: const Text('Đồng bộ từ Cloud'),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (_effectiveTransport != null)
          panel(
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.swap_horiz),
              title: const Text('Đổi chế độ'),
              subtitle:
                  Text(mode == 'executor' ? 'Thực thi' : 'Điều khiển từ xa'),
              onTap: () => choose(mode == 'executor' ? 'remote' : 'executor'),
            ),
          )
        else
          panel(
            const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.smart_toy, color: Color(0xFF10B981)),
              title: Text('Chế độ Thực thi trực tiếp'),
              subtitle: Text(
                'App tự động chạy trực tiếp trên máy này. Nhập URL & Token ở trên để bật điều khiển từ xa.',
              ),
            ),
          ),
        panel(
          const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.security, color: Color(0xFFDDB66B)),
            title: Text('Bảo mật tài khoản'),
            subtitle: Text(
              'Không lưu hay đồng bộ mật khẩu game. Tài khoản dùng danh sách đã đăng nhập sẵn trong game.',
            ),
          ),
        ),
      ],
    );
  }

  Widget remote() => StreamBuilder<RemoteSnapshot>(
        stream: _effectiveTransport?.watch(),
        builder: (context, snapshot) {
          final d = snapshot.data;
          final online = d != null &&
              !snapshot.hasError &&
              DateTime.now().difference(d.lastSeen).inSeconds < 30;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              panel(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.desktop_windows),
                      title: Text(d?.name ?? 'Chưa liên kết thiết bị'),
                      subtitle: Text(
                        online
                            ? 'Có kết nối gần đây'
                            : 'Ngoại tuyến / chưa xác minh',
                      ),
                    ),
                    Text(
                      d?.status ?? 'Chưa có dữ liệu từ máy tính',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 16),
                    if (tab == 0)
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton(
                              onPressed: online && !busy
                                  ? () => send(d.deviceId, 'start')
                                  : null,
                              child: const Text('Chạy'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton(
                              onPressed: online && !busy
                                  ? () => send(d.deviceId, 'pause')
                                  : null,
                              child: const Text('Tạm dừng'),
                            ),
                          ),
                        ],
                      ),
                    if (tab == 1)
                      const Text(
                        'Ghép nối thiết bị sẽ được mở khi tích hợp dịch vụ xác thực.',
                      ),
                  ],
                ),
              ),
              if (tab != 1)
                for (final line in d?.progress ?? <String>[]) panel(Text(line)),
              if (_effectiveTransport == null)
                const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text(
                    'Chưa cấu hình kết nối từ xa. Không có lệnh nào được gửi.',
                  ),
                ),
            ],
          );
        },
      );

  Future<void> send(String id, String action) async {
    final transport = _effectiveTransport;
    if (transport == null) return;
    setState(() => busy = true);
    try {
      await transport.command(id, action);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Đã gửi lệnh; chờ thiết bị báo trạng thái.'),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Không gửi được lệnh.')),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget localProgress() {
    final saved = scheduler;
    final allLogs = saved?.runLogs ?? const <RunLogEntry>[];
    final logUsers = allLogs.map((l) => l.username).toSet().toList()..sort();
    final filteredLogs = _logFilterUsername == null
        ? allLogs
        : allLogs.where((l) => l.username == _logFilterUsername).toList();

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: loadingProgress ? null : refreshLocal,
                icon: const Icon(Icons.refresh),
                label: const Text('Cập nhật tiến độ'),
              ),
            ),
          ],
        ),
        if (loadingProgress) ...[
          const SizedBox(height: 8),
          const LinearProgressIndicator(),
        ],
        if (progressLoadFailed)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text('Không tải được tiến độ. Hãy thử cập nhật lại.'),
          ),
        if (allLogs.isNotEmpty) ...[
          const SizedBox(height: 14),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'HOẠT ĐỘNG & LOG GẦN ĐÂY',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: Color(0xFFDDB66B),
                  ),
                ),
              ),
              if (logUsers.length > 1)
                DropdownButton<String?>(
                  value: logUsers.contains(_logFilterUsername)
                      ? _logFilterUsername
                      : null,
                  underline: const SizedBox.shrink(),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('Tất cả acc', style: TextStyle(fontSize: 12)),
                    ),
                    for (final u in logUsers)
                      DropdownMenuItem<String?>(
                        value: u,
                        child: Text(u, style: TextStyle(fontSize: 12)),
                      ),
                  ],
                  onChanged: (v) => setState(() => _logFilterUsername = v),
                ),
            ],
          ),
          const SizedBox(height: 6),
          for (final log in filteredLogs.take(20))
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                dense: true,
                leading: Icon(
                  log.status.contains('Lỗi') || log.status.contains('trùng')
                      ? Icons.warning_amber_rounded
                      : Icons.check_circle_outline,
                  color: log.status.contains('Lỗi') || log.status.contains('trùng')
                      ? const Color(0xFFF59E0B)
                      : const Color(0xFF10B981),
                ),
                title: Text(
                  '${log.username} · ${log.serverCode}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  '${_formatTime(log.timestampMs)} · ${log.status}',
                  style: const TextStyle(fontSize: 12),
                ),
                trailing: TextButton(
                  onPressed: () => _showLogDetail(log),
                  child: const Text('Xem'),
                ),
              ),
            ),
        ],
        const SizedBox(height: 14),
        const Text(
          'TIẾN ĐỘ THEO HỒ SƠ',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 13,
            color: Color(0xFFDDB66B),
          ),
        ),
        const SizedBox(height: 6),
        if (saved != null && profiles.isEmpty && !progressLoadFailed)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text('Chưa có hồ sơ.'),
          ),
        if (saved != null && !progressLoadFailed)
          for (final profile in profiles) profileProgress(saved, profile),
      ],
    );
  }

  Widget profileProgress(AutoScheduler saved, AccountProfile profile) {
    final key = saved.key(profile);
    final counts = saved.confirmedAttempts[key] ?? const <String, int>{};
    final interrupted = saved.interrupted[key];
    final noFreeAttempts = saved.noFreeAttempts[key] ?? const <String>{};
    final waiting = saved.remaining(profile);
    final total = counts.entries
        .where((entry) => !entry.key.startsWith('Phủ trạch · '))
        .fold(0, (sum, entry) => sum + entry.value);

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ExpansionTile(
        title: Text('${profile.username} · ${profile.serverCode}'),
        subtitle: Text(
          waiting > Duration.zero
              ? 'Chờ đăng nhập lại: ${(waiting.inSeconds + 59) ~/ 60} phút'
              : 'Tổng số lượt đã thực hiện: $total',
        ),
        trailing: waiting > Duration.zero
            ? TextButton(
                onPressed: () async {
                  await saved.clearBlock(profile);
                  if (mounted) setState(() {});
                },
                child: const Text('Xóa chờ'),
              )
            : null,
        children: [
          for (final task in {...tasks, ...counts.keys, ...noFreeAttempts})
            ListTile(
              dense: true,
              title: Text(task),
              subtitle: Text(
                [
                  'Đã thực hiện: ${counts[task] ?? 0} lượt',
                  if (interrupted == task)
                    'Lượt gần nhất chưa xác nhận kết quả',
                  if (noFreeAttempts.contains(task))
                    'Lần kiểm tra gần nhất: hết lượt miễn phí',
                ].join(' · '),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFFDDB66B),
      brightness: Brightness.dark,
      primary: const Color(0xFFDDB66B),
      secondary: const Color(0xFF6366F1),
      surface: const Color(0xFF0F172A),
    );
    final theme = ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: const Color(0xFF090E1A),
      cardTheme: CardThemeData(
        color: const Color(0xFF0F172A),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: Color(0xFF1F2D47)),
        ),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFF0F172A),
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      navigationBarTheme: const NavigationBarThemeData(
        backgroundColor: Color(0xFF0F172A),
        indicatorColor: Color(0x336366F1),
      ),
    );

    final effectiveMode = _effectiveTransport == null ? 'executor' : mode;

    return Theme(
      data: theme,
      child: !loaded
          ? const Scaffold(body: Center(child: CircularProgressIndicator()))
          : effectiveMode == null
              ? Scaffold(
                  body: SafeArea(
                    child: Center(
                      child: ListView(
                        shrinkWrap: true,
                        padding: const EdgeInsets.all(24),
                        children: [
                          const Icon(
                            Icons.workspace_premium,
                            size: 64,
                            color: Color(0xFFDDB66B),
                          ),
                          const Text(
                            'TLQLG',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 24,
                              color: Color(0xFFDDB66B),
                            ),
                          ),
                          const SizedBox(height: 24),
                          panel(
                            ListTile(
                              leading: const Icon(Icons.smart_toy),
                              title: const Text('CHẾ ĐỘ THỰC THI'),
                              subtitle:
                                  const Text('Chạy game trên thiết bị này'),
                              onTap: () => choose('executor'),
                            ),
                          ),
                          panel(
                            ListTile(
                              leading: const Icon(Icons.phone_android),
                              title: const Text('CHẾ ĐỘ ĐIỀU KHIỂN'),
                              subtitle: const Text('Quản lý thiết bị từ xa'),
                              onTap: () => choose('remote'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              : Scaffold(
                  appBar: AppBar(
                    title: Row(
                      children: [
                        const Icon(
                          Icons.workspace_premium,
                          color: Color(0xFFDDB66B),
                          size: 22,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          effectiveMode == 'executor'
                              ? 'TLQLG • Tự động hóa'
                              : 'TLQLG • Remote',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 17,
                          ),
                        ),
                      ],
                    ),
                    actions: [
                      IconButton(
                        tooltip: _availableUpdate != null
                            ? 'Có bản mới v${_availableUpdate!.versionName} — bấm để cập nhật'
                            : 'Kiểm tra cập nhật${_localAppInfo != null ? ' (v${_localAppInfo!.versionName})' : ''}',
                        onPressed: _checkingUpdate ? null : _showUpdateDialog,
                        icon: Badge(
                          isLabelVisible: _availableUpdate != null,
                          smallSize: 9,
                          backgroundColor: const Color(0xFF10B981),
                          child: Icon(
                            Icons.system_update_alt,
                            color: _availableUpdate != null
                                ? const Color(0xFFDDB66B)
                                : const Color(0xFF94A3B8),
                          ),
                        ),
                      ),
                    ],
                  ),
                  body: effectiveMode == 'executor'
                      ? IndexedStack(
                          index: tab.clamp(0, 3),
                          children: [
                            widget.executor,
                            localProgress(),
                            const CalculatorsPage(),
                            settings(),
                          ],
                        )
                      : tab == 3
                          ? settings()
                          : remote(),
                  bottomNavigationBar: NavigationBar(
                    selectedIndex:
                        effectiveMode == 'executor' ? tab.clamp(0, 3) : tab,
                    onDestinationSelected: (i) {
                      setState(() => tab = i);
                      if (effectiveMode == 'executor' && (i == 1 || i == 3)) {
                        refreshLocal();
                      }
                    },
                    destinations: effectiveMode == 'executor'
                        ? const [
                            NavigationDestination(
                              icon: Icon(Icons.smart_toy),
                              label: 'Thực thi',
                            ),
                            NavigationDestination(
                              icon: Icon(Icons.list_alt),
                              label: 'Tiến độ',
                            ),
                            NavigationDestination(
                              icon: Icon(Icons.calculate_outlined),
                              label: 'Tính toán',
                            ),
                            NavigationDestination(
                              icon: Icon(Icons.settings),
                              label: 'Cài đặt',
                            ),
                          ]
                        : const [
                            NavigationDestination(
                              icon: Icon(Icons.dashboard),
                              label: 'Tổng quan',
                            ),
                            NavigationDestination(
                              icon: Icon(Icons.monitor),
                              label: 'Thiết bị',
                            ),
                            NavigationDestination(
                              icon: Icon(Icons.people),
                              label: 'Hồ sơ',
                            ),
                            NavigationDestination(
                              icon: Icon(Icons.settings),
                              label: 'Cài đặt',
                            ),
                          ],
                  ),
                ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'account_profile.dart';
import 'app_updater.dart';
import 'auto_scheduler.dart';
import 'calculators_page.dart';
import 'cloud_transport.dart';

/// Implement this interface with an authenticated transport before enabling remote commands.
abstract class RemoteTransport {
  Stream<RemoteSnapshot> watch();
  Future<void> command(String deviceId, String action);
}

class RemoteRunnerInfo {
  final String id;
  final String name;
  final String platform;
  final bool online;
  final String status;
  final String? activeAccount;
  final String? activeTask;
  final bool accessibilityEnabled;
  final int lastSeenMs;
  final String wsScrcpyUrl;
  final List<String> progressLines;

  const RemoteRunnerInfo({
    required this.id,
    required this.name,
    this.platform = 'CloudPhone',
    this.online = false,
    this.status = '',
    this.activeAccount,
    this.activeTask,
    this.accessibilityEnabled = false,
    this.lastSeenMs = 0,
    this.wsScrcpyUrl = '',
    this.progressLines = const [],
  });

  factory RemoteRunnerInfo.fromJson(Map<String, dynamic> j) => RemoteRunnerInfo(
        id: j['id'] as String? ?? '',
        name: j['name'] as String? ?? 'Cloud Runner',
        platform: j['platform'] as String? ?? 'CloudPhone',
        online: j['online'] as bool? ?? false,
        status: j['status'] as String? ?? '',
        activeAccount: j['activeAccount'] as String?,
        activeTask: j['activeTask'] as String?,
        accessibilityEnabled: j['accessibilityEnabled'] as bool? ?? false,
        lastSeenMs: j['lastSeenMs'] is num ? (j['lastSeenMs'] as num).toInt() : 0,
        wsScrcpyUrl: (j['wsScrcpyUrl'] as String? ?? '').trim(),
        progressLines: ((j['progressLines'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList(),
      );
}

class RemoteAccountInfo {
  final String id;
  final String username;
  final int server;
  final String character;
  final String groupName;
  final String? assignedRunnerId;
  final String assignedRunnerName;
  final bool enabled;
  final int runsToday;
  final int runsPerDay;
  final String configSource;
  final String lastRunStatus;

  const RemoteAccountInfo({
    required this.id,
    required this.username,
    required this.server,
    this.character = '',
    this.groupName = '',
    this.assignedRunnerId,
    this.assignedRunnerName = '',
    this.enabled = true,
    this.runsToday = 0,
    this.runsPerDay = 4,
    this.configSource = 'Mặc định',
    this.lastRunStatus = '',
  });

  factory RemoteAccountInfo.fromJson(Map<String, dynamic> j) => RemoteAccountInfo(
        id: j['id'] as String? ?? '',
        username: j['username'] as String? ?? '',
        server: j['server'] is num ? (j['server'] as num).toInt() : 1,
        character: (j['character'] as String? ?? '').trim(),
        groupName: (j['groupName'] as String? ?? '').trim(),
        assignedRunnerId: j['assignedRunnerId'] as String?,
        assignedRunnerName: (j['assignedRunnerName'] as String? ?? '').trim(),
        enabled: j['enabled'] as bool? ?? true,
        runsToday: j['runsToday'] is num ? (j['runsToday'] as num).toInt() : 0,
        runsPerDay: j['runsPerDay'] is num ? (j['runsPerDay'] as num).toInt() : 4,
        configSource: (j['configSource'] as String? ?? 'Mặc định').trim(),
        lastRunStatus: (j['lastRunStatus'] as String? ?? '').trim(),
      );
}

class RemoteGroupInfo {
  final String id;
  final String name;
  final String? assignedRunnerId;
  final int accountCount;
  final int enabledCount;

  const RemoteGroupInfo({
    required this.id,
    required this.name,
    this.assignedRunnerId,
    this.accountCount = 0,
    this.enabledCount = 0,
  });

  factory RemoteGroupInfo.fromJson(Map<String, dynamic> j) => RemoteGroupInfo(
        id: j['id'] as String? ?? '',
        name: j['name'] as String? ?? '',
        assignedRunnerId: j['assignedRunnerId'] as String?,
        accountCount: j['accountCount'] is num ? (j['accountCount'] as num).toInt() : 0,
        enabledCount: j['enabledCount'] is num ? (j['enabledCount'] as num).toInt() : 0,
      );
}

class RemoteKpi {
  final int totalAccounts;
  final int enabledAccounts;
  final int onlineRunners;
  final int totalRunners;
  final int maxAccounts;

  const RemoteKpi({
    this.totalAccounts = 0,
    this.enabledAccounts = 0,
    this.onlineRunners = 0,
    this.totalRunners = 0,
    this.maxAccounts = 100,
  });

  factory RemoteKpi.fromJson(Map<String, dynamic> j) => RemoteKpi(
        totalAccounts: j['totalAccounts'] is num ? (j['totalAccounts'] as num).toInt() : 0,
        enabledAccounts: j['enabledAccounts'] is num ? (j['enabledAccounts'] as num).toInt() : 0,
        onlineRunners: j['onlineRunners'] is num ? (j['onlineRunners'] as num).toInt() : 0,
        totalRunners: j['totalRunners'] is num ? (j['totalRunners'] as num).toInt() : 0,
        maxAccounts: j['maxAccounts'] is num ? (j['maxAccounts'] as num).toInt() : 100,
      );
}

class RemoteSnapshot {
  final String deviceId, name, status;
  final DateTime lastSeen;
  final List<String> progress;
  final List<RemoteRunnerInfo> runners;
  final List<RemoteAccountInfo> accounts;
  final List<RemoteGroupInfo> groups;
  final RemoteKpi? kpi;
  const RemoteSnapshot({
    required this.deviceId,
    required this.name,
    required this.status,
    required this.lastSeen,
    this.progress = const [],
    this.runners = const [],
    this.accounts = const [],
    this.groups = const [],
    this.kpi,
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
    'Tăng cấp môn khách',
    'Binh khố',
    'Hoàng cung',
    'Xử lý nội các',
    'Lưu đày',
    'Thông thương',
    'Nhà lao',
    'Ngân hiệu',
    'Thăm hỏi',
    'Tàng Kinh Các',
    'Thư viện',
    'Thảo phạt',
    'Vượt ải',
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
  RemoteSnapshot? _manualRemoteSnapshot;
  bool _refreshingRemote = false;
  RemoteTransport? _watchedTransport;
  Stream<RemoteSnapshot>? _remoteStream;

  RemoteTransport? get _effectiveTransport =>
      widget.transport ?? _cloudTransport;

  void _syncRemoteStream() {
    final transport = _effectiveTransport;
    if (!identical(transport, _watchedTransport)) {
      _watchedTransport = transport;
      _remoteStream = transport?.watch();
    }
  }

  @override
  void initState() {
    super.initState();
    cloudConfigRevision.addListener(_onCloudConfigRevisionChanged);
    _syncRemoteStream();
    restore();
  }

  @override
  void didUpdateWidget(covariant AutoModeShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.transport, oldWidget.transport)) {
      _syncRemoteStream();
    }
  }

  @override
  void dispose() {
    cloudConfigRevision.removeListener(_onCloudConfigRevisionChanged);
    _cloudUrlCtrl.dispose();
    _cloudTokenCtrl.dispose();
    _cloudDeviceCtrl.dispose();
    _runsPerDayCtrl.dispose();
    super.dispose();
  }

  Future<void> _onCloudConfigRevisionChanged() async {
    final cloudCfg = await CloudConnectionConfig.load();
    final savedProfiles = await ProfileStorage.load();
    final savedScheduler = AutoScheduler();
    try {
      await savedScheduler.load();
    } catch (_) {}
    if (!mounted) return;
    final configChanged = cloudCfg.normalizedBaseUrl != _cloudConfig.normalizedBaseUrl ||
        cloudCfg.runnerToken != _cloudConfig.runnerToken ||
        cloudCfg.deviceName != _cloudConfig.deviceName;
    final nextTransport = !cloudCfg.isConfigured
        ? null
        : (configChanged || _cloudTransport == null
            ? HttpCloudTransport(cloudCfg)
            : _cloudTransport);
    _runsPerDayCtrl.text = savedScheduler.globalRunsPerDay.toString();
    setState(() {
      _cloudConfig = cloudCfg;
      _cloudTransport = nextTransport;
      _cloudAutoConnect = cloudCfg.autoConnect;
      profiles = savedProfiles;
      scheduler = savedScheduler;
      _syncRemoteStream();
    });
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
      _syncRemoteStream();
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
      barrierDismissible: false,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDlgState) => PopScope(
          canPop: !downloading,
          child: AlertDialog(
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
      _syncRemoteStream();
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
      final sched = scheduler ?? AutoScheduler();
      final result = await CloudRunnerBridge.applySyncBundleToLocal(
        bundle,
        scheduler: sched,
      );
      if (!mounted) return;
      _runsPerDayCtrl.text = sched.globalRunsPerDay.toString();
      setState(() {
        profiles = result.profiles;
        scheduler = sched;
        _cloudStatusMessage =
            '✓ Đã đồng bộ ${bundle.accounts.length} tài khoản (${result.added} mới, ${result.removed} đã xóa) & ${bundle.groups.length} nhóm từ Cloud.';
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
      current.globalRunsPerDay = runsPerDay.clamp(1, 100);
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

  Future<void> _openExternalUrl(String rawUrl) async {
    final url = rawUrl.trim();
    if (url.isEmpty) return;
    bool opened = false;
    try {
      opened = await _channel.invokeMethod<bool>('openUrl', {'url': url}) ?? false;
    } catch (_) {}
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Không mở được trình duyệt. Link: $url')),
      );
    }
  }

  Future<void> _refreshRemoteSnapshot() async {
    final http = _cloudTransport;
    if (http == null || _refreshingRemote) return;
    setState(() => _refreshingRemote = true);
    try {
      final snap = await http.fetchSnapshot();
      if (mounted) setState(() => _manualRemoteSnapshot = snap);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Không tải được trạng thái Cloud: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _refreshingRemote = false);
    }
  }

  Future<void> _showAddCloudAccountDialog(RemoteSnapshot? snap) async {
    final http = _cloudTransport;
    if (http == null) return;
    final userCtrl = TextEditingController();
    final serverCtrl = TextEditingController(text: '565');
    final charCtrl = TextEditingController();
    final groupCtrl = TextEditingController();
    String selectedRunnerId = '';
    final runners = snap?.runners ?? const <RemoteRunnerInfo>[];
    final groups = snap?.groups ?? const <RemoteGroupInfo>[];
    bool submitting = false;
    String? errMsg;

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.person_add_alt_1, color: Color(0xFFDDB66B), size: 22),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Thêm tài khoản lên Cloud',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: userCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Tên đăng nhập / Email game *',
                    hintText: 'VD: anhthi hoặc user@gmail.com',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: serverCtrl,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Server (số) *',
                    hintText: 'VD: 565',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: charCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Tên nhân vật (tùy chọn)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: groupCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Nhóm acc (tùy chọn)',
                    hintText: 'VD: S565 Chính hoặc Clone 1',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                if (groups.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final g in groups)
                        ActionChip(
                          label: Text(g.name, style: const TextStyle(fontSize: 11.5)),
                          onPressed: () => setDlgState(() => groupCtrl.text = g.name),
                        ),
                    ],
                  ),
                ],
                if (runners.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: selectedRunnerId,
                    decoration: const InputDecoration(
                      labelText: 'Gán máy ảo chạy cố định',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: '',
                        child: Text('Tự động chọn máy ảo rảnh'),
                      ),
                      for (final r in runners)
                        DropdownMenuItem(
                          value: r.id,
                          child: Text(
                            '${r.name} (${r.online ? 'Online' : 'Offline'})',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (v) => setDlgState(() => selectedRunnerId = v ?? ''),
                  ),
                ],
                if (errMsg != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    errMsg!,
                    style: const TextStyle(color: Color(0xFFEF4444), fontSize: 12),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: submitting ? null : () => Navigator.pop(dialogCtx),
              child: const Text('Hủy'),
            ),
            FilledButton.icon(
              onPressed: submitting
                  ? null
                  : () async {
                      final u = userCtrl.text.trim();
                      final s = int.tryParse(serverCtrl.text.trim()) ?? 0;
                      if (u.isEmpty || s <= 0) {
                        setDlgState(() => errMsg = 'Vui lòng nhập Tên tài khoản và số Server hợp lệ.');
                        return;
                      }
                      setDlgState(() {
                        submitting = true;
                        errMsg = null;
                      });
                      try {
                        await http.addAccount(
                          username: u,
                          server: s,
                          character: charCtrl.text.trim(),
                          groupName: groupCtrl.text.trim(),
                          assignedRunnerId: selectedRunnerId.isEmpty ? null : selectedRunnerId,
                        );
                        if (dialogCtx.mounted) Navigator.pop(dialogCtx);
                        await _refreshRemoteSnapshot();
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Đã thêm $u (S$s) lên TLQLG Cloud.')),
                          );
                        }
                      } catch (e) {
                        setDlgState(() {
                          submitting = false;
                          errMsg = 'Không thêm được: $e';
                        });
                      }
                    },
              icon: const Icon(Icons.cloud_upload, size: 18),
              label: Text(submitting ? 'Đang lưu...' : 'Thêm lên Cloud'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _runCloudAccount(RemoteAccountInfo acc) async {
    final http = _cloudTransport;
    if (http == null || busy) return;
    setState(() => busy = true);
    try {
      await http.runAccount(acc.id, deviceId: acc.assignedRunnerId);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Đã gửi lệnh chạy ${acc.username} (S${acc.server}) trên Cloud.')),
        );
      }
      await _refreshRemoteSnapshot();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Không gửi được lệnh: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _toggleCloudAccount(RemoteAccountInfo acc, bool enabled) async {
    final http = _cloudTransport;
    if (http == null) return;
    try {
      await http.updateAccount(acc.id, enabled: enabled);
      await _refreshRemoteSnapshot();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Không cập nhật được trạng thái: $e')),
        );
      }
    }
  }

  Future<void> _assignCloudAccountRunner(
    RemoteAccountInfo acc,
    String? runnerId,
  ) async {
    final http = _cloudTransport;
    if (http == null) return;
    try {
      await http.updateAccount(
        acc.id,
        assignedRunnerId: runnerId,
        clearAssignedRunner: runnerId == null || runnerId.isEmpty,
      );
      await _refreshRemoteSnapshot();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Không gán được máy ảo: $e')),
        );
      }
    }
  }

  Future<void> _deleteCloudAccount(RemoteAccountInfo acc) async {
    final http = _cloudTransport;
    if (http == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xóa tài khoản khỏi Cloud?'),
        content: Text('Xóa ${acc.username} (S${acc.server}) khỏi danh sách Cloud?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await http.deleteAccount(acc.id);
      await _refreshRemoteSnapshot();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Không xóa được: $e')),
        );
      }
    }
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
                        hintText: '1 - 100',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: (val) {
                        final n = int.tryParse(val.trim());
                        if (n != null && n >= 1) {
                          _updateSchedule247(runsPerDay: n.clamp(1, 100));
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
                onChanged: (v) async {
                  setState(() => _cloudAutoConnect = v);
                  final next = _cloudConfig.copyWith(
                    serverUrl: _cloudUrlCtrl.text.trim().isNotEmpty
                        ? _cloudUrlCtrl.text.trim()
                        : _cloudConfig.serverUrl,
                    runnerToken: _cloudTokenCtrl.text.trim().isNotEmpty
                        ? _cloudTokenCtrl.text.trim()
                        : _cloudConfig.runnerToken,
                    deviceName: _cloudDeviceCtrl.text.trim().isNotEmpty
                        ? _cloudDeviceCtrl.text.trim()
                        : _cloudConfig.deviceName,
                    autoConnect: v,
                  );
                  _cloudConfig = next;
                  await next.save();
                },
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
                  if (_cloudConfig.isConfigured)
                    OutlinedButton.icon(
                      onPressed: () =>
                          _openExternalUrl(_cloudConfig.normalizedBaseUrl),
                      icon: const Icon(Icons.open_in_browser, size: 18),
                      label: const Text('Mở Web Dashboard'),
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

  Widget _kpiTile(String label, String value, Color accent) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0xFF131D33),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: accent.withValues(alpha: 0.35)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                value,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: accent,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                style: const TextStyle(fontSize: 11.5, color: Color(0xFF94A3B8)),
              ),
            ],
          ),
        ),
      );

  Widget remote() => StreamBuilder<RemoteSnapshot>(
        stream: _remoteStream,
        builder: (context, snapshot) {
          final d = snapshot.data ?? _manualRemoteSnapshot;
          final online = d != null &&
              !snapshot.hasError &&
              (d.runners.any((r) => r.online) ||
                  (d.lastSeen.millisecondsSinceEpoch > 0 &&
                      DateTime.now().difference(d.lastSeen).inSeconds <= 45));
          final kpi = d?.kpi;
          final onlineCount = kpi?.onlineRunners ??
              (d?.runners.where((r) => r.online).length ?? (online ? 1 : 0));
          final totalRunners = kpi?.totalRunners ??
              (d?.runners.isNotEmpty == true ? d!.runners.length : (d != null && d.deviceId.isNotEmpty ? 1 : 0));
          final enabledAccs = kpi?.enabledAccounts ??
              (d?.accounts.where((a) => a.enabled).length ?? 0);
          final totalAccs = kpi?.totalAccounts ?? (d?.accounts.length ?? 0);
          final isHttpCloud = _cloudTransport != null;

          if (tab == 1) {
            final runners = d?.runners ?? const <RemoteRunnerInfo>[];
            return ListView(
              padding: const EdgeInsets.all(14),
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'MÁY ẢO & THIẾT BỊ RUNNER',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: Color(0xFFDDB66B),
                        ),
                      ),
                    ),
                    if (isHttpCloud)
                      TextButton.icon(
                        onPressed: _refreshingRemote ? null : _refreshRemoteSnapshot,
                        icon: const Icon(Icons.refresh, size: 17),
                        label: const Text('Làm mới'),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                if (runners.isEmpty)
                  panel(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(
                            online ? Icons.cloud_done : Icons.cloud_off,
                            color: online
                                ? const Color(0xFF10B981)
                                : const Color(0xFF94A3B8),
                          ),
                          title: Text(d?.name ?? 'Chưa có thiết bị Runner'),
                          subtitle: Text(
                            d?.status ?? 'Hãy kết nối thiết bị/Cloud Phone vào máy chủ TLQLG Cloud.',
                          ),
                        ),
                        if (_cloudConfig.isConfigured)
                          OutlinedButton.icon(
                            onPressed: () =>
                                _openExternalUrl(_cloudConfig.normalizedBaseUrl),
                            icon: const Icon(Icons.open_in_browser, size: 18),
                            label: const Text('Mở Web Dashboard quản lý máy ảo'),
                          ),
                      ],
                    ),
                  )
                else
                  for (final r in runners)
                    panel(
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                r.online ? Icons.phone_android : Icons.phonelink_off,
                                color: r.online
                                    ? const Color(0xFF10B981)
                                    : const Color(0xFF94A3B8),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      r.name,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 15,
                                      ),
                                    ),
                                    Text(
                                      '${r.online ? 'Online' : 'Ngoại tuyến'} · ${r.platform} · Trợ năng: ${r.accessibilityEnabled ? 'Bật' : 'Tắt'}',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: Color(0xFF94A3B8),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            r.activeTask != null
                                ? 'Đang chạy: ${r.activeAccount ?? ''} · ${r.activeTask}'
                                : (r.status.isNotEmpty ? r.status : 'Sẵn sàng'),
                            style: const TextStyle(fontSize: 13.5),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              FilledButton.icon(
                                onPressed: !busy ? () => send(r.id, 'start') : null,
                                icon: const Icon(Icons.play_arrow, size: 18),
                                label: const Text('Chạy'),
                              ),
                              OutlinedButton.icon(
                                onPressed: !busy ? () => send(r.id, 'pause') : null,
                                icon: const Icon(Icons.stop, size: 18),
                                label: const Text('Dừng'),
                              ),
                              OutlinedButton.icon(
                                onPressed: !busy ? () => send(r.id, 'sync') : null,
                                icon: const Icon(Icons.sync, size: 18),
                                label: const Text('Đồng bộ'),
                              ),
                              if (r.wsScrcpyUrl.isNotEmpty)
                                OutlinedButton.icon(
                                  onPressed: () => _openExternalUrl(r.wsScrcpyUrl),
                                  icon: const Icon(
                                    Icons.screen_share_outlined,
                                    size: 18,
                                    color: Color(0xFFDDB66B),
                                  ),
                                  label: const Text('Mở màn hình game'),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
              ],
            );
          }

          if (tab == 2) {
            final accounts = d?.accounts ?? const <RemoteAccountInfo>[];
            final runners = d?.runners ?? const <RemoteRunnerInfo>[];
            return ListView(
              padding: const EdgeInsets.all(14),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: isHttpCloud
                            ? () => _showAddCloudAccountDialog(d)
                            : null,
                        icon: const Icon(Icons.person_add_alt_1, size: 18),
                        label: const Text('Thêm acc lên Cloud'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: isHttpCloud && !_refreshingRemote
                          ? _refreshRemoteSnapshot
                          : null,
                      icon: const Icon(Icons.refresh, size: 18),
                      label: const Text('Tải lại'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (accounts.isEmpty)
                  panel(
                    const Text(
                      'Chưa có tài khoản nào trên Cloud. Bấm "Thêm acc lên Cloud" ở trên để thêm tài khoản chạy thử từ xa.',
                      style: TextStyle(color: Color(0xFF94A3B8)),
                    ),
                  )
                else
                  for (final acc in accounts)
                    panel(
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${acc.username} · S${acc.server}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 15,
                                      ),
                                    ),
                                    Text(
                                      [
                                        if (acc.character.isNotEmpty) acc.character,
                                        if (acc.groupName.isNotEmpty) 'Nhóm: ${acc.groupName}',
                                        '${acc.runsToday}/${acc.runsPerDay} lượt',
                                        acc.configSource,
                                      ].join(' · '),
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: Color(0xFF94A3B8),
                                      ),
                                    ),
                                    if (acc.assignedRunnerName.isNotEmpty)
                                      Text(
                                        'Máy ảo: ${acc.assignedRunnerName}',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: Color(0xFF818CF8),
                                        ),
                                      ),
                                    if (acc.lastRunStatus.isNotEmpty)
                                      Text(
                                        'Gần nhất: ${acc.lastRunStatus}',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: Color(0xFF10B981),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              Switch(
                                value: acc.enabled,
                                onChanged: isHttpCloud
                                    ? (v) => _toggleCloudAccount(acc, v)
                                    : null,
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              FilledButton.tonalIcon(
                                onPressed: isHttpCloud && !busy
                                    ? () => _runCloudAccount(acc)
                                    : null,
                                icon: const Icon(Icons.play_arrow, size: 17),
                                label: const Text('Chạy ngay'),
                              ),
                              if (runners.isNotEmpty && isHttpCloud)
                                PopupMenuButton<String>(
                                  onSelected: (rid) =>
                                      _assignCloudAccountRunner(acc, rid),
                                  itemBuilder: (_) => [
                                    const PopupMenuItem(
                                      value: '',
                                      child: Text('Tự động chọn máy ảo'),
                                    ),
                                    for (final r in runners)
                                      PopupMenuItem(
                                        value: r.id,
                                        child: Text(
                                          '${r.name} (${r.online ? 'Online' : 'Offline'})',
                                        ),
                                      ),
                                  ],
                                  child: const Chip(
                                    avatar: Icon(Icons.devices, size: 16),
                                    label: Text('Gán máy ảo'),
                                  ),
                                ),
                              if (isHttpCloud)
                                IconButton(
                                  tooltip: 'Xóa tài khoản',
                                  onPressed: () => _deleteCloudAccount(acc),
                                  icon: const Icon(
                                    Icons.delete_outline,
                                    color: Color(0xFFEF4444),
                                    size: 20,
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
              ],
            );
          }

          // Tab 0: Tổng quan
          return ListView(
            padding: const EdgeInsets.all(14),
            children: [
              Row(
                children: [
                  _kpiTile(
                    'Máy ảo Online',
                    '$onlineCount/$totalRunners',
                    onlineCount > 0
                        ? const Color(0xFF10B981)
                        : const Color(0xFF94A3B8),
                  ),
                  const SizedBox(width: 8),
                  _kpiTile(
                    'Tài khoản bật',
                    '$enabledAccs/$totalAccs',
                    const Color(0xFFDDB66B),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              panel(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        online ? Icons.cloud_done : Icons.desktop_windows,
                        color: online
                            ? const Color(0xFF10B981)
                            : const Color(0xFF94A3B8),
                      ),
                      title: Text(d?.name ?? 'Chưa liên kết thiết bị'),
                      subtitle: Text(
                        online
                            ? 'Đang kết nối trực tuyến tới Cloud'
                            : (snapshot.hasError
                                ? 'Lỗi kết nối: ${snapshot.error}'
                                : 'Ngoại tuyến / chưa xác minh'),
                      ),
                      trailing: isHttpCloud
                          ? IconButton(
                              tooltip: 'Làm mới',
                              onPressed:
                                  _refreshingRemote ? null : _refreshRemoteSnapshot,
                              icon: const Icon(Icons.refresh),
                            )
                          : null,
                    ),
                    Text(
                      d?.status ?? 'Chưa có dữ liệu từ máy chủ Cloud',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: online && !busy
                                ? () => send(
                                    d.runners.length > 1 ? 'all' : d.deviceId,
                                    'start',
                                  )
                                : null,
                            icon: const Icon(Icons.play_arrow, size: 18),
                            label: Text(
                              (d?.runners.length ?? 0) > 1 ? 'Chạy tất cả' : 'Chạy',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: online && !busy
                                ? () => send(
                                    d.runners.length > 1 ? 'all' : d.deviceId,
                                    'pause',
                                  )
                                : null,
                            icon: const Icon(Icons.pause, size: 18),
                            label: const Text('Tạm dừng'),
                          ),
                        ),
                      ],
                    ),
                    if (_cloudConfig.isConfigured) ...[
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: () =>
                              _openExternalUrl(_cloudConfig.normalizedBaseUrl),
                          icon: const Icon(Icons.open_in_browser, size: 18),
                          label: const Text('Mở Web Dashboard trên trình duyệt'),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if ((d?.progress ?? const <String>[]).isNotEmpty) ...[
                const Padding(
                  padding: EdgeInsets.only(bottom: 6),
                  child: Text(
                    'NHẬT KÝ HOẠT ĐỘNG CLOUD',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                      color: Color(0xFFDDB66B),
                    ),
                  ),
                ),
                for (final line in d!.progress) panel(Text(line)),
              ],
              if (_effectiveTransport == null)
                const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text(
                    'Chưa cấu hình kết nối từ xa. Vào Cài đặt → Kết nối TLQLG Cloud để nhập URL và Runner Token.',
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
                      if (_effectiveTransport != null)
                        IconButton(
                          tooltip: effectiveMode == 'executor'
                              ? 'Chuyển sang Chế độ Điều khiển Cloud'
                              : 'Chuyển sang Chế độ Thực thi',
                          onPressed: () => choose(
                            effectiveMode == 'executor' ? 'remote' : 'executor',
                          ),
                          icon: Icon(
                            effectiveMode == 'executor'
                                ? Icons.cloud_outlined
                                : Icons.smart_toy_outlined,
                            color: const Color(0xFFDDB66B),
                          ),
                        ),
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

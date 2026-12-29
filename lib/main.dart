import 'dart:async';
import 'dart:convert';
import 'game_engine.dart';
import 'game_vision.dart';
import 'auto_scheduler.dart';
import 'cloud_transport.dart';
import 'remote_dashboard.dart';
import 'profile_editor.dart';
import 'account_profile.dart';
import 'task_preset.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  runApp(const AutoQuanApp());
}

class AutoQuanApp extends StatelessWidget {
  const AutoQuanApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'TLQLG',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFDDB66B),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: const AutoModeShell(executor: HomePage()),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  static const channel = MethodChannel('auto_quan/accessibility');
  static const _savedTasksKey = 'selected_tasks_v1';

  bool accessibilityEnabled = false;
  bool canDrawOverlays = false;
  bool overlayVisible = false;
  bool needsScreenCapturePermission = false;
  bool ignoringBatteryOptimizations = true;
  bool notificationsEnabled = true;
  int androidSdkInt = 30;
  Timer? _accessibilityRetryTimer;
  Timer? _cloudPollTimer;
  Timer? _schedule247Timer;
  CloudRunnerBridge? _cloudBridge;
  bool _cloudPollInFlight = false;
  bool _cloudCommandBusy = false;
  String? _activeCloudCommandId;
  String? _cloudLastError;
  final Map<String, String> _cloudAccountIdsByKey = {};
  final List<CloudRunnerCommand> _pendingCloudCommands = [];
  final Map<String, ProfileTaskPreset> _cloudRunOverridesByProfileKey = {};

  static String _cloudAccountKey(String username, int server) =>
      '${username.trim().toLowerCase()}@$server';

  final scheduler = AutoScheduler();
  final gameEngine = GameEngine();

  String? _customOverlayStatus;
  bool _autoBusy = false;
  bool _skipAccountSwitch = false;
  String? _autoMessage;

  /// Real Kinh Thành map order (center default view -> sweep right -> sweep left)
  /// so the camera makes ONE smooth pass with zero back-and-forth swiping.
  static const _cityTaskOrder = <String>[
    'Hoàng cung',
    'Xử lý nội các',
    'Thư viện',
    'Binh khố',
    'Lưu đày',
    'Thông thương',
    'Nha môn',
    'Ngân hiệu',
    'Liên minh',
    'Nhà lao',
    'Bảng xếp hạng',
    'Thăm hỏi',
    'Tàng Kinh Các',
    'Thảo phạt',
    'Diễn võ',
  ];

  /// Bottom-tab Phụ Bản tasks (NOT Kinh Thành map buildings).
  static const _fuBanTaskOrder = <String>[
    'Mỏ tài nguyên',
    'Boss Mông Cổ (12h-14h)',
    'Boss Cát Nhĩ Đan (20h-21h)',
    'Nhất kỵ đương thiên',
  ];

  /// End-of-run reward claim tasks that MUST run AFTER all Phủ Trạch, Kinh Thành,
  /// and Phụ Bản tasks so Độ sôi nổi reaches maximum before claiming chests.
  static const _endRewardTaskOrder = <String>[
    'Hòm thư',
    'Phúc lợi',
    'Thưởng sự kiện',
    'NV Ngày & Thành tựu',
  ];

  static bool _isCityTask(String task) => _cityTaskOrder.contains(task);
  static bool _isFuBanTask(String task) => _fuBanTaskOrder.contains(task);
  static bool _isEndRewardTask(String task) =>
      _endRewardTaskOrder.contains(task);

  /// Orders Phủ Trạch tasks first, then Kinh Thành buildings in real map sweep order,
  /// then Phụ Bản bottom-tab tasks, and finally End-of-Run reward/daily-quest claims
  /// so NV Ngày & Thành tựu claims maximum Độ sôi nổi & milestone chests (10..140).
  static List<String> _optimizeTaskOrder(List<String> input) {
    final estate = <String>[];
    final city = <String>[];
    final fuban = <String>[];
    final endRewards = <String>[];
    for (final t in input) {
      if (_isCityTask(t)) {
        city.add(t);
      } else if (_isFuBanTask(t)) {
        fuban.add(t);
      } else if (_isEndRewardTask(t)) {
        endRewards.add(t);
      } else {
        estate.add(t);
      }
    }
    city.sort(
      (a, b) => _cityTaskOrder.indexOf(a).compareTo(_cityTaskOrder.indexOf(b)),
    );
    fuban.sort(
      (a, b) => _fuBanTaskOrder.indexOf(a).compareTo(_fuBanTaskOrder.indexOf(b)),
    );
    endRewards.sort(
      (a, b) => _endRewardTaskOrder
          .indexOf(a)
          .compareTo(_endRewardTaskOrder.indexOf(b)),
    );
    return [...estate, ...city, ...fuban, ...endRewards];
  }

  List<AccountProfile> profiles = [];
  List<String> groups = [];
  Map<String, ProfileTaskPreset> groupPresets = {};
  Map<String, ProfileTaskPreset> accountPresets = {};
  String _selectedGroupFilter = '__all__';
  final _profileSearchCtrl = TextEditingController();
  final _seatSearchCtrl = TextEditingController();

  final Map<String, bool> tasks = {
    'Phủ trạch': true,
    'Tăng cấp môn khách': false,
    'Thư viện': true,
    'Binh khố': true,
    'Hoàng cung': true,
    'Xử lý nội các': false,
    'Thảo phạt': true,
    'Lưu đày': true,
    'Thông thương': true,
    'Tàng Kinh Các': true,
    'Thăm hỏi': true,
    'Bảng xếp hạng': false,
    'Nhà lao': true,
    'Ngân hiệu': false,
    'Ghép thư miễn phí': false,
    'Vượt ải': false,
    'Hòm thư': false,
    'Phúc lợi': false,
    'NV Ngày & Thành tựu': false,
    'Thưởng sự kiện': false,
    'Trưng thu quan phủ': false,
    'Tự ngồi phủ': false,
    'Tự ngồi quan/thư/thương': false,
    'Liên minh': false,
    'Nha môn': false,
    'Diễn võ': false,
    'Mỏ tài nguyên': false,
    'Boss Mông Cổ (12h-14h)': false,
    'Boss Cát Nhĩ Đan (20h-21h)': false,
    'Nhất kỵ đương thiên': false,
  };

  static const _taskGroups = ProfileTaskPreset.taskGroups;

  final _attemptInputs = {
    for (final task in AutoScheduler.configurableLimits)
      task: TextEditingController(),
  };
  SharedPreferences? _attemptPreferences;
  PrisonMode _prisonMode = PrisonMode.everyDayFull;
  AutoSitPhuConfig _sitPhuConfig = const AutoSitPhuConfig();
  AutoSitInstitutesConfig _sitInstitutesConfig =
      const AutoSitInstitutesConfig();
  NhatKyConfig _nhatKyConfig = const NhatKyConfig();
  final _nhatKyRetainerController = TextEditingController();
  final Map<InstituteBranch, TextEditingController> _instituteAccInputs = {
    for (final branch in InstituteBranch.values) branch: TextEditingController(),
  };

  Future<void> _syncOverlayStatus() async {
    final text = _autoBusy
        ? (_customOverlayStatus ??
            (scheduler.activeTask != null
                ? 'Đang chạy: ${scheduler.activeTask}'
                : 'Đang đăng nhập...'))
        : (_autoMessage ?? 'Sẵn sàng');
    try {
      await channel.invokeMethod('updateOverlayStatus', {
        'status': text,
        'running': _autoBusy,
      });
    } catch (_) {}
  }

  Future<void> _bootstrap() async {
    await Future.wait([
      loadProfiles(),
      _loadPresets(),
      _loadAttemptLimits(),
      _loadSavedTasks(),
      loadProgress(),
      checkAccessibility(),
      checkOverlay(),
      checkScreenCapturePermission(),
      checkSystemStatus(),
    ]);
    await _consumePendingOverlayCommand();
    await _reloadCloudRunner();
    _syncSchedule247Timer();
  }

  void _onCloudConfigChanged() {
    loadProfiles();
    _loadPresets();
    _loadSavedTasks();
    _loadAttemptLimits();
    loadProgress().then((_) => _syncSchedule247Timer());
    _reloadCloudRunner();
  }

  void _syncSchedule247Timer() {
    _schedule247Timer?.cancel();
    _schedule247Timer = null;
    if (!scheduler.autoScheduleEnabled) {
      if (mounted) setState(() {});
      return;
    }
    // Keep foreground overlay alive on Cloud Phone when 24/7 schedule is ON.
    if (canDrawOverlays && !overlayVisible) {
      channel.invokeMethod('showOverlay').then((_) => checkOverlay()).catchError((_) {});
    }
    _schedule247Timer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => _checkSchedule247Tick(),
    );
    // Check immediately if any selected profile is already due.
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (mounted && scheduler.autoScheduleEnabled) _checkSchedule247Tick();
    });
    if (mounted) setState(() {});
  }

  Future<void> _checkSchedule247Tick() async {
    if (!mounted || !scheduler.autoScheduleEnabled) return;
    if (_autoBusy) return;
    if (!accessibilityEnabled) {
      await checkAccessibility();
      if (!accessibilityEnabled) return;
    }
    final dueProfiles = <AccountProfile>[];
    for (final p in profiles) {
      if (!p.selected) continue;
      final resolved = _resolveProfilePreset(p);
      if (resolved.preset.enabledTasks.isEmpty) continue;
      if (scheduler.isDueForCycle(p, runsPerDay: resolved.preset.runsPerDay) ||
          scheduler.isGoldenHourBossDue(p, tasks: resolved.preset.tasks)) {
        dueProfiles.add(p);
      }
    }
    if (dueProfiles.isNotEmpty) {
      await _startAuto(overrideProfiles: dueProfiles);
    } else if (mounted) {
      setState(() {});
    }
  }

  String _nextScheduleCountdownLabel() {
    DateTime? earliest;
    for (final p in profiles.where((e) => e.selected)) {
      final resolved = _resolveProfilePreset(p);
      final nextAt = scheduler.nextCycleAtFor(
        p,
        runsPerDay: resolved.preset.runsPerDay,
      );
      if (nextAt != null && (earliest == null || nextAt.isBefore(earliest))) {
        earliest = nextAt;
      }
    }
    if (earliest == null) return 'Chưa chọn hồ sơ nào';
    final diff = earliest.difference(DateTime.now());
    if (diff.inSeconds <= 30) return 'Sắp chạy ngay...';
    final mins = (diff.inSeconds + 59) ~/ 60;
    if (mins < 60) return 'Lượt tiếp theo sau $mins phút';
    final h = mins ~/ 60;
    final m = mins % 60;
    return m == 0
        ? 'Lượt tiếp theo sau $h giờ'
        : 'Lượt tiếp theo sau ${h}g ${m}p';
  }

  Future<void> _loadPresets() async {
    final gMap = await TaskPresetStorage.loadGroupPresets();
    final aMap = await TaskPresetStorage.loadAccountPresets();
    if (!mounted) return;
    setState(() {
      groupPresets = gMap;
      accountPresets = aMap;
    });
  }

  ProfileTaskPreset _currentGlobalDefaultPreset() => ProfileTaskPreset(
        tasks: Map<String, bool>.from(tasks),
        runsPerDay: scheduler.globalRunsPerDay,
        thaoPhatLimit:
            (int.tryParse(_attemptInputs['Thảo phạt']?.text.trim() ?? '') ?? 10)
                .clamp(1, 999),
        thongThuongLimit:
            (int.tryParse(_attemptInputs['Thông thương']?.text.trim() ?? '') ??
                    10)
                .clamp(1, 999),
        prisonMode: _prisonMode,
        sitPhuConfig: _sitPhuConfig,
        sitInstitutesConfig: _sitInstitutesConfig,
        nhatKyConfig: _nhatKyConfig,
        extendedConfig: scheduler.extendedConfig,
      );

  ResolvedProfilePreset _resolveProfilePreset(AccountProfile profile) {
    final cloudOverride =
        _cloudRunOverridesByProfileKey[TaskPresetStorage.accountKey(profile)];
    if (cloudOverride != null) {
      return ResolvedProfilePreset(
        preset: cloudOverride,
        source: 'cloud',
        sourceLabel: 'Cloud',
      );
    }
    return TaskPresetStorage.resolve(
      profile: profile,
      globalDefault: _currentGlobalDefaultPreset(),
      groupPresets: groupPresets,
      accountPresets: accountPresets,
    );
  }

  Future<void> _editGroupPreset(String groupName) async {
    final existing = groupPresets[groupName];
    final result = await showTaskPresetEditorDialog(
      context,
      title: '⚙ Cài nhiệm vụ nhóm: $groupName',
      subtitle: existing != null
          ? 'Nhóm này đang dùng cấu hình riêng · áp dụng cho tất cả acc trong nhóm (trừ acc cài riêng).'
          : 'Nhóm đang kế thừa Nhiệm vụ mặc định · lưu để tạo cấu hình riêng cho nhóm này.',
      initialPreset: existing ?? _currentGlobalDefaultPreset(),
      hasExistingOverride: existing != null,
      clearButtonLabel: 'Về Mặc định',
    );
    if (!mounted || result == null) return;
    setState(() {
      if (result.cleared) {
        groupPresets.remove(groupName);
      } else if (result.preset != null) {
        groupPresets[groupName] = result.preset!;
      }
    });
    await TaskPresetStorage.saveGroupPresets(groupPresets);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result.cleared
              ? 'Nhóm "$groupName" đã quay về kế thừa Nhiệm vụ mặc định.'
              : 'Đã lưu cấu hình riêng cho nhóm "$groupName"!',
        ),
      ),
    );
  }

  Future<void> _editAccountPreset(AccountProfile profile) async {
    final key = TaskPresetStorage.accountKey(profile);
    final existing = accountPresets[key];
    final resolved = _resolveProfilePreset(profile);
    final fallbackLabel = profile.group.isNotEmpty &&
            groupPresets.containsKey(profile.group)
        ? 'Theo nhóm [${profile.group}]'
        : 'Nhiệm vụ mặc định';
    final result = await showTaskPresetEditorDialog(
      context,
      title: '⚙ Cài riêng: ${profile.username} (${profile.serverCode})',
      subtitle: existing != null
          ? 'Tài khoản này đang dùng cấu hình riêng (ưu tiên cao nhất).'
          : 'Đang kế thừa: $fallbackLabel · lưu để cài nhiệm vụ riêng cho acc này.',
      initialPreset: resolved.preset,
      hasExistingOverride: existing != null,
      clearButtonLabel: 'Xóa cài riêng',
    );
    if (!mounted || result == null) return;
    setState(() {
      if (result.cleared) {
        accountPresets.remove(key);
      } else if (result.preset != null) {
        accountPresets[key] = result.preset!;
      }
    });
    await TaskPresetStorage.saveAccountPresets(accountPresets);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result.cleared
              ? '${profile.username} đã quay về kế thừa $fallbackLabel.'
              : 'Đã lưu cấu hình riêng cho ${profile.username}!',
        ),
      ),
    );
  }

  Future<void> _renameGroupDialog(String oldName) async {
    final ctrl = TextEditingController(text: oldName);
    final nextName = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Đổi tên nhóm'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Tên nhóm mới',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, ctrl.text.trim()),
            child: const Text('Lưu'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (!mounted || nextName == null || nextName.isEmpty || nextName == oldName) {
      return;
    }
    if (groups.contains(nextName)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Nhóm "$nextName" đã tồn tại.')),
      );
      return;
    }
    setState(() {
      final idx = groups.indexOf(oldName);
      if (idx >= 0) groups[idx] = nextName;
      for (var i = 0; i < profiles.length; i++) {
        if (profiles[i].group == oldName) {
          profiles[i] = profiles[i].copyWith(group: nextName);
        }
      }
      final movedPreset = groupPresets.remove(oldName);
      if (movedPreset != null) {
        groupPresets[nextName] = movedPreset;
      }
      if (_selectedGroupFilter == oldName) {
        _selectedGroupFilter = nextName;
      }
    });
    await saveProfiles();
    await TaskPresetStorage.saveGroupPresets(groupPresets);
  }

  Future<void> _deleteGroupDialog(String groupName) async {
    final memberCount = profiles.where((p) => p.group == groupName).length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Xóa nhóm "$groupName"?'),
        content: Text(
          memberCount > 0
              ? '$memberCount tài khoản trong nhóm sẽ chuyển về Chưa phân nhóm (không bị xóa tài khoản).'
              : 'Nhóm này chưa có tài khoản nào.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Hủy'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFFEF4444),
            ),
            child: const Text('Xóa nhóm'),
          ),
        ],
      ),
    );
    if (!mounted || ok != true) return;
    setState(() {
      groups.remove(groupName);
      groupPresets.remove(groupName);
      for (var i = 0; i < profiles.length; i++) {
        if (profiles[i].group == groupName) {
          profiles[i] = profiles[i].copyWith(group: '');
        }
      }
      if (_selectedGroupFilter == groupName) {
        _selectedGroupFilter = '__all__';
      }
    });
    await saveProfiles();
    await TaskPresetStorage.saveGroupPresets(groupPresets);
  }

  Future<void> _copyGroupPresetDialog(String targetGroup) async {
    final otherGroups = groups.where((g) => g != targetGroup).toList();
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text('Sao chép cấu hình cho nhóm "$targetGroup"'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, '__default__'),
            child: const ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.settings_backup_restore),
              title: Text('Từ Nhiệm vụ mặc định hiện tại'),
              subtitle: Text('Tạo bản sao riêng từ bảng nhiệm vụ mặc định'),
            ),
          ),
          for (final g in otherGroups)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, g),
              child: ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  Icons.folder_copy,
                  color: groupPresets.containsKey(g)
                      ? const Color(0xFF10B981)
                      : null,
                ),
                title: Text('Từ nhóm "$g"'),
                subtitle: Text(
                  groupPresets.containsKey(g)
                      ? 'Cấu hình riêng (${groupPresets[g]!.enabledTasks.length} mục · ${groupPresets[g]!.runsPerDay} lượt/ngày)'
                      : 'Đang dùng cấu hình Mặc định',
                ),
              ),
            ),
        ],
      ),
    );
    if (!mounted || choice == null) return;
    final src = choice == '__default__'
        ? _currentGlobalDefaultPreset()
        : (groupPresets[choice] ?? _currentGlobalDefaultPreset());
    setState(() {
      groupPresets[targetGroup] = src.copyWith();
    });
    await TaskPresetStorage.saveGroupPresets(groupPresets);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Đã sao chép cấu hình vào nhóm "$targetGroup" (${src.enabledTasks.length} mục). Bạn có thể bấm Cài nhiệm vụ nhóm để tinh chỉnh thêm!',
        ),
      ),
    );
  }

  Future<void> _runGroupNow(String groupName) async {
    final members = profiles.where((p) => p.group == groupName).toList();
    if (members.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Nhóm "$groupName" chưa có tài khoản nào.')),
      );
      return;
    }
    final enabledMembers = members.where((p) => p.selected).toList();
    await _startAuto(
      overrideProfiles: enabledMembers.isNotEmpty ? enabledMembers : members,
    );
  }

  Future<void> _reloadCloudRunner() async {
    _cloudPollTimer?.cancel();
    _cloudPollTimer = null;
    final cfg = await CloudConnectionConfig.load();
    if (!cfg.isConfigured || !cfg.autoConnect) {
      _cloudBridge = cfg.isConfigured ? CloudRunnerBridge(cfg) : null;
      return;
    }
    _cloudBridge = CloudRunnerBridge(cfg);
    // Keep Android Foreground Service + WakeLock + WifiLock alive 24/7 so Cloud Phone stays online.
    if (canDrawOverlays && !overlayVisible) {
      channel.invokeMethod('showOverlay').then((_) => checkOverlay()).catchError((_) {});
    }
    _cloudPollTick();
    _cloudPollTimer = Timer.periodic(
      const Duration(seconds: 8),
      (_) => _cloudPollTick(),
    );
  }

  void _drainPendingCloudCommands() {
    if (_cloudCommandBusy || _autoBusy || _pendingCloudCommands.isEmpty) return;
    final next = _pendingCloudCommands.removeAt(0);
    _cloudCommandBusy = true;
    unawaited(
      _executeCloudCommand(next).whenComplete(() {
        _cloudCommandBusy = false;
        if (mounted) _drainPendingCloudCommands();
      }),
    );
  }

  List<String>? _resolvePriorityBossTasks(Object? rawPriorityBoss) {
    if (rawPriorityBoss == null) return null;
    final tokens = <String>[];
    if (rawPriorityBoss is List) {
      for (final item in rawPriorityBoss) {
        final s = item.toString().trim();
        if (s.isNotEmpty) tokens.add(s);
      }
    } else {
      final raw = rawPriorityBoss.toString().trim();
      if (raw.isEmpty) return null;
      for (final part in raw.split(',')) {
        final s = part.trim();
        if (s.isNotEmpty) tokens.add(s);
      }
    }
    if (tokens.isEmpty) return null;
    final matched = <String>{};
    for (final token in tokens) {
      if (tasks.containsKey(token)) {
        matched.add(token);
        continue;
      }
      final low = token.toLowerCase();
      if (low.contains('mông cổ') ||
          low.contains('mong co') ||
          low.contains('mongco')) {
        matched.add('Boss Mông Cổ (12h-14h)');
      }
      if (low.contains('cát nhĩ đan') ||
          low.contains('cat nhi dan') ||
          low.contains('catnhidan') ||
          low.contains('tam phiên') ||
          low.contains('tam phien') ||
          low.contains('tamphien')) {
        matched.add('Boss Cát Nhĩ Đan (20h-21h)');
      }
    }
    return matched.isEmpty ? null : matched.toList();
  }

  Future<void> _cloudPollTick() async {
    final bridge = _cloudBridge;
    if (bridge == null || !bridge.isReady || _cloudPollInFlight) return;
    _cloudPollInFlight = true;
    try {
      await bridge.sendHeartbeat(
        status: _autoBusy
            ? (_customOverlayStatus ?? 'Đang chạy: ${scheduler.activeTask ?? 'AUTO'}')
            : (_autoMessage ?? 'Sẵn sàng'),
        accessibilityEnabled: accessibilityEnabled,
        activeAccount: scheduler.activeProfile,
        activeTask: scheduler.activeTask,
        progress: [
          ?_autoMessage,
          for (final l in scheduler.runLogs.take(6))
            '${l.username} (${l.serverCode}): ${l.status}',
        ],
      );
      final busy = _cloudCommandBusy || _autoBusy;
      final commands = await bridge.pollCommands(onlyStop: busy);
      if (_cloudLastError != null && mounted) {
        setState(() => _cloudLastError = null);
      } else {
        _cloudLastError = null;
      }
      for (final cmd in commands) {
        if (cmd.action == 'stop' || cmd.action == 'pause') {
          _pendingCloudCommands.removeWhere((c) => c.action == 'run_accounts');
          stopAuto();
          continue;
        }
        final alreadyQueued =
            cmd.id.isNotEmpty && _pendingCloudCommands.any((c) => c.id == cmd.id);
        if (!alreadyQueued) {
          _pendingCloudCommands.add(cmd);
        }
      }
      _drainPendingCloudCommands();
    } catch (e) {
      // Transient network errors auto-retry on next 8s tick; surface last error for diagnostics.
      final msg = 'Lỗi kết nối Cloud: $e';
      if (_cloudLastError != msg) {
        _cloudLastError = msg;
        if (mounted) setState(() {});
      }
    } finally {
      _cloudPollInFlight = false;
    }
  }

  Future<void> _executeCloudCommand(CloudRunnerCommand cmd) async {
    if (cmd.action == 'stop' || cmd.action == 'pause') {
      _pendingCloudCommands.removeWhere((c) => c.action == 'run_accounts');
      stopAuto();
      return;
    }
    if (cmd.action == 'sync') {
      final bridge = _cloudBridge;
      if (bridge == null || !bridge.isReady) return;
      try {
        final bundle = await bridge.syncFromCloud(commandId: cmd.id);
        await CloudRunnerBridge.applySyncBundleToLocal(
          bundle,
          scheduler: scheduler,
        );
        for (final item in bundle.accounts) {
          if (item.id.isNotEmpty) {
            _cloudAccountIdsByKey[_cloudAccountKey(
              item.profile.username,
              item.profile.server,
            )] = item.id;
          }
        }
        await Future.wait([
          loadProfiles(),
          _loadPresets(),
          _loadSavedTasks(),
          _loadAttemptLimits(),
          loadProgress(),
        ]);
        _cloudLastError = null;
        await bridge.completeCommand(cmd.id);
        if (mounted) setState(() {});
      } catch (e) {
        _cloudLastError = 'Đồng bộ Cloud thất bại: $e';
        if (mounted) setState(() {});
      }
      return;
    }
    if (cmd.action == 'find_seat') {
      final query = (cmd.payload['query'] as String? ?? '').trim();
      final searchId = cmd.payload['searchId'] as String?;
      if (query.isEmpty) return;
      await _startOverlaySeatSearch(query, cloudSearchId: searchId);
      return;
    }
    if (cmd.action == 'run_accounts') {
      if (_autoBusy) return;
      final rawAccs = (cmd.payload['accounts'] as List?) ?? const [];
      if (rawAccs.isEmpty) {
        await _cloudBridge?.completeCommand(cmd.id);
        return;
      }

      final batchProfiles = <AccountProfile>[];
      final overrides = <String, ProfileTaskPreset>{};
      var profilesMutated = false;
      var schedulerMutated = false;

      for (final raw in rawAccs) {
        if (raw is! Map) continue;
        final m = Map<String, dynamic>.from(raw);
        final username = (m['username'] as String? ?? '').trim();
        final server = m['server'] is num ? (m['server'] as num).toInt() : 1;
        if (username.isEmpty) continue;
        final prof = AccountProfile(
          username: username,
          server: server > 0 ? server : 1,
          character: (m['character'] as String? ?? '').trim(),
          selected: true,
        );
        final cloudKey = _cloudAccountKey(prof.username, prof.server);
        if (m['accountId'] is String && (m['accountId'] as String).isNotEmpty) {
          _cloudAccountIdsByKey[cloudKey] = m['accountId'] as String;
        }
        final existingIdx = profiles.indexWhere(
          (p) => _cloudAccountKey(p.username, p.server) == cloudKey,
        );
        final effectiveProfile = existingIdx >= 0
            ? profiles[existingIdx].copyWith(selected: true)
            : prof;
        if (existingIdx < 0) {
          profiles.add(prof);
          profilesMutated = true;
        }

        final cfg = m['config'] is Map
            ? Map<String, dynamic>.from(m['config'] as Map)
            : const <String, dynamic>{};
        final rawTasks = ((m['flutterTasks'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList();
        final priorityBossTasks = _resolvePriorityBossTasks(m['priorityBoss']);
        final effectiveTasks = (priorityBossTasks != null &&
                priorityBossTasks.isNotEmpty)
            ? priorityBossTasks
            : (rawTasks.isNotEmpty
                ? rawTasks
                : CloudRunnerBridge.cloudConfigToTaskList(cfg));

        final basePreset = ProfileTaskPreset.fromCloudConfig(cfg, effectiveTasks);
        final mergedTasks = Map<String, bool>.from(basePreset.tasks);
        for (final t in effectiveTasks) {
          mergedTasks[t] = true;
        }
        overrides[TaskPresetStorage.accountKey(effectiveProfile)] =
            basePreset.copyWith(tasks: mergedTasks);

        if (cfg['loginConflictMode'] is String) {
          scheduler.loginConflictMode =
              LoginConflictMode.fromId(cfg['loginConflictMode'] as String);
          schedulerMutated = true;
        }
        if (cfg['conflictWaitSeconds'] is num) {
          final secs = (cfg['conflictWaitSeconds'] as num).toInt();
          scheduler.conflictWaitMinutes = ((secs + 59) ~/ 60).clamp(1, 240);
          schedulerMutated = true;
        }

        batchProfiles.add(effectiveProfile);
      }

      if (batchProfiles.isEmpty) {
        await _cloudBridge?.completeCommand(cmd.id);
        return;
      }

      if (profilesMutated) {
        await saveProfiles();
      }
      if (schedulerMutated) {
        await scheduler.save();
      }
      _activeCloudCommandId = cmd.id;
      _cloudRunOverridesByProfileKey
        ..clear()
        ..addAll(overrides);
      if (mounted) setState(() {});
      await _startAuto(overrideProfiles: batchProfiles);
    }
  }

  Future<void> _consumePendingOverlayCommand() async {
    try {
      final cmd = await channel.invokeMethod<String>(
        'consumePendingOverlayCommand',
      );
      if (cmd != null && cmd.isNotEmpty) {
        await _handleOverlayCommand(cmd);
      }
    } catch (_) {}
  }

  Future<void> _handleOverlayCommand(String cmd) async {
    if (cmd == 'start') {
      await _startAuto();
    } else if (cmd == 'stop') {
      stopAuto();
    } else if (cmd.startsWith('find_seat:')) {
      await _startOverlaySeatSearch(cmd.substring('find_seat:'.length));
    }
  }

  Future<void> _loadSavedTasks() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_savedTasksKey);
    if (raw == null) return;
    try {
      final map = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      if (!mounted) return;
      setState(() {
        for (final entry in map.entries) {
          if (tasks.containsKey(entry.key) && entry.value is bool) {
            tasks[entry.key] = entry.value as bool;
          }
        }
      });
    } catch (_) {}
  }

  Future<void> _saveSelectedTasks() async {
    final prefs = _attemptPreferences ?? await SharedPreferences.getInstance();
    await prefs.setString(_savedTasksKey, jsonEncode(tasks));
  }

  Future<void> loadProgress() async {
    await scheduler.load();
    if (mounted) {
      setState(() {
        _prisonMode = scheduler.prisonMode;
        _sitPhuConfig = scheduler.sitPhuConfig;
        _sitInstitutesConfig = scheduler.sitInstitutesConfig;
        _nhatKyConfig = scheduler.nhatKyConfig;
        _nhatKyRetainerController.text = _nhatKyConfig.designatedRetainer;
      });
    }
  }

  void stopAuto() {
    _pendingCloudCommands.removeWhere((c) => c.action == 'run_accounts');
    gameEngine.stop();
    scheduler.stop();
    _customOverlayStatus = null;
    _syncOverlayStatus();
    if (mounted) setState(() {});
  }

  Future<void> _startOverlaySeatSearch(
    String query, {
    String? cloudSearchId,
  }) async {
    final cleanQuery = query.trim();
    if (cleanQuery.isEmpty) {
      if (mounted) {
        setState(() => _autoMessage = 'Nhập tên acc cần tìm trong Quan Phủ.');
      }
      _syncOverlayStatus();
      return;
    }
    if (!accessibilityEnabled) {
      await checkAccessibility();
    }
    if (_autoBusy || !accessibilityEnabled) {
      if (!accessibilityEnabled && mounted) {
        setState(() => _autoMessage = 'Hãy bật Trợ năng trước khi tìm vị trí.');
        _syncOverlayStatus();
      }
      return;
    }
    setState(() {
      _autoBusy = true;
      _customOverlayStatus = 'Đang tìm: $cleanQuery...';
      _autoMessage = null;
    });
    _syncOverlayStatus();
    gameEngine.reset();
    try {
      await checkScreenCapturePermission();
      if (needsScreenCapturePermission) {
        final granted = await channel.invokeMethod<bool>(
              'requestScreenCapturePermission',
            ) ??
            false;
        await checkScreenCapturePermission();
        if (!granted || needsScreenCapturePermission) {
          if (mounted) {
            setState(() => _autoMessage =
                'Cần cấp quyền chụp màn hình để tìm trên Android dưới 11.');
          }
          return;
        }
      }
      if (!await gameEngine.openGame()) {
        if (mounted) setState(() => _autoMessage = 'Không mở được game.');
        return;
      }
      final result = await gameEngine.findQuanPhuSeatLocation(
        cleanQuery,
        onProgress: (progress) {
          _customOverlayStatus = progress;
          _syncOverlayStatus();
        },
      );
      await scheduler.recordSeatSearch(cleanQuery, result);
      try {
        await _cloudBridge?.pushSeatSearchResult(
          searchId: cloudSearchId,
          query: cleanQuery,
          result: result,
        );
      } catch (_) {}
      if (mounted) {
        setState(() => _autoMessage = result);
      }
    } on Object catch (error) {
      if (mounted) {
        setState(() => _autoMessage = 'Lỗi tìm vị trí: $error');
      }
    } finally {
      _customOverlayStatus = null;
      if (mounted) setState(() => _autoBusy = false);
      _syncOverlayStatus();
    }
  }

  Future<void> _startAuto({List<AccountProfile>? overrideProfiles}) async {
    if (_autoBusy) return;
    if (!accessibilityEnabled) {
      await checkAccessibility();
    }
    if (!accessibilityEnabled) {
      _cloudRunOverridesByProfileKey.clear();
      _activeCloudCommandId = null;
      if (mounted) {
        setState(
          () => _autoMessage = 'Trợ năng chưa bật. Hãy bật Trợ năng TLQLG trước.',
        );
      }
      _syncOverlayStatus();
      return;
    }
    if (profiles.isEmpty) {
      await loadProfiles();
    }
    final selectedProfiles = overrideProfiles ??
        profiles.where((profile) => profile.selected).toList();
    if (selectedProfiles.isEmpty) {
      _cloudRunOverridesByProfileKey.clear();
      _activeCloudCommandId = null;
      setState(
        () => _autoMessage = 'Chọn ít nhất một hồ sơ và một nhiệm vụ.',
      );
      _syncOverlayStatus();
      return;
    }
    final supported = {
      ...ProfileTaskPreset.allSupportedTasks,
      'Xử lý nội các',
    };

    // Resolve each profile's exact preset (Cloud override > Account > Group > Default).
    final runPlan = <({AccountProfile profile, ResolvedProfilePreset resolved})>[];
    for (final profile in selectedProfiles) {
      final resolved = _resolveProfilePreset(profile);
      final pTasks = resolved.preset.enabledTasks;
      if (pTasks.isEmpty) continue;
      if (!supported.containsAll(pTasks)) {
        _cloudRunOverridesByProfileKey.clear();
        _activeCloudCommandId = null;
        setState(
          () => _autoMessage = 'Một số nhiệm vụ đã chọn chưa có luồng thực thi.',
        );
        _syncOverlayStatus();
        return;
      }
      runPlan.add((profile: profile, resolved: resolved));
    }

    if (runPlan.isEmpty) {
      _cloudRunOverridesByProfileKey.clear();
      _activeCloudCommandId = null;
      setState(
        () => _autoMessage = 'Chọn ít nhất một hồ sơ và một nhiệm vụ.',
      );
      _syncOverlayStatus();
      return;
    }

    setState(() {
      _autoBusy = true;
      _autoMessage = null;
    });
    _syncOverlayStatus();
    gameEngine.reset();
    final savedPrisonMode = _prisonMode;
    final savedSitPhu = _sitPhuConfig;
    final savedSitInst = _sitInstitutesConfig;
    final savedNhatKy = _nhatKyConfig;
    final savedExt = scheduler.extendedConfig;
    RunLogEntry? preRunTopLog;
    var logsSnapshotCaptured = false;
    try {
      await checkScreenCapturePermission();
      if (needsScreenCapturePermission) {
        final granted = await channel.invokeMethod<bool>(
              'requestScreenCapturePermission',
            ) ??
            false;
        await checkScreenCapturePermission();
        if (!granted || needsScreenCapturePermission) {
          if (mounted) {
            setState(() => _autoMessage =
                'Cần cấp quyền chụp màn hình để chạy trên Android dưới 11.');
          }
          return;
        }
      }
      await scheduler.load();
      preRunTopLog = scheduler.runLogs.isNotEmpty ? scheduler.runLogs.first : null;
      logsSnapshotCaptured = true;
      final libraryPrefs =
          _attemptPreferences ?? await SharedPreferences.getInstance();
      if (gameEngine.cancelled) return;
      if (!await gameEngine.openGame()) {
        if (mounted) setState(() => _autoMessage = 'Không mở được game.');
        return;
      }
      if (gameEngine.cancelled) return;
      String? lastProfile;
      String? lastTask;
      final allSkippedReasons = <String>[];
      for (final item in runPlan) {
        if (gameEngine.cancelled) break;
        final profile = item.profile;
        final preset = item.resolved.preset;
        final orderedTasks = _optimizeTaskOrder(preset.enabledTasks);
        scheduler.prisonMode = preset.prisonMode;
        scheduler.sitPhuConfig = preset.sitPhuConfig;
        scheduler.sitInstitutesConfig = preset.sitInstitutesConfig;
        scheduler.nhatKyConfig = preset.nhatKyConfig;
        scheduler.extendedConfig = preset.extendedConfig;
        await scheduler.run(
          profiles: [profile],
          tasks: orderedTasks,
          requestedLimits: preset.requestedLimits,
          getLoginIssue: () => gameEngine.loginIssue,
        login: (profile) async {
          gameEngine.loginIssue = null;
          lastProfile = profile.username;
          // Fast-path when user explicitly enabled "Chạy thẳng acc đang mở" for single-account run.
          if (_skipAccountSwitch && runPlan.length == 1) {
            return TaskOutcome.completed;
          }
          try {
            final outcome = await gameEngine.loginRecognizedProfile(profile);
            final issue = gameEngine.loginIssue;
            if (mounted && outcome == TaskOutcome.uncertain && issue != null) {
              setState(() => _autoMessage = issue);
            }
            return outcome;
          } on Object catch (error) {
            gameEngine.loginIssue ??= 'Lỗi đăng nhập: $error';
            return TaskOutcome.uncertain;
          }
        },
        execute: (profile, task, limit) async {
          final taskIdx = orderedTasks.indexOf(task);
          final nextTask = (taskIdx >= 0 && taskIdx + 1 < orderedTasks.length)
              ? orderedTasks[taskIdx + 1]
              : null;
          gameEngine.stayInCity =
              _isCityTask(task) && nextTask != null && _isCityTask(nextTask);
          try {
            return await switch (task) {
              'Phủ trạch' => gameEngine.runEstate(
                  tapGameBack: gameEngine.tapGameBack,
                  recoverToEstate: () => gameEngine.recoverToEstate(
                    tapGameBack: gameEngine.tapGameBack,
                    closeDialog: gameEngine.closeModalDialog,
                    muteNotice: gameEngine.muteEstateNotice,
                  ),
                  recordActivity: (activity, count) async {
                    final counts = scheduler.confirmedAttempts.putIfAbsent(
                      scheduler.key(profile),
                      () => <String, int>{},
                    );
                    counts.update(
                      'Phủ trạch · $activity',
                      (previous) => previous + count,
                      ifAbsent: () => count,
                    );
                    await scheduler.save();
                  },
                ),
              'Binh khố' => gameEngine.craftFreeEquipment(
                  limit: limit!,
                  tapGameBack: gameEngine.tapGameBack,
                ),
              'Hoàng cung' => gameEngine.collectImperialCourtReward(
                  tapGameBack: gameEngine.tapGameBack,
                ),
              'Xử lý nội các' => gameEngine.runCabinetAffairs(
                  tapGameBack: gameEngine.tapGameBack,
                ),
              'Lưu đày' => gameEngine.collectExileReward(
                  hasReadyBadge: gameEngine.exileReadyBadge,
                  tapGameBack: gameEngine.tapGameBack,
                ),
              'Nhà lao' => () async {
                  final plan = scheduler.resolvePrisonPlan(profile);
                  if (plan.skip) {
                    await scheduler.recordPrisonCycleStep(
                      profile,
                      cycleDay: plan.cycleDay,
                    );
                    return (
                      outcome: TaskOutcome.noFreeAttempts,
                      confirmedAttempts: 0,
                    );
                  }
                  final res = await gameEngine.runPrison(
                    ensureQuickEducation: gameEngine.ensureQuickEducation,
                    tapGameBack: gameEngine.tapGameBack,
                    maxPrisoners: plan.maxPrisoners,
                  );
                  if (res.outcome == TaskOutcome.completed ||
                      res.outcome == TaskOutcome.noFreeAttempts) {
                    await scheduler.recordPrisonCycleStep(
                      profile,
                      cycleDay: plan.cycleDay,
                    );
                  }
                  return res;
                }(),
              'Thảo phạt' || 'Thông thương' => gameEngine.runQuickResourceTask(
                  task: task,
                  limit: limit!,
                  tapGameBack: gameEngine.tapGameBack,
                ),
              'Thăm hỏi' => gameEngine.runVisits(
                  tapGameBack: gameEngine.tapGameBack,
                ),
              'Tàng Kinh Các' => gameEngine.inviteLibraryTutor(
                  tapGameBack: gameEngine.tapGameBack,
                ),
              'Thư viện' => gameEngine.runLibraryStudy(
                  tapGameBack: gameEngine.tapGameBack,
                  preferredRetainers: libraryPrefs.getStringList(
                        'library_retainers:${scheduler.key(profile)}',
                      ) ??
                      const <String>[],
                  onRememberRetainers: (retainers) async {
                    await libraryPrefs.setStringList(
                      'library_retainers:${scheduler.key(profile)}',
                      retainers,
                    );
                  },
                ),
              'Bảng xếp hạng' => gameEngine.collectRankingWorship(
                  tapGameBack: gameEngine.tapGameBack,
                ),
              'Hòm thư' => gameEngine.collectDailyMail(
                  tapGameBack: gameEngine.tapGameBack,
                  closeDialog: gameEngine.closeModalDialog,
                ),
              'Trưng thu quan phủ' => gameEngine.collectQuanPhuStrongholds(
                  tapGameBack: gameEngine.tapGameBack,
                ),
              'Tự ngồi phủ' => gameEngine.sitQuanPhuEstate(
                  profile: profile,
                  config: scheduler.sitPhuConfig,
                  tapGameBack: gameEngine.tapGameBack,
                ),
              'Tự ngồi quan/thư/thương' => gameEngine.sitQuanPhuInstitutes(
                  profile: profile,
                  config: scheduler.sitInstitutesConfig,
                  tapGameBack: gameEngine.tapGameBack,
                ),
              'Nhất kỵ đương thiên' => gameEngine.runNhatKyDuongThien(
                  config: scheduler.nhatKyConfig,
                  tapGameBack: gameEngine.tapGameBack,
                ),
              'Ngân hiệu' => gameEngine.runBankExchange(
                  tapGameBack: gameEngine.tapGameBack,
                ),
              'Liên minh' => gameEngine.runAlliance(
                  config: scheduler.extendedConfig.alliance,
                  tapGameBack: gameEngine.tapGameBack,
                ),
              'Nha môn' => gameEngine.runYamen(
                  tapGameBack: gameEngine.tapGameBack,
                ),
              'Diễn võ' => gameEngine.runArena(
                  tapGameBack: gameEngine.tapGameBack,
                ),
              'Mỏ tài nguyên' => gameEngine.runResourceMines(
                  zones: scheduler.extendedConfig.mineZones,
                  tapGameBack: gameEngine.tapGameBack,
                ),
              'Boss Mông Cổ (12h-14h)' => () async {
                  final res = await gameEngine.runGoldenHourBoss(
                    isEveningBoss: false,
                    retainerLimit: scheduler.extendedConfig.bossRetainerLimit,
                    tapGameBack: gameEngine.tapGameBack,
                  );
                  if (res.outcome == TaskOutcome.completed) {
                    await scheduler.recordGoldenBossDone(profile, 'mongco');
                  }
                  return res;
                }(),
              'Boss Cát Nhĩ Đan (20h-21h)' => () async {
                  final res = await gameEngine.runGoldenHourBoss(
                    isEveningBoss: true,
                    retainerLimit: scheduler.extendedConfig.bossRetainerLimit,
                    tapGameBack: gameEngine.tapGameBack,
                  );
                  if (res.outcome == TaskOutcome.completed) {
                    await scheduler.recordGoldenBossDone(profile, 'catnhidan');
                  }
                  return res;
                }(),
              'Phúc lợi' => gameEngine.runWelfareClaim(
                  tapGameBack: gameEngine.tapGameBack,
                ),
              'NV Ngày & Thành tựu' => gameEngine.runDailyQuestsAndAchievements(
                  tapGameBack: gameEngine.tapGameBack,
                ),
              'Tăng cấp môn khách' => gameEngine.runRetainerLevelUp(
                  limit: 10,
                  tapGameBack: gameEngine.tapGameBack,
                ),
              'Vượt ải' => gameEngine.runCampaignStages(
                  limit: 16,
                  tapGameBack: gameEngine.tapGameBack,
                ),
              'Thưởng sự kiện' => gameEngine.runEventRewardsClaim(
                  tapGameBack: gameEngine.tapGameBack,
                ),
              'Ghép thư miễn phí' => gameEngine.runFreeBagCraft(
                  tapGameBack: gameEngine.tapGameBack,
                ),
              _ => throw StateError('Unsupported task: $task'),
            };
          } on Object catch (error) {
            gameEngine.loginIssue ??= 'Lỗi tác vụ $task: $error';
            return (outcome: TaskOutcome.uncertain, confirmedAttempts: 0);
          }
        },
        recoverAfterFailure: () async {
          try {
            return await gameEngine.recoverToEstate(
              tapGameBack: gameEngine.tapGameBack,
              closeDialog: gameEngine.closeModalDialog,
              muteNotice: gameEngine.muteEstateNotice,
            );
          } on Object catch (error) {
            gameEngine.loginIssue ??= 'Lỗi khôi phục Phủ trạch: $error';
            return false;
          }
        },
        onUpdate: () {
          if (scheduler.activeTask != null) lastTask = scheduler.activeTask;
          if (scheduler.activeProfile != null) {
            final p = selectedProfiles
                .where((e) => scheduler.key(e) == scheduler.activeProfile)
                .firstOrNull;
            if (p != null) lastProfile = p.username;
          }
          _syncOverlayStatus();
          if (mounted) setState(() {});
        },
        );
        allSkippedReasons.addAll(scheduler.skippedReasons);
        if (!gameEngine.cancelled) {
          await scheduler.recordCycleCompleted(profile);
        }
      }
      if (mounted && allSkippedReasons.isNotEmpty) {
        final detail = gameEngine.loginIssue?.trim();
        setState(() {
          _autoMessage =
              'Đã chạy xong lượt (bỏ qua: ${allSkippedReasons.join(', ')}).'
              '${detail == null || detail.isEmpty ? '' : '\n$detail'}';
        });
      } else if (mounted &&
          _autoMessage == null &&
          (scheduler.status == 'Task needs review' ||
              scheduler.status == 'Login needs review')) {
        setState(() {
          _autoMessage = gameEngine.loginIssue ??
              'Tạm dừng ở ${lastProfile ?? 'tài khoản'} (${lastTask ?? 'tác vụ'}): chưa xác nhận được màn hình.';
        });
      } else if (mounted &&
          _autoMessage == null &&
          scheduler.status == 'Run finished') {
        setState(() => _autoMessage = 'Đã hoàn tất lượt AUTO.');
      }
    } on Object catch (error) {
      if (mounted) {
        final issue = gameEngine.loginIssue?.trim();
        setState(() {
          _autoMessage = issue == null || issue.isEmpty
              ? 'Dừng AUTO: $error'
              : '$issue ($error)';
        });
      }
    } finally {
      gameEngine.stayInCity = false;
      _cloudRunOverridesByProfileKey.clear();
      scheduler.prisonMode = savedPrisonMode;
      scheduler.sitPhuConfig = savedSitPhu;
      scheduler.sitInstitutesConfig = savedSitInst;
      scheduler.nhatKyConfig = savedNhatKy;
      scheduler.extendedConfig = savedExt;
      if (mounted) setState(() => _autoBusy = false);
      _syncOverlayStatus();
      // Push ONLY newly generated run logs to TLQLG Cloud Server if paired.
      final bridge = _cloudBridge;
      final cmdId = _activeCloudCommandId;
      _activeCloudCommandId = null;
      if (bridge != null && bridge.isReady) {
        final newlyGenerated = <RunLogEntry>[];
        if (logsSnapshotCaptured) {
          for (final entry in scheduler.runLogs) {
            if (preRunTopLog != null &&
                (identical(entry, preRunTopLog) ||
                    (entry.timestampMs == preRunTopLog.timestampMs &&
                        entry.username == preRunTopLog.username &&
                        entry.server == preRunTopLog.server &&
                        entry.status == preRunTopLog.status))) {
              break;
            }
            newlyGenerated.add(entry);
            if (newlyGenerated.length >= runPlan.length) break;
          }
        }
        final toPush = newlyGenerated.reversed.toList();
        for (var i = 0; i < toPush.length; i++) {
          final entry = toPush[i];
          final k = _cloudAccountKey(entry.username, entry.server);
          final isLast = i == toPush.length - 1;
          try {
            await bridge.pushRunLog(
              entry,
              accountId: _cloudAccountIdsByKey[k],
              commandId: isLast ? cmdId : null,
            );
          } catch (e) {
            _cloudLastError = 'Đẩy log Cloud lỗi: $e';
          }
        }
        if (toPush.isEmpty && cmdId != null && cmdId.isNotEmpty) {
          await bridge.completeCommand(cmdId);
        }
      }
    }
  }

  Future<void> loadProfiles() async {
    final saved = await ProfileStorage.load();
    final savedGroups = await ProfileStorage.loadGroups();
    final mergedGroups = {
      ...savedGroups,
      ...saved.map((p) => p.group).where((g) => g.isNotEmpty),
    }.toList();
    if (!mounted) return;
    setState(() {
      profiles = saved;
      groups = mergedGroups;
    });
  }

  Future<void> saveProfiles() async {
    await ProfileStorage.save(profiles);
    await ProfileStorage.saveGroups(groups);
  }

  Future<void> _addGroupDialog() async {
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Tạo nhóm tài khoản'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Tên nhóm (VD: Acc chính, Acc phụ)',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, ctrl.text.trim()),
            child: const Text('Tạo'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (!mounted || name == null || name.isEmpty) return;
    if (!groups.contains(name)) {
      setState(() {
        groups.add(name);
        _selectedGroupFilter = name;
      });
      await ProfileStorage.saveGroups(groups);
    }
  }

  Future<void> _bulkImportDialog() async {
    final serverCtrl = TextEditingController(text: '552');
    final rawCtrl = TextEditingController();
    var targetGroup =
        (_selectedGroupFilter != '__all__' && _selectedGroupFilter != '__none__')
            ? _selectedGroupFilter
            : '';

    final imported = await showDialog<List<AccountProfile>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Nhập hàng loạt hồ sơ'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: serverCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Server mặc định',
                    prefixText: 'VNM-S',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                if (groups.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: targetGroup,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Gán vào nhóm',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: '',
                        child: Text('Chưa phân nhóm'),
                      ),
                      for (final g in groups)
                        DropdownMenuItem(value: g, child: Text(g)),
                    ],
                    onChanged: (v) =>
                        setDialogState(() => targetGroup = v ?? ''),
                  ),
                ],
                const SizedBox(height: 8),
                TextField(
                  controller: rawCtrl,
                  maxLines: 6,
                  decoration: const InputDecoration(
                    labelText: 'Mỗi dòng: tai_khoan|server|ten_nhan_vat',
                    hintText: 'acc01|552|Gia Hân\nacc02|563|Tư Hà Nội',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () {
                final sv = int.tryParse(serverCtrl.text.trim()) ?? 1;
                final parsed = ProfileStorage.parseBulkProfiles(
                  rawCtrl.text,
                  defaultServer: sv > 0 ? sv : 1,
                  group: targetGroup,
                );
                Navigator.pop(context, parsed);
              },
              child: const Text('Thêm danh sách'),
            ),
          ],
        ),
      ),
    );
    serverCtrl.dispose();
    rawCtrl.dispose();

    if (!mounted || imported == null || imported.isEmpty) return;
    var added = 0;
    setState(() {
      for (final p in imported) {
        final exists = profiles.any(
          (e) =>
              e.username.toLowerCase() == p.username.toLowerCase() &&
              e.server == p.server,
        );
        if (!exists) {
          profiles.add(p);
          added++;
        }
      }
    });
    await saveProfiles();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Đã thêm $added hồ sơ mới.')),
    );
  }

  Future<void> changeProfile([int? index]) async {
    final profile = await editProfile(
      context,
      existing: index == null ? null : profiles[index],
      groups: groups,
    );

    if (!mounted || profile == null) return;

    final duplicate = profiles.asMap().entries.any(
      (entry) =>
          entry.key != index &&
          entry.value.username == profile.username &&
          entry.value.server == profile.server,
    );

    if (duplicate) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Hồ sơ đã tồn tại')),
      );
      return;
    }

    setState(() {
      if (profile.group.isNotEmpty && !groups.contains(profile.group)) {
        groups.add(profile.group);
      }
      if (index == null) {
        profiles.add(profile);
      } else {
        profiles[index] = profile;
      }
    });

    await saveProfiles();
  }

  Future<void> deleteProfile(int index) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Xóa hồ sơ?'),
        content: Text(
          '${profiles[index].username} - ${profiles[index].serverCode}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Hủy'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );

    if (!mounted || confirmed != true) return;

    setState(() {
      profiles.removeAt(index);
    });

    await saveProfiles();
  }

  Future<void> selectProfile(int index, bool selected) async {
    setState(() {
      profiles[index] = profiles[index].copyWith(selected: selected);
    });
    await saveProfiles();
  }

  Future<void> togglePinProfile(int index) async {
    setState(() {
      profiles[index] = profiles[index].copyWith(
        pinned: !profiles[index].pinned,
      );
    });
    await saveProfiles();
  }

  List<int> _filteredProfileIndices() {
    final query = _profileSearchCtrl.text.trim().toLowerCase();
    final indices = <int>[];
    for (var i = 0; i < profiles.length; i++) {
      final p = profiles[i];
      if (_selectedGroupFilter == '__none__' && p.group.isNotEmpty) continue;
      if (_selectedGroupFilter != '__all__' &&
          _selectedGroupFilter != '__none__' &&
          p.group != _selectedGroupFilter) {
        continue;
      }
      if (query.isNotEmpty) {
        final hay =
            '${p.username} ${p.serverCode} ${p.character} ${p.group} ${p.note}'
                .toLowerCase();
        if (!hay.contains(query)) continue;
      }
      indices.add(i);
    }
    indices.sort((a, b) {
      final pa = profiles[a];
      final pb = profiles[b];
      if (pa.pinned != pb.pinned) return pa.pinned ? -1 : 1;
      return a.compareTo(b);
    });
    return indices;
  }

  Widget buildProfiles() {
    final visibleIndices = _filteredProfileIndices();
    final allVisibleSelected = visibleIndices.isNotEmpty &&
        visibleIndices.every((i) => profiles[i].selected);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'DANH SÁCH HỒ SƠ',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFFDDB66B),
                ),
              ),
            ),
            IconButton(
              onPressed: _bulkImportDialog,
              icon: const Icon(Icons.playlist_add),
              tooltip: 'Nhập hàng loạt',
            ),
            IconButton(
              onPressed: () => changeProfile(),
              icon: const Icon(Icons.add_circle, color: Color(0xFFDDB66B)),
              tooltip: 'Thêm hồ sơ',
            ),
          ],
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              ChoiceChip(
                label: Text('Tất cả (${profiles.length})'),
                selected: _selectedGroupFilter == '__all__',
                onSelected: (_) =>
                    setState(() => _selectedGroupFilter = '__all__'),
              ),
              const SizedBox(width: 6),
              for (final g in groups) ...[
                ChoiceChip(
                  label: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (groupPresets.containsKey(g))
                        Container(
                          width: 7,
                          height: 7,
                          margin: const EdgeInsets.only(right: 5),
                          decoration: const BoxDecoration(
                            color: Color(0xFF10B981),
                            shape: BoxShape.circle,
                          ),
                        ),
                      Text('$g (${profiles.where((p) => p.group == g).length})'),
                    ],
                  ),
                  selected: _selectedGroupFilter == g,
                  onSelected: (_) => setState(() => _selectedGroupFilter = g),
                ),
                const SizedBox(width: 6),
              ],
              ActionChip(
                avatar: const Icon(Icons.create_new_folder_outlined, size: 16),
                label: const Text('+ Nhóm'),
                onPressed: _addGroupDialog,
              ),
            ],
          ),
        ),
        if (_selectedGroupFilter != '__all__' &&
            _selectedGroupFilter != '__none__' &&
            groups.contains(_selectedGroupFilter)) ...[
          const SizedBox(height: 8),
          Builder(
            builder: (_) {
              final gName = _selectedGroupFilter;
              final hasCustom = groupPresets.containsKey(gName);
              final customTaskCount =
                  groupPresets[gName]?.enabledTasks.length ?? 0;
              return Card(
                margin: EdgeInsets.zero,
                color: const Color(0xFF131D33),
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.folder_special,
                            size: 18,
                            color: hasCustom
                                ? const Color(0xFF10B981)
                                : const Color(0xFFDDB66B),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              hasCustom
                                  ? 'Nhóm "$gName" · Cấu hình riêng ($customTaskCount nhiệm vụ)'
                                  : 'Nhóm "$gName" · Đang kế thừa Nhiệm vụ mặc định',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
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
                          FilledButton.tonalIcon(
                            onPressed: () => _editGroupPreset(gName),
                            icon: const Icon(Icons.tune, size: 16),
                            label: const Text('Cài nhiệm vụ nhóm này'),
                            style: FilledButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                            ),
                          ),
                          FilledButton.icon(
                            onPressed: _autoBusy
                                ? null
                                : () => _runGroupNow(gName),
                            icon: const Icon(Icons.play_arrow, size: 16),
                            label: const Text('Chạy nhóm này'),
                            style: FilledButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => _copyGroupPresetDialog(gName),
                            icon: const Icon(Icons.copy, size: 15),
                            label: const Text('Sao chép cài đặt'),
                            style: OutlinedButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => _renameGroupDialog(gName),
                            icon: const Icon(Icons.edit, size: 15),
                            label: const Text('Đổi tên'),
                            style: OutlinedButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => _deleteGroupDialog(gName),
                            icon: const Icon(Icons.delete_outline, size: 15),
                            label: const Text('Xóa nhóm'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xFFEF4444),
                              visualDensity: VisualDensity.compact,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
        if (profiles.length >= 4) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _profileSearchCtrl,
                  decoration: const InputDecoration(
                    hintText: 'Tìm tài khoản, server, nhân vật...',
                    prefixIcon: Icon(Icons.search, size: 18),
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 8),
              TextButton(
                onPressed: visibleIndices.isEmpty
                    ? null
                    : () async {
                        final next = !allVisibleSelected;
                        setState(() {
                          for (final i in visibleIndices) {
                            profiles[i] = profiles[i].copyWith(selected: next);
                          }
                        });
                        await saveProfiles();
                      },
                child: Text(allVisibleSelected ? 'Bỏ chọn' : 'Chọn hết'),
              ),
            ],
          ),
        ],
        const SizedBox(height: 8),
        if (profiles.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(14),
              child: Text('Chưa có hồ sơ. Nhấn + để thêm hoặc nhập hàng loạt.'),
            ),
          )
        else if (visibleIndices.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(14),
              child: Text('Không có hồ sơ nào khớp bộ lọc hiện tại.'),
            ),
          )
        else
          ...visibleIndices.map((i) {
            final p = profiles[i];
            final waitRem = scheduler.remaining(p);
            final resolved = _resolveProfilePreset(p);
            final badgeColor = resolved.source == 'account'
                ? const Color(0xFFDDB66B)
                : resolved.source == 'group'
                    ? const Color(0xFF10B981)
                    : const Color(0xFF94A3B8);
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                contentPadding: const EdgeInsets.only(left: 4, right: 6),
                leading: Checkbox(
                  value: p.selected,
                  onChanged: (value) => selectProfile(i, value ?? false),
                ),
                title: Row(
                  children: [
                    if (p.pinned)
                      const Padding(
                        padding: EdgeInsets.only(right: 4),
                        child: Icon(
                          Icons.star,
                          size: 16,
                          color: Color(0xFFDDB66B),
                        ),
                      ),
                    Expanded(
                      child: Text(
                        p.username,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      [
                        p.serverCode,
                        if (p.character.isNotEmpty) p.character,
                        if (p.group.isNotEmpty) '[${p.group}]',
                        if (waitRem > Duration.zero)
                          'Chờ ${(waitRem.inSeconds + 59) ~/ 60}p',
                      ].join(' · '),
                      style: const TextStyle(fontSize: 12),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: badgeColor.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: badgeColor.withValues(alpha: 0.45),
                            ),
                          ),
                          child: Text(
                            '${resolved.sourceLabel} · ${resolved.preset.enabledTasks.length} mục · ${scheduler.runsTodayFor(p)}/${resolved.preset.runsPerDay} lượt (${resolved.preset.intervalMinutes}p)',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: badgeColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints:
                          const BoxConstraints(minWidth: 30, minHeight: 30),
                      icon: Icon(
                        Icons.tune,
                        size: 18,
                        color: resolved.source == 'account'
                            ? const Color(0xFFDDB66B)
                            : const Color(0xFF818CF8),
                      ),
                      tooltip: 'Cài nhiệm vụ riêng',
                      onPressed: () => _editAccountPreset(p),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints:
                          const BoxConstraints(minWidth: 30, minHeight: 30),
                      icon: Icon(
                        p.pinned ? Icons.star : Icons.star_border,
                        size: 18,
                        color: p.pinned ? const Color(0xFFDDB66B) : null,
                      ),
                      tooltip: 'Ghim lên đầu',
                      onPressed: () => togglePinProfile(i),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints:
                          const BoxConstraints(minWidth: 30, minHeight: 30),
                      icon: const Icon(Icons.edit, size: 18),
                      onPressed: () => changeProfile(i),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints:
                          const BoxConstraints(minWidth: 30, minHeight: 30),
                      icon: const Icon(Icons.delete_outline, size: 18),
                      onPressed: () => deleteProfile(i),
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  Future<void> _saveNhatKy(NhatKyConfig next) async {
    setState(() => _nhatKyConfig = next);
    scheduler.nhatKyConfig = next;
    await scheduler.save();
  }

  Future<void> _saveSitPhu(AutoSitPhuConfig next) async {
    setState(() => _sitPhuConfig = next);
    scheduler.sitPhuConfig = next;
    await scheduler.save();
  }

  Future<void> _saveSitInstitutes(AutoSitInstitutesConfig next) async {
    setState(() => _sitInstitutesConfig = next);
    scheduler.sitInstitutesConfig = next;
    await scheduler.save();
  }

  List<String> _addAccountName(List<String> current, String raw) {
    final name = raw.trim();
    if (name.isEmpty) return current;
    if (current.any((a) => a.trim().toLowerCase() == name.toLowerCase())) {
      return current;
    }
    return [...current, name];
  }

  List<String> _removeAccountName(List<String> current, String target) {
    return current
        .where((a) => a.trim().toLowerCase() != target.trim().toLowerCase())
        .toList();
  }

  Widget _sitPhuSelector() {
    final availableProfiles = profiles
        .map((p) => p.username.trim())
        .where((u) =>
            u.isNotEmpty &&
            !_sitPhuConfig.accounts
                .any((a) => a.trim().toLowerCase() == u.toLowerCase()))
        .toSet()
        .toList();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DropdownButtonFormField<PhuEstateLevel>(
            initialValue: _sitPhuConfig.level,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Chọn cấp Phủ đệ tự ngồi',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            items: [
              for (final lv in PhuEstateLevel.values)
                DropdownMenuItem(
                  value: lv,
                  child: Text(lv.label),
                ),
            ],
            onChanged: (value) async {
              if (value == null) return;
              await _saveSitPhu(_sitPhuConfig.copyWith(level: value));
            },
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            key: ValueKey(
                'phu_add_${_sitPhuConfig.accounts.length}_${availableProfiles.length}'),
            isExpanded: true,
            decoration: InputDecoration(
              labelText: availableProfiles.isEmpty
                  ? 'Đã hết acc để thêm từ danh sách máy'
                  : 'Thêm acc cài tự động ngồi phủ',
              border: const OutlineInputBorder(),
              isDense: true,
            ),
            items: [
              for (final username in availableProfiles)
                DropdownMenuItem(
                  value: username,
                  child: Text(username),
                ),
            ],
            onChanged: availableProfiles.isEmpty
                ? null
                : (username) async {
                    if (username == null) return;
                    await _saveSitPhu(
                      _sitPhuConfig.copyWith(
                        accounts:
                            _addAccountName(_sitPhuConfig.accounts, username),
                      ),
                    );
                  },
          ),
          const SizedBox(height: 6),
          if (_sitPhuConfig.accounts.isEmpty)
            const Text(
              'Để trống = tự động áp dụng cho TẤT CẢ hồ sơ đang chọn.',
              style: TextStyle(fontSize: 12, color: Color(0xFF10B981)),
            )
          else
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final acc in _sitPhuConfig.accounts)
                  InputChip(
                    label: Text(acc),
                    onDeleted: () => _saveSitPhu(
                      _sitPhuConfig.copyWith(
                        accounts:
                            _removeAccountName(_sitPhuConfig.accounts, acc),
                      ),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _sitInstitutesSelector() {
    final savedNames = profiles
        .map((p) => p.username.trim())
        .where((u) => u.isNotEmpty)
        .toSet()
        .toList();
    final anyEnabled = InstituteBranch.values
        .any((b) => _sitInstitutesConfig.forBranch(b).enabled);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Column(
        children: [
          if (!anyEnabled)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0x22F59E0B),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0x88F59E0B)),
              ),
              child: const Text(
                'Hãy bật ít nhất 1 mục (Quan / Thư / Thương) bên dưới để AUTO tự động ngồi.',
                style: TextStyle(fontSize: 12, color: Color(0xFFFBBF24)),
              ),
            ),
          for (final branch in InstituteBranch.values)
            Builder(
              builder: (context) {
                final branchCfg = _sitInstitutesConfig.forBranch(branch);
                final ctrl = _instituteAccInputs[branch]!;
                return Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SwitchListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            'Mục ${branch.shortLabel} (${branch.buildingPrefix})',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          value: branchCfg.enabled,
                          onChanged: (enabled) => _saveSitInstitutes(
                            _sitInstitutesConfig.withBranch(
                              branch,
                              branchCfg.copyWith(enabled: enabled),
                            ),
                          ),
                        ),
                        DropdownButtonFormField<InstituteLevel>(
                          initialValue: branchCfg.level,
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: 'Chọn cấp ${branch.buildingPrefix}',
                            border: const OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: [
                            for (final lv in InstituteLevel.values)
                              DropdownMenuItem(
                                value: lv,
                                child: Text('${lv.level}'),
                              ),
                          ],
                          onChanged: (value) {
                            if (value == null) return;
                            _saveSitInstitutes(
                              _sitInstitutesConfig.withBranch(
                                branch,
                                branchCfg.copyWith(level: value),
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 8),
                        DropdownButtonFormField<int>(
                          initialValue: branchCfg.retainersPerSeat,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Số Môn Khách phái mỗi bàn',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: const [
                            DropdownMenuItem(value: 1, child: Text('1 Môn Khách')),
                            DropdownMenuItem(value: 2, child: Text('2 Môn Khách')),
                            DropdownMenuItem(value: 3, child: Text('3 Môn Khách')),
                            DropdownMenuItem(value: 4, child: Text('4 Môn Khách')),
                            DropdownMenuItem(value: 5, child: Text('5 Môn Khách')),
                          ],
                          onChanged: (value) {
                            if (value == null) return;
                            _saveSitInstitutes(
                              _sitInstitutesConfig.withBranch(
                                branch,
                                branchCfg.copyWith(retainersPerSeat: value),
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: ctrl,
                                decoration: InputDecoration(
                                  labelText:
                                      'Giới hạn acc (${branch.shortLabel}) · trống = tất cả',
                                  border: const OutlineInputBorder(),
                                  isDense: true,
                                ),
                                onSubmitted: (val) async {
                                  final next = _addAccountName(
                                    branchCfg.accounts,
                                    val,
                                  );
                                  ctrl.clear();
                                  await _saveSitInstitutes(
                                    _sitInstitutesConfig.withBranch(
                                      branch,
                                      branchCfg.copyWith(accounts: next),
                                    ),
                                  );
                                },
                              ),
                            ),
                            const SizedBox(width: 6),
                            IconButton(
                              tooltip: 'Thêm acc',
                              icon: const Icon(Icons.add_circle),
                              onPressed: () async {
                                final next = _addAccountName(
                                  branchCfg.accounts,
                                  ctrl.text,
                                );
                                ctrl.clear();
                                await _saveSitInstitutes(
                                  _sitInstitutesConfig.withBranch(
                                    branch,
                                    branchCfg.copyWith(accounts: next),
                                  ),
                                );
                              },
                            ),
                            if (savedNames.isNotEmpty)
                              PopupMenuButton<String>(
                                tooltip: 'Chọn acc có sẵn',
                                icon: const Icon(Icons.arrow_drop_down_circle),
                                onSelected: (name) => _saveSitInstitutes(
                                  _sitInstitutesConfig.withBranch(
                                    branch,
                                    branchCfg.copyWith(
                                      accounts: _addAccountName(
                                        branchCfg.accounts,
                                        name,
                                      ),
                                    ),
                                  ),
                                ),
                                itemBuilder: (_) => [
                                  for (final name in savedNames)
                                    PopupMenuItem(
                                      value: name,
                                      child: Text(name),
                                    ),
                                ],
                              ),
                          ],
                        ),
                        if (branchCfg.accounts.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              for (final acc in branchCfg.accounts)
                                InputChip(
                                  label: Text(acc),
                                  onDeleted: () => _saveSitInstitutes(
                                    _sitInstitutesConfig.withBranch(
                                      branch,
                                      branchCfg.copyWith(
                                        accounts: _removeAccountName(
                                          branchCfg.accounts,
                                          acc,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _nhatKySelector() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DropdownButtonFormField<int?>(
            initialValue: _nhatKyConfig.designatedHallLevel,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Võ trường chỉ định (Nhất kỵ)',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            items: [
              const DropdownMenuItem<int?>(
                value: null,
                child: Text(
                  'Tự động theo thứ tự',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              for (final entry in NhatKyConfig.hallNames.entries)
                DropdownMenuItem<int?>(
                  value: entry.key,
                  child: Text(entry.value, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (value) => _saveNhatKy(
              value == null
                  ? _nhatKyConfig.copyWith(clearDesignatedHallLevel: true)
                  : _nhatKyConfig.copyWith(designatedHallLevel: value),
            ),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<NhatKyOrder>(
            initialValue: _nhatKyConfig.hallOrder,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Chọn võ trường',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            items: [
              for (final order in NhatKyOrder.values)
                DropdownMenuItem(
                  value: order,
                  child: Text(
                    'Võ trường ${order.label.toLowerCase()}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (value) {
              if (value != null) {
                _saveNhatKy(_nhatKyConfig.copyWith(hallOrder: value));
              }
            },
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<NhatKyOrder>(
            initialValue: _nhatKyConfig.retainerOrder,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Chọn môn khách',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            items: [
              for (final order in NhatKyOrder.values)
                DropdownMenuItem(
                  value: order,
                  child: Text(
                    'Tư chất ${order.label.toLowerCase()}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (value) {
              if (value != null) {
                _saveNhatKy(_nhatKyConfig.copyWith(retainerOrder: value));
              }
            },
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _nhatKyRetainerController,
            decoration: const InputDecoration(
              labelText: 'Môn khách chỉ định (để trống nếu tự chọn)',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            onChanged: (value) => _saveNhatKy(
              _nhatKyConfig.copyWith(designatedRetainer: value.trim()),
            ),
          ),
        ],
      ),
    );
  }

  Widget _prisonModeSelector() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: DropdownButtonFormField<PrisonMode>(
        initialValue: _prisonMode,
        isExpanded: true,
        decoration: const InputDecoration(
          labelText: 'Chế độ đánh Nhà lao',
          border: OutlineInputBorder(),
          isDense: true,
        ),
        items: [
          for (final mode in PrisonMode.values)
            DropdownMenuItem(
              value: mode,
              child: Text(mode.label, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (value) async {
          if (value == null) return;
          setState(() => _prisonMode = value);
          scheduler.prisonMode = value;
          await scheduler.save();
        },
      ),
    );
  }

  Future<void> _loadAttemptLimits() async {
    final preferences = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _attemptPreferences = preferences;
      for (final entry in _attemptInputs.entries) {
        final value = preferences.getInt('attempt_limit:${entry.key}');
        entry.value.text = (value != null && value >= 1 ? value : 10).toString();
      }
    });
  }

  Widget _attemptLimitField(String task, TextEditingController controller) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: TextFormField(
        controller: controller,
        enabled: _attemptPreferences != null,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: const InputDecoration(
          labelText: 'Số lượt muốn thực hiện',
          border: OutlineInputBorder(),
          isDense: true,
        ),
        autovalidateMode: AutovalidateMode.onUserInteraction,
        validator: (text) {
          final count = int.tryParse(text ?? '');
          return count == null || count < 1 ? 'Nhập số lượt lớn hơn 0' : null;
        },
        onChanged: (text) async {
          final preferences = _attemptPreferences!;
          final key = 'attempt_limit:$task';
          final count = int.tryParse(text);
          final saved = count != null && count >= 1
              ? await preferences.setInt(key, count)
              : await preferences.remove(key);
          if (!saved && mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Không lưu được số lượt.')),
            );
          }
        },
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    cloudConfigRevision.addListener(_onCloudConfigChanged);
    channel.setMethodCallHandler((call) async {
      if (call.method == 'onOverlayCommand') {
        final cmd = call.arguments as String?;
        if (cmd != null && cmd.isNotEmpty) {
          await _handleOverlayCommand(cmd);
        }
      }
    });
    _bootstrap();
    _accessibilityRetryTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted && !accessibilityEnabled) checkAccessibility();
    });
  }

  @override
  void dispose() {
    _accessibilityRetryTimer?.cancel();
    _cloudPollTimer?.cancel();
    _schedule247Timer?.cancel();
    cloudConfigRevision.removeListener(_onCloudConfigChanged);
    channel.setMethodCallHandler(null);
    gameEngine.stop();
    scheduler.stop();
    for (final controller in _attemptInputs.values) {
      controller.dispose();
    }
    _nhatKyRetainerController.dispose();
    _profileSearchCtrl.dispose();
    _seatSearchCtrl.dispose();
    for (final controller in _instituteAccInputs.values) {
      controller.dispose();
    }
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      checkAccessibility();
      checkOverlay();
      checkScreenCapturePermission();
      checkSystemStatus();
      final bridge = _cloudBridge;
      if (bridge != null && bridge.isReady && bridge.config.autoConnect) {
        unawaited(_cloudPollTick());
      }
    }
  }

  final GlobalKey tapTestKey = GlobalKey();
  int tapTestCount = 0;

  Future<void> testAutoTap() async {
    final target = tapTestKey.currentContext;
    if (target == null) return;

    final box = target.findRenderObject() as RenderBox;
    final center = box.localToGlobal(box.size.center(Offset.zero));
    final ratio = MediaQuery.of(context).devicePixelRatio;

    try {
      final accepted = await channel.invokeMethod<bool>(
        'tap',
        {
          'x': center.dx * ratio,
          'y': center.dy * ratio,
        },
      );

      if (!mounted) return;

      if (accepted != true) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Tap request failed')),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error: $e')),
      );
    }
  }

  Future<void> checkAccessibility() async {
    try {
      final enabled = await channel.invokeMethod<bool>(
        'isAccessibilityEnabled',
      );
      if (!mounted) return;
      setState(() => accessibilityEnabled = enabled ?? false);
    } on PlatformException {
      if (!mounted) return;
      setState(() => accessibilityEnabled = false);
    } on MissingPluginException {
      if (!mounted) return;
      setState(() => accessibilityEnabled = false);
    }
  }

  Future<void> checkSystemStatus() async {
    try {
      final ignoring = await channel.invokeMethod<bool>(
        'isIgnoringBatteryOptimizations',
      );
      final notif = await channel.invokeMethod<bool>('areNotificationsEnabled');
      final sdk = await channel.invokeMethod<int>('getAndroidSdkInt');
      if (!mounted) return;
      setState(() {
        if (ignoring != null) ignoringBatteryOptimizations = ignoring;
        if (notif != null) notificationsEnabled = notif;
        if (sdk != null) androidSdkInt = sdk;
      });
    } catch (_) {}
  }

  Future<void> checkOverlay() async {
    try {
      final allowed =
          await channel.invokeMethod<bool>('canDrawOverlays') ?? false;
      final visible =
          await channel.invokeMethod<bool>('isOverlayVisible') ?? false;
      if (!mounted) return;
      setState(() {
        canDrawOverlays = allowed;
        overlayVisible = visible;
      });
    } on PlatformException {
      if (!mounted) return;
      setState(() {
        canDrawOverlays = false;
        overlayVisible = false;
      });
    } on MissingPluginException {
      if (!mounted) return;
      setState(() {
        canDrawOverlays = false;
        overlayVisible = false;
      });
    }
  }

  Future<void> toggleOverlay() async {
    try {
      if (!canDrawOverlays) {
        await channel.invokeMethod('openOverlaySettings');
        return;
      }
      if (overlayVisible) {
        await channel.invokeMethod('hideOverlay');
      } else {
        await channel.invokeMethod('showOverlay');
        await _syncOverlayStatus();
      }
      await checkOverlay();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Lỗi nút nổi: $e')),
      );
    }
  }

  Future<void> checkScreenCapturePermission() async {
    try {
      final needed = await channel.invokeMethod<bool>(
            'needsScreenCapturePermission',
          ) ??
          false;
      if (!mounted) return;
      setState(() => needsScreenCapturePermission = needed);
    } on PlatformException {
      if (!mounted) return;
      setState(() => needsScreenCapturePermission = false);
    } on MissingPluginException {
      if (!mounted) return;
      setState(() => needsScreenCapturePermission = false);
    }
  }

  Future<void> requestScreenCapturePermission() async {
    try {
      await channel.invokeMethod<bool>('requestScreenCapturePermission');
      await checkScreenCapturePermission();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Lỗi quyền chụp màn hình: $e')),
      );
    }
  }

  Future<void> openAccessibilitySettings() async {
    try {
      await channel.invokeMethod('openAccessibilitySettings');
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Lỗi: $e')),
      );
    }
  }

  Future<void> openAppDetailsSettings() async {
    try {
      await channel.invokeMethod('openAppDetailsSettings');
    } catch (_) {}
  }

  Future<void> openBatteryOptimizationSettings() async {
    try {
      await channel.invokeMethod('openBatteryOptimizationSettings');
    } catch (_) {}
  }

  Future<void> requestNotificationPermission() async {
    try {
      await channel.invokeMethod('requestNotificationPermission');
      await checkSystemStatus();
    } catch (_) {}
  }

  Widget _kpiChip(String label, String value, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
        decoration: BoxDecoration(
          color: const Color(0xFF131D33),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFF1F2D47)),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 15,
                color: color,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSeatSearchCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.search, color: Color(0xFFDDB66B), size: 20),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'DÒ KINH THÀNH (SỨ TIẾT QUAN PHỦ)',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13.5,
                      color: Color(0xFFDDB66B),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _seatSearchCtrl,
                    decoration: const InputDecoration(
                      hintText: 'Nhập tên nhân vật cần tìm...',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    onSubmitted: (v) => _startOverlaySeatSearch(v),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: accessibilityEnabled && !_autoBusy
                      ? () => _startOverlaySeatSearch(_seatSearchCtrl.text)
                      : null,
                  child: const Text('Tìm'),
                ),
              ],
            ),
            if (scheduler.seatSearchHistory.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final entry in scheduler.seatSearchHistory.take(5))
                    ActionChip(
                      label: Text(
                        '${entry.query}: ${entry.result}',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11.5),
                      ),
                      onPressed: () {
                        _seatSearchCtrl.text = entry.query;
                      },
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildTaskTile(String taskName) {
    final enabled = tasks[taskName] ?? false;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Column(
        children: [
          SwitchListTile(
            secondary: Icon(
              Icons.task_alt,
              color: enabled
                  ? const Color(0xFFDDB66B)
                  : const Color(0xFF475569),
            ),
            title: Text(taskName),
            subtitle: (taskName == 'Bảng xếp hạng' ||
                    taskName == 'Hòm thư' ||
                    taskName == 'Thư viện' ||
                    taskName == 'Trưng thu quan phủ' ||
                    taskName == 'Tự ngồi phủ' ||
                    taskName == 'Tự ngồi quan/thư/thương' ||
                    taskName == 'Nhất kỵ đương thiên')
                ? const Text(
                    'Tùy chọn nâng cao',
                    style: TextStyle(fontSize: 12),
                  )
                : null,
            value: enabled,
            onChanged: (value) async {
              setState(() => tasks[taskName] = value);
              await _saveSelectedTasks();
            },
          ),
          if (enabled && _attemptInputs.containsKey(taskName))
            _attemptLimitField(taskName, _attemptInputs[taskName]!),
          if (enabled && taskName == 'Nhà lao') _prisonModeSelector(),
          if (enabled && taskName == 'Tự ngồi phủ') _sitPhuSelector(),
          if (enabled && taskName == 'Tự ngồi quan/thư/thương')
            _sitInstitutesSelector(),
          if (enabled && taskName == 'Nhất kỵ đương thiên') _nhatKySelector(),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final selectedProfileCount = profiles.where((p) => p.selected).length;
    final enabledTaskCount = tasks.values.where((v) => v).length;

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'TRUNG TÂM ĐIỀU KHIỂN',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFFDDB66B),
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: accessibilityEnabled
                            ? const Color(0x2210B981)
                            : const Color(0x22EF4444),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: accessibilityEnabled
                              ? const Color(0xFF10B981)
                              : const Color(0xFFEF4444),
                        ),
                      ),
                      child: Text(
                        accessibilityEnabled
                            ? 'Trợ năng: Đã bật'
                            : 'Trợ năng: Đang tắt',
                        style: TextStyle(
                          color: accessibilityEnabled
                              ? const Color(0xFF10B981)
                              : const Color(0xFFEF4444),
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    _kpiChip(
                      'Hồ sơ chọn',
                      '$selectedProfileCount/${profiles.length}',
                      const Color(0xFFDDB66B),
                    ),
                    const SizedBox(width: 8),
                    _kpiChip(
                      'Nhiệm vụ',
                      '$enabledTaskCount/${tasks.length}',
                      const Color(0xFF818CF8),
                    ),
                    const SizedBox(width: 8),
                    _kpiChip(
                      'Trạng thái',
                      _autoBusy ? 'Đang chạy' : 'Sẵn sàng',
                      _autoBusy
                          ? const Color(0xFF10B981)
                          : const Color(0xFF94A3B8),
                    ),
                  ],
                ),
                if (!accessibilityEnabled) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0x22F59E0B),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0x88F59E0B)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Chưa bật dịch vụ Trợ năng TLQLG',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: Color(0xFFFBBF24),
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Trên Android 13/14/15 (cài file APK ngoài): nếu nút bật Trợ năng bị mờ, hãy bấm "Mở chi tiết ứng dụng" → dấu 3 chấm góc trên phải → "Cho phép cài đặt bị hạn chế", sau đó bấm "CÀI ĐẶT TRỢ NĂNG" để bật TLQLG.',
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.4,
                            color: Color(0xFFE2E8F0),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            FilledButton.icon(
                              onPressed: openAccessibilitySettings,
                              icon: const Icon(Icons.accessibility_new, size: 18),
                              label: const Text('CÀI ĐẶT TRỢ NĂNG'),
                            ),
                            OutlinedButton.icon(
                              onPressed: openAppDetailsSettings,
                              icon: const Icon(Icons.app_settings_alt, size: 18),
                              label: const Text('Mở chi tiết ứng dụng'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ] else ...[
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: openAccessibilitySettings,
                        icon: const Icon(Icons.accessibility_new, size: 18),
                        label: const Text('CÀI ĐẶT TRỢ NĂNG'),
                      ),
                      if (!ignoringBatteryOptimizations)
                        OutlinedButton.icon(
                          onPressed: openBatteryOptimizationSettings,
                          icon: const Icon(Icons.battery_saver, size: 18),
                          label: const Text('Tắt tối ưu pin'),
                        ),
                      if (androidSdkInt >= 33 && !notificationsEnabled)
                        OutlinedButton.icon(
                          onPressed: requestNotificationPermission,
                          icon: const Icon(Icons.notifications_active, size: 18),
                          label: const Text('Cấp quyền thông báo'),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 12),
                if (needsScreenCapturePermission) ...[
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: requestScreenCapturePermission,
                      icon: const Icon(Icons.screenshot),
                      label: const Text(
                        'CẤP QUYỀN CHỤP MÀN HÌNH (ANDROID < 11)',
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: toggleOverlay,
                    icon: Icon(
                      overlayVisible ? Icons.layers_clear : Icons.layers,
                    ),
                    label: Text(
                      !canDrawOverlays
                          ? 'CẤP QUYỀN NÚT NỔI TRÊN GAME'
                          : overlayVisible
                              ? 'ẨN NÚT NỔI TRÊN GAME'
                              : 'BẬT NÚT NỔI TRÊN GAME',
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'Chạy thẳng acc đang mở (bỏ qua đổi acc)',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500),
                  ),
                  subtitle: const Text(
                    'Bật khi chỉ chạy 1 acc đang mở sẵn trong game để chạy ngay sau 1 giây',
                    style: TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
                  ),
                  value: _skipAccountSwitch,
                  onChanged: (v) => setState(() => _skipAccountSwitch = v),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF4F46E5),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                        onPressed: accessibilityEnabled && !_autoBusy
                            ? _startAuto
                            : null,
                        icon: const Icon(Icons.play_arrow),
                        label: const Text(
                          'Chạy AUTO',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                    if (_autoBusy) ...[
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFEF4444),
                          padding: const EdgeInsets.symmetric(
                            vertical: 12,
                            horizontal: 14,
                          ),
                        ),
                        onPressed: stopAuto,
                        icon: const Icon(Icons.stop),
                        label: const Text('Dừng AUTO'),
                      ),
                    ],
                  ],
                ),
                if (_cloudLastError != null) ...[
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0x22EF4444),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0x66EF4444)),
                    ),
                    child: Text(
                      _cloudLastError!,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFFFCA5A5),
                      ),
                    ),
                  ),
                ],
                if (_autoMessage != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF131D33),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFF263656)),
                    ),
                    child: Text(
                      _autoMessage!,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: Color(0xFFE2E8F0),
                      ),
                    ),
                  ),
                ],
                if (scheduler.activeTask != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Đang thực thi: ${scheduler.activeTask!}',
                    style: const TextStyle(
                      color: Color(0xFF10B981),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                const SizedBox(height: 6),
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: const Text(
                    'Công cụ kiểm thử & chẩn đoán',
                    style: TextStyle(fontSize: 13, color: Color(0xFF94A3B8)),
                  ),
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ElevatedButton(
                          onPressed: accessibilityEnabled ? testAutoTap : null,
                          child: const Text('TEST AUTO TAP'),
                        ),
                        OutlinedButton(
                          key: tapTestKey,
                          onPressed: () {
                            setState(() => tapTestCount++);
                          },
                          child: Text('Tap count: $tapTestCount'),
                        ),
                        ElevatedButton(
                          onPressed: accessibilityEnabled
                              ? () async {
                                  final messenger =
                                      ScaffoldMessenger.of(context);
                                  try {
                                    final lines = await channel
                                        .invokeListMethod<String>('testGameOCR')
                                        .timeout(const Duration(seconds: 30));
                                    if (!context.mounted) return;
                                    await showDialog<void>(
                                      context: context,
                                      builder: (context) => AlertDialog(
                                        title:
                                            Text('OCR: ${lines?.length ?? 0}'),
                                        content: SingleChildScrollView(
                                          child: SelectableText(
                                            lines?.join('\n') ??
                                                'No text detected',
                                          ),
                                        ),
                                        actions: [
                                          TextButton(
                                            onPressed: () =>
                                                Navigator.pop(context),
                                            child: const Text('OK'),
                                          ),
                                        ],
                                      ),
                                    );
                                  } catch (e) {
                                    if (!mounted) return;
                                    messenger.showSnackBar(
                                      SnackBar(content: Text('Lỗi OCR: $e')),
                                    );
                                  }
                                }
                              : null,
                          child: const Text('KIỂM THỬ OCR'),
                        ),
                        TextButton(
                          onPressed: () {
                            checkAccessibility();
                            checkOverlay();
                            checkScreenCapturePermission();
                            checkSystemStatus();
                          },
                          child: const Text('Kiểm tra kết nối'),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (scheduler.autoScheduleEnabled)
          Card(
            margin: const EdgeInsets.only(bottom: 12),
            color: const Color(0xFF102420),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  const Icon(
                    Icons.schedule,
                    color: Color(0xFF10B981),
                    size: 22,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Lịch 24/7 ĐANG BẬT · ${scheduler.globalRunsPerDay} lượt/ngày (mỗi ${AutoScheduler.intervalMinutesForRuns(scheduler.globalRunsPerDay)} phút)',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF10B981),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _autoBusy
                              ? 'Đang chạy lượt tự động...'
                              : _nextScheduleCountdownLabel(),
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFFCBD5E1),
                          ),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () async {
                      scheduler.autoScheduleEnabled = false;
                      await scheduler.save();
                      _syncSchedule247Timer();
                    },
                    child: const Text('Tắt'),
                  ),
                ],
              ),
            ),
          ),
        _buildSeatSearchCard(),
        const SizedBox(height: 16),
        buildProfiles(),
        const SizedBox(height: 16),
        Row(
          children: [
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'DANH SÁCH NHIỆM VỤ',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFFDDB66B),
                    ),
                  ),
                  Text(
                    'Mặc định chung · Ưu tiên: Cài riêng acc > Cài riêng nhóm > Mặc định',
                    style: TextStyle(fontSize: 11.5, color: Color(0xFF94A3B8)),
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: () async {
                final allOn = tasks.values.every((v) => v);
                setState(() {
                  for (final k in tasks.keys) {
                    tasks[k] = !allOn;
                  }
                });
                await _saveSelectedTasks();
              },
              child: Text(
                tasks.values.every((v) => v) ? 'Bỏ tất cả' : 'Chọn tất cả',
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        for (final group in _taskGroups) ...[
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 6),
            child: Text(
              group.title,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: Color(0xFF94A3B8),
              ),
            ),
          ),
          for (final taskName in group.items) _buildTaskTile(taskName),
        ],
      ],
    );
  }
}

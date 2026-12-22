import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'account_profile.dart';

enum TaskOutcome { completed, noFreeAttempts, interrupted, duplicateLogin, uncertain }

enum LoginConflictMode {
  yieldPlayer('yield_player', 'Nhường người chơi & đợi rồi thử lại'),
  compete('compete', 'Tranh login (thử lại ngay sau 15 giây)');

  final String id;
  final String label;
  const LoginConflictMode(this.id, this.label);

  static LoginConflictMode fromId(String? id) => values.firstWhere(
        (m) => m.id == id,
        orElse: () => LoginConflictMode.yieldPlayer,
      );
}

class TaskStepLog {
  final String task;
  final String outcome;
  final int confirmedAttempts;
  final String note;

  const TaskStepLog({
    required this.task,
    required this.outcome,
    this.confirmedAttempts = 0,
    this.note = '',
  });

  Map<String, dynamic> toJson() => {
        'task': task,
        'outcome': outcome,
        'confirmedAttempts': confirmedAttempts,
        if (note.isNotEmpty) 'note': note,
      };

  factory TaskStepLog.fromJson(Map<String, dynamic> json) => TaskStepLog(
        task: json['task'] as String? ?? '',
        outcome: json['outcome'] as String? ?? 'uncertain',
        confirmedAttempts: json['confirmedAttempts'] as int? ?? 0,
        note: json['note'] as String? ?? '',
      );
}

class RunLogEntry {
  final int timestampMs;
  final String username;
  final int server;
  final String status;
  final List<TaskStepLog> steps;

  const RunLogEntry({
    required this.timestampMs,
    required this.username,
    required this.server,
    required this.status,
    this.steps = const [],
  });

  String get serverCode => 'VNM-S$server';

  Map<String, dynamic> toJson() => {
        'timestampMs': timestampMs,
        'username': username,
        'server': server,
        'status': status,
        'steps': steps.map((s) => s.toJson()).toList(),
      };

  factory RunLogEntry.fromJson(Map<String, dynamic> json) => RunLogEntry(
        timestampMs: json['timestampMs'] as int? ?? 0,
        username: json['username'] as String? ?? '',
        server: json['server'] as int? ?? 0,
        status: json['status'] as String? ?? '',
        steps: ((json['steps'] as List?) ?? const [])
            .map((e) => TaskStepLog.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
      );
}

class SeatSearchEntry {
  final int timestampMs;
  final String query;
  final String result;

  const SeatSearchEntry({
    required this.timestampMs,
    required this.query,
    required this.result,
  });

  Map<String, dynamic> toJson() => {
        'timestampMs': timestampMs,
        'query': query,
        'result': result,
      };

  factory SeatSearchEntry.fromJson(Map<String, dynamic> json) => SeatSearchEntry(
        timestampMs: json['timestampMs'] as int? ?? 0,
        query: json['query'] as String? ?? '',
        result: json['result'] as String? ?? '',
      );
}

enum PrisonMode {
  everyDayFull('every_day_full', '1 ngày 1 lần (đánh hết danh vọng)'),
  everyTwoDaysFull('every_two_days_full', '2 ngày 1 lần (Ngày 1 nghỉ · Ngày 2 đánh hết)'),
  cycle5ThenFull('cycle_5_then_full', 'Ngày 1: 5 phạm nhân · Ngày 2: đánh hết'),
  cycle7ThenFull('cycle_7_then_full', 'Ngày 1: 7 phạm nhân · Ngày 2: đánh hết');

  final String id;
  final String label;
  const PrisonMode(this.id, this.label);

  static PrisonMode fromId(String? id) => PrisonMode.values.firstWhere(
        (m) => m.id == id,
        orElse: () => PrisonMode.everyDayFull,
      );
}

enum PhuEstateLevel {
  level1(1, 'Phủ Đệ cấp 1'),
  level2(2, 'Phủ Đệ cấp 2'),
  level3(3, 'Phủ Đệ cấp 3'),
  level4(4, 'Phủ Đệ cấp 4');

  final int level;
  final String label;
  const PhuEstateLevel(this.level, this.label);

  static PhuEstateLevel fromLevel(int? level) => PhuEstateLevel.values.firstWhere(
        (v) => v.level == level,
        orElse: () => PhuEstateLevel.level4,
      );
}

enum InstituteBranch {
  quan('quan', 'Quan', 'Quan Viện'),
  thu('thu', 'Thư', 'Thư Viện'),
  thuong('thuong', 'Thương', 'Thương Viện');

  final String id;
  final String shortLabel;
  final String buildingPrefix;
  const InstituteBranch(this.id, this.shortLabel, this.buildingPrefix);
}

enum InstituteLevel {
  level1(1, 'cấp 1'),
  level2(2, 'cấp 2'),
  level3(3, 'cấp 3'),
  level4(4, 'cấp 4'),
  level5(5, 'cấp 5'),
  level6(6, 'cấp 6');

  final int level;
  final String suffix;
  const InstituteLevel(this.level, this.suffix);

  String labelFor(InstituteBranch branch) => '${branch.buildingPrefix} $suffix';

  static InstituteLevel fromLevel(int? level) => InstituteLevel.values.firstWhere(
        (v) => v.level == level,
        orElse: () => InstituteLevel.level6,
      );
}

class AutoSitPhuConfig {
  final PhuEstateLevel level;
  final List<String> accounts;

  const AutoSitPhuConfig({
    this.level = PhuEstateLevel.level4,
    this.accounts = const [],
  });

  /// If [accounts] is empty, applies to every selected account.
  /// Otherwise applies only to accounts listed in [accounts].
  bool matchesAccount(AccountProfile profile) {
    if (accounts.isEmpty) return true;
    final target = profile.username.trim().toLowerCase();
    if (target.isEmpty) return false;
    return accounts.any((a) => a.trim().toLowerCase() == target);
  }

  AutoSitPhuConfig copyWith({
    PhuEstateLevel? level,
    List<String>? accounts,
  }) => AutoSitPhuConfig(
        level: level ?? this.level,
        accounts: accounts ?? this.accounts,
      );

  Map<String, dynamic> toJson() => {
        'level': level.level,
        'accounts': accounts,
      };

  factory AutoSitPhuConfig.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const AutoSitPhuConfig();
    return AutoSitPhuConfig(
      level: PhuEstateLevel.fromLevel(json['level'] as int?),
      accounts: List<String>.from((json['accounts'] as List?) ?? const []),
    );
  }
}

class InstituteSeatBranchConfig {
  final bool enabled;
  final InstituteLevel level;
  final List<String> accounts;
  final int retainersPerSeat;

  const InstituteSeatBranchConfig({
    this.enabled = false,
    this.level = InstituteLevel.level6,
    this.accounts = const [],
    this.retainersPerSeat = 1,
  });

  /// When [enabled] is true and [accounts] is empty, applies to every selected account.
  bool matchesAccount(AccountProfile profile) {
    if (!enabled) return false;
    if (accounts.isEmpty) return true;
    final target = profile.username.trim().toLowerCase();
    if (target.isEmpty) return false;
    return accounts.any((a) => a.trim().toLowerCase() == target);
  }

  InstituteSeatBranchConfig copyWith({
    bool? enabled,
    InstituteLevel? level,
    List<String>? accounts,
    int? retainersPerSeat,
  }) => InstituteSeatBranchConfig(
        enabled: enabled ?? this.enabled,
        level: level ?? this.level,
        accounts: accounts ?? this.accounts,
        retainersPerSeat: retainersPerSeat ?? this.retainersPerSeat,
      );

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'level': level.level,
        'accounts': accounts,
        'retainersPerSeat': retainersPerSeat,
      };

  factory InstituteSeatBranchConfig.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const InstituteSeatBranchConfig();
    final rawRetainers = json['retainersPerSeat'];
    return InstituteSeatBranchConfig(
      enabled: json['enabled'] as bool? ?? false,
      level: InstituteLevel.fromLevel(json['level'] as int?),
      accounts: List<String>.from((json['accounts'] as List?) ?? const []),
      retainersPerSeat:
          rawRetainers is int && rawRetainers >= 1 && rawRetainers <= 5
              ? rawRetainers
              : 1,
    );
  }
}

class AutoSitInstitutesConfig {
  final InstituteSeatBranchConfig quan;
  final InstituteSeatBranchConfig thu;
  final InstituteSeatBranchConfig thuong;

  const AutoSitInstitutesConfig({
    this.quan = const InstituteSeatBranchConfig(),
    this.thu = const InstituteSeatBranchConfig(),
    this.thuong = const InstituteSeatBranchConfig(),
  });

  InstituteSeatBranchConfig forBranch(InstituteBranch branch) => switch (branch) {
        InstituteBranch.quan => quan,
        InstituteBranch.thu => thu,
        InstituteBranch.thuong => thuong,
      };

  AutoSitInstitutesConfig withBranch(
    InstituteBranch branch,
    InstituteSeatBranchConfig config,
  ) => switch (branch) {
        InstituteBranch.quan => AutoSitInstitutesConfig(
            quan: config,
            thu: thu,
            thuong: thuong,
          ),
        InstituteBranch.thu => AutoSitInstitutesConfig(
            quan: quan,
            thu: config,
            thuong: thuong,
          ),
        InstituteBranch.thuong => AutoSitInstitutesConfig(
            quan: quan,
            thu: thu,
            thuong: config,
          ),
      };

  Map<String, dynamic> toJson() => {
        'quan': quan.toJson(),
        'thu': thu.toJson(),
        'thuong': thuong.toJson(),
      };

  factory AutoSitInstitutesConfig.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const AutoSitInstitutesConfig();
    return AutoSitInstitutesConfig(
      quan: InstituteSeatBranchConfig.fromJson(
        json['quan'] is Map ? Map<String, dynamic>.from(json['quan'] as Map) : null,
      ),
      thu: InstituteSeatBranchConfig.fromJson(
        json['thu'] is Map ? Map<String, dynamic>.from(json['thu'] as Map) : null,
      ),
      thuong: InstituteSeatBranchConfig.fromJson(
        json['thuong'] is Map ? Map<String, dynamic>.from(json['thuong'] as Map) : null,
      ),
    );
  }
}

enum NhatKyOrder {
  weakToStrong('weak_to_strong', 'Từ yếu đến mạnh'),
  strongToWeak('strong_to_weak', 'Từ mạnh đến yếu');

  const NhatKyOrder(this.id, this.label);
  final String id;
  final String label;

  static NhatKyOrder fromId(String? id) => values.firstWhere(
        (v) => v.id == id,
        orElse: () => weakToStrong,
      );
}

class NhatKyConfig {
  const NhatKyConfig({
    this.designatedRetainer = '',
    this.designatedHallLevel,
    this.retainerOrder = NhatKyOrder.weakToStrong,
    this.hallOrder = NhatKyOrder.weakToStrong,
  });

  final String designatedRetainer;
  final int? designatedHallLevel;
  final NhatKyOrder retainerOrder;
  final NhatKyOrder hallOrder;

  static const hallNames = <int, String>{
    9: 'Diễn võ trường Cửu Phẩm (Bộ Quân)',
    8: 'Diễn võ trường Bát Phẩm (Hổ Thương)',
    7: 'Diễn võ trường Thất Phẩm (Kiện Nhuệ)',
    6: 'Diễn võ trường Lục Phẩm (Trung Vệ Quân)',
    5: 'Diễn võ trường Ngũ Phẩm (Cấm Vệ Quân)',
    4: 'Diễn võ trường Tứ Phẩm',
    3: 'Diễn võ trường Tam Phẩm',
    2: 'Diễn võ trường Nhị Phẩm',
    1: 'Diễn võ trường Nhất Phẩm',
  };

  NhatKyConfig copyWith({
    String? designatedRetainer,
    int? designatedHallLevel,
    bool clearDesignatedHallLevel = false,
    NhatKyOrder? retainerOrder,
    NhatKyOrder? hallOrder,
  }) =>
      NhatKyConfig(
        designatedRetainer: designatedRetainer ?? this.designatedRetainer,
        designatedHallLevel: clearDesignatedHallLevel
            ? null
            : (designatedHallLevel ?? this.designatedHallLevel),
        retainerOrder: retainerOrder ?? this.retainerOrder,
        hallOrder: hallOrder ?? this.hallOrder,
      );

  Map<String, dynamic> toJson() => {
        'designatedRetainer': designatedRetainer,
        'designatedHallLevel': designatedHallLevel,
        'retainerOrder': retainerOrder.id,
        'hallOrder': hallOrder.id,
      };

  factory NhatKyConfig.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const NhatKyConfig();
    final levelRaw = json['designatedHallLevel'];
    final level = levelRaw is int && levelRaw >= 1 && levelRaw <= 9
        ? levelRaw
        : null;
    return NhatKyConfig(
      designatedRetainer: (json['designatedRetainer'] as String? ?? '').trim(),
      designatedHallLevel: level,
      retainerOrder: NhatKyOrder.fromId(json['retainerOrder'] as String?),
      hallOrder: NhatKyOrder.fromId(json['hallOrder'] as String?),
    );
  }
}

typedef TaskExecution = ({TaskOutcome outcome, int confirmedAttempts});

class AutoScheduler {
  static const storageKey = 'auto_scheduler_v1';
  static const maxRunLogs = 100;
  static const maxSeatSearchHistory = 30;
  static const configurableLimits = {'Thông thương', 'Thảo phạt'};
  static const dailyLimits = <String, int?>{
    'Binh khố': 3,
    'Hoàng cung': 1,
    'Lưu đày': 1,
    'Nhà lao': null,
    'Tàng Kinh Các': 1,
    'Bảng xếp hạng': 3,
    'Hòm thư': 1,
  };
  final _dailyProgress = <String, ({String day, int count, bool exhausted})>{};
  final Map<String, int> blockedUntil = {};
  final Map<String, Map<String, int>> confirmedAttempts = {};
  final Map<String, String> interrupted = {};
  final Map<String, Set<String>> noFreeAttempts = {};
  PrisonMode prisonMode = PrisonMode.everyDayFull;
  LoginConflictMode loginConflictMode = LoginConflictMode.yieldPlayer;
  int conflictWaitMinutes = 60;
  // Per-profile cycle tracking: { 'day1': 'yyyy-MM-dd', 'doneDay': 'yyyy-MM-dd', 'forceDay2': bool }
  final Map<String, Map<String, dynamic>> prisonCycle = {};
  AutoSitPhuConfig sitPhuConfig = const AutoSitPhuConfig();
  AutoSitInstitutesConfig sitInstitutesConfig = const AutoSitInstitutesConfig();
  NhatKyConfig nhatKyConfig = const NhatKyConfig();
  final List<RunLogEntry> runLogs = [];
  final List<SeatSearchEntry> seatSearchHistory = [];
  bool running = false;
  bool _busy = false;
  String? activeProfile;
  String? activeTask;
  String status = 'Idle';
  final List<String> skippedReasons = [];
  String key(AccountProfile p) => jsonEncode([p.username, p.server]);

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(storageKey);
    if (raw == null) return;
    final data = jsonDecode(raw) as Map<String, dynamic>;
    blockedUntil
      ..clear()
      ..addAll(Map<String, int>.from((data['blocked'] as Map?) ?? const {}));
    confirmedAttempts
      ..clear()
      ..addAll(
        ((data['confirmedAttempts'] as Map?) ?? const {}).map(
          (key, value) =>
              MapEntry(key as String, Map<String, int>.from(value as Map)),
        ),
      );
    interrupted
      ..clear()
      ..addAll(Map<String, String>.from((data['interrupted'] as Map?) ?? const {}));
    _dailyProgress.clear();
    final daily = (data['dailyProgress'] as Map?) ?? const {};
    for (final entry in daily.entries) {
      final value = entry.value as Map;
      _dailyProgress[entry.key as String] = (
        day: value['day'] as String,
        count: value['count'] as int,
        exhausted: value['exhausted'] as bool,
      );
    }
    noFreeAttempts
      ..clear()
      ..addAll(
        ((data['noFreeAttempts'] as Map?) ?? const {}).map(
          (key, value) => MapEntry(key as String, Set<String>.from(value as List)),
        ),
      );
    prisonMode = PrisonMode.fromId(data['prisonMode'] as String?);
    loginConflictMode =
        LoginConflictMode.fromId(data['loginConflictMode'] as String?);
    final rawWait = data['conflictWaitMinutes'];
    if (rawWait is int && rawWait >= 1 && rawWait <= 240) {
      conflictWaitMinutes = rawWait;
    }
    prisonCycle.clear();
    final rawCycle = (data['prisonCycle'] as Map?) ?? const {};
    for (final entry in rawCycle.entries) {
      prisonCycle[entry.key as String] = Map<String, dynamic>.from(entry.value as Map);
    }
    sitPhuConfig = AutoSitPhuConfig.fromJson(
      data['sitPhuConfig'] is Map
          ? Map<String, dynamic>.from(data['sitPhuConfig'] as Map)
          : null,
    );
    sitInstitutesConfig = AutoSitInstitutesConfig.fromJson(
      data['sitInstitutesConfig'] is Map
          ? Map<String, dynamic>.from(data['sitInstitutesConfig'] as Map)
          : null,
    );
    nhatKyConfig = NhatKyConfig.fromJson(
      data['nhatKyConfig'] is Map
          ? Map<String, dynamic>.from(data['nhatKyConfig'] as Map)
          : null,
    );
    runLogs
      ..clear()
      ..addAll(
        ((data['runLogs'] as List?) ?? const []).map(
          (e) => RunLogEntry.fromJson(Map<String, dynamic>.from(e as Map)),
        ),
      );
    seatSearchHistory
      ..clear()
      ..addAll(
        ((data['seatSearchHistory'] as List?) ?? const []).map(
          (e) => SeatSearchEntry.fromJson(Map<String, dynamic>.from(e as Map)),
        ),
      );
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    final ok = await prefs.setString(storageKey, jsonEncode({
      'blocked': blockedUntil,
      'confirmedAttempts': confirmedAttempts,
      'dailyProgress': _dailyProgress.map((key, value) => MapEntry(key, {
        'day': value.day,
        'count': value.count,
        'exhausted': value.exhausted,
      })),
      'interrupted': interrupted,
      'noFreeAttempts': noFreeAttempts.map((k, v) => MapEntry(k, v.toList())),
      'prisonMode': prisonMode.id,
      'loginConflictMode': loginConflictMode.id,
      'conflictWaitMinutes': conflictWaitMinutes,
      'prisonCycle': prisonCycle,
      'sitPhuConfig': sitPhuConfig.toJson(),
      'sitInstitutesConfig': sitInstitutesConfig.toJson(),
      'nhatKyConfig': nhatKyConfig.toJson(),
      'runLogs': runLogs.take(maxRunLogs).map((e) => e.toJson()).toList(),
      'seatSearchHistory': seatSearchHistory
          .take(maxSeatSearchHistory)
          .map((e) => e.toJson())
          .toList(),
    }));
    if (!ok) throw StateError('Cannot save progress');
  }

  Future<void> recordSeatSearch(String query, String result) async {
    final cleanQuery = query.trim();
    if (cleanQuery.isEmpty) return;
    seatSearchHistory.insert(
      0,
      SeatSearchEntry(
        timestampMs: DateTime.now().millisecondsSinceEpoch,
        query: cleanQuery,
        result: result,
      ),
    );
    if (seatSearchHistory.length > maxSeatSearchHistory) {
      seatSearchHistory.removeRange(
        maxSeatSearchHistory,
        seatSearchHistory.length,
      );
    }
    await save();
  }

  Future<void> clearBlock(AccountProfile p) async {
    blockedUntil.remove(p.username);
    await save();
  }

  void _appendRunLog(RunLogEntry entry) {
    runLogs.insert(0, entry);
    if (runLogs.length > maxRunLogs) {
      runLogs.removeRange(maxRunLogs, runLogs.length);
    }
  }

  static String dayString(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Resolves what Nhà lao should do right now for [profile] under [prisonMode].
  ({bool skip, int? maxPrisoners, int cycleDay}) resolvePrisonPlan(
    AccountProfile profile, {
    DateTime? now,
  }) {
    if (prisonMode == PrisonMode.everyDayFull) {
      return (skip: false, maxPrisoners: null, cycleDay: 1);
    }
    final today = dayString(now ?? DateTime.now());
    final id = key(profile);
    final state = prisonCycle[id];
    final doneDay = state?['doneDay'] as String?;
    if (doneDay == today) {
      return (
        skip: true,
        maxPrisoners: null,
        cycleDay: (state?['lastCycleDay'] as int?) ?? 1,
      );
    }

    final forceDay2 = state?['forceDay2'] == true;
    final day1Date = state?['day1'] as String?;
    final isDay2 = forceDay2 || (day1Date != null && day1Date != today);
    if (isDay2) {
      return (skip: false, maxPrisoners: null, cycleDay: 2);
    }

    return switch (prisonMode) {
      PrisonMode.everyDayFull => (skip: false, maxPrisoners: null, cycleDay: 1),
      PrisonMode.everyTwoDaysFull => (skip: true, maxPrisoners: null, cycleDay: 1),
      PrisonMode.cycle5ThenFull => (skip: false, maxPrisoners: 5, cycleDay: 1),
      PrisonMode.cycle7ThenFull => (skip: false, maxPrisoners: 7, cycleDay: 1),
    };
  }

  /// Records completion (or Day-1 rest) for [profile] and advances the 2-day cycle.
  Future<void> recordPrisonCycleStep(
    AccountProfile profile, {
    required int cycleDay,
    DateTime? now,
  }) async {
    if (prisonMode == PrisonMode.everyDayFull) return;
    final today = dayString(now ?? DateTime.now());
    final id = key(profile);
    if (cycleDay == 1) {
      prisonCycle[id] = {
        'day1': today,
        'doneDay': today,
        'lastCycleDay': 1,
        'forceDay2': false,
      };
    } else {
      prisonCycle[id] = {
        'day1': null,
        'doneDay': today,
        'lastCycleDay': 2,
        'forceDay2': false,
      };
    }
    await save();
  }

  Duration remaining(AccountProfile p) {
    final ms = (blockedUntil[p.username] ?? 0) -
        DateTime.now().millisecondsSinceEpoch;
    return Duration(milliseconds: ms > 0 ? ms : 0);
  }

  void stop() { running = false; }

  Future<void> run({
    required List<AccountProfile> profiles,
    required List<String> tasks,
    required Future<TaskOutcome> Function(AccountProfile) login,
    required Future<TaskExecution> Function(AccountProfile, String, int?) execute,
    Map<String, int> requestedLimits = const {},
    required void Function() onUpdate,
    String? Function(AccountProfile)? verifiedGameDay,
    Future<bool> Function()? recoverAfterFailure,
  }) async {
    if (_busy) return;
    for (final task in tasks.where(configurableLimits.contains)) {
      final count = requestedLimits[task];
      if (count == null || count < 1) {
        throw ArgumentError('Invalid requested attempts for $task');
      }
    }
    final limits = Map<String, int>.of(requestedLimits);
    _busy = true;
    running = true;
    skippedReasons.clear();
    final queue = profiles.where((p) => p.selected).toList();
    final selectedTasks = List<String>.of(tasks);
    final checkedThisRun = <String, Set<String>>{};
    var skippedAnyTask = false;
    bool hasPendingTask(AccountProfile profile, String task) {
      final id = key(profile);
      if (checkedThisRun[id]?.contains(task) ?? false) return false;
      if (!dailyLimits.containsKey(task)) return true;
      final day = verifiedGameDay?.call(profile);
      final saved = _dailyProgress[jsonEncode([id, task])];
      if (day == null || saved == null || saved.day != day) return true;
      final limit = dailyLimits[task];
      return !saved.exhausted && (limit == null || saved.count < limit);
    }
    try {
      while (running) {
        final pending = queue.where((p) =>
            selectedTasks.any((task) => hasPendingTask(p, task))).toList();
        if (pending.isEmpty) {
          status = skippedAnyTask ? 'Finished with skips' : 'Run finished';
          break;
        }
        final ready = pending.where((p) => remaining(p) == Duration.zero).toList();
        if (ready.isEmpty) {
          status = 'Waiting for retry'; onUpdate();
          await Future<void>.delayed(const Duration(seconds: 1));
          continue;
        }
        for (final p in ready) {
          if (!running) break;
          if (remaining(p) > Duration.zero) continue;
          final id = key(p);
          final steps = <TaskStepLog>[];
          final startedAt = DateTime.now().millisecondsSinceEpoch;
          activeProfile = id; activeTask = null; status = 'Login'; onUpdate();
          final result = await login(p);
          if (result == TaskOutcome.duplicateLogin) {
            steps.add(const TaskStepLog(
              task: 'Đăng nhập',
              outcome: 'duplicateLogin',
              note: 'Bị đăng nhập trùng từ thiết bị khác',
            ));
            _appendRunLog(RunLogEntry(
              timestampMs: startedAt,
              username: p.username,
              server: p.server,
              status: 'Đăng nhập trùng',
              steps: steps,
            ));
            await _block(p); onUpdate(); continue;
          }
          if (!running) break;
          if (result != TaskOutcome.completed) {
            checkedThisRun.putIfAbsent(id, () => <String>{}).addAll(selectedTasks);
            skippedAnyTask = true;
            skippedReasons.add('${p.username} (Đăng nhập)');
            steps.add(const TaskStepLog(
              task: 'Đăng nhập',
              outcome: 'uncertain',
              note: 'Không hoàn tất đăng nhập',
            ));
            _appendRunLog(RunLogEntry(
              timestampMs: startedAt,
              username: p.username,
              server: p.server,
              status: 'Lỗi đăng nhập',
              steps: steps,
            ));
            await save();
            await recoverAfterFailure?.call();
            onUpdate();
            continue;
          }
          var profileDuplicateLogin = false;
          var profileHadError = false;
          for (final task in selectedTasks) {
            if (!running) break;
            if (!hasPendingTask(p, task)) continue;
            noFreeAttempts[id]?.remove(task);
            activeTask = task; interrupted[id] = task;
            await save();
            if (!running) break;
            status = 'Running'; onUpdate();
            final day = dailyLimits.containsKey(task)
                ? verifiedGameDay?.call(p)
                : null;
            final saved = _dailyProgress[jsonEncode([id, task])];
            final doneToday = day != null && saved?.day == day ? saved!.count : 0;
            final limit = configurableLimits.contains(task)
                ? limits[task]
                : dailyLimits[task];
            final remainingAttempts = limit == null ? null : limit - doneToday;
            final execution = await execute(p, task, remainingAttempts);
            final outcome = execution.outcome;
            if (execution.confirmedAttempts < 0) {
              throw ArgumentError.value(execution.confirmedAttempts, 'confirmedAttempts');
            }
            steps.add(TaskStepLog(
              task: task,
              outcome: outcome.name,
              confirmedAttempts: execution.confirmedAttempts,
            ));
            if (day != null && verifiedGameDay?.call(p) == day) {
              final dailyKey = jsonEncode([id, task]);
              final previous = _dailyProgress[dailyKey];
              final count = (previous?.day == day ? previous!.count : 0) +
                  execution.confirmedAttempts;
              final limit = dailyLimits[task];
              _dailyProgress[dailyKey] = (
                day: day,
                count: count,
                exhausted: outcome == TaskOutcome.noFreeAttempts ||
                    (limit != null && count >= limit),
              );
            }
            if (execution.confirmedAttempts > 0) {
              final counts = confirmedAttempts.putIfAbsent(id, () => {});
              counts.update(task, (previous) => previous + execution.confirmedAttempts,
                  ifAbsent: () => execution.confirmedAttempts);
              await save();
              onUpdate();
            }
            if (outcome == TaskOutcome.duplicateLogin) {
              profileDuplicateLogin = true;
              await _block(p); onUpdate(); break;
            }
            if (!running) break;
            if (outcome == TaskOutcome.completed ||
                outcome == TaskOutcome.noFreeAttempts) {
              checkedThisRun.putIfAbsent(id, () => <String>{}).add(task);
              if (outcome == TaskOutcome.noFreeAttempts) {
                noFreeAttempts.putIfAbsent(id, () => <String>{}).add(task);
                skippedAnyTask = true;
              }
              interrupted.remove(id);
              await save();
              onUpdate();
            } else {
              profileHadError = true;
              checkedThisRun.putIfAbsent(id, () => <String>{}).add(task);
              skippedAnyTask = true;
              skippedReasons.add('${p.username} · $task');
              interrupted[id] = task;
              await save();
              onUpdate();
              final recovered = recoverAfterFailure == null
                  ? true
                  : await recoverAfterFailure();
              if (!running) break;
              if (!recovered) {
                checkedThisRun[id]!.addAll(selectedTasks);
                break;
              }
            }
          }
          if (steps.isNotEmpty) {
            final okCount = steps.where((s) => s.outcome == 'completed').length;
            final summary = profileDuplicateLogin
                ? 'Đăng nhập trùng'
                : !running
                    ? 'Đã dừng ($okCount/${steps.length})'
                    : profileHadError
                        ? 'Hoàn tất có bỏ qua ($okCount/${steps.length})'
                        : 'Hoàn tất ($okCount/${steps.length})';
            _appendRunLog(RunLogEntry(
              timestampMs: startedAt,
              username: p.username,
              server: p.server,
              status: summary,
              steps: steps,
            ));
            await save();
          }
        }
      }
    } catch (_) {
      status = 'Error - stopped'; rethrow;
    } finally {
      running = false; _busy = false; activeProfile = null; activeTask = null;
      if (status == 'Running' || status == 'Login' || status == 'Waiting for retry') status = 'Stopped';
      onUpdate();
    }
  }

  Future<void> _block(AccountProfile p) async {
    final waitDuration = loginConflictMode == LoginConflictMode.compete
        ? const Duration(seconds: 15)
        : Duration(minutes: conflictWaitMinutes);
    blockedUntil[p.username] =
        DateTime.now().add(waitDuration).millisecondsSinceEpoch;
    status = loginConflictMode == LoginConflictMode.compete
        ? 'Duplicate login - retrying in 15 seconds'
        : 'Duplicate login - waiting $conflictWaitMinutes minutes';
    await save();
  }
}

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

/// Configuration for Liên Minh automation (all KNB-spending build options OFF by default).
class AllianceTaskConfig {
  final String buildMode; // off | item | knb_10 | knb_50 | knb_200
  final bool bossMain;
  final bool bossElite;
  final bool quickTutor;
  final bool claimRewards;

  const AllianceTaskConfig({
    this.buildMode = 'off',
    this.bossMain = true,
    this.bossElite = false,
    this.quickTutor = true,
    this.claimRewards = true,
  });

  AllianceTaskConfig copyWith({
    String? buildMode,
    bool? bossMain,
    bool? bossElite,
    bool? quickTutor,
    bool? claimRewards,
  }) => AllianceTaskConfig(
        buildMode: buildMode ?? this.buildMode,
        bossMain: bossMain ?? this.bossMain,
        bossElite: bossElite ?? this.bossElite,
        quickTutor: quickTutor ?? this.quickTutor,
        claimRewards: claimRewards ?? this.claimRewards,
      );

  Map<String, dynamic> toJson() => {
        'buildMode': buildMode,
        'bossMain': bossMain,
        'bossElite': bossElite,
        'quickTutor': quickTutor,
        'claimRewards': claimRewards,
      };

  factory AllianceTaskConfig.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const AllianceTaskConfig();
    return AllianceTaskConfig(
      buildMode: (json['buildMode'] as String? ?? 'off').trim(),
      bossMain: json['bossMain'] as bool? ?? true,
      bossElite: json['bossElite'] as bool? ?? false,
      quickTutor: json['quickTutor'] as bool? ?? true,
      claimRewards: json['claimRewards'] as bool? ?? true,
    );
  }
}

/// Configuration for Mỏ tài nguyên (Khu 1-4), Boss Mông Cổ / Cát Nhĩ Đan & Liên minh.
class ExtendedTasksConfig {
  final AllianceTaskConfig alliance;
  final List<int> mineZones; // 1..4
  final int bossRetainerLimit; // 0 = all free retainers

  const ExtendedTasksConfig({
    this.alliance = const AllianceTaskConfig(),
    this.mineZones = const [1, 2, 3, 4],
    this.bossRetainerLimit = 0,
  });

  ExtendedTasksConfig copyWith({
    AllianceTaskConfig? alliance,
    List<int>? mineZones,
    int? bossRetainerLimit,
  }) => ExtendedTasksConfig(
        alliance: alliance ?? this.alliance,
        mineZones: mineZones ?? this.mineZones,
        bossRetainerLimit: (bossRetainerLimit ?? this.bossRetainerLimit).clamp(0, 200),
      );

  Map<String, dynamic> toJson() => {
        'alliance': alliance.toJson(),
        'mineZones': mineZones,
        'bossRetainerLimit': bossRetainerLimit,
      };

  factory ExtendedTasksConfig.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const ExtendedTasksConfig();
    final rawZones = ((json['mineZones'] as List?) ?? const [1, 2, 3, 4])
        .whereType<num>()
        .map((e) => e.toInt())
        .where((z) => z >= 1 && z <= 4)
        .toSet()
        .toList()
      ..sort();
    return ExtendedTasksConfig(
      alliance: AllianceTaskConfig.fromJson(
        json['alliance'] is Map
            ? Map<String, dynamic>.from(json['alliance'] as Map)
            : null,
      ),
      mineZones: rawZones.isEmpty ? const [1, 2, 3, 4] : rawZones,
      bossRetainerLimit:
          ((json['bossRetainerLimit'] as num?)?.toInt() ?? 0).clamp(0, 200),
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
  bool autoScheduleEnabled = false;
  int globalRunsPerDay = 10;
  final Map<String, int> lastCycleRunMs = {};
  final Map<String, int> dailyCycleRuns = {};
  String dailyCycleDayVn = '';
  // Per-profile cycle tracking: { 'day1': 'yyyy-MM-dd', 'doneDay': 'yyyy-MM-dd', 'forceDay2': bool }
  final Map<String, Map<String, dynamic>> prisonCycle = {};
  AutoSitPhuConfig sitPhuConfig = const AutoSitPhuConfig();
  AutoSitInstitutesConfig sitInstitutesConfig = const AutoSitInstitutesConfig();
  NhatKyConfig nhatKyConfig = const NhatKyConfig();
  ExtendedTasksConfig extendedConfig = const ExtendedTasksConfig();
  final Map<String, String> goldenBossDoneDay = {};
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
    autoScheduleEnabled = data['autoScheduleEnabled'] as bool? ?? false;
    final rawRuns = data['globalRunsPerDay'];
    if (rawRuns is int && rawRuns >= 1 && rawRuns <= 100) {
      globalRunsPerDay = rawRuns;
    }
    lastCycleRunMs
      ..clear()
      ..addAll(Map<String, int>.from((data['lastCycleRunMs'] as Map?) ?? const {}));
    dailyCycleRuns
      ..clear()
      ..addAll(Map<String, int>.from((data['dailyCycleRuns'] as Map?) ?? const {}));
    dailyCycleDayVn = data['dailyCycleDayVn'] as String? ?? '';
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
    extendedConfig = ExtendedTasksConfig.fromJson(
      data['extendedConfig'] is Map
          ? Map<String, dynamic>.from(data['extendedConfig'] as Map)
          : null,
    );
    goldenBossDoneDay
      ..clear()
      ..addAll(
        Map<String, String>.from((data['goldenBossDoneDay'] as Map?) ?? const {}),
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
      'autoScheduleEnabled': autoScheduleEnabled,
      'globalRunsPerDay': globalRunsPerDay,
      'lastCycleRunMs': lastCycleRunMs,
      'dailyCycleRuns': dailyCycleRuns,
      'dailyCycleDayVn': dailyCycleDayVn,
      'prisonCycle': prisonCycle,
      'sitPhuConfig': sitPhuConfig.toJson(),
      'sitInstitutesConfig': sitInstitutesConfig.toJson(),
      'nhatKyConfig': nhatKyConfig.toJson(),
      'extendedConfig': extendedConfig.toJson(),
      'goldenBossDoneDay': goldenBossDoneDay,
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
    blockedUntil.remove(key(p));
    blockedUntil.remove(p.username);
    await save();
  }

  /// Logical Vietnam auto day (YYYY-MM-DD), resetting at **00:06 VN (UTC+7)**.
  static String logicalDayVn([DateTime? utcNow]) {
    final vn = (utcNow ?? DateTime.now()).toUtc().add(const Duration(hours: 7));
    final shifted = vn.subtract(const Duration(minutes: 6));
    final y = shifted.year.toString().padLeft(4, '0');
    final m = shifted.month.toString().padLeft(2, '0');
    final d = shifted.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// True during Boss Mông Cổ Golden Hour: **12:00–13:59 Vietnam time (UTC+7)** daily.
  static bool isMongCoWindowVn([DateTime? utcNow]) {
    final vn = (utcNow ?? DateTime.now()).toUtc().add(const Duration(hours: 7));
    return vn.hour >= 12 && vn.hour < 14;
  }

  /// True during Evening Boss Golden Hour: **20:00–20:59 Vietnam time (UTC+7)** daily
  /// (Mon–Fri: Cát Nhĩ Đan, Sat–Sun: Tam Phiên).
  static bool isCatNhiDanWindowVn([DateTime? utcNow]) {
    final vn = (utcNow ?? DateTime.now()).toUtc().add(const Duration(hours: 7));
    return vn.hour == 20;
  }

  static String eveningBossNameVn([DateTime? utcNow]) {
    final vn = (utcNow ?? DateTime.now()).toUtc().add(const Duration(hours: 7));
    return (vn.weekday == DateTime.saturday || vn.weekday == DateTime.sunday)
        ? 'Tam Phiên'
        : 'Cát Nhĩ Đan';
  }

  bool isGoldenHourBossDue(
    AccountProfile p, {
    required Map<String, bool> tasks,
    DateTime? utcNow,
  }) {
    if (remaining(p) > Duration.zero) return false;
    final day = logicalDayVn(utcNow);
    final pk = key(p);
    if (tasks['Boss Mông Cổ (12h-14h)'] == true &&
        isMongCoWindowVn(utcNow) &&
        goldenBossDoneDay['$pk:mongco'] != day) {
      return true;
    }
    if (tasks['Boss Cát Nhĩ Đan (20h-21h)'] == true &&
        isCatNhiDanWindowVn(utcNow) &&
        goldenBossDoneDay['$pk:catnhidan'] != day) {
      return true;
    }
    return false;
  }

  Future<void> recordGoldenBossDone(
    AccountProfile p,
    String bossTag, [
    DateTime? utcNow,
  ]) async {
    goldenBossDoneDay['${key(p)}:$bossTag'] = logicalDayVn(utcNow);
    await save();
  }

  /// Divides 24 hours (1440 minutes) evenly by [runsPerDay] (1..100).
  static int intervalMinutesForRuns(int runsPerDay) =>
      (1440 / runsPerDay.clamp(1, 100)).round().clamp(14, 1440);

  /// Human-readable Vietnamese interval, e.g. `144 phút (2 giờ 24 phút)`.
  static String formatInterval(int runsPerDay) {
    final mins = intervalMinutesForRuns(runsPerDay);
    if (mins < 60) return '$mins phút';
    final h = mins ~/ 60;
    final m = mins % 60;
    return m == 0 ? '$mins phút ($h giờ)' : '$mins phút ($h giờ $m phút)';
  }

  void _ensureLogicalDayVn([DateTime? utcNow]) {
    final today = logicalDayVn(utcNow);
    if (dailyCycleDayVn != today) {
      dailyCycleDayVn = today;
      dailyCycleRuns.clear();
    }
  }

  int runsTodayFor(AccountProfile p, [DateTime? utcNow]) {
    _ensureLogicalDayVn(utcNow);
    return dailyCycleRuns[key(p)] ?? 0;
  }

  DateTime? nextCycleAtFor(
    AccountProfile p, {
    required int runsPerDay,
    DateTime? utcNow,
  }) {
    final now = (utcNow ?? DateTime.now()).toUtc();
    _ensureLogicalDayVn(now);
    final count = dailyCycleRuns[key(p)] ?? 0;
    if (count >= runsPerDay.clamp(1, 100)) {
      // Wait until next 00:06 VN reset.
      final vnNow = now.add(const Duration(hours: 7));
      var nextResetVn = DateTime.utc(vnNow.year, vnNow.month, vnNow.day, 0, 6);
      if (!nextResetVn.isAfter(vnNow)) {
        nextResetVn = nextResetVn.add(const Duration(days: 1));
      }
      return nextResetVn.subtract(const Duration(hours: 7)).toLocal();
    }
    final lastMs = lastCycleRunMs[key(p)];
    if (lastMs == null) return now.toLocal();
    final mins = intervalMinutesForRuns(runsPerDay);
    return DateTime.fromMillisecondsSinceEpoch(
      lastMs + mins * 60 * 1000,
    );
  }

  bool isDueForCycle(
    AccountProfile p, {
    required int runsPerDay,
    DateTime? utcNow,
  }) {
    final now = (utcNow ?? DateTime.now()).toUtc();
    _ensureLogicalDayVn(now);
    if (remaining(p) > Duration.zero) return false;
    final count = dailyCycleRuns[key(p)] ?? 0;
    if (count >= runsPerDay.clamp(1, 100)) return false;
    final lastMs = lastCycleRunMs[key(p)];
    if (lastMs == null) return true;
    final intervalMs = intervalMinutesForRuns(runsPerDay) * 60 * 1000;
    return now.millisecondsSinceEpoch >= lastMs + intervalMs;
  }

  Future<void> recordCycleCompleted(AccountProfile p, [DateTime? utcNow]) async {
    final now = (utcNow ?? DateTime.now()).toUtc();
    _ensureLogicalDayVn(now);
    final k = key(p);
    dailyCycleRuns[k] = (dailyCycleRuns[k] ?? 0) + 1;
    lastCycleRunMs[k] = now.millisecondsSinceEpoch;
    await save();
  }

  Future<void> resetCycleTimers() async {
    lastCycleRunMs.clear();
    dailyCycleRuns.clear();
    dailyCycleDayVn = logicalDayVn();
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
    final ms = (blockedUntil[key(p)] ?? 0) -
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
    String? Function()? getLoginIssue,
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
    final retriedLogin = <String>{};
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
          // Do not spin-wait for 60 minutes holding _busy=true while profiles are
          // blocked on duplicate-login cooldown; defer them for the next scheduled cycle.
          for (final p in pending) {
            final pid = key(p);
            checkedThisRun.putIfAbsent(pid, () => <String>{}).addAll(selectedTasks);
            skippedAnyTask = true;
            final reason = '${p.username} (Đang chờ đăng nhập trùng)';
            if (!skippedReasons.contains(reason)) {
              skippedReasons.add(reason);
            }
          }
          status = 'Finished with skips';
          onUpdate();
          break;
        }
        for (final p in ready) {
          if (!running) break;
          if (remaining(p) > Duration.zero) continue;
          final id = key(p);
          final steps = <TaskStepLog>[];
          final startedAt = DateTime.now().millisecondsSinceEpoch;
          activeProfile = id; activeTask = null; status = 'Login'; onUpdate();
          var result = await login(p);
          var loginRecoveryAttemptedAndFailed = false;
          if (result == TaskOutcome.uncertain &&
              running &&
              recoverAfterFailure != null &&
              !retriedLogin.contains(id)) {
            retriedLogin.add(id);
            status = 'Recovering login';
            onUpdate();
            final recovered = await recoverAfterFailure();
            if (recovered && running) {
              status = 'Login retry';
              onUpdate();
              result = await login(p);
            } else {
              loginRecoveryAttemptedAndFailed = true;
            }
          }
          if (result == TaskOutcome.duplicateLogin) {
            checkedThisRun.putIfAbsent(id, () => <String>{}).addAll(selectedTasks);
            skippedAnyTask = true;
            skippedReasons.add('${p.username} (Đăng nhập trùng)');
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
            final rawIssue = getLoginIssue?.call()?.trim();
            final loginNote = (rawIssue != null && rawIssue.isNotEmpty)
                ? rawIssue
                : 'Không hoàn tất đăng nhập';
            steps.add(TaskStepLog(
              task: 'Đăng nhập',
              outcome: 'uncertain',
              note: loginNote,
            ));
            _appendRunLog(RunLogEntry(
              timestampMs: startedAt,
              username: p.username,
              server: p.server,
              status: 'Lỗi đăng nhập',
              steps: steps,
            ));
            await save();
            if (!loginRecoveryAttemptedAndFailed) {
              await recoverAfterFailure?.call();
            }
            onUpdate();
            continue;
          }
          var profileDuplicateLogin = false;
          var profileHadError = false;
          var consecutiveUncertain = 0;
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
              checkedThisRun.putIfAbsent(id, () => <String>{}).addAll(selectedTasks);
              skippedAnyTask = true;
              skippedReasons.add('${p.username} (Đăng nhập trùng)');
              await _block(p); onUpdate(); break;
            }
            if (!running) break;
            if (outcome == TaskOutcome.completed ||
                outcome == TaskOutcome.noFreeAttempts) {
              consecutiveUncertain = 0;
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
              consecutiveUncertain++;
              checkedThisRun.putIfAbsent(id, () => <String>{}).add(task);
              skippedAnyTask = true;
              skippedReasons.add('${p.username} · $task');
              interrupted[id] = task;
              await save();
              onUpdate();
              if (consecutiveUncertain >= 4) {
                checkedThisRun[id]!.addAll(selectedTasks);
                skippedReasons.add(
                  'Tự dừng (${p.username}: 4 mục liên tiếp chưa nhận diện được màn hình)',
                );
                break;
              }
              var recovered = recoverAfterFailure == null
                  ? true
                  : await recoverAfterFailure();
              if (!running) break;
              if (!recovered) {
                // Retry recovery once before aborting the entire account.
                recovered = await recoverAfterFailure();
                if (!running) break;
              }
              if (!recovered) {
                checkedThisRun[id]!.addAll(selectedTasks);
                break;
              }
            }
          }
          if (steps.isNotEmpty) {
            final completedCount =
                steps.where((s) => s.outcome == 'completed').length;
            final noFreeCount =
                steps.where((s) => s.outcome == 'noFreeAttempts').length;
            final healthyCount = completedCount + noFreeCount;
            final errorCount = steps
                .where((s) => s.outcome == 'uncertain' || s.outcome == 'error')
                .length;
            final detailLabel = noFreeCount > 0
                ? '$completedCount xong, $noFreeCount hết lượt/${steps.length}'
                : '$completedCount/${steps.length}';
            final summary = profileDuplicateLogin
                ? 'Đăng nhập trùng'
                : !running
                    ? 'Đã dừng ($healthyCount/${steps.length})'
                    : (profileHadError || errorCount > 0)
                        ? 'Hoàn tất có bỏ qua ($detailLabel)'
                        : 'Hoàn tất ($detailLabel)';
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
    blockedUntil[key(p)] =
        DateTime.now().add(waitDuration).millisecondsSinceEpoch;
    status = loginConflictMode == LoginConflictMode.compete
        ? 'Duplicate login - retrying in 15 seconds'
        : 'Duplicate login - waiting $conflictWaitMinutes minutes';
    await save();
  }
}

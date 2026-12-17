import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'account_profile.dart';

enum TaskOutcome { completed, noFreeAttempts, interrupted, duplicateLogin, uncertain }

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

typedef TaskExecution = ({TaskOutcome outcome, int confirmedAttempts});

class AutoScheduler {
  static const storageKey = 'auto_scheduler_v1';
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
  // Per-profile cycle tracking: { 'day1': 'yyyy-MM-dd', 'doneDay': 'yyyy-MM-dd', 'forceDay2': bool }
  final Map<String, Map<String, dynamic>> prisonCycle = {};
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
    blockedUntil.addAll(Map<String, int>.from(data['blocked'] as Map));
    confirmedAttempts.addAll(
      ((data['confirmedAttempts'] as Map?) ?? const {}).map(
        (key, value) =>
            MapEntry(key as String, Map<String, int>.from(value as Map)),
      ),
    );
    interrupted.addAll(Map<String, String>.from(data['interrupted'] as Map));
    final daily = (data['dailyProgress'] as Map?) ?? const {};
    for (final entry in daily.entries) {
      final value = entry.value as Map;
      _dailyProgress[entry.key as String] = (
        day: value['day'] as String,
        count: value['count'] as int,
        exhausted: value['exhausted'] as bool,
      );
    }
    noFreeAttempts.addAll(
      ((data['noFreeAttempts'] as Map?) ?? const {}).map(
        (key, value) => MapEntry(key as String, Set<String>.from(value as List)),
      ),
    );
    prisonMode = PrisonMode.fromId(data['prisonMode'] as String?);
    final rawCycle = (data['prisonCycle'] as Map?) ?? const {};
    for (final entry in rawCycle.entries) {
      prisonCycle[entry.key as String] = Map<String, dynamic>.from(entry.value as Map);
    }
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
      'prisonCycle': prisonCycle,
    }));
    if (!ok) throw StateError('Cannot save progress');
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
          activeProfile = id; activeTask = null; status = 'Login'; onUpdate();
          final result = await login(p);
          if (result == TaskOutcome.duplicateLogin) {
            await _block(p); onUpdate(); continue;
          }
          if (!running) break;
          if (result != TaskOutcome.completed) {
            checkedThisRun.putIfAbsent(id, () => <String>{}).addAll(selectedTasks);
            skippedAnyTask = true;
            skippedReasons.add('${p.username} (Đăng nhập)');
            await recoverAfterFailure?.call();
            onUpdate();
            continue;
          }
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
            final remaining = limit == null ? null : limit - doneToday;
            final execution = await execute(p, task, remaining);
            final outcome = execution.outcome;
            if (execution.confirmedAttempts < 0) {
              throw ArgumentError.value(execution.confirmedAttempts, 'confirmedAttempts');
            }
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
    blockedUntil[p.username] = DateTime.now().add(const Duration(minutes: 60)).millisecondsSinceEpoch;
    status = 'Duplicate login - waiting 60 minutes';
    await save();
  }
}

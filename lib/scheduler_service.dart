import 'dart:async';
import 'config_resolver.dart';
import 'models.dart';
import 'storage.dart';

/// Background cloud scheduler that evaluates enabled accounts every tick:
/// - Auto-recovers stale `dispatched` commands (>25m or runner offline >3m) and stuck `running` accounts
/// - Resets daily run counts at 00:06 VN time
/// - Respects runsPerDay and intervalHours (24 / runsPerDay)
/// - Supports Golden-Hour Boss priority windows (Mông Cổ 12h-14h, Cát Nhĩ Đan 20h-21h T2-T6, Tam Phiên 20h-21h T7-CN)
/// - Respects duplicate-login conflict cooldown (`Tranh login` 15s vs `Nhường người chơi N giây`)
/// - Enforces strict runner binding (`assignedRunnerId` + `strictRunnerBinding`) so bound accounts
///   are ONLY dispatched to the exact ReDroid/Cloud Phone container where they are logged in.
class CloudSchedulerService {
  static const int dispatchedTimeoutMs = 25 * 60 * 1000; // 25 minutes
  static const int runnerOfflineRecoveryMs = 3 * 60 * 1000; // 3 minutes

  final CloudStorage storage;
  final bool strictRunnerBinding;
  Timer? _timer;
  final Set<String> _bossDispatchedKey = {}; // "$accountId:$day:$boss"

  CloudSchedulerService(this.storage, {this.strictRunnerBinding = true});

  void start({Duration interval = const Duration(seconds: 30)}) {
    stop();
    _timer = Timer.periodic(interval, (_) {
      tick();
    });
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  Set<String> _extractCommandAccountIds(RunnerCommand cmd) {
    final ids = <String>{};
    final rawAccs = cmd.payload['accounts'];
    if (rawAccs is List) {
      for (final item in rawAccs) {
        if (item is Map) {
          final id = (item['accountId'] as String?)?.trim();
          if (id != null && id.isNotEmpty) ids.add(id);
        }
      }
    }
    final singleId = (cmd.payload['accountId'] as String?)?.trim();
    if (singleId != null && singleId.isNotEmpty) {
      ids.add(singleId);
    }
    return ids;
  }

  bool _isRunnerOfflineOverLimit(RunnerDevice? runner, int nowMs) {
    if (runner == null) return true;
    if (runner.lastSeenMs <= 0) return true;
    return (nowMs - runner.lastSeenMs) > runnerOfflineRecoveryMs;
  }

  /// Recovers stale `dispatched` commands (>25m or runner offline >3m) and stuck `running` accounts.
  /// Returns `true` if storage state was modified.
  bool recoverStaleState({int? nowMs, String? onlyUserId}) {
    final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    var dirty = false;

    // 1. Recover stale `dispatched` commands
    for (var i = 0; i < storage.commands.length; i++) {
      final cmd = storage.commands[i];
      if (onlyUserId != null && cmd.userId != onlyUserId) continue;
      if (cmd.status != 'dispatched') continue;

      final refMs = cmd.dispatchedAtMs ?? cmd.createdAtMs;
      final timedOut = refMs > 0 && (now - refMs) >= dispatchedTimeoutMs;
      final runner = storage.runnersById[cmd.runnerId];
      final runnerOfflineTooLong = _isRunnerOfflineOverLimit(runner, now);

      if (timedOut || runnerOfflineTooLong) {
        storage.commands[i] = cmd.copyWith(
          status: 'failed',
          error: 'Hết thời gian chờ Runner',
        );
        for (final accId in _extractCommandAccountIds(cmd)) {
          final acc = storage.accountsById[accId];
          if (acc != null && acc.userId == cmd.userId && acc.status == 'running') {
            storage.accountsById[accId] = acc.copyWith(status: 'idle');
          }
        }
        dirty = true;
      }
    }

    // 2. Collect account IDs still referenced by active (queued / dispatched) commands
    final activeReferencedAccountIds = <String>{};
    for (final cmd in storage.commands) {
      if (onlyUserId != null && cmd.userId != onlyUserId) continue;
      if (cmd.status == 'queued' || cmd.status == 'dispatched') {
        activeReferencedAccountIds.addAll(_extractCommandAccountIds(cmd));
      }
    }

    // 3. Recover stuck `running` accounts whose runner is offline >3m OR idle with no active command
    for (final user in storage.usersById.values) {
      if (onlyUserId != null && user.id != onlyUserId) continue;
      final runners = storage.runnersForUser(user.id);
      final groups = storage.groupMapForUser(user.id);
      final accounts = storage.accountsForUser(user.id);

      for (final acc in accounts) {
        if (acc.status != 'running') continue;

        final activelyRunningOnRunner = runners.any((r) =>
            r.isOnline(now) &&
            r.activeAccount != null &&
            r.activeAccount!.trim().isNotEmpty &&
            (r.activeAccount == acc.username || r.activeAccount == acc.id));
        if (activelyRunningOnRunner) continue;

        final binding = ConfigResolver.resolveAssignedRunner(
          account: acc,
          groupsById: groups,
        );
        final assignedRunner = binding.runnerId != null
            ? storage.runnersById[binding.runnerId]
            : null;

        final runnerOfflineTooLong = binding.runnerId != null
            ? _isRunnerOfflineOverLimit(assignedRunner, now)
            : (runners.isEmpty ||
                runners.every((r) => _isRunnerOfflineOverLimit(r, now)));

        final hasIdleOnlineRunner = runners.any((r) =>
            r.isOnline(now) &&
            (r.activeAccount == null || r.activeAccount!.trim().isEmpty));
        final orphanedWhileRunnerIdle =
            !activeReferencedAccountIds.contains(acc.id) && hasIdleOnlineRunner;

        if (runnerOfflineTooLong || orphanedWhileRunnerIdle) {
          storage.accountsById[acc.id] = acc.copyWith(status: 'idle');
          dirty = true;
        }
      }
    }

    return dirty;
  }

  /// Immediately resets `running` accounts back to `idle` when a `stop` command is issued.
  bool resetRunningAccountsForStop({
    required String userId,
    String? runnerId,
  }) {
    var dirty = false;
    final groups = storage.groupMapForUser(userId);
    final referencedOnRunner = <String>{};
    if (runnerId != null) {
      for (final cmd in storage.commands) {
        if (cmd.userId == userId &&
            cmd.runnerId == runnerId &&
            (cmd.status == 'queued' || cmd.status == 'dispatched')) {
          referencedOnRunner.addAll(_extractCommandAccountIds(cmd));
        }
      }
    }

    for (final acc in storage.accountsForUser(userId)) {
      if (acc.status != 'running') continue;
      if (runnerId == null) {
        storage.accountsById[acc.id] = acc.copyWith(status: 'idle');
        dirty = true;
        continue;
      }
      final binding = ConfigResolver.resolveAssignedRunner(
        account: acc,
        groupsById: groups,
      );
      final matchesRunner = binding.runnerId == runnerId ||
          referencedOnRunner.contains(acc.id) ||
          binding.runnerId == null;
      if (matchesRunner) {
        storage.accountsById[acc.id] = acc.copyWith(status: 'idle');
        dirty = true;
      }
    }
    return dirty;
  }

  /// Evaluates enabled accounts and queues commands for due accounts
  /// onto their online Runners. Returns number of accounts newly queued.
  Future<int> tick({DateTime? utcNow, String? onlyUserId}) async {
    final nowDt = (utcNow ?? DateTime.now()).toUtc();
    final nowMs = nowDt.millisecondsSinceEpoch;
    final logicalDay = ConfigResolver.logicalDayVn(nowDt);
    var dispatchedCount = 0;
    var dirty = false;

    // Prune Golden-Hour Boss dispatch keys from previous logical days.
    _bossDispatchedKey.removeWhere((k) => !k.contains(':$logicalDay:'));

    // Auto-recover stale dispatched commands & stuck running accounts first.
    if (recoverStaleState(nowMs: nowMs, onlyUserId: onlyUserId)) {
      dirty = true;
    }

    for (final user in storage.usersById.values) {
      if (!user.active) continue;
      if (onlyUserId != null && user.id != onlyUserId) continue;
      final onlineRunners = storage
          .runnersForUser(user.id)
          .where((r) => r.isOnline(nowMs))
          .toList();
      if (onlineRunners.isEmpty) continue;
      final onlineRunnerIds = {for (final r in onlineRunners) r.id};

      final groups = storage.groupMapForUser(user.id);
      final userAccounts = storage.accountsForUser(user.id);
      final dueItems = <({
        String? assignedRunnerId,
        bool strict,
        Map<String, dynamic> payload,
      })>[];

      for (var acc in userAccounts) {
        if (!acc.enabled) continue;
        if (acc.status == 'running') continue;

        // Clear expired duplicate-login block.
        if (acc.blockedUntilMs != null) {
          if (nowMs < acc.blockedUntilMs!) {
            continue;
          }
          acc = acc.copyWith(clearBlockedUntil: true, status: 'idle');
          storage.accountsById[acc.id] = acc;
          dirty = true;
        }

        // Daily reset at 00:06 VN.
        if (acc.lastRunDayVn != logicalDay) {
          acc = acc.copyWith(runsToday: 0, lastRunDayVn: logicalDay);
          storage.accountsById[acc.id] = acc;
          dirty = true;
        }

        // Strict Runner Binding check BEFORE dispatching or marking account running:
        // If an account (or its group) has an assignedRunnerId and strictRunnerBinding
        // is enabled, NEVER dispatch it to a different container while its runner is offline.
        final binding = ConfigResolver.resolveAssignedRunner(
          account: acc,
          groupsById: groups,
        );
        final effectiveRunnerId = binding.runnerId;
        final enforceStrict = strictRunnerBinding && acc.strictRunnerBinding;
        if (effectiveRunnerId != null &&
            enforceStrict &&
            !onlineRunnerIds.contains(effectiveRunnerId)) {
          continue;
        }

        final resolved = ConfigResolver.resolve(
          account: acc,
          groupsById: groups,
          globalDefault: user.defaultConfig,
        );
        final cfg = resolved.config;

        // Check Golden-Hour Boss priority trigger first.
        final bosses = ConfigResolver.activeGoldenHourBosses(cfg, nowDt);
        String? priorityBoss;
        for (final boss in bosses) {
          final isPriority = (boss.startsWith('Mông Cổ') && cfg.bossMongCoMode == 'priority') ||
              (boss.startsWith('Cát Nhĩ Đan') && cfg.bossCatNhiDanMode == 'priority') ||
              (boss.startsWith('Tam Phiên') && cfg.bossTamPhienMode == 'priority');
          if (isPriority) {
            final key = '${acc.id}:$logicalDay:$boss';
            if (!_bossDispatchedKey.contains(key)) {
              priorityBoss = boss;
              _bossDispatchedKey.add(key);
              break;
            }
          }
        }

        final withinDailyQuota = acc.runsToday < cfg.runsPerDay;
        final isCycleDue = withinDailyQuota &&
            (acc.nextRunAtMs == null || nowMs >= acc.nextRunAtMs!);

        if (priorityBoss != null) {
          final bossTaskName = priorityBoss.startsWith('Mông Cổ')
              ? 'Boss Mông Cổ (12h-14h)'
              : 'Boss Cát Nhĩ Đan (20h-21h)';
          final enabledTasks = cfg.toFlutterTaskList();
          final priorityTasks = enabledTasks.contains(bossTaskName)
              ? <String>[bossTaskName]
              : <String>[bossTaskName];
          dueItems.add((
            assignedRunnerId: effectiveRunnerId,
            strict: enforceStrict,
            payload: {
              'accountId': acc.id,
              'username': acc.username,
              'server': acc.server,
              'character': acc.character,
              'configSource': resolved.sourceLabel,
              'priorityBoss': priorityBoss,
              'config': cfg.toJson(),
              'flutterTasks': priorityTasks,
            },
          ));
          // Preserve regular cycle nextRunAtMs when running Golden-Hour priority Boss.
          storage.accountsById[acc.id] = acc.copyWith(status: 'running');
          dispatchedCount++;
          dirty = true;
        } else if (isCycleDue) {
          dueItems.add((
            assignedRunnerId: effectiveRunnerId,
            strict: enforceStrict,
            payload: {
              'accountId': acc.id,
              'username': acc.username,
              'server': acc.server,
              'character': acc.character,
              'configSource': resolved.sourceLabel,
              'priorityBoss': null,
              'config': cfg.toJson(),
              'flutterTasks': cfg.toFlutterTaskList(),
            },
          ));
          storage.accountsById[acc.id] = acc.copyWith(
            status: 'running',
            nextRunAtMs: ConfigResolver.computeNextRunMs(cfg, nowMs),
          );
          dispatchedCount++;
          dirty = true;
        }
      }

      if (dueItems.isNotEmpty) {
        // Multi-Runner Parallel Load Balancing with Strict Runner Binding:
        // - Bound accounts go strictly to their assignedRunnerId.
        // - Unbound accounts are distributed evenly across ALL online Runners.
        final buckets = <String, List<Map<String, dynamic>>>{
          for (final r in onlineRunners) r.id: <Map<String, dynamic>>[],
        };
        var autoIdx = 0;
        for (final item in dueItems) {
          final assigned = item.assignedRunnerId;
          if (assigned != null && buckets.containsKey(assigned)) {
            buckets[assigned]!.add(item.payload);
          } else if (assigned != null && item.strict) {
            // Double-guard: never fall back when strictRunnerBinding is enabled.
            continue;
          } else {
            final targetId = onlineRunners[autoIdx % onlineRunners.length].id;
            autoIdx++;
            buckets[targetId]!.add(item.payload);
          }
        }
        for (final entry in buckets.entries) {
          if (entry.value.isEmpty) continue;
          storage.enqueueCommand(
            userId: user.id,
            runnerId: entry.key,
            action: 'run_accounts',
            payload: {
              'trigger': 'scheduler_parallel',
              'logicalDayVn': logicalDay,
              'accounts': entry.value,
            },
          );
          dirty = true;
        }
      }
    }

    if (dirty) {
      await storage.save();
    }
    return dispatchedCount;
  }
}

import 'dart:async';
import 'config_resolver.dart';
import 'storage.dart';

/// Background cloud scheduler that evaluates enabled accounts every tick:
/// - Resets daily run counts at 00:06 VN time
/// - Respects runsPerDay and intervalHours (24 / runsPerDay)
/// - Supports Golden-Hour Boss priority windows (Mông Cổ 12h-14h, Cát Nhĩ Đan 20h-21h T2-T6, Tam Phiên 20h-21h T7-CN)
/// - Respects duplicate-login conflict cooldown (`Tranh login` 15s vs `Nhường người chơi N giây`)
/// - Dispatches ready accounts as commands to the user's online Cloud Phone Runner.
class CloudSchedulerService {
  final CloudStorage storage;
  Timer? _timer;
  final Set<String> _bossDispatchedKey = {}; // "$accountId:$day:$boss"

  CloudSchedulerService(this.storage);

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

  /// Evaluates all users' enabled accounts and queues commands for due accounts
  /// onto their online Runners. Returns number of accounts newly queued.
  Future<int> tick({DateTime? utcNow}) async {
    final nowDt = (utcNow ?? DateTime.now()).toUtc();
    final nowMs = nowDt.millisecondsSinceEpoch;
    final logicalDay = ConfigResolver.logicalDayVn(nowDt);
    var dispatchedCount = 0;
    var dirty = false;

    for (final user in storage.usersById.values) {
      if (!user.active) continue;
      final onlineRunners = storage
          .runnersForUser(user.id)
          .where((r) => r.isOnline(nowMs))
          .toList();
      if (onlineRunners.isEmpty) continue;

      final groups = storage.groupMapForUser(user.id);
      final userAccounts = storage.accountsForUser(user.id);
      final duePayload = <Map<String, dynamic>>[];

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

        if (priorityBoss != null || isCycleDue) {
          duePayload.add({
            'accountId': acc.id,
            'username': acc.username,
            'server': acc.server,
            'character': acc.character,
            'configSource': resolved.sourceLabel,
            'priorityBoss': priorityBoss,
            'config': cfg.toJson(),
            'flutterTasks': cfg.toFlutterTaskList(),
          });
          storage.accountsById[acc.id] = acc.copyWith(
            status: 'running',
            nextRunAtMs: ConfigResolver.computeNextRunMs(cfg, nowMs),
          );
          dispatchedCount++;
          dirty = true;
        }
      }

      if (duePayload.isNotEmpty) {
        // Multi-Runner Parallel Load Balancing:
        // Distribute due accounts evenly across ALL online Runners so large account
        // batches run in parallel instead of queuing sequentially on a single device.
        final buckets = <String, List<Map<String, dynamic>>>{
          for (final r in onlineRunners) r.id: <Map<String, dynamic>>[],
        };
        for (var i = 0; i < duePayload.length; i++) {
          final item = duePayload[i];
          final accId = item['accountId'] as String?;
          final assigned = accId != null
              ? storage.accountsById[accId]?.assignedRunnerId
              : null;
          final targetId = (assigned != null && buckets.containsKey(assigned))
              ? assigned
              : onlineRunners[i % onlineRunners.length].id;
          buckets[targetId]!.add(item);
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

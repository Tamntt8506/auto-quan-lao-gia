import 'models.dart';

/// 3-tier config resolution (Account Override > Group Config > Global Default),
/// VN time (UTC+7), 00:06 VN daily reset, and golden-hour Boss scheduling.
class ResolvedTaskConfig {
  final TaskConfig config;
  final String source; // 'account' | 'group' | 'default'
  final String sourceLabel; // 'Cài riêng' | 'Theo nhóm' | 'Mặc định'
  final String? groupName;

  const ResolvedTaskConfig({
    required this.config,
    required this.source,
    required this.sourceLabel,
    this.groupName,
  });

  Map<String, dynamic> toJson() => {
    'source': source,
    'sourceLabel': sourceLabel,
    'groupName': groupName,
    'config': config.toJson(),
    'flutterTasks': config.toFlutterTaskList(),
  };
}

class ConfigResolver {
  /// Resolves the effective TaskConfig for [account] following strict 3-tier priority:
  /// 1. Account-specific override (`Cài riêng`)
  /// 2. Assigned group's custom config (`Theo nhóm`)
  /// 3. User's global default config (`Mặc định`)
  static ResolvedTaskConfig resolve({
    required GameAccount account,
    required Map<String, AccountGroup> groupsById,
    required TaskConfig globalDefault,
  }) {
    final group = account.groupId != null ? groupsById[account.groupId] : null;
    if (account.overrideConfig != null) {
      return ResolvedTaskConfig(
        config: account.overrideConfig!,
        source: 'account',
        sourceLabel: 'Cài riêng',
        groupName: group?.name,
      );
    }
    if (group != null && group.customConfig != null) {
      return ResolvedTaskConfig(
        config: group.customConfig!,
        source: 'group',
        sourceLabel: 'Theo nhóm',
        groupName: group.name,
      );
    }
    return ResolvedTaskConfig(
      config: globalDefault,
      source: 'default',
      sourceLabel: 'Mặc định',
      groupName: group?.name,
    );
  }

  /// Current Vietnam wall-clock time (UTC+7).
  static DateTime vnNow([DateTime? utcNow]) {
    final base = (utcNow ?? DateTime.now()).toUtc();
    return base.add(const Duration(hours: 7));
  }

  /// Logical TLQLG auto day string (YYYY-MM-DD), resetting at **00:06 VN time**
  /// exactly like QLG Auto Cloud so midnight server lag doesn't miscount daily runs.
  static String logicalDayVn([DateTime? utcNow]) {
    final vn = vnNow(utcNow);
    final shifted = vn.subtract(const Duration(minutes: 6));
    final y = shifted.year.toString().padLeft(4, '0');
    final m = shifted.month.toString().padLeft(2, '0');
    final d = shifted.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Returns active Golden-Hour Boss windows right now in Vietnam time:
  /// - Mông Cổ: 12:00–13:59 daily
  /// - Cát Nhĩ Đan: 20:00–20:59 Mon–Fri
  /// - Tam Phiên: 20:00–20:59 Sat–Sun
  static List<String> activeGoldenHourBosses(TaskConfig cfg, [DateTime? utcNow]) {
    final vn = vnNow(utcNow);
    final hour = vn.hour;
    final weekday = vn.weekday; // 1 = Mon .. 7 = Sun
    final bosses = <String>[];
    if (hour >= 12 && hour < 14 && cfg.bossMongCoMode != 'off') {
      bosses.add('Mông Cổ (12h–14h)');
    }
    if (hour >= 20 && hour < 21) {
      if (weekday >= DateTime.monday &&
          weekday <= DateTime.friday &&
          cfg.bossCatNhiDanMode != 'off') {
        bosses.add('Cát Nhĩ Đan (20h–21h T2–T6)');
      }
      if ((weekday == DateTime.saturday || weekday == DateTime.sunday) &&
          cfg.bossTamPhienMode != 'off') {
        bosses.add('Tam Phiên (20h–21h T7–CN)');
      }
    }
    return bosses;
  }

  /// Computes next scheduled run timestamp (epoch ms) based on runsPerDay.
  static int computeNextRunMs(TaskConfig cfg, int fromMs) {
    final intervalMs = (cfg.intervalHours * 3600 * 1000).round();
    return fromMs + intervalMs.clamp(60 * 1000, 24 * 3600 * 1000);
  }

  /// Computes duplicate-login wait duration according to user's conflict mode.
  static Duration conflictWaitDuration(TaskConfig cfg) {
    if (cfg.loginConflictMode == 'compete') {
      return const Duration(seconds: 15);
    }
    return Duration(seconds: cfg.conflictWaitSeconds.clamp(15, 14400));
  }

  /// Resolves the effective assigned Runner ID for [account]:
  /// 1. Account's own `assignedRunnerId` (if non-empty)
  /// 2. Account's group `assignedRunnerId` (if non-empty)
  /// 3. `null` (auto load-balancing across online runners)
  static ({String? runnerId, String source}) resolveAssignedRunner({
    required GameAccount account,
    required Map<String, AccountGroup> groupsById,
  }) {
    final accRunner = account.assignedRunnerId?.trim();
    if (accRunner != null && accRunner.isNotEmpty) {
      return (runnerId: accRunner, source: 'account');
    }
    final group = account.groupId != null ? groupsById[account.groupId] : null;
    final grpRunner = group?.assignedRunnerId?.trim();
    if (grpRunner != null && grpRunner.isNotEmpty) {
      return (runnerId: grpRunner, source: 'group');
    }
    return (runnerId: null, source: 'auto');
  }
}

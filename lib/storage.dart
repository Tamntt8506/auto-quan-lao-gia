import 'dart:convert';
import 'dart:io';
import 'config_resolver.dart';
import 'crypto_zip.dart';
import 'models.dart';

/// Multi-user persistent storage with atomic file saves and strict per-user data isolation.
class CloudStorage {
  final String dataFilePath;

  final Map<String, CloudUser> usersById = {};
  final Map<String, String> sessions = {}; // token -> userId
  final Map<String, AccountGroup> groupsById = {};
  final Map<String, GameAccount> accountsById = {};
  final List<CloudRunLog> runLogs = [];
  final List<SeatSearchRecord> seatSearches = [];
  final Map<String, RunnerDevice> runnersById = {};
  final List<RunnerCommand> commands = [];

  static const int maxLogsPerUser = 300;
  static const int maxSearchesPerUser = 100;
  static const int maxCommands = 500;

  CloudStorage(this.dataFilePath);

  Future<void> load() async {
    final file = File(dataFilePath);
    if (!await file.exists()) {
      await _ensureDefaultAdmin();
      await save();
      return;
    }
    try {
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) {
        await _ensureDefaultAdmin();
        await save();
        return;
      }
      final data = jsonDecode(raw) as Map<String, dynamic>;
      usersById.clear();
      for (final u in (data['users'] as List?) ?? const []) {
        final user = CloudUser.fromJson(Map<String, dynamic>.from(u as Map));
        usersById[user.id] = user;
      }
      sessions
        ..clear()
        ..addAll(Map<String, String>.from((data['sessions'] as Map?) ?? const {}));
      groupsById.clear();
      for (final g in (data['groups'] as List?) ?? const []) {
        final grp = AccountGroup.fromJson(Map<String, dynamic>.from(g as Map));
        groupsById[grp.id] = grp;
      }
      accountsById.clear();
      for (final a in (data['accounts'] as List?) ?? const []) {
        final acc = GameAccount.fromJson(Map<String, dynamic>.from(a as Map));
        accountsById[acc.id] = acc;
      }
      runLogs
        ..clear()
        ..addAll(
          ((data['runLogs'] as List?) ?? const [])
              .whereType<Map>()
              .map((m) => CloudRunLog.fromJson(Map<String, dynamic>.from(m))),
        );
      seatSearches
        ..clear()
        ..addAll(
          ((data['seatSearches'] as List?) ?? const [])
              .whereType<Map>()
              .map((m) => SeatSearchRecord.fromJson(Map<String, dynamic>.from(m))),
        );
      runnersById.clear();
      for (final r in (data['runners'] as List?) ?? const []) {
        final dev = RunnerDevice.fromJson(Map<String, dynamic>.from(r as Map));
        runnersById[dev.id] = dev;
      }
      commands
        ..clear()
        ..addAll(
          ((data['commands'] as List?) ?? const [])
              .whereType<Map>()
              .map((m) => RunnerCommand.fromJson(Map<String, dynamic>.from(m))),
        );
    } catch (_) {
      // Corrupt file fallback: keep memory clean and re-seed default admin.
    }
    await _ensureDefaultAdmin();
  }

  Future<void> _ensureDefaultAdmin() async {
    if (usersById.isNotEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final admin = CloudUser(
      id: 'usr_admin',
      email: 'admin@tlqlg.local',
      displayName: 'Quản trị TLQLG',
      passwordHash: CryptoUtil.hashPassword('admin123456'),
      role: 'admin',
      active: true,
      maxAccounts: 250,
      createdAtMs: now,
    );
    usersById[admin.id] = admin;
  }

  Future<void> save() async {
    final file = File(dataFilePath);
    await file.parent.create(recursive: true);
    final payload = jsonEncode({
      'users': usersById.values.map((u) => u.toJson(includeSecret: true)).toList(),
      'sessions': sessions,
      'groups': groupsById.values.map((g) => g.toJson()).toList(),
      'accounts': accountsById.values.map((a) => a.toJson()).toList(),
      'runLogs': runLogs.map((l) => l.toJson()).toList(),
      'seatSearches': seatSearches.map((s) => s.toJson()).toList(),
      'runners': runnersById.values.map((r) => r.toJson(includeToken: true)).toList(),
      'commands': commands.map((c) => c.toJson()).toList(),
    });
    final tmp = File('$dataFilePath.tmp');
    await tmp.writeAsString(payload, flush: true);
    if (await file.exists()) {
      await file.delete();
    }
    await tmp.rename(dataFilePath);
  }

  CloudUser? findUserByEmail(String email) {
    final norm = email.trim().toLowerCase();
    for (final u in usersById.values) {
      if (u.email == norm) return u;
    }
    return null;
  }

  CloudUser? userForSession(String? token) {
    if (token == null || token.isEmpty) return null;
    final uid = sessions[token];
    if (uid == null) return null;
    final u = usersById[uid];
    if (u == null || !u.active) return null;
    return u;
  }

  RunnerDevice? runnerForToken(String? token) {
    if (token == null || token.isEmpty) return null;
    for (final r in runnersById.values) {
      if (r.token == token) return r;
    }
    return null;
  }

  String createSession(String userId) {
    final token = 'sess_${CryptoUtil.randomHex(24)}';
    sessions[token] = userId;
    return token;
  }

  List<AccountGroup> groupsForUser(String userId) {
    final list = groupsById.values.where((g) => g.userId == userId).toList();
    list.sort((a, b) => a.createdAtMs.compareTo(b.createdAtMs));
    return list;
  }

  Map<String, AccountGroup> groupMapForUser(String userId) => {
    for (final g in groupsForUser(userId)) g.id: g,
  };

  List<GameAccount> accountsForUser(String userId) {
    final today = ConfigResolver.logicalDayVn();
    final list = <GameAccount>[];
    for (final acc in accountsById.values) {
      if (acc.userId != userId) continue;
      // Normalize daily counter if logical VN day rolled past 00:06.
      if (acc.lastRunDayVn.isNotEmpty && acc.lastRunDayVn != today && acc.runsToday > 0) {
        final reset = acc.copyWith(runsToday: 0, lastRunDayVn: today);
        accountsById[acc.id] = reset;
        list.add(reset);
      } else {
        list.add(acc);
      }
    }
    return list;
  }

  List<RunnerDevice> runnersForUser(String userId) {
    final list = runnersById.values.where((r) => r.userId == userId).toList();
    list.sort((a, b) => b.lastSeenMs.compareTo(a.lastSeenMs));
    return list;
  }

  List<CloudRunLog> logsForUser(String userId, {String? accountId, int limit = 100}) {
    final filtered = runLogs.where((l) {
      if (l.userId != userId) return false;
      if (accountId != null && accountId.isNotEmpty && l.accountId != accountId) {
        return false;
      }
      return true;
    });
    return filtered.take(limit).toList();
  }

  List<SeatSearchRecord> searchesForUser(String userId, {int limit = 50}) {
    return seatSearches
        .where((s) => s.userId == userId)
        .take(limit)
        .toList();
  }

  void appendRunLog(CloudRunLog entry) {
    runLogs.insert(0, entry);
    // Keep per-user cap clean.
    var userCount = 0;
    runLogs.removeWhere((l) {
      if (l.userId != entry.userId) return false;
      userCount++;
      return userCount > maxLogsPerUser;
    });
  }

  void appendSeatSearch(SeatSearchRecord entry) {
    seatSearches.insert(0, entry);
    var userCount = 0;
    seatSearches.removeWhere((s) {
      if (s.userId != entry.userId) return false;
      userCount++;
      return userCount > maxSearchesPerUser;
    });
  }

  RunnerCommand enqueueCommand({
    required String userId,
    required String runnerId,
    required String action,
    Map<String, dynamic> payload = const {},
  }) {
    final cmd = RunnerCommand(
      id: 'cmd_${CryptoUtil.randomHex(10)}',
      userId: userId,
      runnerId: runnerId,
      action: action,
      payload: payload,
      status: 'queued',
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    commands.add(cmd);
    if (commands.length > maxCommands) {
      commands.removeRange(0, commands.length - maxCommands);
    }
    return cmd;
  }

  /// Picks the best runner for [userId]: preferred [runnerId] if valid, else newest online runner, else newest registered runner.
  RunnerDevice? pickRunnerForUser(String userId, {String? preferredRunnerId}) {
    if (preferredRunnerId != null && preferredRunnerId.isNotEmpty) {
      final pref = runnersById[preferredRunnerId];
      if (pref != null && pref.userId == userId) return pref;
    }
    final list = runnersForUser(userId);
    if (list.isEmpty) return null;
    for (final r in list) {
      if (r.isOnline()) return r;
    }
    return list.first;
  }
}

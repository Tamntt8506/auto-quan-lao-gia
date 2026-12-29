import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'config_resolver.dart';
import 'crypto_zip.dart';
import 'models.dart';

/// Multi-user persistent storage with serialized atomic file saves and strict per-user data isolation.
class CloudStorage {
  final String dataFilePath;

  final Map<String, CloudUser> usersById = {};
  final Map<String, CloudSession> sessions = {}; // token -> CloudSession
  final Map<String, AccountGroup> groupsById = {};
  final Map<String, GameAccount> accountsById = {};
  final List<CloudRunLog> runLogs = [];
  final List<SeatSearchRecord> seatSearches = [];
  final Map<String, RunnerDevice> runnersById = {};
  final List<RunnerCommand> commands = [];

  static const int maxLogsPerUser = 300;
  static const int maxSearchesPerUser = 100;
  static const int maxCommands = 500;
  static const int sessionTtlMs = CloudSession.defaultTtlMs;

  Future<void> _saveQueue = Future<void>.value();
  int _saveSeq = 0;
  Timer? _gistSyncTimer;
  String? _pendingGistPayload;

  final String? gistId;
  final String? githubToken;
  static const String gistFileName = 'tlqlg_cloud.json';

  CloudStorage(
    this.dataFilePath, {
    String? gistId,
    String? githubToken,
  })  : gistId = (gistId ?? Platform.environment['TLQLG_GIST_ID'])?.trim(),
        githubToken =
            (githubToken ?? Platform.environment['TLQLG_GITHUB_TOKEN'])?.trim();

  bool get _hasGistSync =>
      (gistId ?? '').isNotEmpty && (githubToken ?? '').isNotEmpty;

  Future<void> load() async {
    final file = File(dataFilePath);
    if (!await file.exists() && _hasGistSync) {
      await _pullFromGistIfAvailable(file);
    }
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
      sessions.clear();
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final rawSessions = data['sessions'];
      if (rawSessions is Map) {
        for (final entry in rawSessions.entries) {
          final sess = CloudSession.fromDynamic(entry.value, nowMs: nowMs);
          if (sess.userId.isNotEmpty && !sess.isExpired(nowMs)) {
            sessions[entry.key.toString()] = sess;
          }
        }
      }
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

  Future<void> restoreFromMap(
    Map<String, dynamic> data, {
    String? keepSessionToken,
  }) async {
    final preserved = keepSessionToken != null ? sessions[keepSessionToken] : null;
    if (data['users'] is List && (data['users'] as List).isNotEmpty) {
      usersById.clear();
      for (final u in (data['users'] as List).whereType<Map>()) {
        final user = CloudUser.fromJson(Map<String, dynamic>.from(u));
        usersById[user.id] = user;
      }
    }
    if (data['groups'] is List) {
      groupsById.clear();
      for (final g in (data['groups'] as List).whereType<Map>()) {
        final grp = AccountGroup.fromJson(Map<String, dynamic>.from(g));
        groupsById[grp.id] = grp;
      }
    }
    if (data['accounts'] is List) {
      accountsById.clear();
      for (final a in (data['accounts'] as List).whereType<Map>()) {
        final acc = GameAccount.fromJson(Map<String, dynamic>.from(a));
        accountsById[acc.id] = acc;
      }
    }
    if (data['runLogs'] is List) {
      runLogs
        ..clear()
        ..addAll(
          (data['runLogs'] as List)
              .whereType<Map>()
              .map((m) => CloudRunLog.fromJson(Map<String, dynamic>.from(m))),
        );
    }
    if (data['seatSearches'] is List) {
      seatSearches
        ..clear()
        ..addAll(
          (data['seatSearches'] as List)
              .whereType<Map>()
              .map((m) => SeatSearchRecord.fromJson(Map<String, dynamic>.from(m))),
        );
    }
    if (data['runners'] is List) {
      runnersById.clear();
      for (final r in (data['runners'] as List).whereType<Map>()) {
        final dev = RunnerDevice.fromJson(Map<String, dynamic>.from(r));
        runnersById[dev.id] = dev;
      }
    }
    await _ensureDefaultAdmin();
    if (keepSessionToken != null && preserved != null) {
      sessions[keepSessionToken] = preserved;
    }
    await save();
  }

  Future<void> save() {
    final next = _saveQueue.then((_) => _writeToDisk());
    _saveQueue = next.catchError((_) {});
    return next;
  }

  Future<void> _writeToDisk() async {
    final file = File(dataFilePath);
    await file.parent.create(recursive: true);
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    sessions.removeWhere((_, s) => s.isExpired(nowMs));
    final payload = jsonEncode({
      'users': usersById.values.map((u) => u.toJson(includeSecret: true)).toList(),
      'sessions': {
        for (final e in sessions.entries) e.key: e.value.toJson(),
      },
      'groups': groupsById.values.map((g) => g.toJson()).toList(),
      'accounts': accountsById.values.map((a) => a.toJson()).toList(),
      'runLogs': runLogs.map((l) => l.toJson()).toList(),
      'seatSearches': seatSearches.map((s) => s.toJson()).toList(),
      'runners': runnersById.values.map((r) => r.toJson(includeToken: true)).toList(),
      'commands': commands.map((c) => c.toJson()).toList(),
    });
    final seq = ++_saveSeq;
    final tmp = File('$dataFilePath.${DateTime.now().microsecondsSinceEpoch}.$seq.tmp');
    await tmp.writeAsString(payload, flush: true);
    try {
      await _atomicReplaceWithRetry(tmp, file);
    } catch (_) {
      if (await tmp.exists()) {
        try {
          await tmp.delete();
        } catch (_) {}
      }
      rethrow;
    }
    if (_hasGistSync) {
      _scheduleGistPush(payload);
    }
  }

  Future<void> _pullFromGistIfAvailable(File target) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await client
          .getUrl(Uri.parse('https://api.github.com/gists/$gistId'))
          .timeout(const Duration(seconds: 15));
      req.headers.set('Authorization', 'Bearer $githubToken');
      req.headers.set('Accept', 'application/vnd.github+json');
      req.headers.set('User-Agent', 'TLQLG-Cloud/1.0');
      final res = await req.close().timeout(const Duration(seconds: 15));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode == 200) {
        final json = jsonDecode(body) as Map<String, dynamic>;
        final files = json['files'];
        if (files is Map && files[gistFileName] is Map) {
          final content = (files[gistFileName]['content'] as String?) ?? '';
          if (content.trim().isNotEmpty) {
            await target.parent.create(recursive: true);
            await target.writeAsString(content, flush: true);
          }
        }
      }
    } catch (_) {
      // Non-fatal: fall back to clean startup if Gist unreachable.
    } finally {
      client.close(force: true);
    }
  }

  void _scheduleGistPush(String payload) {
    _pendingGistPayload = payload;
    _gistSyncTimer ??= Timer(const Duration(seconds: 15), () {
      _gistSyncTimer = null;
      final data = _pendingGistPayload;
      _pendingGistPayload = null;
      if (data != null) {
        unawaited(_pushToGist(data));
      }
    });
  }

  Future<void> _pushToGist(String payload) async {
    if (!_hasGistSync) return;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await client
          .patchUrl(Uri.parse('https://api.github.com/gists/$gistId'))
          .timeout(const Duration(seconds: 15));
      req.headers.set('Authorization', 'Bearer $githubToken');
      req.headers.set('Accept', 'application/vnd.github+json');
      req.headers.set('Content-Type', 'application/json; charset=utf-8');
      req.headers.set('User-Agent', 'TLQLG-Cloud/1.0');
      req.add(utf8.encode(jsonEncode({
        'files': {
          gistFileName: {'content': payload},
        },
      })));
      final res = await req.close().timeout(const Duration(seconds: 15));
      await res.drain<void>();
    } catch (_) {
      // Non-fatal background sync.
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _atomicReplaceWithRetry(File tmp, File target) async {
    const maxAttempts = 6;
    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      try {
        await tmp.rename(target.path);
        return;
      } on FileSystemException {
        if (!Platform.isWindows) {
          if (attempt == maxAttempts) rethrow;
          await Future<void>.delayed(Duration(milliseconds: 20 * attempt));
          continue;
        }
        // On Windows, File.rename over an existing file may fail if the target exists
        // or is briefly locked by AV/indexers. Safely swap via backup so dataFilePath
        // is never left missing if rename fails.
        final bak = File('$dataFilePath.bak');
        try {
          if (await target.exists()) {
            if (await bak.exists()) {
              await bak.delete();
            }
            await target.rename(bak.path);
          }
          await tmp.rename(target.path);
          if (await bak.exists()) {
            try {
              await bak.delete();
            } catch (_) {}
          }
          return;
        } on FileSystemException {
          // Restore backup if target was moved out and tmp rename failed.
          if (!await target.exists() && await bak.exists()) {
            try {
              await bak.rename(target.path);
            } catch (_) {}
          }
          if (attempt == maxAttempts) rethrow;
          await Future<void>.delayed(Duration(milliseconds: 25 * attempt));
        }
      }
    }
  }

  CloudUser? findUserByEmail(String email) {
    final norm = email.trim().toLowerCase();
    for (final u in usersById.values) {
      if (u.email == norm) return u;
    }
    return null;
  }

  CloudUser? userForSession(String? token, {int? nowMs}) {
    if (token == null || token.isEmpty) return null;
    final sess = sessions[token];
    if (sess == null) return null;
    if (sess.isExpired(nowMs)) {
      sessions.remove(token);
      return null;
    }
    final u = usersById[sess.userId];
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

  String createSession(String userId, {int? nowMs}) {
    final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    final token = 'sess_${CryptoUtil.randomHex(24)}';
    sessions[token] = CloudSession(
      userId: userId,
      createdAtMs: now,
      expiresAtMs: now + sessionTtlMs,
    );
    return token;
  }

  int revokeOtherSessions(String userId, String? keepToken) {
    var removed = 0;
    sessions.removeWhere((tok, sess) {
      if (sess.userId == userId && tok != keepToken) {
        removed++;
        return true;
      }
      return false;
    });
    return removed;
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

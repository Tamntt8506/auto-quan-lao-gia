import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'account_profile.dart';
import 'auto_scheduler.dart';
import 'remote_dashboard.dart';
import 'task_preset.dart';

/// Notifier bumped whenever the user updates Cloud connection settings so
/// [HomePage] and [AutoModeShell] immediately refresh their runner/transport.
final ValueNotifier<int> cloudConfigRevision = ValueNotifier<int>(0);

/// Persisted connection settings pairing this Android device / Cloud Phone
/// with a TLQLG Cloud Server.
class CloudConnectionConfig {
  static const _prefsKey = 'tlqlg_cloud_config_v1';

  final String serverUrl;
  final String runnerToken;
  final String deviceName;
  final bool autoConnect;

  const CloudConnectionConfig({
    this.serverUrl = '',
    this.runnerToken = '',
    this.deviceName = 'Cloud Phone TLQLG',
    this.autoConnect = false,
  });

  String get normalizedBaseUrl {
    var url = serverUrl.trim();
    if (url.isNotEmpty &&
        !url.startsWith('http://') &&
        !url.startsWith('https://')) {
      url = 'http://$url';
    }
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    return url;
  }

  bool get isLoopbackUrl {
    final host = Uri.tryParse(normalizedBaseUrl)?.host.toLowerCase() ?? '';
    return host == 'localhost' || host == '127.0.0.1' || host == '::1';
  }

  bool get isConfigured =>
      normalizedBaseUrl.isNotEmpty && runnerToken.trim().isNotEmpty;

  CloudConnectionConfig copyWith({
    String? serverUrl,
    String? runnerToken,
    String? deviceName,
    bool? autoConnect,
  }) => CloudConnectionConfig(
    serverUrl: serverUrl ?? this.serverUrl,
    runnerToken: runnerToken ?? this.runnerToken,
    deviceName: deviceName ?? this.deviceName,
    autoConnect: autoConnect ?? this.autoConnect,
  );

  Map<String, dynamic> toJson() => {
    'serverUrl': normalizedBaseUrl,
    'runnerToken': runnerToken.trim(),
    'deviceName': deviceName.trim(),
    'autoConnect': autoConnect,
  };

  factory CloudConnectionConfig.fromJson(Map<String, dynamic> json) =>
      CloudConnectionConfig(
        serverUrl: (json['serverUrl'] as String? ?? '').trim(),
        runnerToken: (json['runnerToken'] as String? ?? '').trim(),
        deviceName: (json['deviceName'] as String? ?? 'Cloud Phone TLQLG').trim(),
        autoConnect: json['autoConnect'] as bool? ?? false,
      );

  static Future<CloudConnectionConfig> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsKey);
    if (raw == null || raw.trim().isEmpty) {
      return const CloudConnectionConfig();
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return CloudConnectionConfig.fromJson(
          Map<String, dynamic>.from(decoded),
        );
      }
    } catch (_) {}
    return const CloudConnectionConfig();
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKey, jsonEncode(toJson()));
    cloudConfigRevision.value++;
  }
}

class CloudRunnerCommand {
  final String id;
  final String action;
  final Map<String, dynamic> payload;

  const CloudRunnerCommand({
    required this.id,
    required this.action,
    required this.payload,
  });

  factory CloudRunnerCommand.fromJson(Map<String, dynamic> json) =>
      CloudRunnerCommand(
        id: json['id'] as String? ?? '',
        action: json['action'] as String? ?? '',
        payload: json['payload'] is Map
            ? Map<String, dynamic>.from(json['payload'] as Map)
            : const {},
      );
}

class CloudSyncedAccount {
  final String id;
  final AccountProfile profile;
  final String configSource;
  final Map<String, dynamic> config;
  final List<String> flutterTasks;

  const CloudSyncedAccount({
    required this.id,
    required this.profile,
    required this.configSource,
    required this.config,
    required this.flutterTasks,
  });
}

class CloudSyncBundle {
  final List<CloudSyncedAccount> accounts;
  final List<String> groups;
  final Map<String, dynamic> defaultConfig;
  final Map<String, ProfileTaskPreset> groupPresets;
  final Map<String, ProfileTaskPreset> accountPresets;

  const CloudSyncBundle({
    required this.accounts,
    required this.groups,
    required this.defaultConfig,
    this.groupPresets = const {},
    this.accountPresets = const {},
  });
}

/// Real HTTP implementation of [RemoteTransport] talking to TLQLG Cloud Server
/// (`/api/remote/snapshot`, `/api/remote/command`, `/api/remote/accounts`).
class HttpCloudTransport implements RemoteTransport {
  final CloudConnectionConfig config;
  final Duration pollInterval;
  final Duration requestTimeout;

  HttpCloudTransport(
    this.config, {
    this.pollInterval = const Duration(seconds: 5),
    this.requestTimeout = const Duration(seconds: 10),
  });

  Future<RemoteSnapshot> fetchSnapshot() async {
    final data = await _requestJson('GET', '/api/remote/snapshot');
    final lastSeenMs = data['lastSeenMs'] is num
        ? (data['lastSeenMs'] as num).toInt()
        : 0;
    final progress = ((data['progress'] as List?) ?? const [])
        .map((e) => e.toString())
        .toList();
    final runners = ((data['runners'] as List?) ?? const [])
        .whereType<Map>()
        .map((m) => RemoteRunnerInfo.fromJson(Map<String, dynamic>.from(m)))
        .toList();
    final accounts = ((data['accounts'] as List?) ?? const [])
        .whereType<Map>()
        .map((m) => RemoteAccountInfo.fromJson(Map<String, dynamic>.from(m)))
        .toList();
    final groups = ((data['groups'] as List?) ?? const [])
        .whereType<Map>()
        .map((m) => RemoteGroupInfo.fromJson(Map<String, dynamic>.from(m)))
        .toList();
    final kpi = data['kpi'] is Map
        ? RemoteKpi.fromJson(Map<String, dynamic>.from(data['kpi'] as Map))
        : null;

    return RemoteSnapshot(
      deviceId: data['deviceId'] as String? ?? '',
      name: data['name'] as String? ?? 'TLQLG Cloud Runner',
      status: data['status'] as String? ?? 'Đang kết nối',
      lastSeen: lastSeenMs > 0
          ? DateTime.fromMillisecondsSinceEpoch(lastSeenMs)
          : DateTime.now(),
      progress: progress,
      runners: runners,
      accounts: accounts,
      groups: groups,
      kpi: kpi,
    );
  }

  @override
  Stream<RemoteSnapshot> watch() {
    late StreamController<RemoteSnapshot> controller;
    Timer? timer;
    var active = true;

    Future<void> fetchOnce() async {
      if (!active || controller.isClosed) return;
      try {
        final snap = await fetchSnapshot();
        if (!active || controller.isClosed) return;
        controller.add(snap);
      } catch (e) {
        if (!active || controller.isClosed) return;
        controller.addError(e);
      }
    }

    controller = StreamController<RemoteSnapshot>(
      onListen: () {
        fetchOnce();
        timer = Timer.periodic(pollInterval, (_) => fetchOnce());
      },
      onCancel: () {
        active = false;
        timer?.cancel();
      },
    );
    return controller.stream;
  }

  @override
  Future<void> command(String deviceId, String action) async {
    await _requestJson(
      'POST',
      '/api/remote/command',
      body: {'deviceId': deviceId, 'action': action},
    );
  }

  Future<void> runAccount(String accountId, {String? deviceId}) async {
    await _requestJson(
      'POST',
      '/api/remote/command',
      body: {
        'action': 'run_account',
        'accountId': accountId,
        if (deviceId != null && deviceId.isNotEmpty) 'deviceId': deviceId,
      },
    );
  }

  Future<Map<String, dynamic>> addAccount({
    required String username,
    required int server,
    String character = '',
    String groupName = '',
    String? assignedRunnerId,
  }) => _requestJson(
    'POST',
    '/api/remote/accounts',
    body: {
      'username': username.trim(),
      'server': server,
      'character': character.trim(),
      if (groupName.trim().isNotEmpty) 'groupName': groupName.trim(),
      if (assignedRunnerId != null && assignedRunnerId.trim().isNotEmpty)
        'assignedRunnerId': assignedRunnerId.trim(),
    },
  );

  Future<void> updateAccount(
    String accountId, {
    bool? enabled,
    String? assignedRunnerId,
    bool clearAssignedRunner = false,
  }) async {
    final body = <String, dynamic>{};
    if (enabled != null) body['enabled'] = enabled;
    if (clearAssignedRunner) {
      body['assignedRunnerId'] = '';
    } else if (assignedRunnerId != null) {
      body['assignedRunnerId'] = assignedRunnerId;
    }
    await _requestJson('PATCH', '/api/remote/accounts/$accountId', body: body);
  }

  Future<void> deleteAccount(String accountId) async {
    await _requestJson('DELETE', '/api/remote/accounts/$accountId');
  }

  Future<Map<String, dynamic>> _requestJson(
    String method,
    String path, {
    Object? body,
  }) => _cloudHttpJson(
    baseUrl: config.normalizedBaseUrl,
    runnerToken: config.runnerToken.trim(),
    method: method,
    path: path,
    body: body,
    timeout: requestTimeout,
  );
}

/// Bridge used by the Android Executor / Cloud Phone to communicate with
/// TLQLG Cloud Server (heartbeat, command polling, 3-tier sync, log push).
class CloudRunnerBridge {
  final CloudConnectionConfig config;
  final Duration requestTimeout;

  CloudRunnerBridge(
    this.config, {
    this.requestTimeout = const Duration(seconds: 12),
  });

  bool get isReady => config.isConfigured;

  Future<bool> sendHeartbeat({
    required String status,
    required bool accessibilityEnabled,
    String? activeAccount,
    String? activeTask,
    List<String> progress = const [],
  }) async {
    if (!isReady) return false;
    final res = await _cloudHttpJson(
      baseUrl: config.normalizedBaseUrl,
      runnerToken: config.runnerToken.trim(),
      method: 'POST',
      path: '/api/runner/heartbeat',
      body: {
        if (config.deviceName.trim().isNotEmpty) 'name': config.deviceName.trim(),
        'status': status,
        'accessibilityEnabled': accessibilityEnabled,
        'activeAccount': activeAccount,
        'activeTask': activeTask,
        'progress': progress,
      },
      timeout: requestTimeout,
    );
    return res['ok'] == true;
  }

  Future<List<CloudRunnerCommand>> pollCommands() async {
    if (!isReady) return const [];
    final res = await _cloudHttpJson(
      baseUrl: config.normalizedBaseUrl,
      runnerToken: config.runnerToken.trim(),
      method: 'POST',
      path: '/api/runner/poll',
      timeout: requestTimeout,
    );
    return ((res['commands'] as List?) ?? const [])
        .whereType<Map>()
        .map((m) => CloudRunnerCommand.fromJson(Map<String, dynamic>.from(m)))
        .toList();
  }

  Future<CloudSyncBundle> syncFromCloud() async {
    final res = await _cloudHttpJson(
      baseUrl: config.normalizedBaseUrl,
      runnerToken: config.runnerToken.trim(),
      method: 'GET',
      path: '/api/runner/sync',
      timeout: requestTimeout,
    );
    final groups = ((res['groups'] as List?) ?? const [])
        .whereType<Map>()
        .map((g) => (g['name'] as String? ?? '').trim())
        .where((n) => n.isNotEmpty)
        .toList();

    final accounts = <CloudSyncedAccount>[];
    for (final raw in ((res['accounts'] as List?) ?? const [])) {
      if (raw is! Map) continue;
      final m = Map<String, dynamic>.from(raw);
      final username = (m['username'] as String? ?? '').trim();
      final server = m['server'] is num ? (m['server'] as num).toInt() : 1;
      if (username.isEmpty) continue;
      final profile = AccountProfile(
        username: username,
        server: server > 0 ? server : 1,
        character: (m['character'] as String? ?? '').trim(),
        group: (m['groupName'] as String? ?? '').trim(),
        selected: m['enabled'] as bool? ?? true,
        pinned: m['pinned'] as bool? ?? false,
      );
      accounts.add(
        CloudSyncedAccount(
          id: m['id'] as String? ?? '',
          profile: profile,
          configSource: m['configSource'] as String? ?? 'Mặc định',
          config: m['config'] is Map
              ? Map<String, dynamic>.from(m['config'] as Map)
              : const {},
          flutterTasks: ((m['flutterTasks'] as List?) ?? const [])
              .map((e) => e.toString())
              .toList(),
        ),
      );
    }

    final groupPresets = <String, ProfileTaskPreset>{};
    final accountPresets = <String, ProfileTaskPreset>{};
    for (final item in accounts) {
      if (item.configSource == 'Cài riêng' && item.flutterTasks.isNotEmpty) {
        accountPresets[TaskPresetStorage.accountKey(item.profile)] =
            ProfileTaskPreset.fromCloudConfig(item.config, item.flutterTasks);
      } else if (item.configSource == 'Theo nhóm' &&
          item.profile.group.isNotEmpty &&
          item.flutterTasks.isNotEmpty) {
        groupPresets.putIfAbsent(
          item.profile.group,
          () =>
              ProfileTaskPreset.fromCloudConfig(item.config, item.flutterTasks),
        );
      }
    }

    return CloudSyncBundle(
      accounts: accounts,
      groups: groups,
      defaultConfig: res['defaultConfig'] is Map
          ? Map<String, dynamic>.from(res['defaultConfig'] as Map)
          : const {},
      groupPresets: groupPresets,
      accountPresets: accountPresets,
    );
  }

  Future<void> pushRunLog(
    RunLogEntry entry, {
    String? accountId,
    String? commandId,
  }) async {
    if (!isReady) return;
    final steps = entry.steps
        .map(
          (s) => {
            'task': s.task,
            'outcome': s.outcome,
            'confirmedAttempts': s.confirmedAttempts,
            'note': s.note,
          },
        )
        .toList();

    await _cloudHttpJson(
      baseUrl: config.normalizedBaseUrl,
      runnerToken: config.runnerToken.trim(),
      method: 'POST',
      path: '/api/runner/logs',
      body: {
        if (accountId != null && accountId.isNotEmpty) 'accountId': accountId,
        if (commandId != null && commandId.isNotEmpty) 'commandId': commandId,
        'username': entry.username,
        'server': entry.server,
        'status': entry.status,
        'timestampMs': entry.timestampMs,
        'steps': steps,
      },
      timeout: requestTimeout,
    );
  }

  Future<void> pushSeatSearchResult({
    String? searchId,
    required String query,
    required String result,
  }) async {
    if (!isReady) return;
    await _cloudHttpJson(
      baseUrl: config.normalizedBaseUrl,
      runnerToken: config.runnerToken.trim(),
      method: 'POST',
      path: '/api/runner/seat-result',
      body: {
        if (searchId != null && searchId.isNotEmpty) 'searchId': searchId,
        'query': query,
        'result': result,
      },
      timeout: requestTimeout,
    );
  }

  /// Applies a resolved 3-tier Cloud TaskConfig JSON onto the local [AutoScheduler].
  static void applyConfigToScheduler(
    Map<String, dynamic> cfg,
    AutoScheduler scheduler,
  ) {
    if (cfg.isEmpty) return;

    if (cfg['prisonMode'] is String) {
      scheduler.prisonMode = PrisonMode.fromId(cfg['prisonMode'] as String);
    }

    if (cfg['loginConflictMode'] is String) {
      scheduler.loginConflictMode =
          LoginConflictMode.fromId(cfg['loginConflictMode'] as String);
    }

    if (cfg['conflictWaitSeconds'] is num) {
      final secs = (cfg['conflictWaitSeconds'] as num).toInt();
      scheduler.conflictWaitMinutes = ((secs + 59) ~/ 60).clamp(1, 240);
    }

    if (cfg['runsPerDay'] is num) {
      scheduler.globalRunsPerDay =
          (cfg['runsPerDay'] as num).toInt().clamp(1, 96);
    }

    final phuLevelIdx = ((cfg['phuLevel'] as num?)?.toInt() ?? 4).clamp(1, 4);
    scheduler.sitPhuConfig = scheduler.sitPhuConfig.copyWith(
      level: PhuEstateLevel.fromLevel(phuLevelIdx),
    );

    final retainersPerSeat =
        ((cfg['retainersPerSeat'] as num?)?.toInt() ?? 1).clamp(1, 5);
    InstituteLevel levelFromInt(Object? raw) =>
        InstituteLevel.fromLevel(((raw as num?)?.toInt() ?? 6).clamp(1, 6));

    scheduler.sitInstitutesConfig = AutoSitInstitutesConfig(
      quan: scheduler.sitInstitutesConfig.quan.copyWith(
        enabled: cfg['vienQuan'] as bool? ?? scheduler.sitInstitutesConfig.quan.enabled,
        level: levelFromInt(cfg['vienQuanLevel']),
        retainersPerSeat: retainersPerSeat,
      ),
      thu: scheduler.sitInstitutesConfig.thu.copyWith(
        enabled: cfg['vienThu'] as bool? ?? scheduler.sitInstitutesConfig.thu.enabled,
        level: levelFromInt(cfg['vienThuLevel']),
        retainersPerSeat: retainersPerSeat,
      ),
      thuong: scheduler.sitInstitutesConfig.thuong.copyWith(
        enabled: cfg['vienThuong'] as bool? ?? scheduler.sitInstitutesConfig.thuong.enabled,
        level: levelFromInt(cfg['vienThuongLevel']),
        retainersPerSeat: retainersPerSeat,
      ),
    );
  }
}

Future<Map<String, dynamic>> _cloudHttpJson({
  required String baseUrl,
  required String runnerToken,
  required String method,
  required String path,
  Object? body,
  Duration timeout = const Duration(seconds: 10),
}) async {
  final uri = Uri.parse('$baseUrl$path');
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    final req = await client.openUrl(method, uri).timeout(timeout);
    req.headers.set('X-Runner-Token', runnerToken);
    req.headers.set('Accept', 'application/json');
    if (body != null) {
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(body));
    }
    final res = await req.close().timeout(timeout);
    final text = await utf8.decoder.bind(res).join().timeout(timeout);
    Map<String, dynamic> decoded = {};
    if (text.trim().isNotEmpty) {
      final raw = jsonDecode(text);
      if (raw is Map) {
        decoded = Map<String, dynamic>.from(raw);
      }
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw HttpException(
        decoded['error'] as String? ?? 'HTTP ${res.statusCode}',
        uri: uri,
      );
    }
    return decoded;
  } finally {
    client.close(force: true);
  }
}

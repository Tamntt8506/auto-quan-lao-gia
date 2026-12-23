import 'dart:convert';
import 'dart:io';
import 'package:auto_quan/auto_scheduler.dart';
import 'package:auto_quan/cloud_transport.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('CloudConnectionConfig saves, normalizes URL, and loads cleanly', () async {
    const cfg = CloudConnectionConfig(
      serverUrl: '127.0.0.1:8787///',
      runnerToken: 'tlqlg_run_abc123',
      deviceName: 'LDCloud S552',
      autoConnect: true,
    );
    expect(cfg.normalizedBaseUrl, 'http://127.0.0.1:8787');
    expect(cfg.isLoopbackUrl, isTrue);
    expect(cfg.isConfigured, isTrue);

    await cfg.save();
    final loaded = await CloudConnectionConfig.load();
    expect(loaded.serverUrl, 'http://127.0.0.1:8787');
    expect(loaded.runnerToken, 'tlqlg_run_abc123');
    expect(loaded.deviceName, 'LDCloud S552');
    expect(loaded.autoConnect, isTrue);
  });

  test('HttpCloudTransport and CloudRunnerBridge end-to-end against local HTTP server', () async {
    final receivedPaths = <String>[];
    Map<String, dynamic>? pushedLog;
    Map<String, dynamic>? pushedSeat;
    Map<String, dynamic>? remoteCommandBody;

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final token = req.headers.value('x-runner-token');
      if (token != 'test_runner_token') {
        req.response.statusCode = 401;
        req.response.write(jsonEncode({'error': 'Unauthorized'}));
        await req.response.close();
        return;
      }
      receivedPaths.add('${req.method} ${req.uri.path}');
      final bodyText = await utf8.decoder.bind(req).join();
      final body = bodyText.trim().isEmpty
          ? <String, dynamic>{}
          : Map<String, dynamic>.from(jsonDecode(bodyText) as Map);

      req.response.headers.contentType = ContentType.json;
      if (req.uri.path == '/api/runner/heartbeat') {
        req.response.write(jsonEncode({'ok': true}));
      } else if (req.uri.path == '/api/runner/poll') {
        req.response.write(jsonEncode({
          'commands': [
            {
              'id': 'cmd_01',
              'action': 'run_accounts',
              'payload': {
                'accounts': [
                  {'accountId': 'acc_1', 'username': 'sophandoianh', 'server': 552},
                ],
              },
            },
          ],
        }));
      } else if (req.uri.path == '/api/runner/sync') {
        req.response.write(jsonEncode({
          'defaultConfig': {
            'prisonMode': 'cycle_5_then_full',
            'loginConflictMode': 'compete',
            'conflictWaitSeconds': 300,
            'phuLevel': 2,
            'vienQuan': true,
            'vienQuanLevel': 5,
            'vienThuong': true,
            'vienThuongLevel': 6,
            'retainersPerSeat': 2,
          },
          'groups': [
            {'id': 'grp_1', 'name': 'Nhóm Cày Phủ'},
          ],
          'accounts': [
            {
              'id': 'acc_1',
              'username': 'sophandoianh',
              'server': 552,
              'character': 'S552-Chính',
              'groupName': 'Nhóm Cày Phủ',
              'enabled': true,
              'pinned': true,
              'configSource': 'Theo nhóm',
              'config': {'phuLevel': 3},
              'flutterTasks': ['Phủ trạch', 'Tự ngồi phủ', 'Tự ngồi quan/thư/thương'],
            },
          ],
        }));
      } else if (req.uri.path == '/api/runner/logs') {
        pushedLog = body;
        req.response.statusCode = 201;
        req.response.write(jsonEncode({'ok': true}));
      } else if (req.uri.path == '/api/runner/seat-result') {
        pushedSeat = body;
        req.response.write(jsonEncode({'ok': true}));
      } else if (req.uri.path == '/api/remote/snapshot') {
        req.response.write(jsonEncode({
          'deviceId': 'run_01',
          'name': 'LDCloud Test',
          'status': 'Sẵn sàng',
          'lastSeenMs': DateTime.now().millisecondsSinceEpoch,
          'progress': ['sophandoianh (S552): Hoàn tất'],
        }));
      } else if (req.uri.path == '/api/remote/command') {
        remoteCommandBody = body;
        req.response.write(jsonEncode({'ok': true}));
      } else {
        req.response.statusCode = 404;
        req.response.write(jsonEncode({'error': 'Not found'}));
      }
      await req.response.close();
    });

    try {
      final cfg = CloudConnectionConfig(
        serverUrl: 'http://127.0.0.1:${server.port}',
        runnerToken: 'test_runner_token',
        deviceName: 'LDCloud Test',
        autoConnect: true,
      );

      final bridge = CloudRunnerBridge(cfg);
      expect(
        await bridge.sendHeartbeat(
          status: 'Sẵn sàng',
          accessibilityEnabled: true,
          progress: ['OK'],
        ),
        isTrue,
      );

      final cmds = await bridge.pollCommands();
      expect(cmds.length, 1);
      expect(cmds.first.id, 'cmd_01');
      expect(cmds.first.action, 'run_accounts');

      final sync = await bridge.syncFromCloud();
      expect(sync.groups, ['Nhóm Cày Phủ']);
      expect(sync.accounts.length, 1);
      expect(sync.accounts.first.profile.username, 'sophandoianh');
      expect(sync.accounts.first.profile.group, 'Nhóm Cày Phủ');
      expect(sync.accounts.first.configSource, 'Theo nhóm');

      final sched = AutoScheduler();
      CloudRunnerBridge.applyConfigToScheduler(sync.defaultConfig, sched);
      expect(sched.prisonMode, PrisonMode.cycle5ThenFull);
      expect(sched.loginConflictMode, LoginConflictMode.compete);
      expect(sched.conflictWaitMinutes, 5);
      expect(sched.sitPhuConfig.level, PhuEstateLevel.level2);
      expect(sched.sitInstitutesConfig.quan.enabled, isTrue);
      expect(sched.sitInstitutesConfig.quan.level, InstituteLevel.level5);
      expect(sched.sitInstitutesConfig.quan.retainersPerSeat, 2);

      await bridge.pushRunLog(
        RunLogEntry(
          timestampMs: 1700000000000,
          username: 'sophandoianh',
          server: 552,
          status: 'Hoàn tất 2/3 mục',
          steps: const [
            TaskStepLog(task: 'Phủ trạch', outcome: 'completed', confirmedAttempts: 3),
            TaskStepLog(task: 'Thư viện', outcome: 'noFreeAttempts'),
            TaskStepLog(task: 'Tự ngồi phủ', outcome: 'duplicateLogin'),
          ],
        ),
        accountId: 'acc_1',
        commandId: 'cmd_01',
      );
      expect(pushedLog?['accountId'], 'acc_1');
      expect(pushedLog?['commandId'], 'cmd_01');
      final steps = (pushedLog?['steps'] as List).cast<Map<String, dynamic>>();
      expect(steps[0]['outcome'], 'completed');
      expect(steps[0]['confirmedAttempts'], 3);
      expect(steps[1]['outcome'], 'noFreeAttempts');
      expect(steps[2]['outcome'], 'duplicateLogin');

      await bridge.pushSeatSearchResult(
        searchId: 'kt_01',
        query: 'Tần Thủy Hoàng',
        result: 'Thấy tại Thương Viện #12',
      );
      expect(pushedSeat?['searchId'], 'kt_01');
      expect(pushedSeat?['result'], 'Thấy tại Thương Viện #12');

      // Test HttpCloudTransport watch() & command()
      final transport = HttpCloudTransport(
        cfg,
        pollInterval: const Duration(seconds: 60),
      );
      final snap = await transport.watch().first;
      expect(snap.deviceId, 'run_01');
      expect(snap.name, 'LDCloud Test');
      expect(snap.progress, ['sophandoianh (S552): Hoàn tất']);

      await transport.command('run_01', 'start');
      expect(remoteCommandBody?['deviceId'], 'run_01');
      expect(remoteCommandBody?['action'], 'start');
      expect(receivedPaths.length, greaterThanOrEqualTo(7));
    } finally {
      await server.close(force: true);
    }
  });

  test('HttpCloudTransport parses multi-runner snapshot and executes remote account CRUD + runAccount', () async {
    String? lastMethod;
    String? lastPath;
    Map<String, dynamic>? lastBody;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      lastMethod = req.method;
      lastPath = req.uri.path;
      final raw = await utf8.decoder.bind(req).join();
      lastBody = raw.isNotEmpty ? Map<String, dynamic>.from(jsonDecode(raw) as Map) : null;
      req.response.headers.contentType = ContentType.json;
      if (req.uri.path == '/api/remote/snapshot') {
        req.response.write(jsonEncode({
          'deviceId': 'run_01',
          'name': 'Redroid #1',
          'status': 'Sẵn sàng',
          'lastSeenMs': DateTime.now().millisecondsSinceEpoch,
          'progress': ['anhthi (S565): Hoàn tất'],
          'kpi': {
            'totalAccounts': 2,
            'enabledAccounts': 1,
            'onlineRunners': 1,
            'totalRunners': 2,
            'maxAccounts': 100,
          },
          'runners': [
            {
              'id': 'run_01',
              'name': 'Redroid #1',
              'platform': 'Redroid',
              'online': true,
              'status': 'Sẵn sàng',
              'accessibilityEnabled': true,
              'wsScrcpyUrl': 'https://cloud.example.com/scrcpy/#!action=stream&udid=redroid-1:5555',
            },
          ],
          'accounts': [
            {
              'id': 'acc_1',
              'username': 'anhthi',
              'server': 565,
              'character': 'VÔ PHÚC TỬ',
              'groupName': 'Chính',
              'assignedRunnerId': 'run_01',
              'assignedRunnerName': 'Redroid #1',
              'enabled': true,
              'runsToday': 2,
              'runsPerDay': 10,
              'configSource': 'Theo nhóm',
              'lastRunStatus': 'Hoàn tất',
            },
          ],
          'groups': [
            {'id': 'grp_1', 'name': 'Chính', 'accountCount': 1, 'enabledCount': 1},
          ],
        }));
      } else {
        req.response.write(jsonEncode({'ok': true, 'added': 1}));
      }
      await req.response.close();
    });

    try {
      final transport = HttpCloudTransport(
        CloudConnectionConfig(
          serverUrl: 'http://127.0.0.1:${server.port}',
          runnerToken: 'tlqlg_run_test',
        ),
      );
      final snap = await transport.fetchSnapshot();
      expect(snap.runners.length, 1);
      expect(snap.runners.first.wsScrcpyUrl, contains('redroid-1:5555'));
      expect(snap.accounts.length, 1);
      expect(snap.accounts.first.username, 'anhthi');
      expect(snap.kpi?.onlineRunners, 1);

      await transport.addAccount(
        username: 'cuong26092007',
        server: 565,
        groupName: 'Chính',
        assignedRunnerId: 'run_01',
      );
      expect(lastMethod, 'POST');
      expect(lastPath, '/api/remote/accounts');
      expect(lastBody?['username'], 'cuong26092007');

      await transport.updateAccount('acc_1', enabled: false);
      expect(lastMethod, 'PATCH');
      expect(lastPath, '/api/remote/accounts/acc_1');
      expect(lastBody?['enabled'], isFalse);

      await transport.runAccount('acc_1', deviceId: 'run_01');
      expect(lastMethod, 'POST');
      expect(lastPath, '/api/remote/command');
      expect(lastBody?['action'], 'run_account');
      expect(lastBody?['accountId'], 'acc_1');

      await transport.deleteAccount('acc_1');
      expect(lastMethod, 'DELETE');
      expect(lastPath, '/api/remote/accounts/acc_1');
    } finally {
      await server.close(force: true);
    }
  });
}

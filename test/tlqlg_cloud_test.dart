import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:tlqlg_cloud/bulk_import.dart';
import 'package:tlqlg_cloud/cloud_server.dart';
import 'package:tlqlg_cloud/config_resolver.dart';
import 'package:tlqlg_cloud/models.dart';
import 'package:tlqlg_cloud/storage.dart';

int _passed = 0;
int _failed = 0;

void expect(Object? actual, Object? expected, String label) {
  if (actual != expected) {
    throw StateError('FAIL [$label]: expected <$expected> but got <$actual>');
  }
}

void expectTrue(bool cond, String label) {
  if (!cond) {
    throw StateError('FAIL [$label]: expected true');
  }
}

Future<void> runTest(String name, Future<void> Function() body) async {
  try {
    await body();
    _passed++;
    stdout.writeln('  ✓ $name');
  } catch (e, st) {
    _failed++;
    stderr.writeln('  ✕ $name -> $e\n$st');
  }
}

class _ApiRes {
  final int status;
  final Map<String, dynamic> json;
  final Uint8List bytes;
  const _ApiRes(this.status, this.json, this.bytes);
}

Future<_ApiRes> _req(
  HttpClient client,
  String method,
  Uri uri, {
  String? bearer,
  String? runnerToken,
  Object? body,
  Uint8List? rawBytes,
}) async {
  final req = await client.openUrl(method, uri);
  if (bearer != null) {
    req.headers.set('Authorization', 'Bearer $bearer');
  }
  if (runnerToken != null) {
    req.headers.set('X-Runner-Token', runnerToken);
  }
  if (rawBytes != null) {
    req.headers.contentType = ContentType.binary;
    req.add(rawBytes);
  } else if (body != null) {
    req.headers.contentType = ContentType.json;
    req.write(jsonEncode(body));
  }
  final res = await req.close();
  final builder = BytesBuilder(copy: false);
  await for (final chunk in res) {
    builder.add(chunk);
  }
  final bytes = builder.toBytes();
  Map<String, dynamic> parsed = {};
  if (bytes.isNotEmpty) {
    try {
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is Map) parsed = Map<String, dynamic>.from(decoded);
    } catch (_) {
      // Binary response (e.g. .xlsx)
    }
  }
  return _ApiRes(res.statusCode, parsed, bytes);
}

Future<void> main() async {
  final tempDir = await Directory.systemTemp.createTemp('tlqlg_cloud_test_');
  final dataFile = '${tempDir.path}${Platform.pathSeparator}cloud_data.json';
  final storage = CloudStorage(dataFile);
  final server = TlqlgCloudServer(storage: storage, webRoot: 'web');
  await server.start(host: '127.0.0.1', port: 0);
  final base = 'http://127.0.0.1:${server.port}';
  final client = HttpClient();

  Uri u(String path) => Uri.parse('$base$path');

  stdout.writeln('Chạy bộ kiểm thử tự động TLQLG Cloud (port ${server.port})...');

  try {
    // 1. Unit tests for ConfigResolver: 00:06 VN reset, Golden-Hour Boss, Conflict Wait
    await runTest('ConfigResolver: mốc reset 00:06 giờ Việt Nam', () async {
      // 2026-06-15 00:05:00 VN = 2026-06-14 17:05:00 UTC -> vẫn thuộc ngày 2026-06-14
      final beforeReset = DateTime.utc(2026, 6, 14, 17, 5, 0);
      expect(ConfigResolver.logicalDayVn(beforeReset), '2026-06-14', '00:05 VN');

      // 2026-06-15 00:06:00 VN = 2026-06-14 17:06:00 UTC -> sang ngày 2026-06-15
      final atReset = DateTime.utc(2026, 6, 14, 17, 6, 0);
      expect(ConfigResolver.logicalDayVn(atReset), '2026-06-15', '00:06 VN');
    });

    await runTest('ConfigResolver: khung Giờ Vàng Boss (Mông Cổ / Cát Nhĩ Đan / Tam Phiên)', () async {
      const cfg = TaskConfig(
        bossMongCoMode: 'priority',
        bossCatNhiDanMode: 'priority',
        bossTamPhienMode: 'priority',
      );
      // 12:30 VN (05:30 UTC) Monday 2026-06-15 -> Mông Cổ
      final noonMon = DateTime.utc(2026, 6, 15, 5, 30);
      expectTrue(
        ConfigResolver.activeGoldenHourBosses(cfg, noonMon).any((b) => b.contains('Mông Cổ')),
        'Mông Cổ 12h-14h',
      );
      // 20:30 VN (13:30 UTC) Monday 2026-06-15 -> Cát Nhĩ Đan (T2-T6)
      final eveMon = DateTime.utc(2026, 6, 15, 13, 30);
      final monBosses = ConfigResolver.activeGoldenHourBosses(cfg, eveMon);
      expectTrue(monBosses.any((b) => b.contains('Cát Nhĩ Đan')), 'Cát Nhĩ Đan T2');
      expectTrue(!monBosses.any((b) => b.contains('Tam Phiên')), 'Không Tam Phiên T2');

      // 20:30 VN (13:30 UTC) Saturday 2026-06-20 -> Tam Phiên (T7-CN)
      final eveSat = DateTime.utc(2026, 6, 20, 13, 30);
      final satBosses = ConfigResolver.activeGoldenHourBosses(cfg, eveSat);
      expectTrue(satBosses.any((b) => b.contains('Tam Phiên')), 'Tam Phiên T7');
      expectTrue(!satBosses.any((b) => b.contains('Cát Nhĩ Đan')), 'Không Cát Nhĩ Đan T7');
    });

    await runTest('ConfigResolver: mặc định tất cả tính năng tiêu KNB phải TẮT & chế độ trùng login', () async {
      const def = TaskConfig();
      expect(def.ghepThuDienVoKnb, false, 'ghepThuDienVoKnb off');
      expect(def.ghepThuTruyNaKnb, false, 'ghepThuTruyNaKnb off');
      expect(def.muaTuiThomThanMatKnb, false, 'muaTuiThomThanMatKnb off');
      expect(def.muaTuiThomMiLucKnb, false, 'muaTuiThomMiLucKnb off');
      expect(def.hdPhucLoiBuyKnb, false, 'hdPhucLoiBuyKnb off');
      expect(def.lmBuildMode, 'off', 'lmBuildMode off (no KNB spend)');

      expect(
        ConfigResolver.conflictWaitDuration(const TaskConfig(loginConflictMode: 'compete')),
        const Duration(seconds: 15),
        'Tranh login = 15s',
      );
      expect(
        ConfigResolver.conflictWaitDuration(
          const TaskConfig(loginConflictMode: 'yield_player', conflictWaitSeconds: 1800),
        ),
        const Duration(seconds: 1800),
        'Nhường người chơi = 1800s',
      );
    });

    // 2. Public health & Auth + Multi-user isolation + Role-gated Admin
    late String adminToken;
    late String userAToken;
    late String userBToken;
    late String userAId;

    await runTest('API Health & Auth: đăng nhập admin, đăng ký user A/B, chống trùng email, đổi mật khẩu', () async {
      final health = await _req(client, 'GET', u('/api/health'));
      expect(health.status, 200, 'health status');
      expect(health.json['ok'], true, 'health ok');

      final adminLogin = await _req(client, 'POST', u('/api/auth/login'), body: {
        'email': 'admin@tlqlg.local',
        'password': 'admin123456',
      });
      expect(adminLogin.status, 200, 'admin login');
      adminToken = adminLogin.json['token'] as String;

      final regA = await _req(client, 'POST', u('/api/auth/register'), body: {
        'email': 'usera@test.local',
        'password': 'passwordA123',
        'displayName': 'Người dùng A',
      });
      expect(regA.status, 201, 'register user A');
      userAToken = regA.json['token'] as String;
      userAId = (regA.json['user'] as Map)['id'] as String;

      final dupA = await _req(client, 'POST', u('/api/auth/register'), body: {
        'email': 'usera@test.local',
        'password': 'passwordA123',
      });
      expect(dupA.status, 409, 'duplicate email rejected');

      final regB = await _req(client, 'POST', u('/api/auth/register'), body: {
        'email': 'userb@test.local',
        'password': 'passwordB123',
        'displayName': 'Người dùng B',
      });
      expect(regB.status, 201, 'register user B');
      userBToken = regB.json['token'] as String;

      // Change password for User B and verify new login works
      final chPw = await _req(client, 'POST', u('/api/me/password'), bearer: userBToken, body: {
        'currentPassword': 'passwordB123',
        'newPassword': 'passwordB999',
      });
      expect(chPw.status, 200, 'change password');
      final loginBNew = await _req(client, 'POST', u('/api/auth/login'), body: {
        'email': 'userb@test.local',
        'password': 'passwordB999',
      });
      expect(loginBNew.status, 200, 'login after password change');
      userBToken = loginBNew.json['token'] as String;
    });

    await runTest('Phân quyền Admin: User thường bị chặn 403, Admin quản trị được danh sách & quota', () async {
      final forbidden = await _req(client, 'GET', u('/api/admin/users'), bearer: userAToken);
      expect(forbidden.status, 403, 'non-admin blocked 403');

      final adminUsers = await _req(client, 'GET', u('/api/admin/users'), bearer: adminToken);
      expect(adminUsers.status, 200, 'admin users 200');
      final list = adminUsers.json['users'] as List;
      expectTrue(list.length >= 3, 'at least 3 users');

      final patchQuota = await _req(
        client,
        'PATCH',
        u('/api/admin/users/$userAId'),
        bearer: adminToken,
        body: {'maxAccounts': 150},
      );
      expect(patchQuota.status, 200, 'admin patch quota');
      expect((patchQuota.json['user'] as Map)['maxAccounts'], 150, 'quota updated to 150');
    });

    // 3. Bulk Import (Text + CSV + 4-column password-ignoring + XLSX round-trip) & Strict Isolation
    late String groupVipId;
    late String acc1Id;
    late String acc2Id;
    late String acc3Id;

    await runTest('Nhóm tài khoản & Nhập hàng loạt (text, 4 cột bỏ mật khẩu, template .xlsx round-trip)', () async {
      final grpRes = await _req(client, 'POST', u('/api/groups'), bearer: userAToken, body: {
        'name': 'Nhóm Cày Phủ Chính',
      });
      expect(grpRes.status, 201, 'create group');
      groupVipId = (grpRes.json['group'] as Map)['id'] as String;

      // Bulk text import including 4-column format (must ignore password column!)
      final bulkRes = await _req(client, 'POST', u('/api/accounts/bulk'), bearer: userAToken, body: {
        'raw': 'sophandoianh|552|S552-Chính\nacc_clone_01|secret_pw_ignored|552|Clone 01\nacc_clone_02,553,Clone 02',
        'defaultServer': 552,
        'groupId': groupVipId,
      });
      expect(bulkRes.status, 201, 'bulk import');
      expect(bulkRes.json['added'], 3, '3 accounts added');

      // Ensure raw password is NEVER persisted in storage JSON file
      final savedText = await File(dataFile).readAsString();
      expectTrue(!savedText.contains('secret_pw_ignored'), 'never store game password');

      // Download template .xlsx & re-import it for User B
      final tplRes = await _req(client, 'GET', u('/api/accounts/template.xlsx'));
      expect(tplRes.status, 200, 'template xlsx 200');
      expectTrue(tplRes.bytes.length > 200, 'template xlsx non-empty');
      final parsedRows = BulkAccountImporter.parseXlsx(tplRes.bytes);
      expectTrue(parsedRows.length >= 2, 'template xlsx parseable');

      final xlsxImport = await _req(
        client,
        'POST',
        u('/api/accounts/import-xlsx?filename=tlqlg_accounts_template.xlsx'),
        bearer: userBToken,
        rawBytes: tplRes.bytes,
      );
      expect(xlsxImport.status, 201, 'xlsx import 201');
      expectTrue((xlsxImport.json['added'] as int) >= 2, 'xlsx rows added for user B');

      // Verify strict multi-user isolation: User A only sees their 3 accounts; User B cannot touch User A's group
      final listA = await _req(client, 'GET', u('/api/accounts'), bearer: userAToken);
      final accsA = (listA.json['accounts'] as List).cast<Map<String, dynamic>>();
      expect(accsA.length, 3, 'user A sees exactly 3 accounts');
      acc1Id = accsA[0]['id'] as String;
      acc2Id = accsA[1]['id'] as String;
      acc3Id = accsA[2]['id'] as String;

      final crossGroup = await _req(
        client,
        'PATCH',
        u('/api/groups/$groupVipId'),
        bearer: userBToken,
        body: {'name': 'Hack'},
      );
      expect(crossGroup.status, 404, 'user B cannot modify user A group');
    });

    // 4. 3-Tier Config Inheritance (Cài riêng > Theo nhóm > Mặc định)
    await runTest('Kế thừa cấu hình 3 tầng: Cài riêng > Theo nhóm > Nhiệm vụ mặc định', () async {
      // Remove acc3 from group so it inherits Global Default
      await _req(client, 'PATCH', u('/api/accounts/$acc3Id'), bearer: userAToken, body: {
        'groupId': '',
      });

      // Tier 3: Global Default runsPerDay = 4, tuNgoiPhu = false
      await _req(client, 'PUT', u('/api/config/default'), bearer: userAToken, body: {
        'applyScope': 'default',
        'config': const TaskConfig(runsPerDay: 4, tuNgoiPhu: false).toJson(),
      });

      // Tier 2: Group custom config runsPerDay = 6, tuNgoiPhu = true, phuLevel = 3
      await _req(client, 'PUT', u('/api/groups/$groupVipId/config'), bearer: userAToken, body: {
        'config': const TaskConfig(
          runsPerDay: 6,
          tuNgoiPhu: true,
          phuLevel: 3,
        ).toJson(),
      });

      // Tier 1: Account 1 override runsPerDay = 8, loginConflictMode = compete
      await _req(client, 'PUT', u('/api/accounts/$acc1Id/config'), bearer: userAToken, body: {
        'config': const TaskConfig(
          runsPerDay: 8,
          loginConflictMode: 'compete',
          phuLevel: 1,
        ).toJson(),
      });

      final res = await _req(client, 'GET', u('/api/accounts'), bearer: userAToken);
      final byId = {
        for (final a in (res.json['accounts'] as List).cast<Map<String, dynamic>>())
          a['id'] as String: a,
      };

      // acc1 -> Cài riêng (8 runs/day)
      expect(byId[acc1Id]!['configSourceLabel'], 'Cài riêng', 'acc1 tier 1');
      expect(byId[acc1Id]!['runsPerDay'], 8, 'acc1 runsPerDay=8');

      // acc2 -> Theo nhóm (6 runs/day, phuLevel=3)
      expect(byId[acc2Id]!['configSourceLabel'], 'Theo nhóm', 'acc2 tier 2');
      expect(byId[acc2Id]!['runsPerDay'], 6, 'acc2 runsPerDay=6');
      expect((byId[acc2Id]!['effectiveConfig'] as Map)['phuLevel'], 3, 'acc2 phuLevel=3');

      // acc3 -> Mặc định (4 runs/day)
      expect(byId[acc3Id]!['configSourceLabel'], 'Mặc định', 'acc3 tier 3');
      expect(byId[acc3Id]!['runsPerDay'], 4, 'acc3 runsPerDay=4');

      // Clear acc1 override -> should cleanly fall back to Theo nhóm (6 runs/day)
      await _req(client, 'PUT', u('/api/accounts/$acc1Id/config'), bearer: userAToken, body: {
        'clear': true,
      });
      final afterClear = await _req(client, 'GET', u('/api/accounts'), bearer: userAToken);
      final byId2 = {
        for (final a in (afterClear.json['accounts'] as List).cast<Map<String, dynamic>>())
          a['id'] as String: a,
      };
      expect(byId2[acc1Id]!['configSourceLabel'], 'Theo nhóm', 'acc1 falls back to group');
      expect(byId2[acc1Id]!['runsPerDay'], 6, 'acc1 falls back to 6 runs/day');
    });

    // 5. Runner / Cloud Phone Pairing, Scheduler Tick, Step Logs, Kinh Thành & Remote API
    late String runnerId;
    late String runnerToken;

    await runTest('Runner Cloud Phone: ghép token, heartbeat, sync 3 tầng, scheduler tick & nhận lệnh', () async {
      final createRunner = await _req(client, 'POST', u('/api/runners'), bearer: userAToken, body: {
        'name': 'LDCloud S552 #1',
        'platform': 'CloudPhone',
      });
      expect(createRunner.status, 201, 'create runner');
      final runnerObj = createRunner.json['runner'] as Map<String, dynamic>;
      runnerId = runnerObj['id'] as String;
      runnerToken = runnerObj['token'] as String;

      // Heartbeat marks runner online
      final hb = await _req(client, 'POST', u('/api/runner/heartbeat'), runnerToken: runnerToken, body: {
        'status': 'Sẵn sàng',
        'accessibilityEnabled': true,
        'progress': ['Đã kết nối TLQLG Cloud'],
      });
      expect(hb.status, 200, 'runner heartbeat');
      expect((hb.json['runner'] as Map)['online'], true, 'runner online');

      // Sync returns resolved 3-tier configs and Flutter task lists
      final sync = await _req(client, 'GET', u('/api/runner/sync'), runnerToken: runnerToken);
      expect(sync.status, 200, 'runner sync');
      final syncedAccs = (sync.json['accounts'] as List).cast<Map<String, dynamic>>();
      expect(syncedAccs.length, 3, 'runner receives 3 accounts');
      expectTrue((syncedAccs.first['flutterTasks'] as List).isNotEmpty, 'flutterTasks mapped');

      // Scheduler tick automatically queues due accounts to the online runner
      final tickRes = await _req(client, 'POST', u('/api/scheduler/tick'), bearer: userAToken);
      expect(tickRes.status, 200, 'scheduler tick');
      expect(tickRes.json['dispatched'], 3, '3 accounts dispatched by scheduler');

      // Runner polls commands
      final poll = await _req(client, 'POST', u('/api/runner/poll'), runnerToken: runnerToken);
      expect(poll.status, 200, 'runner poll');
      final cmds = (poll.json['commands'] as List).cast<Map<String, dynamic>>();
      expect(cmds.length, 1, '1 batched run_accounts command');
      expect(cmds.first['action'], 'run_accounts', 'command action');
      final cmdId = cmds.first['id'] as String;

      // Runner reports step logs (✓ / • / ✕)
      final pushLog = await _req(client, 'POST', u('/api/runner/logs'), runnerToken: runnerToken, body: {
        'accountId': acc1Id,
        'username': 'sophandoianh',
        'server': 552,
        'commandId': cmdId,
        'status': 'Hoàn tất 2/3 mục',
        'steps': [
          {'task': 'Trưng thu quan phủ', 'outcome': 'done', 'detail': 'Thu đủ 3 lượt'},
          {'task': 'Tự ngồi phủ', 'outcome': 'done', 'detail': 'Đã ngồi Phủ Đệ cấp 4'},
          {'task': 'Tự ngồi quan/thư/thương', 'outcome': 'skipped', 'detail': 'Hết lượt trống'},
        ],
      });
      expect(pushLog.status, 201, 'push run log');

      // Verify logs API & runsToday increment
      final logsRes = await _req(client, 'GET', u('/api/logs?account_id=$acc1Id'), bearer: userAToken);
      expect(logsRes.status, 200, 'get logs');
      final logs = (logsRes.json['logs'] as List).cast<Map<String, dynamic>>();
      expect(logs.length, 1, '1 run log stored');
      expect((logs.first['steps'] as List).length, 3, '3 step logs preserved');
    });

    await runTest('Dò Kinh Thành & RemoteTransport API (/api/remote/snapshot & /command)', () async {
      final searchRes = await _req(client, 'POST', u('/api/kinh-thanh/search'), bearer: userAToken, body: {
        'query': 'Tần Thủy Hoàng',
        'baitAccountId': acc1Id,
      });
      expect(searchRes.status, 201, 'kinh thanh search queued');
      final searchId = (searchRes.json['record'] as Map)['id'] as String;

      // Runner polls find_seat command
      final poll = await _req(client, 'POST', u('/api/runner/poll'), runnerToken: runnerToken);
      final cmds = (poll.json['commands'] as List).cast<Map<String, dynamic>>();
      expectTrue(cmds.any((c) => c['action'] == 'find_seat'), 'runner got find_seat');

      // Runner submits seat result
      final seatPush = await _req(client, 'POST', u('/api/runner/seat-result'), runnerToken: runnerToken, body: {
        'searchId': searchId,
        'query': 'Tần Thủy Hoàng',
        'result': 'Thấy Tần Thủy Hoàng tại Thương Viện #12 (còn 02:14:00)',
      });
      expect(seatPush.status, 200, 'seat result updated');

      final hist = await _req(client, 'GET', u('/api/kinh-thanh/history'), bearer: userAToken);
      expect(hist.status, 200, 'kinh thanh history');
      final firstRec = (hist.json['history'] as List).first as Map<String, dynamic>;
      expect(firstRec['status'], 'done', 'search marked done');
      expectTrue((firstRec['result'] as String).contains('Thương Viện #12'), 'result saved');

      // Remote API snapshot & command (used by Flutter HttpCloudTransport)
      final snap = await _req(client, 'GET', u('/api/remote/snapshot'), runnerToken: runnerToken);
      expect(snap.status, 200, 'remote snapshot');
      expect(snap.json['deviceId'], runnerId, 'snapshot deviceId');

      final remCmd = await _req(client, 'POST', u('/api/remote/command'), runnerToken: runnerToken, body: {
        'deviceId': runnerId,
        'action': 'pause',
      });
      expect(remCmd.status, 200, 'remote pause command');
      final poll2 = await _req(client, 'POST', u('/api/runner/poll'), runnerToken: runnerToken);
      final cmds2 = (poll2.json['commands'] as List).cast<Map<String, dynamic>>();
      expectTrue(cmds2.any((c) => c['action'] == 'stop'), 'pause translates to stop command');
    });

    await runTest('Chia tải song song đa Runner (Multi-Runner Parallel Load Balancing)', () async {
      // Create a 2nd online runner for User A and dispatch all 3 accounts in parallel
      final createR2 = await _req(client, 'POST', u('/api/runners'), bearer: userAToken, body: {
        'name': 'LDCloud S552 #2',
        'platform': 'CloudPhone',
      });
      expect(createR2.status, 201, 'create runner #2');
      final token2 = (createR2.json['runner'] as Map)['token'] as String;
      await _req(client, 'POST', u('/api/runner/heartbeat'), runnerToken: token2, body: {
        'status': 'Sẵn sàng',
        'accessibilityEnabled': true,
      });

      final bulkRun = await _req(client, 'POST', u('/api/accounts/bulk-action'), bearer: userAToken, body: {
        'action': 'run',
        'accountIds': [acc1Id, acc2Id, acc3Id],
      });
      expect(bulkRun.status, 200, 'parallel bulk run');
      expect(bulkRun.json['runnersUsed'], 2, 'split across 2 online runners in parallel');

      final p1 = await _req(client, 'POST', u('/api/runner/poll'), runnerToken: runnerToken);
      final p2 = await _req(client, 'POST', u('/api/runner/poll'), runnerToken: token2);
      final c1 = (p1.json['commands'] as List).cast<Map<String, dynamic>>();
      final c2 = (p2.json['commands'] as List).cast<Map<String, dynamic>>();
      expect(c1.length, 1, 'runner 1 gets parallel batch');
      expect(c2.length, 1, 'runner 2 gets parallel batch');
      final n1 = ((c1.first['payload'] as Map)['accounts'] as List).length;
      final n2 = ((c2.first['payload'] as Map)['accounts'] as List).length;
      expect(n1 + n2, 3, 'all 3 accounts distributed across 2 runners (2 + 1)');
      expectTrue(n1 >= 1 && n2 >= 1, 'both runners actively share load');
    });
  } finally {
    client.close(force: true);
    await server.stop();
    await tempDir.delete(recursive: true);
  }

  stdout.writeln('\nKết quả kiểm thử TLQLG Cloud: $_passed pass, $_failed fail.');
  if (_failed > 0) {
    exitCode = 1;
  }
}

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
          {'task': 'Trưng thu quan phủ', 'outcome': 'completed', 'note': 'Thu đủ 3 lượt'},
          {'task': 'Tự ngồi phủ', 'outcome': 'completed', 'note': 'Đã ngồi Phủ Đệ cấp 4'},
          {'task': 'Tự ngồi quan/thư/thương', 'outcome': 'noFreeAttempts', 'note': 'Hết lượt trống'},
        ],
      });
      expect(pushLog.status, 201, 'push run log');

      // Verify logs API & runsToday increment
      final logsRes = await _req(client, 'GET', u('/api/logs?account_id=$acc1Id'), bearer: userAToken);
      expect(logsRes.status, 200, 'get logs');
      final logs = (logsRes.json['logs'] as List).cast<Map<String, dynamic>>();
      expect(logs.length, 1, '1 run log stored');
      expect((logs.first['steps'] as List).length, 3, '3 step logs preserved');
      expect((logs.first['steps'] as List).first['outcome'], 'completed', 'step outcome completed');
      expect((logs.first['steps'] as List).first['note'], 'Thu đủ 3 lượt', 'step note preserved');
      expect((logs.first['steps'] as List).last['outcome'], 'noFreeAttempts', 'step outcome noFreeAttempts');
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

    await runTest('strictRunnerBinding: chỉ đẩy acc đúng Runner đã gán, không đẩy nhầm khi Runner đó offline', () async {
      // Create a fresh isolated user C with 2 runners (R1, R2) and 3 accounts + 1 group
      final regC = await _req(client, 'POST', u('/api/auth/register'), body: {
        'email': 'userc_strict@test.local',
        'password': 'passwordC123',
        'displayName': 'User Strict Binding',
      });
      expect(regC.status, 201, 'register user C');
      final tokenC = regC.json['token'] as String;

      // Create R1 and R2 (with wsScrcpyUrl)
      final cr1 = await _req(client, 'POST', u('/api/runners'), bearer: tokenC, body: {
        'name': 'ReDroid #1',
        'platform': 'ReDroid',
        'wsScrcpyUrl': 'https://screen.example.com/#runner1',
      });
      final cr2 = await _req(client, 'POST', u('/api/runners'), bearer: tokenC, body: {
        'name': 'ReDroid #2',
        'platform': 'ReDroid',
      });
      expect(cr1.status, 201, 'create R1');
      expect(cr2.status, 201, 'create R2');
      final r1Id = (cr1.json['runner'] as Map)['id'] as String;
      final r1Token = (cr1.json['runner'] as Map)['token'] as String;
      final r2Id = (cr2.json['runner'] as Map)['id'] as String;
      final r2Token = (cr2.json['runner'] as Map)['token'] as String;
      expect(
        (cr1.json['runner'] as Map)['wsScrcpyUrl'],
        'https://screen.example.com/#runner1',
        'wsScrcpyUrl persisted on create',
      );

      // Update R2 wsScrcpyUrl via PATCH
      final patchR2 = await _req(client, 'PATCH', u('/api/runners/$r2Id'), bearer: tokenC, body: {
        'wsScrcpyUrl': 'https://screen.example.com/#runner2',
      });
      expect(patchR2.status, 200, 'patch R2 wsScrcpyUrl');
      expect(
        (patchR2.json['runner'] as Map)['wsScrcpyUrl'],
        'https://screen.example.com/#runner2',
        'R2 wsScrcpyUrl updated',
      );

      // Create group bound to R1
      final grpC = await _req(client, 'POST', u('/api/groups'), bearer: tokenC, body: {
        'name': 'Nhóm Container 1',
        'assignedRunnerId': r1Id,
      });
      expect(grpC.status, 201, 'create group bound to R1');
      final grpCId = (grpC.json['group'] as Map)['id'] as String;
      expect((grpC.json['group'] as Map)['assignedRunnerId'], r1Id, 'group assignedRunnerId');

      // Add 3 accounts:
      // - accStrict: directly bound to R1 (strictRunnerBinding = true)
      // - accGroupBound: in grpC (inherits R1 via group, strictRunnerBinding = true)
      // - accFree: unbound (auto load balance)
      final addC = await _req(client, 'POST', u('/api/accounts/bulk'), bearer: tokenC, body: {
        'raw': 'acc_strict_r1|552|Strict R1\nacc_group_r1|552|Group R1\nacc_free_auto|552|Free Auto',
        'defaultServer': 552,
      });
      expect(addC.status, 201, 'add 3 accounts for user C');
      final listC = await _req(client, 'GET', u('/api/accounts'), bearer: tokenC);
      final accsC = (listC.json['accounts'] as List).cast<Map<String, dynamic>>();
      final accStrictId = accsC.firstWhere((a) => a['username'] == 'acc_strict_r1')['id'] as String;
      final accGroupId = accsC.firstWhere((a) => a['username'] == 'acc_group_r1')['id'] as String;
      final accFreeId = accsC.firstWhere((a) => a['username'] == 'acc_free_auto')['id'] as String;

      // Bind accStrict directly to R1, and put accGroup into grpC
      final patchStrict = await _req(client, 'PATCH', u('/api/accounts/$accStrictId'), bearer: tokenC, body: {
        'assignedRunnerId': r1Id,
        'strictRunnerBinding': true,
      });
      expect(patchStrict.status, 200, 'bind accStrict to R1');
      final patchGrpAcc = await _req(client, 'PATCH', u('/api/accounts/$accGroupId'), bearer: tokenC, body: {
        'groupId': grpCId,
      });
      expect(patchGrpAcc.status, 200, 'move accGroup to grpC');

      // Scenario A: ONLY R2 is online (R1 is offline!)
      await _req(client, 'POST', u('/api/runner/heartbeat'), runnerToken: r2Token, body: {
        'status': 'Sẵn sàng',
        'accessibilityEnabled': true,
      });

      // Verify /api/runner/sync on R2 excludes accounts strictly bound to R1!
      final syncR2 = await _req(client, 'GET', u('/api/runner/sync'), runnerToken: r2Token);
      expect(syncR2.status, 200, 'sync R2');
      final r2SyncedUsernames = ((syncR2.json['accounts'] as List).cast<Map<String, dynamic>>())
          .map((a) => a['username'] as String)
          .toList();
      expect(r2SyncedUsernames.length, 1, 'R2 sync only gets unbound account');
      expect(r2SyncedUsernames.first, 'acc_free_auto', 'R2 sync does not leak R1-bound accounts');

      // Scheduler tick while R1 is offline: ONLY acc_free_auto should be dispatched to R2!
      final tick1 = await _req(client, 'POST', u('/api/scheduler/tick'), bearer: tokenC);
      expect(tick1.status, 200, 'scheduler tick while R1 offline');
      expect(tick1.json['dispatched'], 1, 'only 1 unbound account dispatched while R1 offline');

      final pollR2 = await _req(client, 'POST', u('/api/runner/poll'), runnerToken: r2Token);
      final r2Cmds = (pollR2.json['commands'] as List).cast<Map<String, dynamic>>();
      expect(r2Cmds.length, 1, 'R2 gets 1 command');
      final r2DispatchedAccs = ((r2Cmds.first['payload'] as Map)['accounts'] as List)
          .cast<Map<String, dynamic>>()
          .map((a) => a['username'] as String)
          .toList();
      expect(r2DispatchedAccs.length, 1, 'R2 only receives acc_free_auto');
      expect(r2DispatchedAccs.first, 'acc_free_auto', 'strict R1 accounts NOT dispatched to R2');

      // Verify R1-bound accounts remained idle (not stuck in running)
      expect(storage.accountsById[accStrictId]!.status, 'idle', 'accStrict stays idle while R1 offline');
      expect(storage.accountsById[accGroupId]!.status, 'idle', 'accGroup stays idle while R1 offline');

      // Manual run on accStrict while R1 is offline must be rejected (409) instead of sending to R2!
      final manualOffline = await _req(client, 'POST', u('/api/accounts/$accStrictId/run'), bearer: tokenC, body: {});
      expect(manualOffline.status, 409, 'manual run blocked with 409 when strict assigned runner is offline');

      // Scenario B: Now R1 comes online -> scheduler dispatches BOTH R1-bound accounts strictly to R1!
      await _req(client, 'POST', u('/api/runner/heartbeat'), runnerToken: r1Token, body: {
        'status': 'Sẵn sàng',
        'accessibilityEnabled': true,
      });
      final tick2 = await _req(client, 'POST', u('/api/scheduler/tick'), bearer: tokenC);
      expect(tick2.status, 200, 'scheduler tick after R1 online');
      expect(tick2.json['dispatched'], 2, 'both R1-bound accounts dispatched once R1 comes online');

      final pollR1 = await _req(client, 'POST', u('/api/runner/poll'), runnerToken: r1Token);
      final r1Cmds = (pollR1.json['commands'] as List).cast<Map<String, dynamic>>();
      expect(r1Cmds.length, 1, 'R1 gets 1 command');
      final r1Usernames = ((r1Cmds.first['payload'] as Map)['accounts'] as List)
          .cast<Map<String, dynamic>>()
          .map((a) => a['username'] as String)
          .toSet();
      expectTrue(
        r1Usernames.contains('acc_strict_r1') && r1Usernames.contains('acc_group_r1'),
        'R1 receives both direct-bound and group-bound accounts',
      );

      // R2 must NOT have received any extra command
      final pollR2Again = await _req(client, 'POST', u('/api/runner/poll'), runnerToken: r2Token);
      expect((pollR2Again.json['commands'] as List).length, 0, 'R2 gets 0 commands for R1-bound accounts');

      // Scenario C: Non-strict account (strictRunnerBinding=false) falls back to R2 when R1 goes offline
      storage.accountsById[accStrictId] = storage.accountsById[accStrictId]!.copyWith(
        status: 'idle',
        clearNextRunAt: true,
        strictRunnerBinding: false,
      );
      // Force R1 offline (lastSeenMs far in the past)
      storage.runnersById[r1Id] = storage.runnersById[r1Id]!.copyWith(lastSeenMs: 1);
      final tick3 = await _req(client, 'POST', u('/api/scheduler/tick'), bearer: tokenC);
      expect(tick3.json['dispatched'], 1, 'non-strict account allowed to fall back when R1 offline');
      final pollR2Fallback = await _req(client, 'POST', u('/api/runner/poll'), runnerToken: r2Token);
      final fbCmds = (pollR2Fallback.json['commands'] as List).cast<Map<String, dynamic>>();
      expect(fbCmds.length, 1, 'R2 receives fallback command for non-strict account');
      expect(
        (((fbCmds.first['payload'] as Map)['accounts'] as List).first as Map)['username'],
        'acc_strict_r1',
        'non-strict account dispatched to online R2',
      );

      // Scenario D: Bulk assign_runner & Delete runner cleans up dangling references
      final bulkAssign = await _req(client, 'POST', u('/api/accounts/bulk-action'), bearer: tokenC, body: {
        'action': 'assign_runner',
        'accountIds': [accFreeId],
        'assignedRunnerId': r1Id,
      });
      expect(bulkAssign.status, 200, 'bulk assign_runner');
      expect(storage.accountsById[accFreeId]!.assignedRunnerId, r1Id, 'accFree bound to R1');

      final delR1 = await _req(client, 'DELETE', u('/api/runners/$r1Id'), bearer: tokenC);
      expect(delR1.status, 200, 'delete R1');
      expect(storage.accountsById[accFreeId]!.assignedRunnerId, null, 'deleted runner cleared from account');
      expect(storage.groupsById[grpCId]!.assignedRunnerId, null, 'deleted runner cleared from group');
    });

    await runTest('Phone Remote Controller API: rich snapshot, add/toggle/delete account, run_account', () async {
      // Snapshot returns runners, accounts, groups, and KPI
      final snap1 = await _req(client, 'GET', u('/api/remote/snapshot'), runnerToken: runnerToken);
      expect(snap1.status, 200, 'remote snapshot 200');
      expectTrue((snap1.json['runners'] as List).isNotEmpty, 'snapshot includes runners');
      expectTrue((snap1.json['accounts'] as List).isNotEmpty, 'snapshot includes accounts');
      expectTrue((snap1.json['kpi'] as Map)['totalRunners'] >= 1, 'snapshot includes KPI');

      // Add account directly via Phone Controller
      final addRes = await _req(client, 'POST', u('/api/remote/accounts'), runnerToken: runnerToken, body: {
        'username': 'remote_test_acc',
        'server': 565,
        'character': 'Tướng Quân Test',
        'groupName': 'Nhóm Test Mobile',
        'assignedRunnerId': runnerId,
      });
      expect(addRes.status, 201, 'remote add account');
      expect(addRes.json['added'], 1, '1 account added via remote API');

      final snap2 = await _req(client, 'GET', u('/api/remote/snapshot'), runnerToken: runnerToken);
      final accList = (snap2.json['accounts'] as List).cast<Map<String, dynamic>>();
      final addedAcc = accList.firstWhere((a) => a['username'] == 'remote_test_acc');
      expect(addedAcc['groupName'], 'Nhóm Test Mobile', 'group auto-created & bound');
      expect(addedAcc['assignedRunnerId'], runnerId, 'assignedRunnerId saved');

      // Toggle account off then on
      final patchRes = await _req(
        client,
        'PATCH',
        u('/api/remote/accounts/${addedAcc['id']}'),
        runnerToken: runnerToken,
        body: {'enabled': false},
      );
      expect(patchRes.status, 200, 'remote patch account');
      expect((patchRes.json['account'] as Map)['enabled'], false, 'account disabled');

      // Dispatch single account via run_account
      final runRes = await _req(client, 'POST', u('/api/remote/command'), runnerToken: runnerToken, body: {
        'action': 'run_account',
        'accountId': addedAcc['id'],
        'deviceId': runnerId,
      });
      expect(runRes.status, 200, 'remote run_account dispatched');

      // Delete account cleanly
      final delRes = await _req(
        client,
        'DELETE',
        u('/api/remote/accounts/${addedAcc['id']}'),
        runnerToken: runnerToken,
      );
      expect(delRes.status, 200, 'remote delete account');
    });

    await runTest('TaskConfig: noiCac (Xử lý nội các), lmBuildMode, tranhDoatZones & Nhất Kỵ orders', () async {
      const cfg = TaskConfig(
        noiCac: true,
        lmBuildMode: 'item_1200',
        tranhDoatZones: [1, 3, 4],
        bossRetainerLimit: 12,
        nhatKyRetainerOrder: 'strong_to_weak',
        nhatKyHallOrder: 'strong_to_weak',
      );
      final tasks = cfg.toFlutterTaskList();
      expectTrue(tasks.contains('Xử lý nội các'), 'noiCac maps to Xử lý nội các');
      expectTrue(tasks.contains('Liên minh'), 'item_1200 enables Liên minh');
      expectTrue(tasks.contains('Mỏ tài nguyên'), 'tranhDoatZones enables Mỏ tài nguyên');

      final roundTrip = TaskConfig.fromJson(cfg.toJson());
      expect(roundTrip.noiCac, true, 'noiCac round-trip');
      expect(roundTrip.lmBuildMode, 'item_1200', 'lmBuildMode item_1200 round-trip');
      expect(roundTrip.tranhDoatZones.join(','), '1,3,4', 'tranhDoatZones round-trip');
      expect(roundTrip.bossRetainerLimit, 12, 'bossRetainerLimit round-trip');
      expect(roundTrip.nhatKyRetainerOrder, 'strong_to_weak', 'nhatKyRetainerOrder round-trip');
      expect(roundTrip.nhatKyHallOrder, 'strong_to_weak', 'nhatKyHallOrder round-trip');

      // Invalid values fall back cleanly to safe defaults
      final sanitized = TaskConfig.fromJson({
        'lmBuildMode': 'bogus_mode',
        'tranhDoatZones': [0, 2, 2, 9],
        'nhatKyRetainerOrder': 'invalid',
        'nhatKyHallOrder': 'invalid',
      });
      expect(sanitized.lmBuildMode, 'off', 'invalid lmBuildMode falls back to off');
      expect(sanitized.tranhDoatZones.join(','), '2', 'tranhDoatZones filtered to 1..4 & deduplicated');
      expect(sanitized.nhatKyRetainerOrder, 'weak_to_strong', 'default retainer order');
      expect(sanitized.nhatKyHallOrder, 'weak_to_strong', 'default hall order');
    });

    await runTest('GET /api/runner/commands?onlyStop=1 chỉ lấy lệnh stop, giữ nguyên run_accounts queued', () async {
      // Create isolated user D with 1 online runner
      final regD = await _req(client, 'POST', u('/api/auth/register'), body: {
        'email': 'userd_onlystop@test.local',
        'password': 'passwordD123',
        'displayName': 'User D',
      });
      expect(regD.status, 201, 'register user D');
      final tokenD = regD.json['token'] as String;
      final userDId = (regD.json['user'] as Map)['id'] as String;

      final crD = await _req(client, 'POST', u('/api/runners'), bearer: tokenD, body: {
        'name': 'Runner D',
        'platform': 'ReDroid',
      });
      final rDId = (crD.json['runner'] as Map)['id'] as String;
      final rDToken = (crD.json['runner'] as Map)['token'] as String;
      await _req(client, 'POST', u('/api/runner/heartbeat'), runnerToken: rDToken, body: {
        'status': 'Sẵn sàng',
      });

      final runCmd = storage.enqueueCommand(
        userId: userDId,
        runnerId: rDId,
        action: 'run_accounts',
        payload: {'accounts': []},
      );
      final stopCmd = storage.enqueueCommand(
        userId: userDId,
        runnerId: rDId,
        action: 'stop',
        payload: {'trigger': 'manual'},
      );
      await storage.save();

      // Poll with onlyStop=1 via GET /api/runner/commands?onlyStop=1
      final stopOnlyRes = await _req(
        client,
        'GET',
        u('/api/runner/commands?onlyStop=1'),
        runnerToken: rDToken,
      );
      expect(stopOnlyRes.status, 200, 'onlyStop poll 200');
      final stopList = (stopOnlyRes.json['commands'] as List).cast<Map<String, dynamic>>();
      expect(stopList.length, 1, 'only 1 stop command returned');
      expect(stopList.first['id'], stopCmd.id, 'returned command is stop');
      expect(stopList.first['action'], 'stop', 'action is stop');

      // Verify run_accounts is STILL queued in storage
      final stillQueued = storage.commands.firstWhere((c) => c.id == runCmd.id);
      expect(stillQueued.status, 'queued', 'run_accounts remains queued');

      // Normal poll when idle now retrieves run_accounts
      final normalRes = await _req(
        client,
        'GET',
        u('/api/runner/commands'),
        runnerToken: rDToken,
      );
      final normalList = (normalRes.json['commands'] as List).cast<Map<String, dynamic>>();
      expect(normalList.length, 1, 'normal poll returns remaining run_accounts');
      expect(normalList.first['id'], runCmd.id, 'run_accounts now dispatched');
    });

    await runTest('Auto-recovery: stale dispatched (>25m), runner offline (>3m), idle heartbeat & stop reset', () async {
      final regE = await _req(client, 'POST', u('/api/auth/register'), body: {
        'email': 'usere_recover@test.local',
        'password': 'passwordE123',
      });
      final tokenE = regE.json['token'] as String;
      final userEId = (regE.json['user'] as Map)['id'] as String;

      final crE = await _req(client, 'POST', u('/api/runners'), bearer: tokenE, body: {
        'name': 'Runner E',
      });
      final rEId = (crE.json['runner'] as Map)['id'] as String;
      final rEToken = (crE.json['runner'] as Map)['token'] as String;

      await _req(client, 'POST', u('/api/accounts/bulk'), bearer: tokenE, body: {
        'raw': 'acc_e1|552|E1\nacc_e2|552|E2',
        'defaultServer': 552,
      });
      final listE = await _req(client, 'GET', u('/api/accounts'), bearer: tokenE);
      final accsE = (listE.json['accounts'] as List).cast<Map<String, dynamic>>();
      final accE1Id = accsE.firstWhere((a) => a['username'] == 'acc_e1')['id'] as String;
      final accE2Id = accsE.firstWhere((a) => a['username'] == 'acc_e2')['id'] as String;

      final nowMs = DateTime.now().millisecondsSinceEpoch;
      // Put runner online, mark accE1 running under a 30-minute-old dispatched command
      storage.runnersById[rEId] = storage.runnersById[rEId]!.copyWith(lastSeenMs: nowMs);
      storage.accountsById[accE1Id] = storage.accountsById[accE1Id]!.copyWith(
        status: 'running',
        nextRunAtMs: nowMs + 3600000,
      );
      final staleCmd = RunnerCommand(
        id: 'cmd_stale_25m',
        userId: userEId,
        runnerId: rEId,
        action: 'run_accounts',
        payload: {
          'accounts': [
            {'accountId': accE1Id, 'username': 'acc_e1'},
          ],
        },
        status: 'dispatched',
        createdAtMs: nowMs - 30 * 60 * 1000,
        dispatchedAtMs: nowMs - 30 * 60 * 1000,
      );
      storage.commands.add(staleCmd);

      // Mark accE2 running with NO active command while runner is idle (activeAccount == '')
      storage.accountsById[accE2Id] = storage.accountsById[accE2Id]!.copyWith(
        status: 'running',
        nextRunAtMs: nowMs + 3600000,
      );
      storage.runnersById[rEId] = storage.runnersById[rEId]!.copyWith(activeAccount: '');

      server.scheduler.recoverStaleState(nowMs: nowMs, onlyUserId: userEId);
      final recoveredCmd = storage.commands.firstWhere((c) => c.id == 'cmd_stale_25m');
      expect(recoveredCmd.status, 'failed', 'stale dispatched command marked failed');
      expect(recoveredCmd.error, 'Hết thời gian chờ Runner', 'timeout error message set');
      expect(storage.accountsById[accE1Id]!.status, 'idle', 'accE1 reset to idle');
      expect(storage.accountsById[accE2Id]!.status, 'idle', 'accE2 orphaned running reset to idle');

      // Stop command immediately resets running accounts to idle
      storage.accountsById[accE1Id] = storage.accountsById[accE1Id]!.copyWith(status: 'running');
      final stopRes = await _req(
        client,
        'POST',
        u('/api/runners/$rEId/command'),
        bearer: tokenE,
        body: {'action': 'stop'},
      );
      expect(stopRes.status, 201, 'stop command queued');
      expect(storage.accountsById[accE1Id]!.status, 'idle', 'stop immediately resets running account to idle');

      // Runner offline >3m recovers running account too
      storage.accountsById[accE1Id] = storage.accountsById[accE1Id]!.copyWith(status: 'running');
      storage.runnersById[rEId] = storage.runnersById[rEId]!.copyWith(
        lastSeenMs: nowMs - 5 * 60 * 1000,
      );
      server.scheduler.recoverStaleState(nowMs: nowMs, onlyUserId: userEId);
      expect(storage.accountsById[accE1Id]!.status, 'idle', 'offline >3m recovers running account');

      // Heartbeat with empty activeAccount clears orphaned running state
      storage.accountsById[accE2Id] = storage.accountsById[accE2Id]!.copyWith(status: 'running');
      await _req(client, 'POST', u('/api/runner/heartbeat'), runnerToken: rEToken, body: {
        'status': 'Idle',
        'activeAccount': '',
      });
      expect(storage.accountsById[accE2Id]!.status, 'idle', 'idle heartbeat recovers orphaned running account');
    });

    await runTest('duplicateLogin & Lỗi đăng nhập không đốt runsToday, duplicateLogin retry tại blockedUntilMs', () async {
      final regF = await _req(client, 'POST', u('/api/auth/register'), body: {
        'email': 'userf_conflict@test.local',
        'password': 'passwordF123',
      });
      final tokenF = regF.json['token'] as String;
      final crF = await _req(client, 'POST', u('/api/runners'), bearer: tokenF, body: {
        'name': 'Runner F',
      });
      final rFToken = (crF.json['runner'] as Map)['token'] as String;
      await _req(client, 'POST', u('/api/runner/heartbeat'), runnerToken: rFToken, body: {
        'status': 'Sẵn sàng',
      });

      await _req(client, 'POST', u('/api/accounts/bulk'), bearer: tokenF, body: {
        'raw': 'acc_dup_test|552|DupTest',
        'defaultServer': 552,
      });
      final listF = await _req(client, 'GET', u('/api/accounts'), bearer: tokenF);
      final accFId = ((listF.json['accounts'] as List).first as Map)['id'] as String;

      // 1. Report duplicateLogin
      final dupLog = await _req(client, 'POST', u('/api/runner/logs'), runnerToken: rFToken, body: {
        'accountId': accFId,
        'username': 'acc_dup_test',
        'server': 552,
        'status': 'Bị đăng nhập trùng',
        'steps': [
          {'task': 'Đăng nhập', 'outcome': 'duplicateLogin', 'note': 'Thiết bị khác đang mở'},
        ],
      });
      expect(dupLog.status, 201, 'duplicate log accepted');
      final accAfterDup = storage.accountsById[accFId]!;
      expect(accAfterDup.status, 'waiting', 'status set to waiting');
      expect(accAfterDup.runsToday, 0, 'duplicateLogin must NOT increment runsToday');
      expectTrue(accAfterDup.blockedUntilMs != null, 'blockedUntilMs set');
      expect(accAfterDup.nextRunAtMs, accAfterDup.blockedUntilMs, 'nextRunAtMs equals blockedUntilMs for immediate retry');

      // 2. Report Lỗi đăng nhập -> must NOT increment runsToday, status = error
      final loginErrLog = await _req(client, 'POST', u('/api/runner/logs'), runnerToken: rFToken, body: {
        'accountId': accFId,
        'username': 'acc_dup_test',
        'server': 552,
        'status': 'Lỗi đăng nhập',
        'steps': [
          {'task': 'Đăng nhập', 'outcome': 'uncertain', 'note': 'Không hoàn tất đăng nhập'},
        ],
      });
      expect(loginErrLog.status, 201, 'login error log accepted');
      final accAfterLoginErr = storage.accountsById[accFId]!;
      expect(accAfterLoginErr.status, 'error', 'login error sets status error');
      expect(accAfterLoginErr.runsToday, 0, 'Lỗi đăng nhập must NOT increment runsToday');

      // 3. Report normal status with uncertain step -> detected as error
      final uncLog = await _req(client, 'POST', u('/api/runner/logs'), runnerToken: rFToken, body: {
        'accountId': accFId,
        'username': 'acc_dup_test',
        'server': 552,
        'status': 'Hoàn tất có bỏ qua',
        'steps': [
          {'task': 'Phủ trạch', 'outcome': 'uncertain', 'note': 'Chưa xác nhận'},
        ],
      });
      expect(uncLog.status, 201, 'uncertain log accepted');
      expect(storage.accountsById[accFId]!.status, 'error', 'uncertain step surfaces as error');
      expect(storage.accountsById[accFId]!.runsToday, 1, 'non-login-error run increments runsToday');
    });

    await runTest('strictRunnerBinding 409 khi mọi Runner đều offline (không fallback allRunners.first)', () async {
      final regG = await _req(client, 'POST', u('/api/auth/register'), body: {
        'email': 'userg_strict_alloff@test.local',
        'password': 'passwordG123',
      });
      final tokenG = regG.json['token'] as String;
      final crG = await _req(client, 'POST', u('/api/runners'), bearer: tokenG, body: {
        'name': 'Offline Runner G',
      });
      final rGId = (crG.json['runner'] as Map)['id'] as String;

      await _req(client, 'POST', u('/api/accounts/bulk'), bearer: tokenG, body: {
        'raw': 'acc_g_strict|552|GStrict',
        'defaultServer': 552,
        'assignedRunnerId': rGId,
      });
      final listG = await _req(client, 'GET', u('/api/accounts'), bearer: tokenG);
      final accGId = ((listG.json['accounts'] as List).first as Map)['id'] as String;

      // Runner G has never heartbeated (offline) -> both manual run & preferred runner must return 409!
      final run1 = await _req(client, 'POST', u('/api/accounts/$accGId/run'), bearer: tokenG, body: {});
      expect(run1.status, 409, 'strict bound returns 409 when all runners offline');

      final run2 = await _req(client, 'POST', u('/api/accounts/$accGId/run'), bearer: tokenG, body: {
        'runnerId': rGId,
      });
      expect(run2.status, 409, 'strict bound returns 409 even when offline runner passed as preferred');
    });

    await runTest('Golden-Hour priorityBoss giữ nguyên nextRunAtMs và chỉ gửi task Boss', () async {
      final regH = await _req(client, 'POST', u('/api/auth/register'), body: {
        'email': 'userh_boss@test.local',
        'password': 'passwordH123',
      });
      final tokenH = regH.json['token'] as String;
      final userHId = (regH.json['user'] as Map)['id'] as String;

      final crH = await _req(client, 'POST', u('/api/runners'), bearer: tokenH, body: {
        'name': 'Runner H',
      });
      final rHId = (crH.json['runner'] as Map)['id'] as String;
      final rHToken = (crH.json['runner'] as Map)['token'] as String;

      await _req(client, 'POST', u('/api/accounts/bulk'), bearer: tokenH, body: {
        'raw': 'acc_boss_h|552|BossH',
        'defaultServer': 552,
      });
      final listH = await _req(client, 'GET', u('/api/accounts'), bearer: tokenH);
      final accHId = ((listH.json['accounts'] as List).first as Map)['id'] as String;

      // Simulate 12:30 VN (05:30 UTC) Monday 2026-06-15 -> Mông Cổ priority window
      final noonUtc = DateTime.utc(2026, 6, 15, 5, 30);
      final noonMs = noonUtc.millisecondsSinceEpoch;
      final originalNextRun = noonMs + 2 * 3600 * 1000; // 2 hours later

      storage.runnersById[rHId] = storage.runnersById[rHId]!.copyWith(lastSeenMs: noonMs);
      storage.accountsById[accHId] = storage.accountsById[accHId]!.copyWith(
        status: 'idle',
        nextRunAtMs: originalNextRun,
        lastRunDayVn: '2026-06-15',
      );

      final count = await server.scheduler.tick(utcNow: noonUtc, onlyUserId: userHId);
      expect(count, 1, '1 account dispatched for priority boss');

      // nextRunAtMs must NOT be overwritten
      expect(
        storage.accountsById[accHId]!.nextRunAtMs,
        originalNextRun,
        'priorityBoss preserves regular cycle nextRunAtMs',
      );

      final pollH = await _req(client, 'POST', u('/api/runner/poll'), runnerToken: rHToken);
      final cmdsH = (pollH.json['commands'] as List).cast<Map<String, dynamic>>();
      expect(cmdsH.length, 1, '1 command queued');
      final dispatchedAcc = ((cmdsH.first['payload'] as Map)['accounts'] as List).first as Map;
      expectTrue((dispatchedAcc['priorityBoss'] as String).contains('Mông Cổ'), 'priorityBoss set');
      final tasks = (dispatchedAcc['flutterTasks'] as List).cast<String>();
      expect(tasks.length, 1, 'only 1 task sent during priorityBoss');
      expect(tasks.first, 'Boss Mông Cổ (12h-14h)', 'only active boss task sent');
    });

    await runTest('Bảo mật API: cross-user baitId bị chặn 403, malformed JSON trả 400, đổi mật khẩu thu hồi phiên khác', () async {
      // Cross-user baitAccountId rejected with 403
      final crossBait = await _req(client, 'POST', u('/api/kinh-thanh/search'), bearer: userBToken, body: {
        'query': 'Target',
        'baitAccountId': acc1Id, // belongs to User A!
      });
      expect(crossBait.status, 403, 'cross-user baitAccountId rejected with 403');

      // Malformed JSON returns 400 (not 500)
      final badReq = await client.openUrl('POST', u('/api/auth/login'));
      badReq.headers.contentType = ContentType.json;
      badReq.write('{not valid json!!!');
      final badRes = await badReq.close();
      await badRes.drain<void>();
      expect(badRes.statusCode, 400, 'malformed JSON returns HTTP 400');

      // Password change revokes other sessions of the same user
      final loginA2 = await _req(client, 'POST', u('/api/auth/login'), body: {
        'email': 'usera@test.local',
        'password': 'passwordA123',
      });
      expect(loginA2.status, 200, 'second session for user A');
      final secondSessionA = loginA2.json['token'] as String;

      final chPwA = await _req(client, 'POST', u('/api/me/password'), bearer: userAToken, body: {
        'currentPassword': 'passwordA123',
        'newPassword': 'passwordA456',
      });
      expect(chPwA.status, 200, 'user A change password');

      // Current session still works, other session is revoked (401)
      final meKeep = await _req(client, 'GET', u('/api/me'), bearer: userAToken);
      expect(meKeep.status, 200, 'current session stays active');
      final meRevoked = await _req(client, 'GET', u('/api/me'), bearer: secondSessionA);
      expect(meRevoked.status, 401, 'other session revoked after password change');

      // Concurrent storage.save() serialization test
      await Future.wait(List.generate(10, (_) => storage.save()));
      final rawSaved = await File(dataFile).readAsString();
      final decoded = jsonDecode(rawSaved);
      expectTrue(decoded is Map, 'concurrent saves produce valid JSON');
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

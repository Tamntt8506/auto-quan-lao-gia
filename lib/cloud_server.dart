import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'bulk_import.dart';
import 'config_resolver.dart';
import 'crypto_zip.dart';
import 'models.dart';
import 'scheduler_service.dart';
import 'storage.dart';

class _HttpBodyException implements Exception {
  final int statusCode;
  final String message;
  const _HttpBodyException(this.statusCode, this.message);
}

/// Complete HTTP REST API + Web Dashboard server for TLQLG Cloud.
class TlqlgCloudServer {
  static const int maxJsonBodyBytes = 2 * 1024 * 1024; // 2 MB
  static const int maxUploadBytes = 10 * 1024 * 1024; // 10 MB

  final CloudStorage storage;
  final CloudSchedulerService scheduler;
  final String webRoot;
  HttpServer? _server;

  TlqlgCloudServer({
    required this.storage,
    required this.webRoot,
  }) : scheduler = CloudSchedulerService(storage);

  int get port => _server?.port ?? 0;

  Future<void> start({String host = '0.0.0.0', int port = 8787}) async {
    await storage.load();
    _server = await HttpServer.bind(host, port);
    scheduler.start();
    _server!.listen(_handleRequest);
  }

  Future<void> stop() async {
    scheduler.stop();
    await _server?.close(force: true);
    _server = null;
  }

  Future<void> _handleRequest(HttpRequest req) async {
    _addCors(req.response);
    if (req.method == 'OPTIONS') {
      req.response.statusCode = HttpStatus.noContent;
      await req.response.close();
      return;
    }

    final path = req.uri.path;
    try {
      if (path.startsWith('/api/')) {
        await _handleApi(req, path);
      } else {
        await _serveStatic(req, path);
      }
    } on _HttpBodyException catch (e) {
      await _json(req.response, e.statusCode, {'error': e.message});
    } catch (e) {
      await _json(req.response, HttpStatus.internalServerError, {
        'error': 'Lỗi máy chủ nội bộ: $e',
      });
    }
  }

  void _addCors(HttpResponse res) {
    res.headers.set('Access-Control-Allow-Origin', '*');
    res.headers.set('Access-Control-Allow-Headers', 'Content-Type, Authorization, X-Runner-Token');
    res.headers.set('Access-Control-Allow-Methods', 'GET, POST, PUT, PATCH, DELETE, OPTIONS');
  }

  String? _bearerToken(HttpRequest req) {
    final auth = req.headers.value('authorization');
    if (auth != null && auth.toLowerCase().startsWith('bearer ')) {
      return auth.substring(7).trim();
    }
    final q = req.uri.queryParameters['token'];
    if (q != null && q.isNotEmpty) return q;
    return null;
  }

  String? _runnerToken(HttpRequest req) {
    final h = req.headers.value('x-runner-token');
    if (h != null && h.trim().isNotEmpty) return h.trim();
    return _bearerToken(req);
  }

  Future<Map<String, dynamic>> _readJsonBody(HttpRequest req) async {
    final builder = BytesBuilder(copy: false);
    var total = 0;
    await for (final chunk in req) {
      total += chunk.length;
      if (total > maxJsonBodyBytes) {
        throw const _HttpBodyException(
          HttpStatus.badRequest,
          'Dữ liệu JSON vượt quá giới hạn cho phép (2 MB).',
        );
      }
      builder.add(chunk);
    }
    try {
      final raw = utf8.decode(builder.takeBytes(), allowMalformed: false).trim();
      if (raw.isEmpty) return <String, dynamic>{};
      final decoded = jsonDecode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
      throw const _HttpBodyException(
        HttpStatus.badRequest,
        'Dữ liệu JSON phải là đối tượng (JSON object).',
      );
    } on _HttpBodyException {
      rethrow;
    } catch (_) {
      throw const _HttpBodyException(
        HttpStatus.badRequest,
        'Dữ liệu JSON không hợp lệ.',
      );
    }
  }

  Future<Uint8List> _readRawBytes(HttpRequest req) async {
    final builder = BytesBuilder(copy: false);
    var total = 0;
    await for (final chunk in req) {
      total += chunk.length;
      if (total > maxUploadBytes) {
        throw const _HttpBodyException(
          HttpStatus.badRequest,
          'Tệp tải lên vượt quá giới hạn 10 MB.',
        );
      }
      builder.add(chunk);
    }
    return builder.toBytes();
  }

  Future<void> _json(HttpResponse res, int status, Object body) async {
    res.statusCode = status;
    res.headers.contentType = ContentType.json;
    res.write(jsonEncode(body));
    await res.close();
  }

  Future<void> _handleApi(HttpRequest req, String path) async {
    final method = req.method;

    // 1. Public health & template download
    if (method == 'GET' && path == '/api/health') {
      final vn = ConfigResolver.vnNow();
      return _json(req.response, 200, {
        'ok': true,
        'service': 'TLQLG Cloud',
        'version': '1.0.0',
        'vnTime': vn.toIso8601String(),
        'logicalDayVn': ConfigResolver.logicalDayVn(),
      });
    }

    if (method == 'GET' && path == '/api/accounts/template.xlsx') {
      final bytes = BulkAccountImporter.buildTemplateXlsx();
      req.response.statusCode = 200;
      req.response.headers.set(
        'Content-Type',
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      );
      req.response.headers.set(
        'Content-Disposition',
        'attachment; filename="tlqlg_accounts_template.xlsx"',
      );
      req.response.add(bytes);
      await req.response.close();
      return;
    }

    // 2. Auth endpoints
    if (method == 'POST' && path == '/api/auth/register') {
      final body = await _readJsonBody(req);
      final email = (body['email'] as String? ?? '').trim().toLowerCase();
      final password = body['password'] as String? ?? '';
      final displayName = (body['displayName'] as String? ?? '').trim();
      if (email.isEmpty || !email.contains('@')) {
        return _json(req.response, 400, {'error': 'Email không hợp lệ.'});
      }
      if (password.length < 6) {
        return _json(req.response, 400, {'error': 'Mật khẩu tối thiểu 6 ký tự.'});
      }
      if (storage.findUserByEmail(email) != null) {
        return _json(req.response, 409, {'error': 'Email này đã được đăng ký.'});
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      final isFirstNonAdmin = storage.usersById.isEmpty;
      final user = CloudUser(
        id: 'usr_${CryptoUtil.randomHex(8)}',
        email: email,
        displayName: displayName.isEmpty ? email.split('@').first : displayName,
        passwordHash: CryptoUtil.hashPassword(password),
        role: isFirstNonAdmin ? 'admin' : 'user',
        active: true,
        maxAccounts: 100,
        createdAtMs: now,
      );
      storage.usersById[user.id] = user;
      final token = storage.createSession(user.id);
      await storage.save();
      return _json(req.response, 201, {
        'token': token,
        'user': user.toJson(),
      });
    }

    if (method == 'POST' && path == '/api/auth/login') {
      final body = await _readJsonBody(req);
      final email = (body['email'] as String? ?? '').trim().toLowerCase();
      final password = body['password'] as String? ?? '';
      final user = storage.findUserByEmail(email);
      if (user == null || !CryptoUtil.verifyPassword(password, user.passwordHash)) {
        return _json(req.response, 401, {'error': 'Sai email hoặc mật khẩu.'});
      }
      if (!user.active) {
        return _json(req.response, 403, {'error': 'Tài khoản đã bị quản trị viên khóa.'});
      }
      final token = storage.createSession(user.id);
      await storage.save();
      return _json(req.response, 200, {
        'token': token,
        'user': user.toJson(),
      });
    }

    // 3. Runner Bridge API (authenticated via X-Runner-Token)
    if (path.startsWith('/api/runner/')) {
      return _handleRunnerApi(req, path);
    }

    // 4. Remote Transport API (supports both user session token & runner token)
    if (path.startsWith('/api/remote/')) {
      return _handleRemoteApi(req, path);
    }

    // 5. All remaining endpoints require user session authentication
    final token = _bearerToken(req);
    final user = storage.userForSession(token);
    if (user == null) {
      return _json(req.response, 401, {'error': 'Chưa đăng nhập hoặc phiên đã hết hạn.'});
    }

    if (method == 'POST' && path == '/api/auth/logout') {
      if (token != null) storage.sessions.remove(token);
      await storage.save();
      return _json(req.response, 200, {'ok': true});
    }

    if (method == 'GET' && path == '/api/me') {
      final accs = storage.accountsForUser(user.id);
      final runners = storage.runnersForUser(user.id);
      final kpi = _computeKpi(accs, user.maxAccounts);
      return _json(req.response, 200, {
        'user': user.toJson(),
        'kpi': kpi,
        'onlineRunners': runners.where((r) => r.isOnline()).length,
        'totalRunners': runners.length,
        'logicalDayVn': ConfigResolver.logicalDayVn(),
        'activeBosses': ConfigResolver.activeGoldenHourBosses(user.defaultConfig),
      });
    }

    if (method == 'POST' && path == '/api/me/password') {
      final body = await _readJsonBody(req);
      final currentPw = body['currentPassword'] as String? ?? '';
      final newPw = body['newPassword'] as String? ?? '';
      if (newPw.length < 6) {
        return _json(req.response, 400, {'error': 'Mật khẩu mới tối thiểu 6 ký tự.'});
      }
      if (!CryptoUtil.verifyPassword(currentPw, user.passwordHash)) {
        return _json(req.response, 400, {'error': 'Mật khẩu hiện tại không đúng.'});
      }
      storage.usersById[user.id] =
          user.copyWith(passwordHash: CryptoUtil.hashPassword(newPw));
      storage.revokeOtherSessions(user.id, token);
      await storage.save();
      return _json(req.response, 200, {'ok': true});
    }

    if (method == 'POST' && path == '/api/me/email') {
      final body = await _readJsonBody(req);
      final newEmail = (body['newEmail'] as String? ?? '').trim().toLowerCase();
      final currentPw = body['currentPassword'] as String? ?? '';
      final newName = (body['displayName'] as String? ?? '').trim();
      if (newEmail.isEmpty || !newEmail.contains('@')) {
        return _json(req.response, 400, {'error': 'Email mới không hợp lệ.'});
      }
      if (!CryptoUtil.verifyPassword(currentPw, user.passwordHash)) {
        return _json(req.response, 400, {'error': 'Mật khẩu hiện tại không đúng.'});
      }
      final existing = storage.findUserByEmail(newEmail);
      if (existing != null && existing.id != user.id) {
        return _json(req.response, 409, {'error': 'Email này đã được sử dụng.'});
      }
      final updated = user.copyWith(
        email: newEmail,
        displayName: newName.isNotEmpty ? newName : user.displayName,
      );
      storage.usersById[user.id] = updated;
      await storage.save();
      return _json(req.response, 200, {'ok': true, 'user': updated.toJson()});
    }

    // 6. Default Task Config (Tier 3) & Bulk Apply
    if (method == 'GET' && path == '/api/config/default') {
      return _json(req.response, 200, {'config': user.defaultConfig.toJson()});
    }

    if (method == 'PUT' && path == '/api/config/default') {
      final body = await _readJsonBody(req);
      final cfg = TaskConfig.fromJson(
        body['config'] is Map ? Map<String, dynamic>.from(body['config'] as Map) : body,
      );
      final scope = (body['applyScope'] as String? ?? 'default').trim();
      final selectedIds = ((body['accountIds'] as List?) ?? const [])
          .map((e) => e.toString())
          .toSet();

      if (scope == 'default' || scope == 'all') {
        storage.usersById[user.id] = user.copyWith(defaultConfig: cfg);
      }
      if (scope == 'all') {
        // Override all groups and clear per-account overrides so every account uses this config.
        for (final g in storage.groupsForUser(user.id)) {
          storage.groupsById[g.id] = g.copyWith(clearCustomConfig: true);
        }
        for (final a in storage.accountsForUser(user.id)) {
          storage.accountsById[a.id] = a.copyWith(clearOverrideConfig: true);
        }
      } else if (scope == 'selected' && selectedIds.isNotEmpty) {
        for (final a in storage.accountsForUser(user.id)) {
          if (selectedIds.contains(a.id)) {
            storage.accountsById[a.id] = a.copyWith(overrideConfig: cfg);
          }
        }
      }
      await storage.save();
      return _json(req.response, 200, {'ok': true, 'config': cfg.toJson()});
    }

    // 7. Account Groups (Tier 2 — "Chia nhóm acc ra chăm")
    if (method == 'GET' && path == '/api/groups') {
      final accs = storage.accountsForUser(user.id);
      final runnersById = {
        for (final r in storage.runnersForUser(user.id)) r.id: r,
      };
      final groups = storage.groupsForUser(user.id).map((g) {
        final count = accs.where((a) => a.groupId == g.id).length;
        final enabledCount = accs.where((a) => a.groupId == g.id && a.enabled).length;
        final assignedRunner = g.assignedRunnerId != null
            ? runnersById[g.assignedRunnerId]
            : null;
        return {
          ...g.toJson(),
          'assignedRunnerName': assignedRunner?.name,
          'accountCount': count,
          'enabledCount': enabledCount,
        };
      }).toList();
      return _json(req.response, 200, {'groups': groups});
    }

    if (method == 'POST' && path == '/api/groups') {
      final body = await _readJsonBody(req);
      final name = (body['name'] as String? ?? '').trim();
      if (name.isEmpty) {
        return _json(req.response, 400, {'error': 'Tên nhóm không được để trống.'});
      }
      final rawRunner = (body['assignedRunnerId'] as String?)?.trim();
      final validRunnerId = (rawRunner != null &&
              rawRunner.isNotEmpty &&
              storage.runnersById[rawRunner]?.userId == user.id)
          ? rawRunner
          : null;
      final grp = AccountGroup(
        id: 'grp_${CryptoUtil.randomHex(8)}',
        userId: user.id,
        name: name,
        assignedRunnerId: validRunnerId,
        createdAtMs: DateTime.now().millisecondsSinceEpoch,
      );
      storage.groupsById[grp.id] = grp;
      await storage.save();
      return _json(req.response, 201, {'group': grp.toJson()});
    }

    final grpMatch = RegExp(r'^/api/groups/([^/]+)(?:/(.*))?$').firstMatch(path);
    if (grpMatch != null) {
      final groupId = grpMatch.group(1)!;
      final sub = grpMatch.group(2) ?? '';
      final grp = storage.groupsById[groupId];
      if (grp == null || grp.userId != user.id) {
        return _json(req.response, 404, {'error': 'Không tìm thấy nhóm tài khoản.'});
      }
      if (method == 'PATCH' && sub.isEmpty) {
        final body = await _readJsonBody(req);
        var updated = grp;
        if (body.containsKey('name')) {
          final name = (body['name'] as String? ?? '').trim();
          if (name.isEmpty) {
            return _json(req.response, 400, {'error': 'Tên nhóm không hợp lệ.'});
          }
          updated = updated.copyWith(name: name);
        }
        if (body.containsKey('assignedRunnerId')) {
          final rid = (body['assignedRunnerId'] as String?)?.trim();
          if (rid == null || rid.isEmpty) {
            updated = updated.copyWith(clearAssignedRunner: true);
          } else if (storage.runnersById[rid]?.userId == user.id) {
            updated = updated.copyWith(assignedRunnerId: rid);
          } else {
            return _json(req.response, 400, {'error': 'Máy Runner không hợp lệ.'});
          }
        }
        storage.groupsById[groupId] = updated;
        await storage.save();
        return _json(req.response, 200, {'group': updated.toJson()});
      }
      if (method == 'DELETE' && sub.isEmpty) {
        storage.groupsById.remove(groupId);
        for (final a in storage.accountsForUser(user.id)) {
          if (a.groupId == groupId) {
            storage.accountsById[a.id] = a.copyWith(clearGroupId: true);
          }
        }
        await storage.save();
        return _json(req.response, 200, {'ok': true});
      }
      if (method == 'PUT' && sub == 'config') {
        final body = await _readJsonBody(req);
        if (body['clear'] == true) {
          final updated = grp.copyWith(clearCustomConfig: true);
          storage.groupsById[groupId] = updated;
          await storage.save();
          return _json(req.response, 200, {'group': updated.toJson()});
        }
        final cfg = TaskConfig.fromJson(
          body['config'] is Map ? Map<String, dynamic>.from(body['config'] as Map) : body,
        );
        final updated = grp.copyWith(customConfig: cfg);
        storage.groupsById[groupId] = updated;
        if (body['clearAccountOverrides'] == true) {
          for (final a in storage.accountsForUser(user.id)) {
            if (a.groupId == groupId) {
              storage.accountsById[a.id] = a.copyWith(clearOverrideConfig: true);
            }
          }
        }
        await storage.save();
        return _json(req.response, 200, {'group': updated.toJson()});
      }
      if (method == 'POST' && sub == 'toggle') {
        final body = await _readJsonBody(req);
        final enable = body['enabled'] as bool? ?? true;
        var changed = 0;
        for (final a in storage.accountsForUser(user.id)) {
          if (a.groupId == groupId) {
            storage.accountsById[a.id] = a.copyWith(
              enabled: enable,
              status: enable ? 'idle' : 'disabled',
            );
            changed++;
          }
        }
        await storage.save();
        return _json(req.response, 200, {'ok': true, 'changed': changed});
      }
      if (method == 'POST' && sub == 'run') {
        final body = await _readJsonBody(req);
        final targets = storage
            .accountsForUser(user.id)
            .where((a) => a.groupId == groupId && a.enabled)
            .toList();
        return _dispatchAccountsRun(
          req.response,
          user,
          targets,
          runnerId: body['runnerId'] as String?,
          trigger: 'group:${grp.name}',
        );
      }
    }

    // 8. Game Accounts (CRUD + Bulk Import + Bulk Actions + 3-Tier Resolved View)
    if (method == 'GET' && path == '/api/accounts') {
      final groups = storage.groupMapForUser(user.id);
      final runnersById = {
        for (final r in storage.runnersForUser(user.id)) r.id: r,
      };
      final accounts = storage.accountsForUser(user.id);
      final enriched = accounts.map((a) {
        final resolved = ConfigResolver.resolve(
          account: a,
          groupsById: groups,
          globalDefault: user.defaultConfig,
        );
        final binding = ConfigResolver.resolveAssignedRunner(
          account: a,
          groupsById: groups,
        );
        final boundRunner = binding.runnerId != null
            ? runnersById[binding.runnerId]
            : null;
        return {
          ...a.toJson(),
          'groupName': resolved.groupName,
          'effectiveAssignedRunnerId': binding.runnerId,
          'assignedRunnerSource': binding.source,
          'assignedRunnerName': boundRunner?.name,
          'assignedRunnerOnline': boundRunner?.isOnline() ?? false,
          'configSource': resolved.source,
          'configSourceLabel': resolved.sourceLabel,
          'effectiveConfig': resolved.config.toJson(),
          'runsPerDay': resolved.config.runsPerDay,
          'intervalHours': resolved.config.intervalHours,
        };
      }).toList();
      return _json(req.response, 200, {
        'accounts': enriched,
        'kpi': _computeKpi(accounts, user.maxAccounts),
      });
    }

    if (method == 'POST' && path == '/api/accounts/bulk') {
      final body = await _readJsonBody(req);
      final rawText = body['raw'] as String? ?? '';
      final defaultServer = body['defaultServer'] is num
          ? (body['defaultServer'] as num).toInt()
          : 552;
      final groupId = (body['groupId'] as String?)?.trim();
      final validGroupId =
          (groupId != null && storage.groupsById[groupId]?.userId == user.id)
              ? groupId
              : null;
      final runnerId = (body['assignedRunnerId'] as String?)?.trim();
      final validRunnerId = (runnerId != null &&
              runnerId.isNotEmpty &&
              storage.runnersById[runnerId]?.userId == user.id)
          ? runnerId
          : null;

      final parsed = BulkAccountImporter.parseText(
        rawText,
        defaultServer: defaultServer,
      );
      return _insertParsedAccounts(
        req.response,
        user,
        parsed,
        validGroupId,
        assignedRunnerId: validRunnerId,
      );
    }

    if (method == 'POST' && path == '/api/accounts/import-xlsx') {
      final bytes = await _readRawBytes(req);
      final defaultServer =
          int.tryParse(req.uri.queryParameters['defaultServer'] ?? '') ?? 552;
      final groupId = req.uri.queryParameters['groupId']?.trim();
      final validGroupId =
          (groupId != null && storage.groupsById[groupId]?.userId == user.id)
              ? groupId
              : null;
      final runnerId = req.uri.queryParameters['assignedRunnerId']?.trim();
      final validRunnerId = (runnerId != null &&
              runnerId.isNotEmpty &&
              storage.runnersById[runnerId]?.userId == user.id)
          ? runnerId
          : null;
      final filename = (req.uri.queryParameters['filename'] ?? '').toLowerCase();
      final parsed = filename.endsWith('.csv') || filename.endsWith('.txt')
          ? BulkAccountImporter.parseText(
              utf8.decode(bytes, allowMalformed: true),
              defaultServer: defaultServer,
            )
          : BulkAccountImporter.parseXlsx(bytes, defaultServer: defaultServer);
      return _insertParsedAccounts(
        req.response,
        user,
        parsed,
        validGroupId,
        assignedRunnerId: validRunnerId,
      );
    }

    if (method == 'POST' && path == '/api/accounts/bulk-action') {
      final body = await _readJsonBody(req);
      final action = body['action'] as String? ?? '';
      final ids = ((body['accountIds'] as List?) ?? const [])
          .map((e) => e.toString())
          .toSet();
      final userAccs = storage.accountsForUser(user.id);
      final targets = ids.isEmpty
          ? userAccs
          : userAccs.where((a) => ids.contains(a.id)).toList();

      if (action == 'enable' || action == 'disable') {
        final on = action == 'enable';
        for (final a in targets) {
          storage.accountsById[a.id] = a.copyWith(
            enabled: on,
            status: on ? 'idle' : 'disabled',
          );
        }
        await storage.save();
        return _json(req.response, 200, {'ok': true, 'affected': targets.length});
      }
      if (action == 'run') {
        final runnable = targets.where((a) => a.enabled).toList();
        return _dispatchAccountsRun(
          req.response,
          user,
          runnable,
          runnerId: body['runnerId'] as String?,
          trigger: 'manual_bulk',
        );
      }
      if (action == 'assign_group') {
        final gid = (body['groupId'] as String?)?.trim();
        final valid = (gid != null &&
                gid.isNotEmpty &&
                storage.groupsById[gid]?.userId == user.id)
            ? gid
            : null;
        for (final a in targets) {
          storage.accountsById[a.id] = valid == null
              ? a.copyWith(clearGroupId: true)
              : a.copyWith(groupId: valid);
        }
        await storage.save();
        return _json(req.response, 200, {'ok': true, 'affected': targets.length});
      }
      if (action == 'assign_runner') {
        final rid = ((body['assignedRunnerId'] ?? body['runnerId']) as String?)
            ?.trim();
        final valid = (rid != null &&
                rid.isNotEmpty &&
                storage.runnersById[rid]?.userId == user.id)
            ? rid
            : null;
        if (rid != null && rid.isNotEmpty && valid == null) {
          return _json(req.response, 400, {'error': 'Máy Runner không hợp lệ.'});
        }
        for (final a in targets) {
          storage.accountsById[a.id] = valid == null
              ? a.copyWith(clearAssignedRunner: true)
              : a.copyWith(assignedRunnerId: valid);
        }
        await storage.save();
        return _json(req.response, 200, {'ok': true, 'affected': targets.length});
      }
      return _json(req.response, 400, {'error': 'Thao tác hàng loạt không hợp lệ.'});
    }

    final accMatch = RegExp(r'^/api/accounts/([^/]+)(?:/(.*))?$').firstMatch(path);
    if (accMatch != null) {
      final accId = accMatch.group(1)!;
      final sub = accMatch.group(2) ?? '';
      final acc = storage.accountsById[accId];
      if (acc == null || acc.userId != user.id) {
        return _json(req.response, 404, {'error': 'Không tìm thấy tài khoản.'});
      }
      if (method == 'PATCH' && sub.isEmpty) {
        final body = await _readJsonBody(req);
        var next = acc;
        if (body.containsKey('enabled')) {
          final en = body['enabled'] == true;
          next = next.copyWith(enabled: en, status: en ? 'idle' : 'disabled');
        }
        if (body.containsKey('pinned')) {
          next = next.copyWith(pinned: body['pinned'] == true);
        }
        if (body.containsKey('displayName')) {
          next = next.copyWith(displayName: (body['displayName'] as String? ?? '').trim());
        }
        if (body.containsKey('character')) {
          next = next.copyWith(character: (body['character'] as String? ?? '').trim());
        }
        if (body.containsKey('server') && body['server'] is num) {
          final sv = (body['server'] as num).toInt();
          if (sv > 0) next = next.copyWith(server: sv);
        }
        if (body.containsKey('groupId')) {
          final gid = (body['groupId'] as String?)?.trim();
          if (gid == null || gid.isEmpty) {
            next = next.copyWith(clearGroupId: true);
          } else if (storage.groupsById[gid]?.userId == user.id) {
            next = next.copyWith(groupId: gid);
          }
        }
        if (body.containsKey('assignedRunnerId')) {
          final rid = (body['assignedRunnerId'] as String?)?.trim();
          if (rid == null || rid.isEmpty) {
            next = next.copyWith(clearAssignedRunner: true);
          } else if (storage.runnersById[rid]?.userId == user.id) {
            next = next.copyWith(assignedRunnerId: rid);
          } else {
            return _json(req.response, 400, {'error': 'Máy Runner không hợp lệ.'});
          }
        }
        if (body.containsKey('strictRunnerBinding')) {
          next = next.copyWith(strictRunnerBinding: body['strictRunnerBinding'] == true);
        }
        if (body['clearBlock'] == true) {
          next = next.copyWith(
            clearBlockedUntil: true,
            clearNextRunAt: true,
            status: 'idle',
          );
        }
        storage.accountsById[accId] = next;
        await storage.save();
        return _json(req.response, 200, {'account': next.toJson()});
      }
      if (method == 'DELETE' && sub.isEmpty) {
        storage.accountsById.remove(accId);
        await storage.save();
        return _json(req.response, 200, {'ok': true});
      }
      if (method == 'PUT' && sub == 'config') {
        final body = await _readJsonBody(req);
        final updated = body['clear'] == true
            ? acc.copyWith(clearOverrideConfig: true)
            : acc.copyWith(
                overrideConfig: TaskConfig.fromJson(
                  body['config'] is Map
                      ? Map<String, dynamic>.from(body['config'] as Map)
                      : body,
                ),
              );
        storage.accountsById[accId] = updated;
        await storage.save();
        final resolved = ConfigResolver.resolve(
          account: updated,
          groupsById: storage.groupMapForUser(user.id),
          globalDefault: user.defaultConfig,
        );
        return _json(req.response, 200, {
          'account': updated.toJson(),
          'resolved': resolved.toJson(),
        });
      }
      if (method == 'POST' && sub == 'run') {
        final body = await _readJsonBody(req);
        return _dispatchAccountsRun(
          req.response,
          user,
          [acc],
          runnerId: body['runnerId'] as String?,
          trigger: 'manual_single',
        );
      }
    }

    // 9. Activity & Run Logs
    if (method == 'GET' && path == '/api/logs') {
      final accId = req.uri.queryParameters['account_id'];
      final limit = int.tryParse(req.uri.queryParameters['limit'] ?? '') ?? 100;
      final list = storage.logsForUser(user.id, accountId: accId, limit: limit);
      return _json(req.response, 200, {
        'logs': list.map((l) => l.toJson()).toList(),
      });
    }

    // 10. Kinh Thành Scouting (Dò Kinh Thành + Lịch sử)
    if (method == 'GET' && path == '/api/kinh-thanh/history') {
      final list = storage.searchesForUser(user.id);
      return _json(req.response, 200, {
        'history': list.map((s) => s.toJson()).toList(),
      });
    }

    if (method == 'POST' && path == '/api/kinh-thanh/search') {
      final body = await _readJsonBody(req);
      final query = (body['query'] as String? ?? '').trim();
      if (query.isEmpty) {
        return _json(req.response, 400, {'error': 'Nhập tên nhân vật cần dò trong Kinh Thành.'});
      }
      final baitId = (body['baitAccountId'] as String?)?.trim();
      GameAccount? bait;
      if (baitId != null && baitId.isNotEmpty) {
        final candidate = storage.accountsById[baitId];
        if (candidate == null || candidate.userId != user.id) {
          return _json(req.response, 403, {
            'error': 'Tài khoản mồi không tồn tại hoặc không thuộc quyền sở hữu của bạn.',
          });
        }
        bait = candidate;
      }
      final runner = storage.pickRunnerForUser(
        user.id,
        preferredRunnerId: body['runnerId'] as String?,
      );
      final rec = SeatSearchRecord(
        id: 'kt_${CryptoUtil.randomHex(8)}',
        userId: user.id,
        query: query,
        baitAccount: bait?.username ?? (body['baitAccount'] as String? ?? ''),
        server: bait?.server ?? 0,
        runnerId: runner?.id ?? '',
        status: runner != null ? 'queued' : 'done',
        result: runner != null
            ? 'Đã gửi lệnh dò "$query" tới thiết bị ${runner.name}...'
            : 'Chưa có thiết bị Runner kết nối — hãy ghép Cloud Phone trong tab Thiết bị Runner.',
        timestampMs: DateTime.now().millisecondsSinceEpoch,
      );
      storage.appendSeatSearch(rec);
      String? cmdId;
      if (runner != null) {
        final cmd = storage.enqueueCommand(
          userId: user.id,
          runnerId: runner.id,
          action: 'find_seat',
          payload: {
            'searchId': rec.id,
            'query': query,
            'baitAccount': rec.baitAccount,
            'server': rec.server,
          },
        );
        cmdId = cmd.id;
      }
      await storage.save();
      return _json(req.response, 201, {
        'record': rec.toJson(),
        'commandId': cmdId,
      });
    }

    // 11. Runner / Cloud Phone Device Management
    if (method == 'GET' && path == '/api/runners') {
      final list = storage.runnersForUser(user.id);
      final recentCmds = storage.commands
          .where((c) => c.userId == user.id)
          .toList()
          .reversed
          .take(30)
          .map((c) => c.toJson())
          .toList();
      final lanUrls = <String>[];
      try {
        final ifaces = await NetworkInterface.list(
          type: InternetAddressType.IPv4,
          includeLoopback: false,
        );
        for (final iface in ifaces) {
          for (final addr in iface.addresses) {
            if (!addr.address.startsWith('169.254.')) {
              lanUrls.add('http://${addr.address}:$port');
            }
          }
        }
      } catch (_) {}
      return _json(req.response, 200, {
        'runners': list.map((r) => r.toJson(includeToken: true)).toList(),
        'commands': recentCmds,
        'lanUrls': lanUrls,
        'wsScrcpyBaseUrl': (Platform.environment['TLQLG_WS_SCRCPY_URL'] ?? '').trim(),
      });
    }

    if (method == 'POST' && path == '/api/runners') {
      final body = await _readJsonBody(req);
      final name = (body['name'] as String? ?? '').trim();
      final platform = (body['platform'] as String? ?? 'CloudPhone').trim();
      final rawScrcpy = (body['wsScrcpyUrl'] as String?)?.trim();
      final dev = RunnerDevice(
        id: 'run_${CryptoUtil.randomHex(8)}',
        userId: user.id,
        name: name.isEmpty ? 'Cloud Phone #${storage.runnersForUser(user.id).length + 1}' : name,
        platform: platform.isEmpty ? 'CloudPhone' : platform,
        token: 'tlqlg_run_${CryptoUtil.randomHex(20)}',
        wsScrcpyUrl:
            (rawScrcpy != null && rawScrcpy.isNotEmpty) ? rawScrcpy : null,
        createdAtMs: DateTime.now().millisecondsSinceEpoch,
      );
      storage.runnersById[dev.id] = dev;
      await storage.save();
      return _json(req.response, 201, {
        'runner': dev.toJson(includeToken: true),
      });
    }

    final runMatch = RegExp(r'^/api/runners/([^/]+)(?:/(.*))?$').firstMatch(path);
    if (runMatch != null) {
      final rid = runMatch.group(1)!;
      final sub = runMatch.group(2) ?? '';
      final dev = storage.runnersById[rid];
      if (dev == null || dev.userId != user.id) {
        return _json(req.response, 404, {'error': 'Không tìm thấy thiết bị Runner.'});
      }
      if (method == 'PATCH' && sub.isEmpty) {
        final body = await _readJsonBody(req);
        var updated = dev;
        if (body.containsKey('name')) {
          final n = (body['name'] as String? ?? '').trim();
          if (n.isNotEmpty) updated = updated.copyWith(name: n);
        }
        if (body.containsKey('platform')) {
          final p = (body['platform'] as String? ?? '').trim();
          if (p.isNotEmpty) updated = updated.copyWith(platform: p);
        }
        if (body.containsKey('wsScrcpyUrl')) {
          final s = (body['wsScrcpyUrl'] as String?)?.trim();
          if (s == null || s.isEmpty) {
            updated = updated.copyWith(clearWsScrcpyUrl: true);
          } else {
            updated = updated.copyWith(wsScrcpyUrl: s);
          }
        }
        storage.runnersById[rid] = updated;
        await storage.save();
        return _json(req.response, 200, {
          'runner': updated.toJson(includeToken: true),
        });
      }
      if (method == 'DELETE' && sub.isEmpty) {
        storage.runnersById.remove(rid);
        for (final a in storage.accountsForUser(user.id)) {
          if (a.assignedRunnerId == rid) {
            storage.accountsById[a.id] = a.copyWith(clearAssignedRunner: true);
          }
        }
        for (final g in storage.groupsForUser(user.id)) {
          if (g.assignedRunnerId == rid) {
            storage.groupsById[g.id] = g.copyWith(clearAssignedRunner: true);
          }
        }
        await storage.save();
        return _json(req.response, 200, {'ok': true});
      }
      if (method == 'POST' && sub == 'command') {
        final body = await _readJsonBody(req);
        final action = (body['action'] as String? ?? '').trim();
        if (action.isEmpty) {
          return _json(req.response, 400, {'error': 'Thiếu lệnh action.'});
        }
        final normalizedAction = action == 'pause' ? 'stop' : action;
        final cmd = storage.enqueueCommand(
          userId: user.id,
          runnerId: dev.id,
          action: normalizedAction,
          payload: body['payload'] is Map
              ? Map<String, dynamic>.from(body['payload'] as Map)
              : const {},
        );
        if (normalizedAction == 'stop') {
          scheduler.resetRunningAccountsForStop(
            userId: user.id,
            runnerId: dev.id,
          );
        }
        await storage.save();
        return _json(req.response, 201, {'command': cmd.toJson()});
      }
    }

    // 12. Scheduler manual trigger (admin ticks all users; non-admin strictly scoped to own userId)
    if (method == 'POST' && path == '/api/scheduler/tick') {
      final count = await scheduler.tick(
        onlyUserId: user.isAdmin ? null : user.id,
      );
      return _json(req.response, 200, {'ok': true, 'dispatched': count});
    }

    // 13. Admin Area (Role-gated: admin only!)
    if (path.startsWith('/api/admin/')) {
      if (!user.isAdmin) {
        return _json(req.response, 403, {
          'error': 'Chỉ Quản trị viên mới được phép vào khu vực Quản trị!',
        });
      }
      if (method == 'GET' && path == '/api/admin/backup') {
        return _json(req.response, 200, {
          'users': storage.usersById.values.map((u) => u.toJson(includeSecret: true)).toList(),
          'groups': storage.groupsById.values.map((g) => g.toJson()).toList(),
          'accounts': storage.accountsById.values.map((a) => a.toJson()).toList(),
          'runLogs': storage.runLogs.map((l) => l.toJson()).toList(),
          'seatSearches': storage.seatSearches.map((s) => s.toJson()).toList(),
          'runners': storage.runnersById.values.map((r) => r.toJson(includeToken: true)).toList(),
        });
      }
      if (method == 'POST' && path == '/api/admin/restore') {
        final body = await _readJsonBody(req);
        await storage.restoreFromMap(body, keepSessionToken: token);
        return _json(req.response, 200, {
          'ok': true,
          'users': storage.usersById.length,
          'groups': storage.groupsById.length,
          'accounts': storage.accountsById.length,
          'runners': storage.runnersById.length,
          'runLogs': storage.runLogs.length,
        });
      }
      if (method == 'GET' && path == '/api/admin/users') {
        final list = storage.usersById.values.map((u) {
          final accCount = storage.accountsForUser(u.id).length;
          final runnerCount = storage.runnersForUser(u.id).length;
          return {
            ...u.toJson(),
            'accountCount': accCount,
            'runnerCount': runnerCount,
          };
        }).toList()
          ..sort((a, b) => (a['createdAtMs'] as int).compareTo(b['createdAtMs'] as int));
        return _json(req.response, 200, {
          'users': list,
          'stats': {
            'totalUsers': storage.usersById.length,
            'totalAccounts': storage.accountsById.length,
            'totalRunners': storage.runnersById.length,
            'onlineRunners':
                storage.runnersById.values.where((r) => r.isOnline()).length,
            'totalLogs': storage.runLogs.length,
          },
        });
      }
      final uMatch = RegExp(r'^/api/admin/users/([^/]+)$').firstMatch(path);
      if (method == 'PATCH' && uMatch != null) {
        final targetId = uMatch.group(1)!;
        final target = storage.usersById[targetId];
        if (target == null) {
          return _json(req.response, 404, {'error': 'Không tìm thấy người dùng.'});
        }
        final body = await _readJsonBody(req);
        var next = target;
        if (body.containsKey('role')) {
          final r = body['role'] as String;
          if (r == 'admin' || r == 'user') next = next.copyWith(role: r);
        }
        if (body.containsKey('active')) {
          next = next.copyWith(active: body['active'] == true);
        }
        if (body.containsKey('maxAccounts') && body['maxAccounts'] is num) {
          next = next.copyWith(
            maxAccounts: (body['maxAccounts'] as num).toInt().clamp(1, 5000),
          );
        }
        storage.usersById[targetId] = next;
        await storage.save();
        return _json(req.response, 200, {'user': next.toJson()});
      }
    }

    return _json(req.response, 404, {'error': 'Endpoint không tồn tại: $method $path'});
  }

  /// Runner / Cloud Phone Bridge API (authenticated via X-Runner-Token).
  Future<void> _handleRunnerApi(HttpRequest req, String path) async {
    final token = _runnerToken(req);
    final dev = storage.runnerForToken(token);
    if (dev == null) {
      return _json(req.response, 401, {'error': 'Runner Token không hợp lệ.'});
    }
    final owner = storage.usersById[dev.userId];
    if (owner == null || !owner.active) {
      return _json(req.response, 403, {'error': 'Tài khoản chủ thiết bị đã bị khóa.'});
    }

    final now = DateTime.now().millisecondsSinceEpoch;

    if (req.method == 'POST' && path == '/api/runner/heartbeat') {
      final body = await _readJsonBody(req);
      final incomingName = (body['name'] as String?)?.trim() ?? '';
      final isGenericDefaultName =
          incomingName.isEmpty || incomingName == 'Cloud Phone TLQLG';
      final keepExistingName =
          dev.name.trim().isNotEmpty && isGenericDefaultName;
      final updated = dev.copyWith(
        name: keepExistingName
            ? dev.name
            : (incomingName.isNotEmpty ? incomingName : dev.name),
        status: (body['status'] as String?)?.trim().isNotEmpty == true
            ? (body['status'] as String).trim()
            : dev.status,
        accessibilityEnabled:
            body['accessibilityEnabled'] as bool? ?? dev.accessibilityEnabled,
        activeAccount: body['activeAccount'] as String?,
        clearActiveAccount: body.containsKey('activeAccount') && body['activeAccount'] == null,
        activeTask: body['activeTask'] as String?,
        clearActiveTask: body.containsKey('activeTask') && body['activeTask'] == null,
        progressLines: body['progress'] is List
            ? (body['progress'] as List).map((e) => e.toString()).take(20).toList()
            : dev.progressLines,
        lastSeenMs: now,
      );
      storage.runnersById[dev.id] = updated;
      if (updated.activeAccount == null || updated.activeAccount!.trim().isEmpty) {
        scheduler.recoverStaleState(nowMs: now, onlyUserId: owner.id);
      }
      await storage.save();
      return _json(req.response, 200, {
        'ok': true,
        'runner': updated.toJson(),
        'serverTimeMs': now,
      });
    }

    if ((req.method == 'POST' && path == '/api/runner/poll') ||
        ((req.method == 'GET' || req.method == 'POST') &&
            path == '/api/runner/commands')) {
      // Refresh lastSeen on poll as well.
      storage.runnersById[dev.id] = dev.copyWith(lastSeenMs: now);
      final onlyStopParam =
          (req.uri.queryParameters['onlyStop'] ?? '').trim().toLowerCase();
      final onlyStop = onlyStopParam == '1' || onlyStopParam == 'true';
      final pending = <Map<String, dynamic>>[];
      for (var i = 0; i < storage.commands.length; i++) {
        final cmd = storage.commands[i];
        if (cmd.runnerId == dev.id && cmd.status == 'queued') {
          if (onlyStop && cmd.action != 'stop') {
            continue;
          }
          storage.commands[i] = cmd.copyWith(
            status: 'dispatched',
            dispatchedAtMs: now,
          );
          pending.add(storage.commands[i].toJson());
        }
      }
      await storage.save();
      return _json(req.response, 200, {
        'commands': pending,
        'serverTimeMs': now,
      });
    }

    if (req.method == 'GET' && path == '/api/runner/sync') {
      storage.runnersById[dev.id] = dev.copyWith(lastSeenMs: now);
      final groups = storage.groupMapForUser(owner.id);
      final accounts = storage.accountsForUser(owner.id).where((a) {
        final binding = ConfigResolver.resolveAssignedRunner(
          account: a,
          groupsById: groups,
        );
        if (binding.runnerId != null &&
            binding.runnerId != dev.id &&
            a.strictRunnerBinding) {
          return false;
        }
        return true;
      }).map((a) {
        final resolved = ConfigResolver.resolve(
          account: a,
          groupsById: groups,
          globalDefault: owner.defaultConfig,
        );
        final binding = ConfigResolver.resolveAssignedRunner(
          account: a,
          groupsById: groups,
        );
        return {
          'id': a.id,
          'username': a.username,
          'server': a.server,
          'character': a.character,
          'displayName': a.displayName,
          'groupName': resolved.groupName ?? '',
          'enabled': a.enabled,
          'pinned': a.pinned,
          'assignedRunnerId': binding.runnerId,
          'strictRunnerBinding': a.strictRunnerBinding,
          'configSource': resolved.sourceLabel,
          'config': resolved.config.toJson(),
          'flutterTasks': resolved.config.toFlutterTaskList(),
        };
      }).toList();
      await storage.save();
      return _json(req.response, 200, {
        'runner': dev.toJson(),
        'defaultConfig': owner.defaultConfig.toJson(),
        'groups': storage.groupsForUser(owner.id).map((g) => g.toJson()).toList(),
        'accounts': accounts,
      });
    }

    if (req.method == 'POST' && path == '/api/runner/logs') {
      final body = await _readJsonBody(req);
      final username = (body['username'] as String? ?? '').trim();
      final server = body['server'] is num ? (body['server'] as num).toInt() : 0;
      var accountId = (body['accountId'] as String? ?? '').trim();
      GameAccount? matched = accountId.isNotEmpty ? storage.accountsById[accountId] : null;
      if (matched == null && username.isNotEmpty) {
        for (final a in storage.accountsForUser(owner.id)) {
          if (a.username.toLowerCase() == username.toLowerCase() &&
              (server == 0 || a.server == server)) {
            matched = a;
            accountId = a.id;
            break;
          }
        }
      }

      final steps = ((body['steps'] as List?) ?? const [])
          .whereType<Map>()
          .map((m) => CloudTaskStepLog.fromJson(Map<String, dynamic>.from(m)))
          .toList();
      final status = (body['status'] as String? ?? 'Hoàn tất').trim();
      final log = CloudRunLog(
        id: 'log_${CryptoUtil.randomHex(8)}',
        userId: owner.id,
        accountId: accountId,
        username: matched?.username ?? username,
        server: matched?.server ?? server,
        runnerId: dev.id,
        status: status,
        timestampMs: body['timestampMs'] is num ? (body['timestampMs'] as num).toInt() : now,
        steps: steps,
      );
      storage.appendRunLog(log);

      if (matched != null && matched.userId == owner.id) {
        final groups = storage.groupMapForUser(owner.id);
        final resolved = ConfigResolver.resolve(
          account: matched,
          groupsById: groups,
          globalDefault: owner.defaultConfig,
        );
        final today = ConfigResolver.logicalDayVn();
        final prevRuns = matched.lastRunDayVn == today ? matched.runsToday : 0;
        final statusLower = status.toLowerCase();
        final isDuplicate = statusLower.contains('trùng') ||
            steps.any((s) => s.outcome == 'duplicateLogin');
        final isLoginError = statusLower.contains('lỗi đăng nhập');
        final isPriorityBossRun =
            (body['priorityBoss'] as String? ?? '').trim().isNotEmpty;
        final hasError = !isDuplicate &&
            (statusLower.contains('lỗi') ||
                steps.any(
                  (s) => s.outcome == 'error' || s.outcome == 'uncertain',
                ));
        final waitDur = ConfigResolver.conflictWaitDuration(resolved.config);
        final blockedUntil = isDuplicate ? now + waitDur.inMilliseconds : null;
        final shouldIncrementRuns = !isDuplicate && !isLoginError;

        storage.accountsById[matched.id] = matched.copyWith(
          status: isDuplicate ? 'waiting' : (hasError ? 'error' : 'idle'),
          lastError: hasError ? status : null,
          clearLastError: !hasError,
          runsToday: shouldIncrementRuns ? prevRuns + 1 : prevRuns,
          lastRunDayVn: today,
          lastRunAtMs: now,
          nextRunAtMs: isDuplicate
              ? blockedUntil
              : (isPriorityBossRun
                  ? matched.nextRunAtMs
                  : ConfigResolver.computeNextRunMs(resolved.config, now)),
          blockedUntilMs: blockedUntil,
          clearBlockedUntil: !isDuplicate,
        );
      }

      // Mark dispatched command completed if commandId provided.
      final cmdId = body['commandId'] as String?;
      if (cmdId != null && cmdId.isNotEmpty) {
        for (var i = 0; i < storage.commands.length; i++) {
          if (storage.commands[i].id == cmdId && storage.commands[i].runnerId == dev.id) {
            storage.commands[i] = storage.commands[i].copyWith(status: 'completed');
          }
        }
      }

      storage.runnersById[dev.id] = dev.copyWith(lastSeenMs: now);
      await storage.save();
      return _json(req.response, 201, {'ok': true, 'log': log.toJson()});
    }

    if (req.method == 'POST' && path == '/api/runner/seat-result') {
      final body = await _readJsonBody(req);
      final searchId = (body['searchId'] as String? ?? '').trim();
      final query = (body['query'] as String? ?? '').trim();
      final result = (body['result'] as String? ?? '').trim();
      final status = result.toLowerCase().contains('không tìm thấy') ? 'not_found' : 'done';
      var updated = false;
      for (var i = 0; i < storage.seatSearches.length; i++) {
        if (searchId.isNotEmpty &&
            storage.seatSearches[i].id == searchId &&
            storage.seatSearches[i].userId == owner.id) {
          storage.seatSearches[i] = storage.seatSearches[i].copyWith(
            status: status,
            result: result,
            runnerId: dev.id,
          );
          updated = true;
          break;
        }
      }
      if (!updated && query.isNotEmpty) {
        storage.appendSeatSearch(SeatSearchRecord(
          id: 'kt_${CryptoUtil.randomHex(8)}',
          userId: owner.id,
          query: query,
          runnerId: dev.id,
          status: status,
          result: result,
          timestampMs: now,
        ));
      }
      storage.runnersById[dev.id] = dev.copyWith(lastSeenMs: now);
      await storage.save();
      return _json(req.response, 200, {'ok': true});
    }

    return _json(req.response, 404, {'error': 'Runner endpoint không tồn tại.'});
  }

  /// RemoteTransport API used directly by Flutter `HttpCloudTransport`.
  Future<void> _handleRemoteApi(HttpRequest req, String path) async {
    final token = _runnerToken(req);
    final dev = storage.runnerForToken(token);
    final user = dev != null ? storage.usersById[dev.userId] : storage.userForSession(token);
    if (user == null) {
      return _json(req.response, 401, {'error': 'Token điều khiển từ xa không hợp lệ.'});
    }

    if (req.method == 'GET' && path == '/api/remote/snapshot') {
      final allRunners = storage.runnersForUser(user.id);
      final target = dev ?? storage.pickRunnerForUser(user.id);
      final allAccs = storage.accountsForUser(user.id);
      final allGroups = storage.groupsForUser(user.id);
      final groupsById = {for (final g in allGroups) g.id: g};
      final runnersById = {for (final r in allRunners) r.id: r};

      final runnersJson = allRunners
          .map((r) => {
                'id': r.id,
                'name': r.name,
                'platform': r.platform,
                'online': r.isOnline(),
                'status': r.isOnline() ? r.status : 'Ngoại tuyến',
                'activeAccount': r.activeAccount,
                'activeTask': r.activeTask,
                'accessibilityEnabled': r.accessibilityEnabled,
                'lastSeenMs': r.lastSeenMs,
                'wsScrcpyUrl': r.wsScrcpyUrl,
                'progressLines': r.progressLines,
              })
          .toList();

      final accountsJson = allAccs.map((a) {
        final grp = a.groupId != null ? groupsById[a.groupId] : null;
        final resolved = ConfigResolver.resolve(
          account: a,
          groupsById: groupsById,
          globalDefault: user.defaultConfig,
        );
        final binding = ConfigResolver.resolveAssignedRunner(
          account: a,
          groupsById: groupsById,
        );
        final effectiveRunnerId = binding.runnerId;
        final assignedRunner =
            effectiveRunnerId != null ? runnersById[effectiveRunnerId] : null;
        return {
          'id': a.id,
          'username': a.username,
          'server': a.server,
          'character': a.character,
          'groupId': a.groupId,
          'groupName': grp?.name ?? '',
          'assignedRunnerId': effectiveRunnerId,
          'ownAssignedRunnerId': a.assignedRunnerId,
          'assignedRunnerSource': binding.source,
          'assignedRunnerName': assignedRunner?.name ?? '',
          'enabled': a.enabled,
          'pinned': a.pinned,
          'runsToday': a.runsToday,
          'runsPerDay': resolved.config.runsPerDay,
          'configSource': resolved.sourceLabel,
          'lastRunStatus': a.status,
          'lastRunAtMs': a.lastRunAtMs,
        };
      }).toList();

      final groupsJson = allGroups.map((g) {
        final count = allAccs.where((a) => a.groupId == g.id).length;
        final enabledCount =
            allAccs.where((a) => a.groupId == g.id && a.enabled).length;
        return {
          'id': g.id,
          'name': g.name,
          'assignedRunnerId': g.assignedRunnerId,
          'accountCount': count,
          'enabledCount': enabledCount,
        };
      }).toList();

      final recentLogs = storage.logsForUser(user.id, limit: 15).map((l) {
        return '${l.username} (S${l.server}): ${l.status}';
      }).toList();

      final kpi = {
        'totalAccounts': allAccs.length,
        'enabledAccounts': allAccs.where((a) => a.enabled).length,
        'onlineRunners': allRunners.where((r) => r.isOnline()).length,
        'totalRunners': allRunners.length,
        'maxAccounts': user.maxAccounts,
      };

      if (target == null) {
        return _json(req.response, 200, {
          'deviceId': '',
          'name': 'Chưa có thiết bị Runner',
          'status': 'Chưa ghép nối Cloud Phone',
          'lastSeenMs': 0,
          'progress': recentLogs,
          'runners': runnersJson,
          'accounts': accountsJson,
          'groups': groupsJson,
          'kpi': kpi,
        });
      }
      final lines =
          target.progressLines.isNotEmpty ? target.progressLines : recentLogs;
      return _json(req.response, 200, {
        'deviceId': target.id,
        'name': target.name,
        'status': target.isOnline()
            ? (target.activeTask != null
                ? 'Đang chạy: ${target.activeAccount ?? ''} · ${target.activeTask}'
                : target.status)
            : 'Ngoại tuyến',
        'lastSeenMs': target.lastSeenMs,
        'progress': lines,
        'runners': runnersJson,
        'accounts': accountsJson,
        'groups': groupsJson,
        'kpi': kpi,
      });
    }

    if (req.method == 'POST' && path == '/api/remote/accounts') {
      final body = await _readJsonBody(req);
      final username = (body['username'] as String? ?? '').trim();
      final server = body['server'] is num
          ? (body['server'] as num).toInt()
          : int.tryParse('${body['server'] ?? ''}') ?? 1;
      final character = (body['character'] as String? ?? '').trim();
      var groupId = (body['groupId'] as String?)?.trim();
      final groupName = (body['groupName'] as String? ?? '').trim();
      final rawRunner = (body['assignedRunnerId'] as String?)?.trim();
      if (username.isEmpty) {
        return _json(req.response, 400, {'error': 'Tên tài khoản không được để trống.'});
      }
      if ((groupId == null || groupId.isEmpty) && groupName.isNotEmpty) {
        final existingGrp = storage
            .groupsForUser(user.id)
            .where((g) => g.name.toLowerCase() == groupName.toLowerCase())
            .firstOrNull;
        if (existingGrp != null) {
          groupId = existingGrp.id;
        } else {
          final created = AccountGroup(
            id: 'grp_${CryptoUtil.randomHex(8)}',
            userId: user.id,
            name: groupName,
            createdAtMs: DateTime.now().millisecondsSinceEpoch,
          );
          storage.groupsById[created.id] = created;
          groupId = created.id;
        }
      }
      final validRunnerId = (rawRunner != null &&
              rawRunner.isNotEmpty &&
              storage.runnersById[rawRunner]?.userId == user.id)
          ? rawRunner
          : null;
      return _insertParsedAccounts(
        req.response,
        user,
        [
          ParsedAccountRow(
            username: username,
            server: server > 0 ? server : 1,
            character: character,
            displayName: character.isNotEmpty ? character : username,
          ),
        ],
        (groupId != null && groupId.isNotEmpty) ? groupId : null,
        assignedRunnerId: validRunnerId,
      );
    }

    final remoteAccMatch = RegExp(r'^/api/remote/accounts/([^/]+)$').firstMatch(path);
    if (remoteAccMatch != null) {
      final accId = remoteAccMatch.group(1)!;
      final acc = storage.accountsById[accId];
      if (acc == null || acc.userId != user.id) {
        return _json(req.response, 404, {'error': 'Không tìm thấy tài khoản.'});
      }
      if (req.method == 'PATCH') {
        final body = await _readJsonBody(req);
        final clearRunner = body.containsKey('assignedRunnerId') &&
            (body['assignedRunnerId'] == null ||
                (body['assignedRunnerId'] as String).trim().isEmpty);
        final rawRunner = (body['assignedRunnerId'] as String?)?.trim();
        final validRunnerId = (rawRunner != null &&
                rawRunner.isNotEmpty &&
                storage.runnersById[rawRunner]?.userId == user.id)
            ? rawRunner
            : null;
        storage.accountsById[accId] = acc.copyWith(
          enabled: body['enabled'] is bool ? body['enabled'] as bool : null,
          assignedRunnerId: validRunnerId,
          clearAssignedRunner: clearRunner,
        );
        await storage.save();
        return _json(req.response, 200, {
          'ok': true,
          'account': storage.accountsById[accId]!.toJson(),
        });
      }
      if (req.method == 'DELETE') {
        storage.accountsById.remove(accId);
        await storage.save();
        return _json(req.response, 200, {'ok': true});
      }
    }

    if (req.method == 'POST' && path == '/api/remote/command') {
      final body = await _readJsonBody(req);
      final deviceId = (body['deviceId'] as String? ?? '').trim();
      final action = (body['action'] as String? ?? '').trim();
      final accountId = (body['accountId'] as String? ?? '').trim();

      if (action == 'run_account' && accountId.isNotEmpty) {
        final acc = storage.accountsById[accountId];
        if (acc == null || acc.userId != user.id) {
          return _json(req.response, 404, {'error': 'Không tìm thấy tài khoản để chạy.'});
        }
        final groups = storage.groupMapForUser(user.id);
        final binding = ConfigResolver.resolveAssignedRunner(
          account: acc,
          groupsById: groups,
        );
        final preferredRunner = (deviceId.isNotEmpty &&
                deviceId != 'all' &&
                storage.runnersById[deviceId]?.userId == user.id)
            ? deviceId
            : binding.runnerId;
        return _dispatchAccountsRun(
          req.response,
          user,
          [acc],
          runnerId: preferredRunner,
          trigger: 'remote_app',
        );
      }

      if (deviceId == 'all') {
        final allRunners = storage.runnersForUser(user.id);
        if (allRunners.isEmpty) {
          return _json(req.response, 404, {'error': 'Chưa có thiết bị Runner khả dụng.'});
        }
        if (action == 'start') {
          final enabledAccs =
              storage.accountsForUser(user.id).where((a) => a.enabled).toList();
          return _dispatchAccountsRun(
            req.response,
            user,
            enabledAccs,
            trigger: 'remote_app',
          );
        }
        final normalizedAction = action == 'pause' ? 'stop' : action;
        final cmds = <Map<String, dynamic>>[];
        for (final r in allRunners) {
          final cmd = storage.enqueueCommand(
            userId: user.id,
            runnerId: r.id,
            action: normalizedAction,
            payload: const {'trigger': 'remote_app'},
          );
          cmds.add(cmd.toJson());
        }
        if (normalizedAction == 'stop') {
          scheduler.resetRunningAccountsForStop(userId: user.id);
        }
        await storage.save();
        return _json(req.response, 200, {'ok': true, 'commands': cmds});
      }

      final target = (deviceId.isNotEmpty && storage.runnersById[deviceId]?.userId == user.id)
          ? storage.runnersById[deviceId]
          : (dev ?? storage.pickRunnerForUser(user.id));
      if (target == null) {
        return _json(req.response, 404, {'error': 'Không có thiết bị Runner khả dụng.'});
      }

      if (action == 'start') {
        final groups = storage.groupMapForUser(user.id);
        final enabledAccs = storage.accountsForUser(user.id).where((a) {
          if (!a.enabled) return false;
          final binding = ConfigResolver.resolveAssignedRunner(
            account: a,
            groupsById: groups,
          );
          if (binding.runnerId != null &&
              binding.runnerId != target.id &&
              a.strictRunnerBinding) {
            return false;
          }
          return true;
        }).toList();
        return _dispatchAccountsRun(
          req.response,
          user,
          enabledAccs,
          runnerId: target.id,
          trigger: 'remote_app',
        );
      }
      final normalizedAction = action == 'pause' ? 'stop' : action;
      final cmd = storage.enqueueCommand(
        userId: user.id,
        runnerId: target.id,
        action: normalizedAction,
        payload: const {'trigger': 'remote_app'},
      );
      if (normalizedAction == 'stop') {
        scheduler.resetRunningAccountsForStop(
          userId: user.id,
          runnerId: target.id,
        );
      }
      await storage.save();
      return _json(req.response, 200, {'ok': true, 'command': cmd.toJson()});
    }

    return _json(req.response, 404, {'error': 'Remote endpoint không tồn tại.'});
  }

  Future<void> _insertParsedAccounts(
    HttpResponse res,
    CloudUser user,
    List<ParsedAccountRow> parsed,
    String? groupId, {
    String? assignedRunnerId,
  }) async {
    final existing = storage.accountsForUser(user.id);
    final remainingQuota = user.maxAccounts - existing.length;
    var added = 0;
    var skipped = 0;
    final now = DateTime.now().millisecondsSinceEpoch;
    final today = ConfigResolver.logicalDayVn();

    for (final row in parsed) {
      if (added >= remainingQuota) {
        skipped++;
        continue;
      }
      final dup = existing.any(
        (a) =>
            a.username.toLowerCase() == row.username.toLowerCase() &&
            a.server == row.server,
      );
      if (dup) {
        skipped++;
        continue;
      }
      final acc = GameAccount(
        id: 'acc_${CryptoUtil.randomHex(8)}',
        userId: user.id,
        username: row.username,
        server: row.server,
        character: row.character,
        displayName: row.displayName,
        groupId: groupId,
        assignedRunnerId: assignedRunnerId,
        enabled: true,
        status: 'idle',
        lastRunDayVn: today,
        createdAtMs: now + added,
      );
      storage.accountsById[acc.id] = acc;
      existing.add(acc);
      added++;
    }
    await storage.save();
    return _json(res, 201, {
      'ok': true,
      'added': added,
      'skipped': skipped,
      'totalParsed': parsed.length,
    });
  }

  Future<void> _dispatchAccountsRun(
    HttpResponse res,
    CloudUser user,
    List<GameAccount> targets, {
    String? runnerId,
    required String trigger,
  }) async {
    if (targets.isEmpty) {
      return _json(res, 400, {'error': 'Không có tài khoản nào đang bật để chạy.'});
    }
    final allRunners = storage.runnersForUser(user.id);
    if (allRunners.isEmpty) {
      return _json(res, 400, {
        'error': 'Chưa có thiết bị Runner / Cloud Phone nào. Hãy tạo token và kết nối thiết bị trong tab Thiết bị Runner.',
      });
    }
    final preferred = (runnerId != null && runnerId.isNotEmpty)
        ? allRunners.where((r) => r.id == runnerId).toList()
        : const <RunnerDevice>[];
    final onlineRunners = allRunners.where((r) => r.isOnline()).toList();
    final onlineRunnerIds = {for (final r in onlineRunners) r.id};
    final targetRunners = preferred.isNotEmpty
        ? preferred
        : (onlineRunners.isNotEmpty ? onlineRunners : [allRunners.first]);

    final groups = storage.groupMapForUser(user.id);
    final now = DateTime.now().millisecondsSinceEpoch;
    final buckets = <String, List<Map<String, dynamic>>>{
      for (final r in targetRunners) r.id: <Map<String, dynamic>>[],
    };
    var queuedCount = 0;
    var skippedOfflineRunner = 0;
    var autoIdx = 0;

    for (final acc in targets) {
      final resolved = ConfigResolver.resolve(
        account: acc,
        groupsById: groups,
        globalDefault: user.defaultConfig,
      );
      final binding = ConfigResolver.resolveAssignedRunner(
        account: acc,
        groupsById: groups,
      );
      final assigned = binding.runnerId;
      String? targetRunnerId;
      if (assigned != null) {
        if (acc.strictRunnerBinding) {
          // Strict runner binding: NEVER fall back to an offline runner or a different container.
          if (buckets.containsKey(assigned) && onlineRunnerIds.contains(assigned)) {
            targetRunnerId = assigned;
          } else {
            skippedOfflineRunner++;
            continue;
          }
        } else if (buckets.containsKey(assigned) && onlineRunnerIds.contains(assigned)) {
          targetRunnerId = assigned;
        }
      }
      if (targetRunnerId == null) {
        final onlineTargets =
            targetRunners.where((r) => onlineRunnerIds.contains(r.id)).toList();
        if (onlineTargets.isNotEmpty) {
          targetRunnerId = onlineTargets[autoIdx++ % onlineTargets.length].id;
        } else {
          targetRunnerId = targetRunners[autoIdx++ % targetRunners.length].id;
        }
      }

      buckets[targetRunnerId]!.add({
        'accountId': acc.id,
        'username': acc.username,
        'server': acc.server,
        'character': acc.character,
        'configSource': resolved.sourceLabel,
        'config': resolved.config.toJson(),
        'flutterTasks': resolved.config.toFlutterTaskList(),
      });
      storage.accountsById[acc.id] = acc.copyWith(
        status: 'running',
        nextRunAtMs: ConfigResolver.computeNextRunMs(resolved.config, now),
      );
      queuedCount++;
    }

    if (queuedCount == 0 && skippedOfflineRunner > 0) {
      return _json(res, 409, {
        'error':
            'Máy Runner phụ trách của các tài khoản này đang ngoại tuyến (strictRunnerBinding). Hãy bật lại đúng máy Runner hoặc chuyển sang chế độ Tự động.',
        'skippedOfflineRunner': skippedOfflineRunner,
      });
    }

    final commandIds = <String>[];
    for (final entry in buckets.entries) {
      if (entry.value.isEmpty) continue;
      final cmd = storage.enqueueCommand(
        userId: user.id,
        runnerId: entry.key,
        action: 'run_accounts',
        payload: {
          'trigger': trigger,
          'accounts': entry.value,
        },
      );
      commandIds.add(cmd.id);
    }
    await storage.save();
    final runnerNames = targetRunners
        .where((r) => (buckets[r.id]?.isNotEmpty ?? false))
        .map((r) => r.name)
        .join(', ');
    return _json(res, 200, {
      'ok': true,
      'queuedAccounts': queuedCount,
      'skippedOfflineRunner': skippedOfflineRunner,
      'runnersUsed': commandIds.length,
      'runnerName': runnerNames,
      'runnerOnline': onlineRunners.isNotEmpty,
      'commandId': commandIds.isNotEmpty ? commandIds.first : '',
      'commandIds': commandIds,
    });
  }

  Map<String, dynamic> _computeKpi(List<GameAccount> accounts, int maxAccounts) {
    final total = accounts.length;
    final enabled = accounts.where((a) => a.enabled).length;
    final running = accounts.where((a) => a.status == 'running').length;
    final errors = accounts.where((a) => a.status == 'error').length;
    return {
      'total': total,
      'maxAccounts': maxAccounts,
      'enabled': enabled,
      'running': running,
      'errors': errors,
    };
  }

  Future<void> _serveStatic(HttpRequest req, String path) async {
    final safePath = path == '/' ? '/index.html' : path;
    if (safePath.contains('..')) {
      req.response.statusCode = HttpStatus.forbidden;
      await req.response.close();
      return;
    }
    final file = File('$webRoot$safePath');
    final target = await file.exists() ? file : File('$webRoot/index.html');
    if (!await target.exists()) {
      req.response.statusCode = HttpStatus.notFound;
      req.response.write('Web Dashboard assets not found at $webRoot');
      await req.response.close();
      return;
    }
    final ext = target.path.split('.').last.toLowerCase();
    req.response.headers.contentType = switch (ext) {
      'html' => ContentType.html,
      'css' => ContentType('text', 'css', charset: 'utf-8'),
      'js' => ContentType('application', 'javascript', charset: 'utf-8'),
      'json' => ContentType.json,
      'svg' => ContentType('image', 'svg+xml'),
      'png' => ContentType('image', 'png'),
      _ => ContentType.binary,
    };
    await target.openRead().pipe(req.response);
  }
}

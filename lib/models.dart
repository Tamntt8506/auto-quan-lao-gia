/// Core data models for TLQLG Cloud Server (multi-user, 3-tier config, scheduler, logs, runners).

class CloudSession {
  final String userId;
  final int createdAtMs;
  final int expiresAtMs;

  static const int defaultTtlMs = 30 * 24 * 3600 * 1000; // 30 days

  const CloudSession({
    required this.userId,
    required this.createdAtMs,
    required this.expiresAtMs,
  });

  bool isExpired([int? nowMs]) {
    final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    return expiresAtMs > 0 && now >= expiresAtMs;
  }

  Map<String, dynamic> toJson() => {
    'userId': userId,
    'createdAtMs': createdAtMs,
    'expiresAtMs': expiresAtMs,
  };

  factory CloudSession.fromDynamic(Object? raw, {int? nowMs}) {
    final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    if (raw is String) {
      return CloudSession(
        userId: raw,
        createdAtMs: now,
        expiresAtMs: now + defaultTtlMs,
      );
    }
    if (raw is Map) {
      final m = Map<String, dynamic>.from(raw);
      final created = m['createdAtMs'] is num
          ? (m['createdAtMs'] as num).toInt()
          : now;
      final expires = m['expiresAtMs'] is num
          ? (m['expiresAtMs'] as num).toInt()
          : created + defaultTtlMs;
      return CloudSession(
        userId: m['userId'] as String? ?? '',
        createdAtMs: created,
        expiresAtMs: expires,
      );
    }
    return CloudSession(userId: '', createdAtMs: now, expiresAtMs: 0);
  }
}

class CloudUser {
  final String id;
  final String email;
  final String displayName;
  final String passwordHash;
  final String role; // 'admin' | 'user'
  final bool active;
  final int maxAccounts;
  final int createdAtMs;
  final TaskConfig defaultConfig;

  const CloudUser({
    required this.id,
    required this.email,
    required this.displayName,
    required this.passwordHash,
    this.role = 'user',
    this.active = true,
    this.maxAccounts = 100,
    required this.createdAtMs,
    this.defaultConfig = const TaskConfig(),
  });

  bool get isAdmin => role == 'admin';

  CloudUser copyWith({
    String? email,
    String? displayName,
    String? passwordHash,
    String? role,
    bool? active,
    int? maxAccounts,
    TaskConfig? defaultConfig,
  }) => CloudUser(
    id: id,
    email: email ?? this.email,
    displayName: displayName ?? this.displayName,
    passwordHash: passwordHash ?? this.passwordHash,
    role: role ?? this.role,
    active: active ?? this.active,
    maxAccounts: maxAccounts ?? this.maxAccounts,
    createdAtMs: createdAtMs,
    defaultConfig: defaultConfig ?? this.defaultConfig,
  );

  Map<String, dynamic> toJson({bool includeSecret = false}) => {
    'id': id,
    'email': email,
    'displayName': displayName,
    if (includeSecret) 'passwordHash': passwordHash,
    'role': role,
    'active': active,
    'maxAccounts': maxAccounts,
    'createdAtMs': createdAtMs,
    'defaultConfig': defaultConfig.toJson(),
  };

  factory CloudUser.fromJson(Map<String, dynamic> json) => CloudUser(
    id: json['id'] as String,
    email: (json['email'] as String).trim().toLowerCase(),
    displayName: json['displayName'] as String? ?? 'Người dùng',
    passwordHash: json['passwordHash'] as String? ?? '',
    role: json['role'] as String? ?? 'user',
    active: json['active'] as bool? ?? true,
    maxAccounts: json['maxAccounts'] as int? ?? 100,
    createdAtMs: json['createdAtMs'] as int? ?? 0,
    defaultConfig: TaskConfig.fromJson(
      json['defaultConfig'] is Map
          ? Map<String, dynamic>.from(json['defaultConfig'] as Map)
          : null,
    ),
  );
}

class AccountGroup {
  final String id;
  final String userId;
  final String name;
  final String? assignedRunnerId;
  final TaskConfig? customConfig;
  final int createdAtMs;

  const AccountGroup({
    required this.id,
    required this.userId,
    required this.name,
    this.assignedRunnerId,
    this.customConfig,
    required this.createdAtMs,
  });

  bool get hasCustomConfig => customConfig != null;

  AccountGroup copyWith({
    String? name,
    String? assignedRunnerId,
    bool clearAssignedRunner = false,
    TaskConfig? customConfig,
    bool clearCustomConfig = false,
  }) => AccountGroup(
    id: id,
    userId: userId,
    name: name ?? this.name,
    assignedRunnerId: clearAssignedRunner
        ? null
        : (assignedRunnerId ?? this.assignedRunnerId),
    customConfig: clearCustomConfig ? null : (customConfig ?? this.customConfig),
    createdAtMs: createdAtMs,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'userId': userId,
    'name': name,
    'assignedRunnerId': assignedRunnerId,
    'hasCustomConfig': hasCustomConfig,
    'customConfig': customConfig?.toJson(),
    'createdAtMs': createdAtMs,
  };

  factory AccountGroup.fromJson(Map<String, dynamic> json) {
    final rawRunner = (json['assignedRunnerId'] as String?)?.trim();
    return AccountGroup(
      id: json['id'] as String,
      userId: json['userId'] as String,
      name: json['name'] as String,
      assignedRunnerId:
          (rawRunner != null && rawRunner.isNotEmpty) ? rawRunner : null,
      customConfig: json['customConfig'] is Map
          ? TaskConfig.fromJson(
              Map<String, dynamic>.from(json['customConfig'] as Map),
            )
          : null,
      createdAtMs: json['createdAtMs'] as int? ?? 0,
    );
  }
}

class GameAccount {
  final String id;
  final String userId;
  final String username;
  final int server;
  final String character;
  final String displayName;
  final String? groupId;
  final bool enabled;
  final bool pinned;
  final String status; // 'idle' | 'running' | 'error' | 'waiting' | 'disabled'
  final String? lastError;
  final int runsToday;
  final String lastRunDayVn; // YYYY-MM-DD (reset 00:06 VN)
  final int? lastRunAtMs;
  final int? nextRunAtMs;
  final int? blockedUntilMs;
  final String? assignedRunnerId;
  final bool strictRunnerBinding;
  final TaskConfig? overrideConfig;
  final int createdAtMs;

  const GameAccount({
    required this.id,
    required this.userId,
    required this.username,
    required this.server,
    this.character = '',
    this.displayName = '',
    this.groupId,
    this.enabled = true,
    this.pinned = false,
    this.status = 'idle',
    this.lastError,
    this.runsToday = 0,
    this.lastRunDayVn = '',
    this.lastRunAtMs,
    this.nextRunAtMs,
    this.blockedUntilMs,
    this.assignedRunnerId,
    this.strictRunnerBinding = true,
    this.overrideConfig,
    required this.createdAtMs,
  });

  String get serverCode => 'VNM-S$server';
  bool get hasOverrideConfig => overrideConfig != null;

  GameAccount copyWith({
    String? username,
    int? server,
    String? character,
    String? displayName,
    String? groupId,
    bool clearGroupId = false,
    bool? enabled,
    bool? pinned,
    String? status,
    String? lastError,
    bool clearLastError = false,
    int? runsToday,
    String? lastRunDayVn,
    int? lastRunAtMs,
    int? nextRunAtMs,
    bool clearNextRunAt = false,
    int? blockedUntilMs,
    bool clearBlockedUntil = false,
    String? assignedRunnerId,
    bool clearAssignedRunner = false,
    bool? strictRunnerBinding,
    TaskConfig? overrideConfig,
    bool clearOverrideConfig = false,
  }) => GameAccount(
    id: id,
    userId: userId,
    username: username ?? this.username,
    server: server ?? this.server,
    character: character ?? this.character,
    displayName: displayName ?? this.displayName,
    groupId: clearGroupId ? null : (groupId ?? this.groupId),
    enabled: enabled ?? this.enabled,
    pinned: pinned ?? this.pinned,
    status: status ?? this.status,
    lastError: clearLastError ? null : (lastError ?? this.lastError),
    runsToday: runsToday ?? this.runsToday,
    lastRunDayVn: lastRunDayVn ?? this.lastRunDayVn,
    lastRunAtMs: lastRunAtMs ?? this.lastRunAtMs,
    nextRunAtMs: clearNextRunAt ? null : (nextRunAtMs ?? this.nextRunAtMs),
    blockedUntilMs:
        clearBlockedUntil ? null : (blockedUntilMs ?? this.blockedUntilMs),
    assignedRunnerId: clearAssignedRunner
        ? null
        : (assignedRunnerId ?? this.assignedRunnerId),
    strictRunnerBinding: strictRunnerBinding ?? this.strictRunnerBinding,
    overrideConfig: clearOverrideConfig
        ? null
        : (overrideConfig ?? this.overrideConfig),
    createdAtMs: createdAtMs,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'userId': userId,
    'username': username,
    'server': server,
    'serverCode': serverCode,
    'character': character,
    'displayName': displayName,
    'groupId': groupId,
    'enabled': enabled,
    'pinned': pinned,
    'status': status,
    'lastError': lastError,
    'runsToday': runsToday,
    'lastRunDayVn': lastRunDayVn,
    'lastRunAtMs': lastRunAtMs,
    'nextRunAtMs': nextRunAtMs,
    'blockedUntilMs': blockedUntilMs,
    'assignedRunnerId': assignedRunnerId,
    'strictRunnerBinding': strictRunnerBinding,
    'hasOverrideConfig': hasOverrideConfig,
    'overrideConfig': overrideConfig?.toJson(),
    'createdAtMs': createdAtMs,
  };

  factory GameAccount.fromJson(Map<String, dynamic> json) {
    final rawRunner = (json['assignedRunnerId'] as String?)?.trim();
    return GameAccount(
      id: json['id'] as String,
      userId: json['userId'] as String,
      username: json['username'] as String,
      server: json['server'] as int,
      character: json['character'] as String? ?? '',
      displayName: json['displayName'] as String? ?? '',
      groupId: json['groupId'] as String?,
      enabled: json['enabled'] as bool? ?? true,
      pinned: json['pinned'] as bool? ?? false,
      status: json['status'] as String? ?? 'idle',
      lastError: json['lastError'] as String?,
      runsToday: json['runsToday'] as int? ?? 0,
      lastRunDayVn: json['lastRunDayVn'] as String? ?? '',
      lastRunAtMs: json['lastRunAtMs'] as int?,
      nextRunAtMs: json['nextRunAtMs'] as int?,
      blockedUntilMs: json['blockedUntilMs'] as int?,
      assignedRunnerId:
          (rawRunner != null && rawRunner.isNotEmpty) ? rawRunner : null,
      strictRunnerBinding: json['strictRunnerBinding'] as bool? ?? true,
      overrideConfig: json['overrideConfig'] is Map
          ? TaskConfig.fromJson(
              Map<String, dynamic>.from(json['overrideConfig'] as Map),
            )
          : null,
      createdAtMs: json['createdAtMs'] as int? ?? 0,
    );
  }
}

/// Complete 5-tab automation configuration modeled after QLG Auto Cloud.
/// All KNB-spending tasks default to false for account safety.
class TaskConfig {
  // Tab 1: Phủ Trạch & Sử Tiết
  final bool phuTrach;
  final bool tangCapMonKhach;
  final int suGiaChoice; // 2 = Chính Tích, 1 = Tài Nguyên
  final bool hoaAn;
  final bool hoangCung;
  final bool hongNhan;
  final bool nuoiCon;
  final bool thuVien;
  final String thuVienRetainerIds;
  final bool luuDay;
  final bool tranThu;
  final bool duyenTanPhong;
  final bool trungThuQuanPhu;
  final bool tuNgoiPhu;
  final int phuLevel; // 1..4
  final int phuStartRow;
  final bool tuNgoiVien;
  final List<String> vienPriority; // ['phu', 'quan', 'thuong', 'thu']
  final bool vienQuan;
  final int vienQuanLevel; // 1..6
  final bool vienThu;
  final int vienThuLevel; // 1..6
  final bool vienThuong;
  final int vienThuongLevel; // 1..6
  final int vienStartRow;
  final int retainersPerSeat; // 1..5
  final int maxScanPages;

  // Tab 2: Bản Đồ & Đạo Cụ
  final bool thamHoi;
  final bool nhaLao;
  final String prisonMode; // every_day_full | every_two_days_full | cycle_5_then_full | cycle_7_then_full
  final bool bangXepHang;
  final bool nganHieu;
  final bool binhKho;
  final bool tangKinhCac;
  final bool phuDaoTangKinhCac;
  final bool trieuHoi;
  final bool noiCac;
  final bool thaoPhat;
  final int thaoPhatStages;
  final bool thongThuong;
  final int thongThuongStages;
  final bool vuotAi;
  final bool ghepThuKhieuChienFree;
  final bool ghepThuMoiChienFree;
  final bool ghepThuDienVoKnb; // KNB - default OFF
  final bool ghepThuTruyNaKnb; // KNB - default OFF
  final bool muaTuiThomThanMatKnb; // KNB - default OFF
  final bool muaTuiThomMiLucKnb; // KNB - default OFF
  final int muaTuiThomKnbLimit;

  // Tab 3: Liên Minh
  final String lmBuildMode; // off | knb_10 | knb_50 | knb_200 | item_400 | item_1200
  final int lmCarTier; // 0 = off, 1..3
  final bool lmCarFallbackLower;
  final bool lmBossMain;
  final bool lmBossElite;
  final bool lmQuickTutor;
  final bool lmClaimRecharge;
  final bool lmClaimTranhBa;
  final Map<String, int> lmShopItems;

  // Tab 4: Phụ Bản & Sự Kiện
  final bool nhaMon;
  final bool dienVoDuong;
  final int bossRetainerLimit;
  final String bossMongCoMode; // off | cycle | priority (12h-14h daily)
  final String bossCatNhiDanMode; // off | cycle | priority (20h-21h Mon-Fri)
  final String bossTamPhienMode; // off | cycle | priority (20h-21h Sat-Sun)
  final List<int> tranhDoatZones; // [1..4]
  final bool phuongVuClaim;
  final bool hdPhucLoiBuySilver;
  final bool hdPhucLoiBuyKnb; // KNB - default OFF
  final bool hdPhucLoiAutoPlay;
  final bool cuuTuClaimAll;
  final bool cuuTuClaimFlag;
  final bool cuuTuThiLuyen;
  final String cuuTuCoord;
  final bool nhatKyDuongThien;
  final int? nhatKyHallLevel; // null = auto, 1..9
  final String nhatKyRetainerOrder; // weak_to_strong | strong_to_weak
  final String nhatKyHallOrder; // weak_to_strong | strong_to_weak
  final String nhatKyDesignatedRetainer;

  // Tab 5: Thưởng, Lịch chạy & Trùng login
  final bool homThu;
  final bool phucLoi;
  final bool chienLenh;
  final bool thuongHanGio;
  final bool thuongHdServer;
  final bool thanhTuu;
  final bool nvNgay;
  final bool hdLienServer;
  final int runsPerDay; // 1..100, default 10 (2.4h/cycle)
  final String loginConflictMode; // yield_player | compete
  final int conflictWaitSeconds; // default 300s (5m)

  const TaskConfig({
    this.phuTrach = true,
    this.tangCapMonKhach = false,
    this.suGiaChoice = 2,
    this.hoaAn = true,
    this.hoangCung = true,
    this.hongNhan = true,
    this.nuoiCon = true,
    this.thuVien = true,
    this.thuVienRetainerIds = '',
    this.luuDay = true,
    this.tranThu = true,
    this.duyenTanPhong = false,
    this.trungThuQuanPhu = false,
    this.tuNgoiPhu = false,
    this.phuLevel = 4,
    this.phuStartRow = 0,
    this.tuNgoiVien = false,
    this.vienPriority = const ['phu', 'quan', 'thuong', 'thu'],
    this.vienQuan = false,
    this.vienQuanLevel = 6,
    this.vienThu = false,
    this.vienThuLevel = 6,
    this.vienThuong = true,
    this.vienThuongLevel = 6,
    this.vienStartRow = 0,
    this.retainersPerSeat = 1,
    this.maxScanPages = 12,
    this.thamHoi = true,
    this.nhaLao = true,
    this.prisonMode = 'every_day_full',
    this.bangXepHang = true,
    this.nganHieu = false,
    this.binhKho = true,
    this.tangKinhCac = true,
    this.phuDaoTangKinhCac = false,
    this.trieuHoi = false,
    this.noiCac = false,
    this.thaoPhat = true,
    this.thaoPhatStages = 10,
    this.thongThuong = true,
    this.thongThuongStages = 10,
    this.vuotAi = false,
    this.ghepThuKhieuChienFree = true,
    this.ghepThuMoiChienFree = true,
    this.ghepThuDienVoKnb = false,
    this.ghepThuTruyNaKnb = false,
    this.muaTuiThomThanMatKnb = false,
    this.muaTuiThomMiLucKnb = false,
    this.muaTuiThomKnbLimit = 0,
    this.lmBuildMode = 'off',
    this.lmCarTier = 0,
    this.lmCarFallbackLower = true,
    this.lmBossMain = false,
    this.lmBossElite = false,
    this.lmQuickTutor = false,
    this.lmClaimRecharge = false,
    this.lmClaimTranhBa = false,
    this.lmShopItems = const {},
    this.nhaMon = false,
    this.dienVoDuong = false,
    this.bossRetainerLimit = 0,
    this.bossMongCoMode = 'priority',
    this.bossCatNhiDanMode = 'priority',
    this.bossTamPhienMode = 'priority',
    this.tranhDoatZones = const [],
    this.phuongVuClaim = false,
    this.hdPhucLoiBuySilver = false,
    this.hdPhucLoiBuyKnb = false,
    this.hdPhucLoiAutoPlay = false,
    this.cuuTuClaimAll = false,
    this.cuuTuClaimFlag = false,
    this.cuuTuThiLuyen = false,
    this.cuuTuCoord = '',
    this.nhatKyDuongThien = false,
    this.nhatKyHallLevel,
    this.nhatKyRetainerOrder = 'weak_to_strong',
    this.nhatKyHallOrder = 'weak_to_strong',
    this.nhatKyDesignatedRetainer = '',
    this.homThu = true,
    this.phucLoi = true,
    this.chienLenh = false,
    this.thuongHanGio = false,
    this.thuongHdServer = false,
    this.thanhTuu = false,
    this.nvNgay = true,
    this.hdLienServer = false,
    this.runsPerDay = 10,
    this.loginConflictMode = 'yield_player',
    this.conflictWaitSeconds = 300,
  });

  double get intervalHours => runsPerDay <= 0 ? 24.0 : 24.0 / runsPerDay;

  /// Maps cloud task toggles to the exact 30 task names supported by the Flutter TLQLG executor.
  List<String> toFlutterTaskList() {
    final out = <String>[];
    if (phuTrach || hoaAn || hongNhan || nuoiCon) out.add('Phủ trạch');
    if (tangCapMonKhach) out.add('Tăng cấp môn khách');
    if (thuVien) out.add('Thư viện');
    if (binhKho) out.add('Binh khố');
    if (hoangCung) out.add('Hoàng cung');
    if (noiCac) out.add('Xử lý nội các');
    if (thaoPhat) out.add('Thảo phạt');
    if (luuDay) out.add('Lưu đày');
    if (thongThuong) out.add('Thông thương');
    if (vuotAi) out.add('Vượt ải');
    if (tangKinhCac) out.add('Tàng Kinh Các');
    if (thamHoi) out.add('Thăm hỏi');
    if (bangXepHang) out.add('Bảng xếp hạng');
    if (nhaLao) out.add('Nhà lao');
    if (nganHieu) out.add('Ngân hiệu');
    if (ghepThuKhieuChienFree || ghepThuMoiChienFree) {
      out.add('Ghép thư miễn phí');
    }
    if (homThu) out.add('Hòm thư');
    if (phucLoi || chienLenh) out.add('Phúc lợi');
    if (nvNgay || thanhTuu) out.add('NV Ngày & Thành tựu');
    if (thuongHanGio || thuongHdServer || hdLienServer) {
      out.add('Thưởng sự kiện');
    }
    if (trungThuQuanPhu) out.add('Trưng thu quan phủ');
    if (tuNgoiPhu) out.add('Tự ngồi phủ');
    if (tuNgoiVien) out.add('Tự ngồi quan/thư/thương');
    if (lmBuildMode != 'off' ||
        lmBossMain ||
        lmBossElite ||
        lmQuickTutor ||
        lmClaimRecharge ||
        lmClaimTranhBa) {
      out.add('Liên minh');
    }
    if (nhaMon) out.add('Nha môn');
    if (dienVoDuong) out.add('Diễn võ');
    if (tranhDoatZones.isNotEmpty) out.add('Mỏ tài nguyên');
    if (bossMongCoMode != 'off') out.add('Boss Mông Cổ (12h-14h)');
    if (bossCatNhiDanMode != 'off' || bossTamPhienMode != 'off') {
      out.add('Boss Cát Nhĩ Đan (20h-21h)');
    }
    if (nhatKyDuongThien) out.add('Nhất kỵ đương thiên');
    return out;
  }

  Map<String, dynamic> toJson() => {
    'phuTrach': phuTrach,
    'tangCapMonKhach': tangCapMonKhach,
    'suGiaChoice': suGiaChoice,
    'hoaAn': hoaAn,
    'hoangCung': hoangCung,
    'hongNhan': hongNhan,
    'nuoiCon': nuoiCon,
    'thuVien': thuVien,
    'thuVienRetainerIds': thuVienRetainerIds,
    'luuDay': luuDay,
    'tranThu': tranThu,
    'duyenTanPhong': duyenTanPhong,
    'trungThuQuanPhu': trungThuQuanPhu,
    'tuNgoiPhu': tuNgoiPhu,
    'phuLevel': phuLevel,
    'phuStartRow': phuStartRow,
    'tuNgoiVien': tuNgoiVien,
    'vienPriority': vienPriority,
    'vienQuan': vienQuan,
    'vienQuanLevel': vienQuanLevel,
    'vienThu': vienThu,
    'vienThuLevel': vienThuLevel,
    'vienThuong': vienThuong,
    'vienThuongLevel': vienThuongLevel,
    'vienStartRow': vienStartRow,
    'retainersPerSeat': retainersPerSeat,
    'maxScanPages': maxScanPages,
    'thamHoi': thamHoi,
    'nhaLao': nhaLao,
    'prisonMode': prisonMode,
    'bangXepHang': bangXepHang,
    'nganHieu': nganHieu,
    'binhKho': binhKho,
    'tangKinhCac': tangKinhCac,
    'phuDaoTangKinhCac': phuDaoTangKinhCac,
    'trieuHoi': trieuHoi,
    'noiCac': noiCac,
    'thaoPhat': thaoPhat,
    'thaoPhatStages': thaoPhatStages,
    'thongThuong': thongThuong,
    'thongThuongStages': thongThuongStages,
    'vuotAi': vuotAi,
    'ghepThuKhieuChienFree': ghepThuKhieuChienFree,
    'ghepThuMoiChienFree': ghepThuMoiChienFree,
    'ghepThuDienVoKnb': ghepThuDienVoKnb,
    'ghepThuTruyNaKnb': ghepThuTruyNaKnb,
    'muaTuiThomThanMatKnb': muaTuiThomThanMatKnb,
    'muaTuiThomMiLucKnb': muaTuiThomMiLucKnb,
    'muaTuiThomKnbLimit': muaTuiThomKnbLimit,
    'lmBuildMode': lmBuildMode,
    'lmCarTier': lmCarTier,
    'lmCarFallbackLower': lmCarFallbackLower,
    'lmBossMain': lmBossMain,
    'lmBossElite': lmBossElite,
    'lmQuickTutor': lmQuickTutor,
    'lmClaimRecharge': lmClaimRecharge,
    'lmClaimTranhBa': lmClaimTranhBa,
    'lmShopItems': lmShopItems,
    'nhaMon': nhaMon,
    'dienVoDuong': dienVoDuong,
    'bossRetainerLimit': bossRetainerLimit,
    'bossMongCoMode': bossMongCoMode,
    'bossCatNhiDanMode': bossCatNhiDanMode,
    'bossTamPhienMode': bossTamPhienMode,
    'tranhDoatZones': tranhDoatZones,
    'phuongVuClaim': phuongVuClaim,
    'hdPhucLoiBuySilver': hdPhucLoiBuySilver,
    'hdPhucLoiBuyKnb': hdPhucLoiBuyKnb,
    'hdPhucLoiAutoPlay': hdPhucLoiAutoPlay,
    'cuuTuClaimAll': cuuTuClaimAll,
    'cuuTuClaimFlag': cuuTuClaimFlag,
    'cuuTuThiLuyen': cuuTuThiLuyen,
    'cuuTuCoord': cuuTuCoord,
    'nhatKyDuongThien': nhatKyDuongThien,
    'nhatKyHallLevel': nhatKyHallLevel,
    'nhatKyRetainerOrder': nhatKyRetainerOrder,
    'nhatKyHallOrder': nhatKyHallOrder,
    'nhatKyDesignatedRetainer': nhatKyDesignatedRetainer,
    'homThu': homThu,
    'phucLoi': phucLoi,
    'chienLenh': chienLenh,
    'thuongHanGio': thuongHanGio,
    'thuongHdServer': thuongHdServer,
    'thanhTuu': thanhTuu,
    'nvNgay': nvNgay,
    'hdLienServer': hdLienServer,
    'runsPerDay': runsPerDay,
    'loginConflictMode': loginConflictMode,
    'conflictWaitSeconds': conflictWaitSeconds,
  };

  factory TaskConfig.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const TaskConfig();
    bool b(String k, bool d) => json[k] is bool ? json[k] as bool : d;
    int i(String k, int d, [int? min, int? max]) {
      final raw = json[k];
      var val = raw is int ? raw : (raw is num ? raw.toInt() : d);
      if (min != null && val < min) val = min;
      if (max != null && val > max) val = max;
      return val;
    }
    String s(String k, String d) => json[k] is String ? json[k] as String : d;
    const validLmBuildModes = {
      'off',
      'item_400',
      'item_1200',
      'knb_10',
      'knb_50',
      'knb_200',
    };
    const validNhatKyOrders = {'weak_to_strong', 'strong_to_weak'};
    final rawLmBuild = s('lmBuildMode', 'off');
    final normLmBuild = validLmBuildModes.contains(rawLmBuild) ? rawLmBuild : 'off';
    final rawRetOrder = s('nhatKyRetainerOrder', 'weak_to_strong');
    final normRetOrder =
        validNhatKyOrders.contains(rawRetOrder) ? rawRetOrder : 'weak_to_strong';
    final rawHallOrder = s('nhatKyHallOrder', 'weak_to_strong');
    final normHallOrder =
        validNhatKyOrders.contains(rawHallOrder) ? rawHallOrder : 'weak_to_strong';
    final rawZones = json['tranhDoatZones'];
    final normZones = rawZones is List
        ? (rawZones
            .map((e) => e is num ? e.toInt() : int.tryParse(e.toString()))
            .whereType<int>()
            .where((z) => z >= 1 && z <= 4)
            .toSet()
            .toList()
          ..sort())
        : const <int>[];
    final rawShop = json['lmShopItems'];
    final shopMap = <String, int>{};
    if (rawShop is Map) {
      for (final e in rawShop.entries) {
        final v = e.value is num ? (e.value as num).toInt() : 0;
        if (v > 0) shopMap[e.key.toString()] = v;
      }
    }
    return TaskConfig(
      phuTrach: b('phuTrach', true),
      tangCapMonKhach: b('tangCapMonKhach', false),
      suGiaChoice: i('suGiaChoice', 2, 1, 2),
      hoaAn: b('hoaAn', true),
      hoangCung: b('hoangCung', true),
      hongNhan: b('hongNhan', true),
      nuoiCon: b('nuoiCon', true),
      thuVien: b('thuVien', true),
      thuVienRetainerIds: s('thuVienRetainerIds', ''),
      luuDay: b('luuDay', true),
      tranThu: b('tranThu', true),
      duyenTanPhong: b('duyenTanPhong', false),
      trungThuQuanPhu: b('trungThuQuanPhu', false),
      tuNgoiPhu: b('tuNgoiPhu', false),
      phuLevel: i('phuLevel', 4, 1, 4),
      phuStartRow: i('phuStartRow', 0, 0, 9999),
      tuNgoiVien: b('tuNgoiVien', false),
      vienPriority: json['vienPriority'] is List
          ? List<String>.from(json['vienPriority'] as List)
          : const ['phu', 'quan', 'thuong', 'thu'],
      vienQuan: b('vienQuan', false),
      vienQuanLevel: i('vienQuanLevel', 6, 1, 6),
      vienThu: b('vienThu', false),
      vienThuLevel: i('vienThuLevel', 6, 1, 6),
      vienThuong: b('vienThuong', true),
      vienThuongLevel: i('vienThuongLevel', 6, 1, 6),
      vienStartRow: i('vienStartRow', 0, 0, 9999),
      retainersPerSeat: i('retainersPerSeat', 1, 1, 5),
      maxScanPages: i('maxScanPages', 12, 1, 50),
      thamHoi: b('thamHoi', true),
      nhaLao: b('nhaLao', true),
      prisonMode: s('prisonMode', 'every_day_full'),
      bangXepHang: b('bangXepHang', true),
      nganHieu: b('nganHieu', false),
      binhKho: b('binhKho', true),
      tangKinhCac: b('tangKinhCac', true),
      phuDaoTangKinhCac: b('phuDaoTangKinhCac', false),
      trieuHoi: b('trieuHoi', false),
      noiCac: b('noiCac', false),
      thaoPhat: b('thaoPhat', true),
      thaoPhatStages: i('thaoPhatStages', 10, 1, 500),
      thongThuong: b('thongThuong', true),
      thongThuongStages: i('thongThuongStages', 10, 1, 500),
      vuotAi: b('vuotAi', false),
      ghepThuKhieuChienFree: b('ghepThuKhieuChienFree', true),
      ghepThuMoiChienFree: b('ghepThuMoiChienFree', true),
      ghepThuDienVoKnb: b('ghepThuDienVoKnb', false),
      ghepThuTruyNaKnb: b('ghepThuTruyNaKnb', false),
      muaTuiThomThanMatKnb: b('muaTuiThomThanMatKnb', false),
      muaTuiThomMiLucKnb: b('muaTuiThomMiLucKnb', false),
      muaTuiThomKnbLimit: i('muaTuiThomKnbLimit', 0, 0, 999999),
      lmBuildMode: normLmBuild,
      lmCarTier: i('lmCarTier', 0, 0, 3),
      lmCarFallbackLower: b('lmCarFallbackLower', true),
      lmBossMain: b('lmBossMain', false),
      lmBossElite: b('lmBossElite', false),
      lmQuickTutor: b('lmQuickTutor', false),
      lmClaimRecharge: b('lmClaimRecharge', false),
      lmClaimTranhBa: b('lmClaimTranhBa', false),
      lmShopItems: shopMap,
      nhaMon: b('nhaMon', false),
      dienVoDuong: b('dienVoDuong', false),
      bossRetainerLimit: i('bossRetainerLimit', 0, 0, 200),
      bossMongCoMode: s('bossMongCoMode', 'priority'),
      bossCatNhiDanMode: s('bossCatNhiDanMode', 'priority'),
      bossTamPhienMode: s('bossTamPhienMode', 'priority'),
      tranhDoatZones: normZones,
      phuongVuClaim: b('phuongVuClaim', false),
      hdPhucLoiBuySilver: b('hdPhucLoiBuySilver', false),
      hdPhucLoiBuyKnb: b('hdPhucLoiBuyKnb', false),
      hdPhucLoiAutoPlay: b('hdPhucLoiAutoPlay', false),
      cuuTuClaimAll: b('cuuTuClaimAll', false),
      cuuTuClaimFlag: b('cuuTuClaimFlag', false),
      cuuTuThiLuyen: b('cuuTuThiLuyen', false),
      cuuTuCoord: s('cuuTuCoord', ''),
      nhatKyDuongThien: b('nhatKyDuongThien', false),
      nhatKyHallLevel: json['nhatKyHallLevel'] is num
          ? (json['nhatKyHallLevel'] as num).toInt().clamp(1, 9)
          : null,
      nhatKyRetainerOrder: normRetOrder,
      nhatKyHallOrder: normHallOrder,
      nhatKyDesignatedRetainer: s('nhatKyDesignatedRetainer', ''),
      homThu: b('homThu', true),
      phucLoi: b('phucLoi', true),
      chienLenh: b('chienLenh', false),
      thuongHanGio: b('thuongHanGio', false),
      thuongHdServer: b('thuongHdServer', false),
      thanhTuu: b('thanhTuu', false),
      nvNgay: b('nvNgay', true),
      hdLienServer: b('hdLienServer', false),
      runsPerDay: i('runsPerDay', 10, 1, 100),
      loginConflictMode: s('loginConflictMode', 'yield_player'),
      conflictWaitSeconds: i('conflictWaitSeconds', 300, 15, 14400),
    );
  }
}

class CloudTaskStepLog {
  final String task;
  final String outcome; // 'completed' | 'noFreeAttempts' | 'duplicateLogin' | 'uncertain' | 'error'
  final int confirmedAttempts;
  final String note;

  const CloudTaskStepLog({
    required this.task,
    required this.outcome,
    this.confirmedAttempts = 0,
    this.note = '',
  });

  Map<String, dynamic> toJson() => {
    'task': task,
    'outcome': outcome,
    'confirmedAttempts': confirmedAttempts,
    'note': note,
  };

  factory CloudTaskStepLog.fromJson(Map<String, dynamic> json) => CloudTaskStepLog(
    task: json['task'] as String? ?? '',
    outcome: json['outcome'] as String? ?? 'uncertain',
    confirmedAttempts: json['confirmedAttempts'] is num
        ? (json['confirmedAttempts'] as num).toInt()
        : 0,
    note: json['note'] as String? ?? '',
  );
}

class CloudRunLog {
  final String id;
  final String userId;
  final String accountId;
  final String username;
  final int server;
  final String runnerId;
  final String status;
  final int timestampMs;
  final List<CloudTaskStepLog> steps;

  const CloudRunLog({
    required this.id,
    required this.userId,
    required this.accountId,
    required this.username,
    required this.server,
    this.runnerId = '',
    required this.status,
    required this.timestampMs,
    this.steps = const [],
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'userId': userId,
    'accountId': accountId,
    'username': username,
    'server': server,
    'serverCode': 'VNM-S$server',
    'runnerId': runnerId,
    'status': status,
    'timestampMs': timestampMs,
    'steps': steps.map((s) => s.toJson()).toList(),
  };

  factory CloudRunLog.fromJson(Map<String, dynamic> json) => CloudRunLog(
    id: json['id'] as String,
    userId: json['userId'] as String,
    accountId: json['accountId'] as String? ?? '',
    username: json['username'] as String? ?? '',
    server: json['server'] is num ? (json['server'] as num).toInt() : 0,
    runnerId: json['runnerId'] as String? ?? '',
    status: json['status'] as String? ?? '',
    timestampMs: json['timestampMs'] as int? ?? 0,
    steps: ((json['steps'] as List?) ?? const [])
        .whereType<Map>()
        .map((m) => CloudTaskStepLog.fromJson(Map<String, dynamic>.from(m)))
        .toList(),
  );
}

class SeatSearchRecord {
  final String id;
  final String userId;
  final String query;
  final String baitAccount;
  final int server;
  final String runnerId;
  final String status; // 'queued' | 'done' | 'not_found' | 'error'
  final String result;
  final int timestampMs;

  const SeatSearchRecord({
    required this.id,
    required this.userId,
    required this.query,
    this.baitAccount = '',
    this.server = 0,
    this.runnerId = '',
    this.status = 'queued',
    this.result = '',
    required this.timestampMs,
  });

  SeatSearchRecord copyWith({
    String? status,
    String? result,
    String? runnerId,
  }) => SeatSearchRecord(
    id: id,
    userId: userId,
    query: query,
    baitAccount: baitAccount,
    server: server,
    runnerId: runnerId ?? this.runnerId,
    status: status ?? this.status,
    result: result ?? this.result,
    timestampMs: timestampMs,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'userId': userId,
    'query': query,
    'baitAccount': baitAccount,
    'server': server,
    'runnerId': runnerId,
    'status': status,
    'result': result,
    'timestampMs': timestampMs,
  };

  factory SeatSearchRecord.fromJson(Map<String, dynamic> json) => SeatSearchRecord(
    id: json['id'] as String,
    userId: json['userId'] as String,
    query: json['query'] as String? ?? '',
    baitAccount: json['baitAccount'] as String? ?? '',
    server: json['server'] is num ? (json['server'] as num).toInt() : 0,
    runnerId: json['runnerId'] as String? ?? '',
    status: json['status'] as String? ?? 'done',
    result: json['result'] as String? ?? '',
    timestampMs: json['timestampMs'] as int? ?? 0,
  );
}

class RunnerDevice {
  final String id;
  final String userId;
  final String name;
  final String platform; // 'CloudPhone' | 'ReDroid' | 'Android' | 'Emulator'
  final String token;
  final String? wsScrcpyUrl;
  final String status; // 'Idle' | 'Running' | 'Paused' | 'Offline'
  final bool accessibilityEnabled;
  final String? activeAccount;
  final String? activeTask;
  final List<String> progressLines;
  final int lastSeenMs;
  final int createdAtMs;

  const RunnerDevice({
    required this.id,
    required this.userId,
    required this.name,
    this.platform = 'CloudPhone',
    required this.token,
    this.wsScrcpyUrl,
    this.status = 'Idle',
    this.accessibilityEnabled = false,
    this.activeAccount,
    this.activeTask,
    this.progressLines = const [],
    this.lastSeenMs = 0,
    required this.createdAtMs,
  });

  bool isOnline([int? nowMs]) {
    final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    return lastSeenMs > 0 && (now - lastSeenMs) <= 45000;
  }

  RunnerDevice copyWith({
    String? name,
    String? platform,
    String? wsScrcpyUrl,
    bool clearWsScrcpyUrl = false,
    String? status,
    bool? accessibilityEnabled,
    String? activeAccount,
    bool clearActiveAccount = false,
    String? activeTask,
    bool clearActiveTask = false,
    List<String>? progressLines,
    int? lastSeenMs,
  }) => RunnerDevice(
    id: id,
    userId: userId,
    name: name ?? this.name,
    platform: platform ?? this.platform,
    token: token,
    wsScrcpyUrl: clearWsScrcpyUrl ? null : (wsScrcpyUrl ?? this.wsScrcpyUrl),
    status: status ?? this.status,
    accessibilityEnabled: accessibilityEnabled ?? this.accessibilityEnabled,
    activeAccount:
        clearActiveAccount ? null : (activeAccount ?? this.activeAccount),
    activeTask: clearActiveTask ? null : (activeTask ?? this.activeTask),
    progressLines: progressLines ?? this.progressLines,
    lastSeenMs: lastSeenMs ?? this.lastSeenMs,
    createdAtMs: createdAtMs,
  );

  Map<String, dynamic> toJson({bool includeToken = false}) => {
    'id': id,
    'userId': userId,
    'name': name,
    'platform': platform,
    if (includeToken) 'token': token,
    'tokenPreview': token.length >= 8 ? '${token.substring(0, 8)}...' : token,
    'wsScrcpyUrl': wsScrcpyUrl,
    'status': status,
    'online': isOnline(),
    'accessibilityEnabled': accessibilityEnabled,
    'activeAccount': activeAccount,
    'activeTask': activeTask,
    'progressLines': progressLines,
    'lastSeenMs': lastSeenMs,
    'createdAtMs': createdAtMs,
  };

  factory RunnerDevice.fromJson(Map<String, dynamic> json) {
    final rawScrcpy = (json['wsScrcpyUrl'] as String?)?.trim();
    return RunnerDevice(
      id: json['id'] as String,
      userId: json['userId'] as String,
      name: json['name'] as String? ?? 'Cloud Phone',
      platform: json['platform'] as String? ?? 'CloudPhone',
      token: json['token'] as String? ?? '',
      wsScrcpyUrl:
          (rawScrcpy != null && rawScrcpy.isNotEmpty) ? rawScrcpy : null,
      status: json['status'] as String? ?? 'Idle',
      accessibilityEnabled: json['accessibilityEnabled'] as bool? ?? false,
      activeAccount: json['activeAccount'] as String?,
      activeTask: json['activeTask'] as String?,
      progressLines: ((json['progressLines'] as List?) ?? const [])
          .map((e) => e.toString())
          .toList(),
      lastSeenMs: json['lastSeenMs'] as int? ?? 0,
      createdAtMs: json['createdAtMs'] as int? ?? 0,
    );
  }
}

class RunnerCommand {
  final String id;
  final String userId;
  final String runnerId;
  final String action; // 'run_accounts' | 'stop' | 'pause' | 'find_seat' | 'sync'
  final Map<String, dynamic> payload;
  final String status; // 'queued' | 'dispatched' | 'completed' | 'failed'
  final int createdAtMs;
  final int? dispatchedAtMs;
  final String? error;

  const RunnerCommand({
    required this.id,
    required this.userId,
    required this.runnerId,
    required this.action,
    this.payload = const {},
    this.status = 'queued',
    required this.createdAtMs,
    this.dispatchedAtMs,
    this.error,
  });

  RunnerCommand copyWith({
    String? status,
    int? dispatchedAtMs,
    String? error,
  }) => RunnerCommand(
    id: id,
    userId: userId,
    runnerId: runnerId,
    action: action,
    payload: payload,
    status: status ?? this.status,
    createdAtMs: createdAtMs,
    dispatchedAtMs: dispatchedAtMs ?? this.dispatchedAtMs,
    error: error ?? this.error,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'userId': userId,
    'runnerId': runnerId,
    'action': action,
    'payload': payload,
    'status': status,
    'createdAtMs': createdAtMs,
    if (dispatchedAtMs != null) 'dispatchedAtMs': dispatchedAtMs,
    if (error != null) 'error': error,
  };

  factory RunnerCommand.fromJson(Map<String, dynamic> json) => RunnerCommand(
    id: json['id'] as String,
    userId: json['userId'] as String,
    runnerId: json['runnerId'] as String,
    action: json['action'] as String,
    payload: json['payload'] is Map
        ? Map<String, dynamic>.from(json['payload'] as Map)
        : const {},
    status: json['status'] as String? ?? 'queued',
    createdAtMs: json['createdAtMs'] as int? ?? 0,
    dispatchedAtMs: json['dispatchedAtMs'] is num
        ? (json['dispatchedAtMs'] as num).toInt()
        : null,
    error: json['error'] as String?,
  );
}

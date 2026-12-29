import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'account_profile.dart';
import 'auto_scheduler.dart';

/// Complete automation task configuration for a Group (Tier 2) or Account (Tier 1),
/// matching the 3-tier inheritance model of TLQLG Cloud Web Dashboard:
/// **Cài riêng từng acc > Cài riêng nhóm > Nhiệm vụ mặc định**.
class ProfileTaskPreset {
  static const List<String> allSupportedTasks = [
    'Phủ trạch',
    'Tăng cấp môn khách',
    'Hoàng cung',
    'Thư viện',
    'Lưu đày',
    'Trưng thu quan phủ',
    'Tự ngồi phủ',
    'Tự ngồi quan/thư/thương',
    'Thăm hỏi',
    'Nhà lao',
    'Binh khố',
    'Ngân hiệu',
    'Tàng Kinh Các',
    'Thảo phạt',
    'Thông thương',
    'Bảng xếp hạng',
    'Xử lý nội các',
    'Ghép thư miễn phí',
    'Vượt ải',
    'Liên minh',
    'Nha môn',
    'Diễn võ',
    'Mỏ tài nguyên',
    'Boss Mông Cổ (12h-14h)',
    'Boss Cát Nhĩ Đan (20h-21h)',
    'Nhất kỵ đương thiên',
    'Hòm thư',
    'Phúc lợi',
    'NV Ngày & Thành tựu',
    'Thưởng sự kiện',
  ];

  static const taskGroups = <({String title, List<String> items})>[
    (
      title: '1. Phủ Trạch & Sử Tiết Quan Phủ',
      items: [
        'Phủ trạch',
        'Tăng cấp môn khách',
        'Hoàng cung',
        'Thư viện',
        'Lưu đày',
        'Trưng thu quan phủ',
        'Tự ngồi phủ',
        'Tự ngồi quan/thư/thương',
      ],
    ),
    (
      title: '2. Bản Đồ & Đạo Cụ',
      items: [
        'Thăm hỏi',
        'Nhà lao',
        'Binh khố',
        'Ngân hiệu',
        'Tàng Kinh Các',
        'Thảo phạt',
        'Thông thương',
        'Bảng xếp hạng',
        'Xử lý nội các',
        'Ghép thư miễn phí',
        'Vượt ải',
      ],
    ),
    (
      title: '3. Liên Minh',
      items: [
        'Liên minh',
      ],
    ),
    (
      title: '4. Phụ Bản, Mỏ & Giờ Vàng Boss',
      items: [
        'Nha môn',
        'Diễn võ',
        'Mỏ tài nguyên',
        'Boss Mông Cổ (12h-14h)',
        'Boss Cát Nhĩ Đan (20h-21h)',
        'Nhất kỵ đương thiên',
      ],
    ),
    (
      title: '5. Thưởng & Phúc Lợi Cuối Vòng',
      items: [
        'Hòm thư',
        'Phúc lợi',
        'NV Ngày & Thành tựu',
        'Thưởng sự kiện',
      ],
    ),
  ];

  final Map<String, bool> tasks;
  final int runsPerDay;
  final int thaoPhatLimit;
  final int thongThuongLimit;
  final PrisonMode prisonMode;
  final AutoSitPhuConfig sitPhuConfig;
  final AutoSitInstitutesConfig sitInstitutesConfig;
  final NhatKyConfig nhatKyConfig;
  final ExtendedTasksConfig extendedConfig;

  const ProfileTaskPreset({
    required this.tasks,
    this.runsPerDay = 10,
    this.thaoPhatLimit = 10,
    this.thongThuongLimit = 10,
    this.prisonMode = PrisonMode.everyDayFull,
    this.sitPhuConfig = const AutoSitPhuConfig(),
    this.sitInstitutesConfig = const AutoSitInstitutesConfig(),
    this.nhatKyConfig = const NhatKyConfig(),
    this.extendedConfig = const ExtendedTasksConfig(),
  });

  int get intervalMinutes => AutoScheduler.intervalMinutesForRuns(runsPerDay);
  String get intervalLabel => AutoScheduler.formatInterval(runsPerDay);

  List<String> get enabledTasks => [
        for (final t in allSupportedTasks)
          if (tasks[t] == true) t,
      ];

  Map<String, int> get requestedLimits => {
        if (tasks['Thảo phạt'] == true)
          'Thảo phạt': thaoPhatLimit.clamp(1, 999),
        if (tasks['Thông thương'] == true)
          'Thông thương': thongThuongLimit.clamp(1, 999),
      };

  ProfileTaskPreset copyWith({
    Map<String, bool>? tasks,
    int? runsPerDay,
    int? thaoPhatLimit,
    int? thongThuongLimit,
    PrisonMode? prisonMode,
    AutoSitPhuConfig? sitPhuConfig,
    AutoSitInstitutesConfig? sitInstitutesConfig,
    NhatKyConfig? nhatKyConfig,
    ExtendedTasksConfig? extendedConfig,
  }) => ProfileTaskPreset(
        tasks: tasks ?? Map<String, bool>.from(this.tasks),
        runsPerDay: (runsPerDay ?? this.runsPerDay).clamp(1, 96),
        thaoPhatLimit: thaoPhatLimit ?? this.thaoPhatLimit,
        thongThuongLimit: thongThuongLimit ?? this.thongThuongLimit,
        prisonMode: prisonMode ?? this.prisonMode,
        sitPhuConfig: sitPhuConfig ?? this.sitPhuConfig,
        sitInstitutesConfig: sitInstitutesConfig ?? this.sitInstitutesConfig,
        nhatKyConfig: nhatKyConfig ?? this.nhatKyConfig,
        extendedConfig: extendedConfig ?? this.extendedConfig,
      );

  Map<String, dynamic> toJson() => {
        'tasks': tasks,
        'runsPerDay': runsPerDay,
        'thaoPhatLimit': thaoPhatLimit,
        'thongThuongLimit': thongThuongLimit,
        'prisonMode': prisonMode.id,
        'sitPhuConfig': sitPhuConfig.toJson(),
        'sitInstitutesConfig': sitInstitutesConfig.toJson(),
        'nhatKyConfig': nhatKyConfig.toJson(),
        'extendedConfig': extendedConfig.toJson(),
      };

  /// Normalizes Alliance buildMode from local JSON or Cloud config so
  /// Preset Editor DropdownButtonFormField never crashes on unknown values.
  static String normalizeAllianceBuildMode(String? raw) {
    final mode = (raw ?? 'off').trim().toLowerCase();
    if (mode == 'item' || mode == 'item_400' || mode == 'item_1200') {
      return 'item';
    }
    return 'off';
  }

  factory ProfileTaskPreset.fromJson(Map<String, dynamic> json) {
    final rawTasks = json['tasks'] is Map
        ? Map<String, dynamic>.from(json['tasks'] as Map)
        : const <String, dynamic>{};
    final tasksMap = <String, bool>{
      for (final t in allSupportedTasks) t: rawTasks[t] == true,
    };
    final parsedExt = ExtendedTasksConfig.fromJson(
      json['extendedConfig'] is Map
          ? Map<String, dynamic>.from(json['extendedConfig'] as Map)
          : null,
    );
    final normalizedExt = parsedExt.copyWith(
      alliance: parsedExt.alliance.copyWith(
        buildMode: normalizeAllianceBuildMode(parsedExt.alliance.buildMode),
      ),
    );
    return ProfileTaskPreset(
      tasks: tasksMap,
      runsPerDay: ((json['runsPerDay'] as num?)?.toInt() ?? 10).clamp(1, 96),
      thaoPhatLimit:
          ((json['thaoPhatLimit'] as num?)?.toInt() ?? 10).clamp(1, 999),
      thongThuongLimit:
          ((json['thongThuongLimit'] as num?)?.toInt() ?? 10).clamp(1, 999),
      prisonMode: PrisonMode.fromId(json['prisonMode'] as String?),
      sitPhuConfig: AutoSitPhuConfig.fromJson(
        json['sitPhuConfig'] is Map
            ? Map<String, dynamic>.from(json['sitPhuConfig'] as Map)
            : null,
      ),
      sitInstitutesConfig: AutoSitInstitutesConfig.fromJson(
        json['sitInstitutesConfig'] is Map
            ? Map<String, dynamic>.from(json['sitInstitutesConfig'] as Map)
            : null,
      ),
      nhatKyConfig: NhatKyConfig.fromJson(
        json['nhatKyConfig'] is Map
            ? Map<String, dynamic>.from(json['nhatKyConfig'] as Map)
            : null,
      ),
      extendedConfig: normalizedExt,
    );
  }

  /// Builds a [ProfileTaskPreset] from TLQLG Cloud Server's synced TaskConfig JSON.
  factory ProfileTaskPreset.fromCloudConfig(
    Map<String, dynamic> cfg,
    List<String> flutterTasks,
  ) {
    final taskSet = flutterTasks.toSet();
    final tasksMap = <String, bool>{
      for (final t in allSupportedTasks) t: taskSet.contains(t),
    };
    final retainers =
        ((cfg['retainersPerSeat'] as num?)?.toInt() ?? 1).clamp(1, 5);
    return ProfileTaskPreset(
      tasks: tasksMap,
      runsPerDay: ((cfg['runsPerDay'] as num?)?.toInt() ?? 10).clamp(1, 96),
      thaoPhatLimit:
          ((cfg['thaoPhatStages'] as num?)?.toInt() ?? 10).clamp(1, 999),
      thongThuongLimit:
          ((cfg['thongThuongStages'] as num?)?.toInt() ?? 10).clamp(1, 999),
      prisonMode: PrisonMode.fromId(cfg['prisonMode'] as String?),
      sitPhuConfig: AutoSitPhuConfig(
        level: PhuEstateLevel.fromLevel((cfg['phuLevel'] as num?)?.toInt()),
      ),
      sitInstitutesConfig: AutoSitInstitutesConfig(
        quan: InstituteSeatBranchConfig(
          enabled: cfg['vienQuan'] as bool? ?? false,
          level:
              InstituteLevel.fromLevel((cfg['vienQuanLevel'] as num?)?.toInt()),
          retainersPerSeat: retainers,
        ),
        thu: InstituteSeatBranchConfig(
          enabled: cfg['vienThu'] as bool? ?? false,
          level:
              InstituteLevel.fromLevel((cfg['vienThuLevel'] as num?)?.toInt()),
          retainersPerSeat: retainers,
        ),
        thuong: InstituteSeatBranchConfig(
          enabled: cfg['vienThuong'] as bool? ?? true,
          level: InstituteLevel.fromLevel(
            (cfg['vienThuongLevel'] as num?)?.toInt(),
          ),
          retainersPerSeat: retainers,
        ),
      ),
      nhatKyConfig: NhatKyConfig(
        designatedHallLevel: (cfg['nhatKyHallLevel'] as num?)?.toInt(),
        hallOrder: NhatKyOrder.fromId(cfg['nhatKyHallOrder'] as String?),
        retainerOrder: NhatKyOrder.fromId(cfg['nhatKyRetainerOrder'] as String?),
        designatedRetainer:
            (cfg['nhatKyDesignatedRetainer'] as String? ?? '').trim(),
      ),
      extendedConfig: ExtendedTasksConfig(
        alliance: AllianceTaskConfig(
          buildMode: normalizeAllianceBuildMode(cfg['lmBuildMode'] as String?),
          bossMain: cfg['lmBossMain'] as bool? ?? false,
          bossElite: cfg['lmBossElite'] as bool? ?? false,
          quickTutor: cfg['lmQuickTutor'] as bool? ?? false,
          claimRewards: (cfg['lmClaimRecharge'] as bool? ?? false) ||
              (cfg['lmClaimTranhBa'] as bool? ?? false),
        ),
        mineZones: ((cfg['tranhDoatZones'] as List?) ?? const [1, 2, 3, 4])
            .whereType<num>()
            .map((e) => e.toInt())
            .where((z) => z >= 1 && z <= 4)
            .toList(),
        bossRetainerLimit:
            ((cfg['bossRetainerLimit'] as num?)?.toInt() ?? 0).clamp(0, 200),
      ),
    );
  }
}

class ResolvedProfilePreset {
  final ProfileTaskPreset preset;
  final String source; // 'account' | 'group' | 'default'
  final String sourceLabel; // 'Cài riêng' | 'Theo nhóm' | 'Mặc định'

  const ResolvedProfilePreset({
    required this.preset,
    required this.source,
    required this.sourceLabel,
  });
}

class TaskPresetStorage {
  static const groupPresetsKey = 'tlqlg_group_presets_v1';
  static const accountPresetsKey = 'tlqlg_account_presets_v1';

  static String accountKey(AccountProfile profile) =>
      '${profile.username.trim().toLowerCase()}@${profile.server}';

  /// Strict 3-tier resolution:
  /// 1. Account override (`Cài riêng`)
  /// 2. Group custom config (`Theo nhóm`)
  /// 3. Global default (`Mặc định`)
  static ResolvedProfilePreset resolve({
    required AccountProfile profile,
    required ProfileTaskPreset globalDefault,
    required Map<String, ProfileTaskPreset> groupPresets,
    required Map<String, ProfileTaskPreset> accountPresets,
  }) {
    final accPreset = accountPresets[accountKey(profile)];
    if (accPreset != null) {
      return ResolvedProfilePreset(
        preset: accPreset,
        source: 'account',
        sourceLabel: 'Cài riêng',
      );
    }
    final grpName = profile.group.trim();
    if (grpName.isNotEmpty) {
      final grpPreset = groupPresets[grpName];
      if (grpPreset != null) {
        return ResolvedProfilePreset(
          preset: grpPreset,
          source: 'group',
          sourceLabel: 'Theo nhóm',
        );
      }
    }
    return ResolvedProfilePreset(
      preset: globalDefault,
      source: 'default',
      sourceLabel: 'Mặc định',
    );
  }

  static Future<Map<String, ProfileTaskPreset>> loadGroupPresets() =>
      _loadMap(groupPresetsKey);

  static Future<void> saveGroupPresets(
    Map<String, ProfileTaskPreset> map,
  ) => _saveMap(groupPresetsKey, map);

  static Future<Map<String, ProfileTaskPreset>> loadAccountPresets() =>
      _loadMap(accountPresetsKey);

  static Future<void> saveAccountPresets(
    Map<String, ProfileTaskPreset> map,
  ) => _saveMap(accountPresetsKey, map);

  static Future<Map<String, ProfileTaskPreset>> _loadMap(String key) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(key);
    if (raw == null || raw.trim().isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      final result = <String, ProfileTaskPreset>{};
      for (final entry in decoded.entries) {
        if (entry.value is Map) {
          result[entry.key.toString()] = ProfileTaskPreset.fromJson(
            Map<String, dynamic>.from(entry.value as Map),
          );
        }
      }
      return result;
    } catch (_) {
      return {};
    }
  }

  static Future<void> _saveMap(
    String key,
    Map<String, ProfileTaskPreset> map,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = {
      for (final entry in map.entries) entry.key: entry.value.toJson(),
    };
    await prefs.setString(key, jsonEncode(encoded));
  }
}

/// Result returned from [showTaskPresetEditorDialog].
class TaskPresetEditorResult {
  final ProfileTaskPreset? preset;
  final bool cleared;

  const TaskPresetEditorResult({this.preset, this.cleared = false});
}

/// Full-featured dark-mode dialog for configuring Group-level (Tier 2) or
/// Account-level (Tier 1) tasks & options, matching TLQLG Cloud Web Dashboard.
Future<TaskPresetEditorResult?> showTaskPresetEditorDialog(
  BuildContext context, {
  required String title,
  required String subtitle,
  required ProfileTaskPreset initialPreset,
  required bool hasExistingOverride,
  String clearButtonLabel = 'Xóa cài riêng',
}) async {
  var draftTasks = Map<String, bool>.from(initialPreset.tasks);
  var draftRunsPerDay = initialPreset.runsPerDay.clamp(1, 96);
  var prisonMode = initialPreset.prisonMode;
  var sitPhu = initialPreset.sitPhuConfig;
  var sitInst = initialPreset.sitInstitutesConfig;
  var nhatKy = initialPreset.nhatKyConfig;
  var extCfg = initialPreset.extendedConfig;

  final runsCtrl = TextEditingController(text: draftRunsPerDay.toString());
  final tpCtrl = TextEditingController(text: initialPreset.thaoPhatLimit.toString());
  final ttCtrl = TextEditingController(text: initialPreset.thongThuongLimit.toString());
  final nkRetainerCtrl = TextEditingController(text: nhatKy.designatedRetainer);
  final bossLimitCtrl =
      TextEditingController(text: extCfg.bossRetainerLimit.toString());

  try {
    return await showDialog<TaskPresetEditorResult>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDlg) {
          final allChecked = ProfileTaskPreset.allSupportedTasks
              .every((t) => draftTasks[t] == true);
          return AlertDialog(
            titlePadding: const EdgeInsets.fromLTRB(18, 16, 12, 6),
            contentPadding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFFDDB66B),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF94A3B8),
                    fontWeight: FontWeight.normal,
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: double.maxFinite,
              height: MediaQuery.of(context).size.height * 0.62,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      margin: const EdgeInsets.only(bottom: 8),
                      decoration: BoxDecoration(
                        color: const Color(0xFF131D33),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFF263656)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Lịch chạy 24/7 riêng (số lượt / ngày)',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFFDDB66B),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              SizedBox(
                                width: 88,
                                child: TextField(
                                  controller: runsCtrl,
                                  keyboardType: TextInputType.number,
                                  inputFormatters: [
                                    FilteringTextInputFormatter.digitsOnly,
                                  ],
                                  decoration: const InputDecoration(
                                    labelText: 'Lượt/ngày',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                  onChanged: (v) {
                                    final parsed = int.tryParse(v.trim());
                                    if (parsed != null && parsed >= 1) {
                                      setDlg(
                                        () => draftRunsPerDay =
                                            parsed.clamp(1, 96),
                                      );
                                    }
                                  },
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  '→ Quay lại sau mỗi\n${AutoScheduler.formatInterval(draftRunsPerDay)}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Color(0xFF10B981),
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    Row(
                      children: [
                        Text(
                          'Đã bật ${ProfileTaskPreset.allSupportedTasks.where((t) => draftTasks[t] == true).length}/${ProfileTaskPreset.allSupportedTasks.length} nhiệm vụ',
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: Color(0xFF10B981),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const Spacer(),
                        TextButton(
                          onPressed: () {
                            setDlg(() {
                              for (final t in ProfileTaskPreset.allSupportedTasks) {
                                draftTasks[t] = !allChecked;
                              }
                            });
                          },
                          child: Text(allChecked ? 'Bỏ tất cả' : 'Chọn tất cả'),
                        ),
                      ],
                    ),
                    for (final grp in ProfileTaskPreset.taskGroups) ...[
                      Padding(
                        padding: const EdgeInsets.only(top: 6, bottom: 4),
                        child: Text(
                          grp.title,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF818CF8),
                          ),
                        ),
                      ),
                      for (final taskName in grp.items) ...[
                        CheckboxListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          visualDensity: VisualDensity.compact,
                          title: Text(
                            taskName,
                            style: const TextStyle(fontSize: 13.5),
                          ),
                          value: draftTasks[taskName] == true,
                          onChanged: (v) =>
                              setDlg(() => draftTasks[taskName] = v ?? false),
                        ),
                        if (taskName == 'Tự ngồi phủ' &&
                            draftTasks[taskName] == true)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 0, 4, 8),
                            child: DropdownButtonFormField<PhuEstateLevel>(
                              initialValue: sitPhu.level,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Cấp Phủ Đệ',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                              items: [
                                for (final lv in PhuEstateLevel.values)
                                  DropdownMenuItem(
                                    value: lv,
                                    child: Text('${lv.level}'),
                                  ),
                              ],
                              onChanged: (lv) {
                                if (lv != null) {
                                  setDlg(() => sitPhu = sitPhu.copyWith(level: lv));
                                }
                              },
                            ),
                          ),
                        if (taskName == 'Tự ngồi quan/thư/thương' &&
                            draftTasks[taskName] == true)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(10, 0, 4, 8),
                            child: Column(
                              children: [
                                for (final branch in InstituteBranch.values)
                                  Builder(
                                    builder: (_) {
                                      final cfg = sitInst.forBranch(branch);
                                      return Card(
                                        margin: const EdgeInsets.only(bottom: 6),
                                        child: Padding(
                                          padding: const EdgeInsets.all(8),
                                          child: Column(
                                            children: [
                                              SwitchListTile(
                                                dense: true,
                                                contentPadding: EdgeInsets.zero,
                                                title: Text(
                                                  'Ngồi ${branch.buildingPrefix}',
                                                  style: const TextStyle(fontSize: 13),
                                                ),
                                                value: cfg.enabled,
                                                onChanged: (v) => setDlg(() {
                                                  sitInst = sitInst.withBranch(
                                                    branch,
                                                    cfg.copyWith(enabled: v),
                                                  );
                                                }),
                                              ),
                                              if (cfg.enabled) ...[
                                                Row(
                                                  children: [
                                                    Expanded(
                                                      flex: 3,
                                                      child: DropdownButtonFormField<
                                                          InstituteLevel>(
                                                        initialValue: cfg.level,
                                                        isExpanded: true,
                                                        decoration:
                                                            const InputDecoration(
                                                          labelText: 'Cấp',
                                                          border:
                                                              OutlineInputBorder(),
                                                          isDense: true,
                                                        ),
                                                        items: [
                                                          for (final lv
                                                              in InstituteLevel
                                                                  .values)
                                                            DropdownMenuItem(
                                                              value: lv,
                                                              child: Text(
                                                                '${lv.level}',
                                                              ),
                                                            ),
                                                        ],
                                                        onChanged: (lv) {
                                                          if (lv != null) {
                                                            setDlg(() {
                                                              sitInst = sitInst
                                                                  .withBranch(
                                                                branch,
                                                                cfg.copyWith(
                                                                  level: lv,
                                                                ),
                                                              );
                                                            });
                                                          }
                                                        },
                                                      ),
                                                    ),
                                                    const SizedBox(width: 6),
                                                    Expanded(
                                                      flex: 2,
                                                      child: DropdownButtonFormField<
                                                          int>(
                                                        initialValue:
                                                            cfg.retainersPerSeat,
                                                        isExpanded: true,
                                                        decoration:
                                                            const InputDecoration(
                                                          labelText: 'Số MK',
                                                          border:
                                                              OutlineInputBorder(),
                                                          isDense: true,
                                                        ),
                                                        items: [
                                                          for (var k = 1; k <= 5; k++)
                                                            DropdownMenuItem(
                                                              value: k,
                                                              child: Text('$k'),
                                                            ),
                                                        ],
                                                        onChanged: (k) {
                                                          if (k != null) {
                                                            setDlg(() {
                                                              sitInst = sitInst
                                                                  .withBranch(
                                                                branch,
                                                                cfg.copyWith(
                                                                  retainersPerSeat: k,
                                                                ),
                                                              );
                                                            });
                                                          }
                                                        },
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ],
                                            ],
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                              ],
                            ),
                          ),
                        if (taskName == 'Nhà lao' &&
                            draftTasks[taskName] == true)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 0, 4, 8),
                            child: DropdownButtonFormField<PrisonMode>(
                              initialValue: prisonMode,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Chế độ đánh Nhà lao',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                              items: [
                                for (final m in PrisonMode.values)
                                  DropdownMenuItem(
                                    value: m,
                                    child: Text(
                                      m.label,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                              ],
                              onChanged: (m) {
                                if (m != null) setDlg(() => prisonMode = m);
                              },
                            ),
                          ),
                        if (taskName == 'Thảo phạt' &&
                            draftTasks[taskName] == true)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 0, 4, 8),
                            child: TextField(
                              controller: tpCtrl,
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                              ],
                              decoration: const InputDecoration(
                                labelText: 'Số lượt Thảo phạt',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                        if (taskName == 'Thông thương' &&
                            draftTasks[taskName] == true)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 0, 4, 8),
                            child: TextField(
                              controller: ttCtrl,
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                              ],
                              decoration: const InputDecoration(
                                labelText: 'Số lượt Thông thương',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                        if (taskName == 'Liên minh' &&
                            draftTasks[taskName] == true)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 0, 4, 8),
                            child: Column(
                              children: [
                                SwitchListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('Phụ đạo nhanh LM', style: TextStyle(fontSize: 13)),
                                  value: extCfg.alliance.quickTutor,
                                  onChanged: (v) => setDlg(() => extCfg = extCfg.copyWith(
                                        alliance: extCfg.alliance.copyWith(quickTutor: v),
                                      )),
                                ),
                                SwitchListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('Đánh Boss Liên Minh (miễn phí)', style: TextStyle(fontSize: 13)),
                                  value: extCfg.alliance.bossMain,
                                  onChanged: (v) => setDlg(() => extCfg = extCfg.copyWith(
                                        alliance: extCfg.alliance.copyWith(bossMain: v),
                                      )),
                                ),
                                SwitchListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('Nhận thưởng Nạp / Tranh Bá LM', style: TextStyle(fontSize: 13)),
                                  value: extCfg.alliance.claimRewards,
                                  onChanged: (v) => setDlg(() => extCfg = extCfg.copyWith(
                                        alliance: extCfg.alliance.copyWith(claimRewards: v),
                                      )),
                                ),
                                DropdownButtonFormField<String>(
                                  initialValue: ProfileTaskPreset
                                      .normalizeAllianceBuildMode(
                                    extCfg.alliance.buildMode,
                                  ),
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    labelText: 'Xây dựng Liên Minh (mặc định Tắt)',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                  items: const [
                                    DropdownMenuItem(value: 'off', child: Text('Tắt (không tiêu KNB)')),
                                    DropdownMenuItem(value: 'item', child: Text('Chỉ dùng Vật phẩm / Miễn phí')),
                                  ],
                                  onChanged: (v) {
                                    if (v != null) {
                                      setDlg(() => extCfg = extCfg.copyWith(
                                            alliance: extCfg.alliance.copyWith(buildMode: v),
                                          ));
                                    }
                                  },
                                ),
                              ],
                            ),
                          ),
                        if (taskName == 'Mỏ tài nguyên' &&
                            draftTasks[taskName] == true)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 0, 4, 8),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Chọn khu Mỏ tài nguyên (Tranh Đoạt):',
                                  style: TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
                                ),
                                const SizedBox(height: 4),
                                Wrap(
                                  spacing: 6,
                                  children: [
                                    for (var z = 1; z <= 4; z++)
                                      FilterChip(
                                        label: Text('Khu $z'),
                                        selected: extCfg.mineZones.contains(z),
                                        onSelected: (sel) => setDlg(() {
                                          final next = {...extCfg.mineZones};
                                          if (sel) {
                                            next.add(z);
                                          } else if (next.length > 1) {
                                            next.remove(z);
                                          }
                                          final sorted = next.toList()..sort();
                                          extCfg = extCfg.copyWith(mineZones: sorted);
                                        }),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        if ((taskName == 'Boss Mông Cổ (12h-14h)' ||
                                taskName == 'Boss Cát Nhĩ Đan (20h-21h)') &&
                            draftTasks[taskName] == true)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 0, 4, 8),
                            child: TextField(
                              controller: bossLimitCtrl,
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                              ],
                              decoration: const InputDecoration(
                                labelText: 'Giới hạn số MK đánh Boss (0 = tất cả miễn phí)',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                        if (taskName == 'Nhất kỵ đương thiên' &&
                            draftTasks[taskName] == true)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 0, 4, 8),
                            child: Column(
                              children: [
                                DropdownButtonFormField<int?>(
                                  initialValue: nhatKy.designatedHallLevel,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    labelText: 'Võ trường chỉ định',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                  items: [
                                    const DropdownMenuItem<int?>(
                                      value: null,
                                      child: Text('Tự động theo thứ tự'),
                                    ),
                                    for (final e in NhatKyConfig.hallNames.entries)
                                      DropdownMenuItem<int?>(
                                        value: e.key,
                                        child: Text(e.value),
                                      ),
                                  ],
                                  onChanged: (v) => setDlg(() {
                                    nhatKy = v == null
                                        ? nhatKy.copyWith(
                                            clearDesignatedHallLevel: true,
                                          )
                                        : nhatKy.copyWith(designatedHallLevel: v);
                                  }),
                                ),
                                const SizedBox(height: 6),
                                TextField(
                                  controller: nkRetainerCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'Môn khách chỉ định (trống = tự chọn)',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              if (hasExistingOverride)
                TextButton(
                  onPressed: () => Navigator.pop(
                    context,
                    const TaskPresetEditorResult(cleared: true),
                  ),
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFFEF4444),
                  ),
                  child: Text(clearButtonLabel),
                ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Hủy'),
              ),
              FilledButton(
                onPressed: () {
                  final rpd =
                      (int.tryParse(runsCtrl.text.trim()) ?? draftRunsPerDay)
                          .clamp(1, 96);
                  final tp = (int.tryParse(tpCtrl.text.trim()) ?? 10).clamp(1, 999);
                  final tt = (int.tryParse(ttCtrl.text.trim()) ?? 10).clamp(1, 999);
                  Navigator.pop(
                    context,
                    TaskPresetEditorResult(
                      preset: ProfileTaskPreset(
                        tasks: draftTasks,
                        runsPerDay: rpd,
                        thaoPhatLimit: tp,
                        thongThuongLimit: tt,
                        prisonMode: prisonMode,
                        sitPhuConfig: sitPhu,
                        sitInstitutesConfig: sitInst,
                        nhatKyConfig: nhatKy.copyWith(
                          designatedRetainer: nkRetainerCtrl.text.trim(),
                        ),
                        extendedConfig: extCfg.copyWith(
                          bossRetainerLimit:
                              (int.tryParse(bossLimitCtrl.text.trim()) ?? 0)
                                  .clamp(0, 200),
                        ),
                      ),
                    ),
                  );
                },
                child: const Text('Lưu cấu hình'),
              ),
            ],
          );
        },
      ),
    );
  } finally {
    runsCtrl.dispose();
    tpCtrl.dispose();
    ttCtrl.dispose();
    nkRetainerCtrl.dispose();
    bossLimitCtrl.dispose();
  }
}

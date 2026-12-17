import 'dart:async';
import 'game_engine.dart';
import 'game_vision.dart';
import 'auto_scheduler.dart';
import 'remote_dashboard.dart';
import 'profile_editor.dart';
import 'account_profile.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  runApp(const AutoQuanApp());
}

class AutoQuanApp extends StatelessWidget {
  const AutoQuanApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'TLQLG',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFB8860B),
        ),
        useMaterial3: true,
      ),
      home: const AutoModeShell(executor: HomePage()),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage>
    with WidgetsBindingObserver {

  static const channel =
      MethodChannel('auto_quan/accessibility');

  bool accessibilityEnabled = false;
  bool canDrawOverlays = false;
  bool overlayVisible = false;
  bool needsScreenCapturePermission = false;
  Timer? _accessibilityRetryTimer;

  final scheduler = AutoScheduler();
  final gameEngine = GameEngine();

  String? _customOverlayStatus;

  Future<void> _syncOverlayStatus() async {
    final text = _autoBusy
        ? (_customOverlayStatus ??
            (scheduler.activeTask != null
                ? 'Đang chạy: ${scheduler.activeTask}'
                : 'Đang đăng nhập...'))
        : (_autoMessage ?? 'Sẵn sàng');
    try {
      await channel.invokeMethod('updateOverlayStatus', {
        'status': text,
        'running': _autoBusy,
      });
    } catch (_) {}
  }

  Future<void> loadProgress() async {
    await scheduler.load();
    if (mounted) {
      setState(() {
        _prisonMode = scheduler.prisonMode;
        _sitPhuConfig = scheduler.sitPhuConfig;
        _sitInstitutesConfig = scheduler.sitInstitutesConfig;
        _nhatKyConfig = scheduler.nhatKyConfig;
        _nhatKyRetainerController.text = _nhatKyConfig.designatedRetainer;
      });
    }
  }

  void stopAuto() {
    gameEngine.stop();
    scheduler.stop();
    _customOverlayStatus = null;
    _syncOverlayStatus();
    if (mounted) setState(() {});
  }

  bool _autoBusy = false;
  String? _autoMessage;

  Future<void> _startOverlaySeatSearch(String query) async {
    if (_autoBusy || !accessibilityEnabled) {
      if (!accessibilityEnabled && mounted) {
        setState(() => _autoMessage = 'Hãy bật Trợ năng trước khi tìm vị trí.');
        _syncOverlayStatus();
      }
      return;
    }
    setState(() {
      _autoBusy = true;
      _customOverlayStatus = 'Đang tìm: $query...';
      _autoMessage = null;
    });
    _syncOverlayStatus();
    gameEngine.reset();
    try {
      await checkScreenCapturePermission();
      if (needsScreenCapturePermission) {
        final granted = await channel.invokeMethod<bool>(
              'requestScreenCapturePermission',
            ) ??
            false;
        await checkScreenCapturePermission();
        if (!granted || needsScreenCapturePermission) {
          if (mounted) {
            setState(() => _autoMessage =
                'Cần cấp quyền chụp màn hình để tìm trên Android dưới 11.');
          }
          return;
        }
      }
      if (!await gameEngine.openGame()) {
        if (mounted) setState(() => _autoMessage = 'Không mở được game.');
        return;
      }
      final result = await gameEngine.findQuanPhuSeatLocation(
        query,
        onProgress: (progress) {
          _customOverlayStatus = progress;
          _syncOverlayStatus();
        },
      );
      if (mounted) {
        setState(() => _autoMessage = result);
      }
    } on Object catch (error) {
      if (mounted) {
        setState(() => _autoMessage = 'Lỗi tìm vị trí: $error');
      }
    } finally {
      _customOverlayStatus = null;
      if (mounted) setState(() => _autoBusy = false);
      _syncOverlayStatus();
    }
  }

  Future<void> _startAuto() async {
    if (_autoBusy || !accessibilityEnabled) return;
    final selectedTasks = [
      for (final task in tasks.entries)
        if (task.value) task.key,
    ];
    final selectedProfiles = profiles.where((profile) => profile.selected).toList();
    if (selectedTasks.isEmpty || selectedProfiles.isEmpty) {
      setState(() => _autoMessage = 'Chọn ít nhất một hồ sơ và một nhiệm vụ.');
      return;
    }
    const supported = {
      'Phủ trạch',
      'Binh khố',
      'Hoàng cung',
      'Lưu đày',
      'Nhà lao',
      'Thăm hỏi',
      'Tàng Kinh Các',
      'Thư viện',
      'Thảo phạt',
      'Thông thương',
      'Bảng xếp hạng',
      'Hòm thư',
      'Trưng thu quan phủ',
      'Tự ngồi phủ',
      'Tự ngồi quan/thư/thương',
      'Nhất kỵ đương thiên',
    };
    if (!supported.containsAll(selectedTasks)) {
      setState(() => _autoMessage = 'Một số nhiệm vụ đã chọn chưa có luồng thực thi.');
      return;
    }

    final requestedLimits = <String, int>{};
    for (final task in selectedTasks.where(AutoScheduler.configurableLimits.contains)) {
      final count = int.tryParse(_attemptInputs[task]!.text.trim());
      if (count == null || count < 1) {
        setState(() => _autoMessage = 'Nhập số lượt lớn hơn 0 cho $task.');
        return;
      }
      requestedLimits[task] = count;
    }

    setState(() {
      _autoBusy = true;
      _autoMessage = null;
    });
    _syncOverlayStatus();
    gameEngine.reset();
    try {
      await checkScreenCapturePermission();
      if (needsScreenCapturePermission) {
        final granted = await channel.invokeMethod<bool>(
          'requestScreenCapturePermission',
        ) ?? false;
        await checkScreenCapturePermission();
        if (!granted || needsScreenCapturePermission) {
          if (mounted) {
            setState(() => _autoMessage =
                'Cần cấp quyền chụp màn hình để chạy trên Android dưới 11.');
          }
          return;
        }
      }
      await scheduler.load();
      final libraryPrefs = _attemptPreferences ?? await SharedPreferences.getInstance();
      if (gameEngine.cancelled) return;
      if (!await gameEngine.openGame()) {
        if (mounted) setState(() => _autoMessage = 'Không mở được game.');
        return;
      }
      if (gameEngine.cancelled) return;
      String? lastProfile;
      String? lastTask;
      await scheduler.run(
        profiles: selectedProfiles,
        tasks: selectedTasks,
        requestedLimits: requestedLimits,
        login: (profile) async {
          lastProfile = profile.username;
          try {
            final outcome = await gameEngine.loginRecognizedProfile(profile);
            final issue = gameEngine.loginIssue;
            if (mounted && outcome == TaskOutcome.uncertain && issue != null) {
              setState(() => _autoMessage = issue);
            }
            return outcome;
          } on Object catch (error) {
            gameEngine.loginIssue ??= 'Lỗi đăng nhập: $error';
            return TaskOutcome.uncertain;
          }
        },
        execute: (profile, task, limit) async {
          try {
            return await switch (task) {
          'Phủ trạch' => gameEngine.runEstate(
            tapGameBack: gameEngine.tapGameBack,
            recoverToEstate: () => gameEngine.recoverToEstate(
              tapGameBack: gameEngine.tapGameBack,
              closeDialog: gameEngine.closeModalDialog,
              muteNotice: gameEngine.muteEstateNotice,
            ),
            recordActivity: (activity, count) async {
              final counts = scheduler.confirmedAttempts.putIfAbsent(
                scheduler.key(profile), () => <String, int>{},
              );
              counts.update('Phủ trạch · $activity', (previous) => previous + count,
                ifAbsent: () => count,
              );
              await scheduler.save();
            },
          ),
          'Binh khố' => gameEngine.craftFreeEquipment(
            limit: limit!,
            tapGameBack: gameEngine.tapGameBack,
          ),
          'Hoàng cung' => gameEngine.collectImperialCourtReward(
            tapGameBack: gameEngine.tapGameBack,
          ),
          'Lưu đày' => gameEngine.collectExileReward(
            hasReadyBadge: gameEngine.exileReadyBadge,
            tapGameBack: gameEngine.tapGameBack,
          ),
          'Nhà lao' => () async {
            final plan = scheduler.resolvePrisonPlan(profile);
            if (plan.skip) {
              await scheduler.recordPrisonCycleStep(
                profile,
                cycleDay: plan.cycleDay,
              );
              return (outcome: TaskOutcome.noFreeAttempts, confirmedAttempts: 0);
            }
            final res = await gameEngine.runPrison(
              ensureQuickEducation: gameEngine.ensureQuickEducation,
              tapGameBack: gameEngine.tapGameBack,
              maxPrisoners: plan.maxPrisoners,
            );
            if (res.outcome == TaskOutcome.completed ||
                res.outcome == TaskOutcome.noFreeAttempts) {
              await scheduler.recordPrisonCycleStep(
                profile,
                cycleDay: plan.cycleDay,
              );
            }
            return res;
          }(),
          'Thảo phạt' || 'Thông thương' => gameEngine.runQuickResourceTask(
            task: task,
            limit: limit!,
            tapGameBack: gameEngine.tapGameBack,
          ),
          'Thăm hỏi' => gameEngine.runVisits(
            tapGameBack: gameEngine.tapGameBack,
          ),
          'Tàng Kinh Các' => gameEngine.inviteLibraryTutor(
            tapGameBack: gameEngine.tapGameBack,
          ),
          'Thư viện' => gameEngine.runLibraryStudy(
            tapGameBack: gameEngine.tapGameBack,
            preferredRetainers: libraryPrefs.getStringList(
                  'library_retainers:${scheduler.key(profile)}',
                ) ??
                const <String>[],
            onRememberRetainers: (retainers) async {
              await libraryPrefs.setStringList(
                'library_retainers:${scheduler.key(profile)}',
                retainers,
              );
            },
          ),
          'Bảng xếp hạng' => gameEngine.collectRankingWorship(
            tapGameBack: gameEngine.tapGameBack,
          ),
          'Hòm thư' => gameEngine.collectDailyMail(
            tapGameBack: gameEngine.tapGameBack,
            closeDialog: gameEngine.closeModalDialog,
          ),
          'Trưng thu quan phủ' => gameEngine.collectQuanPhuStrongholds(
            tapGameBack: gameEngine.tapGameBack,
          ),
          'Tự ngồi phủ' => gameEngine.sitQuanPhuEstate(
            profile: profile,
            config: scheduler.sitPhuConfig,
            tapGameBack: gameEngine.tapGameBack,
          ),
          'Tự ngồi quan/thư/thương' => gameEngine.sitQuanPhuInstitutes(
            profile: profile,
            config: scheduler.sitInstitutesConfig,
            tapGameBack: gameEngine.tapGameBack,
          ),
          'Nhất kỵ đương thiên' => gameEngine.runNhatKyDuongThien(
            config: scheduler.nhatKyConfig,
            tapGameBack: gameEngine.tapGameBack,
          ),
          _ => throw StateError('Unsupported task: $task'),
            };
          } on Object catch (error) {
            gameEngine.loginIssue ??= 'Lỗi tác vụ $task: $error';
            return (outcome: TaskOutcome.uncertain, confirmedAttempts: 0);
          }
        },
        recoverAfterFailure: () async {
          try {
            return await gameEngine.recoverToEstate(
              tapGameBack: gameEngine.tapGameBack,
              closeDialog: gameEngine.closeModalDialog,
              muteNotice: gameEngine.muteEstateNotice,
            );
          } on Object catch (error) {
            gameEngine.loginIssue ??= 'Lỗi khôi phục Phủ trạch: $error';
            return false;
          }
        },
        onUpdate: () {
          if (scheduler.activeTask != null) lastTask = scheduler.activeTask;
          if (scheduler.activeProfile != null) {
            final p = selectedProfiles
                .where((e) => scheduler.key(e) == scheduler.activeProfile)
                .firstOrNull;
            if (p != null) lastProfile = p.username;
          }
          _syncOverlayStatus();
          if (mounted) setState(() {});
        },
      );
      if (mounted && scheduler.skippedReasons.isNotEmpty) {
        final detail = gameEngine.loginIssue?.trim();
        setState(() {
          _autoMessage =
              'Đã chạy xong lượt (bỏ qua: ${scheduler.skippedReasons.join(', ')}).'
              '${detail == null || detail.isEmpty ? '' : '\n$detail'}';
        });
      } else if (mounted &&
          _autoMessage == null &&
          (scheduler.status == 'Task needs review' ||
              scheduler.status == 'Login needs review')) {
        setState(() {
          _autoMessage = gameEngine.loginIssue ??
              'Tạm dừng ở ${lastProfile ?? 'tài khoản'} (${lastTask ?? 'tác vụ'}): chưa xác nhận được màn hình.';
        });
      }
    } on Object catch (error) {
      if (mounted) {
        final issue = gameEngine.loginIssue?.trim();
        setState(() {
          _autoMessage = issue == null || issue.isEmpty
              ? 'Dừng AUTO: $error'
              : '$issue ($error)';
        });
      }
    } finally {
      if (mounted) setState(() => _autoBusy = false);
      _syncOverlayStatus();
    }
  }

  List<AccountProfile> profiles = [];

  Future<void> loadProfiles() async {
    final saved = await ProfileStorage.load();
    if (!mounted) return;
    setState(() {
      profiles = saved;
    });
  }

  Future<void> saveProfiles() async {
    await ProfileStorage.save(profiles);
  }

  Future<void> changeProfile([int? index]) async {
    final profile = await editProfile(
      context,
      existing: index == null ? null : profiles[index],
    );

    if (!mounted || profile == null) return;

    final duplicate = profiles.asMap().entries.any(
      (entry) =>
        entry.key != index &&
        entry.value.username == profile.username &&
        entry.value.server == profile.server,
    );

    if (duplicate) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Hồ sơ đã tồn tại')),
      );
      return;
    }

    setState(() {
      if (index == null) {
        profiles.add(profile);
      } else {
        profiles[index] = profile;
      }
    });

    await saveProfiles();
  }

  Future<void> deleteProfile(int index) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Xóa hồ sơ?'),
        content: Text(
          '${profiles[index].username} - ${profiles[index].serverCode}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Hủy'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );

    if (!mounted || confirmed != true) return;

    setState(() {
      profiles.removeAt(index);
    });

    await saveProfiles();
  }

  Future<void> selectProfile(int index, bool selected) async {
    final p = profiles[index];

    setState(() {
      profiles[index] = AccountProfile(
        username: p.username,
        server: p.server,
        character: p.character,
        selected: selected,
      );
    });

    await saveProfiles();
  }

  Widget buildProfiles() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'DANH SÁCH HỒ SƠ',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            IconButton(
              onPressed: () => changeProfile(),
              icon: const Icon(Icons.add_circle),
              tooltip: 'Thêm hồ sơ',
            ),
          ],
        ),
        if (profiles.isEmpty)
          const Text('Chưa có hồ sơ. Nhấn + để thêm.'),
        ...profiles.asMap().entries.map((entry) {
          final i = entry.key;
          final p = entry.value;

          return Card(
            child: ListTile(
              leading: Checkbox(
                value: p.selected,
                onChanged: (value) =>
                  selectProfile(i, value ?? false),
              ),
              title: Text(p.username),
              subtitle: Text(
                p.character.isEmpty
                  ? p.serverCode
                  : '${p.serverCode} - ${p.character}',
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: const Icon(Icons.edit),
                    onPressed: () => changeProfile(i),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => deleteProfile(i),
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }

  final Map<String, bool> tasks = {
    'Phủ trạch': true,
    'Thư viện': true,
    'Binh khố': true,
    'Hoàng cung': true,
    'Thảo phạt': true,
    'Lưu đày': true,
    'Thông thương': true,
    'Tàng Kinh Các': true,
    'Thăm hỏi': true,
    'Bảng xếp hạng': false,
    'Nhà lao': true,
    'Hòm thư': false,
    'Trưng thu quan phủ': false,
    'Tự ngồi phủ': false,
    'Tự ngồi quan/thư/thương': false,
    'Nhất kỵ đương thiên': false,
  };

  final _attemptInputs = {
    for (final task in AutoScheduler.configurableLimits)
      task: TextEditingController(),
  };
  SharedPreferences? _attemptPreferences;
  PrisonMode _prisonMode = PrisonMode.everyDayFull;
  AutoSitPhuConfig _sitPhuConfig = const AutoSitPhuConfig();
  AutoSitInstitutesConfig _sitInstitutesConfig =
      const AutoSitInstitutesConfig();
  NhatKyConfig _nhatKyConfig = const NhatKyConfig();
  final _nhatKyRetainerController = TextEditingController();
  final Map<InstituteBranch, TextEditingController> _instituteAccInputs = {
    for (final branch in InstituteBranch.values) branch: TextEditingController(),
  };

  Future<void> _saveNhatKy(NhatKyConfig next) async {
    setState(() => _nhatKyConfig = next);
    scheduler.nhatKyConfig = next;
    await scheduler.save();
  }

  Future<void> _saveSitPhu(AutoSitPhuConfig next) async {
    setState(() => _sitPhuConfig = next);
    scheduler.sitPhuConfig = next;
    await scheduler.save();
  }

  Future<void> _saveSitInstitutes(AutoSitInstitutesConfig next) async {
    setState(() => _sitInstitutesConfig = next);
    scheduler.sitInstitutesConfig = next;
    await scheduler.save();
  }

  List<String> _addAccountName(List<String> current, String raw) {
    final name = raw.trim();
    if (name.isEmpty) return current;
    if (current.any((a) => a.trim().toLowerCase() == name.toLowerCase())) {
      return current;
    }
    return [...current, name];
  }

  List<String> _removeAccountName(List<String> current, String target) {
    return current
        .where((a) => a.trim().toLowerCase() != target.trim().toLowerCase())
        .toList();
  }

  Widget _sitPhuSelector() {
    final availableProfiles = profiles
        .map((p) => p.username.trim())
        .where((u) =>
            u.isNotEmpty &&
            !_sitPhuConfig.accounts
                .any((a) => a.trim().toLowerCase() == u.toLowerCase()))
        .toSet()
        .toList();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DropdownButtonFormField<PhuEstateLevel>(
            initialValue: _sitPhuConfig.level,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Chọn cấp Phủ đệ tự ngồi',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            items: [
              for (final lv in PhuEstateLevel.values)
                DropdownMenuItem(
                  value: lv,
                  child: Text(lv.label),
                ),
            ],
            onChanged: (value) async {
              if (value == null) return;
              await _saveSitPhu(_sitPhuConfig.copyWith(level: value));
            },
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            key: ValueKey('phu_add_${_sitPhuConfig.accounts.length}_${availableProfiles.length}'),
            isExpanded: true,
            decoration: InputDecoration(
              labelText: availableProfiles.isEmpty
                  ? 'Đã hết acc để thêm từ danh sách máy'
                  : 'Thêm acc cài tự động ngồi phủ',
              border: const OutlineInputBorder(),
              isDense: true,
            ),
            items: [
              for (final username in availableProfiles)
                DropdownMenuItem(
                  value: username,
                  child: Text(username),
                ),
            ],
            onChanged: availableProfiles.isEmpty
                ? null
                : (username) async {
                    if (username == null) return;
                    await _saveSitPhu(
                      _sitPhuConfig.copyWith(
                        accounts: _addAccountName(_sitPhuConfig.accounts, username),
                      ),
                    );
                  },
          ),
          const SizedBox(height: 6),
          if (_sitPhuConfig.accounts.isEmpty)
            const Text(
              'Chưa chọn acc nào. Thêm acc có trong máy để tự động ngồi phủ.',
              style: TextStyle(fontSize: 12),
            )
          else
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final acc in _sitPhuConfig.accounts)
                  InputChip(
                    label: Text(acc),
                    onDeleted: () => _saveSitPhu(
                      _sitPhuConfig.copyWith(
                        accounts: _removeAccountName(_sitPhuConfig.accounts, acc),
                      ),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _sitInstitutesSelector() {
    final savedNames = profiles
        .map((p) => p.username.trim())
        .where((u) => u.isNotEmpty)
        .toSet()
        .toList();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Column(
        children: [
          for (final branch in InstituteBranch.values)
            Builder(
              builder: (context) {
                final branchCfg = _sitInstitutesConfig.forBranch(branch);
                final ctrl = _instituteAccInputs[branch]!;
                return Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SwitchListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            'Mục ${branch.shortLabel} (${branch.buildingPrefix})',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          value: branchCfg.enabled,
                          onChanged: (enabled) => _saveSitInstitutes(
                            _sitInstitutesConfig.withBranch(
                              branch,
                              branchCfg.copyWith(enabled: enabled),
                            ),
                          ),
                        ),
                        DropdownButtonFormField<InstituteLevel>(
                          initialValue: branchCfg.level,
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: 'Chọn cấp ${branch.buildingPrefix}',
                            border: const OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: [
                            for (final lv in InstituteLevel.values)
                              DropdownMenuItem(
                                value: lv,
                                child: Text(lv.labelFor(branch)),
                              ),
                          ],
                          onChanged: (value) {
                            if (value == null) return;
                            _saveSitInstitutes(
                              _sitInstitutesConfig.withBranch(
                                branch,
                                branchCfg.copyWith(level: value),
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: ctrl,
                                decoration: InputDecoration(
                                  labelText: 'Điền tên acc (${branch.shortLabel})',
                                  border: const OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            IconButton(
                              tooltip: 'Thêm acc',
                              icon: const Icon(Icons.add_circle),
                              onPressed: () async {
                                final next = _addAccountName(
                                  branchCfg.accounts,
                                  ctrl.text,
                                );
                                ctrl.clear();
                                await _saveSitInstitutes(
                                  _sitInstitutesConfig.withBranch(
                                    branch,
                                    branchCfg.copyWith(accounts: next),
                                  ),
                                );
                              },
                            ),
                            if (savedNames.isNotEmpty)
                              PopupMenuButton<String>(
                                tooltip: 'Chọn acc có sẵn',
                                icon: const Icon(Icons.arrow_drop_down_circle),
                                onSelected: (name) => _saveSitInstitutes(
                                  _sitInstitutesConfig.withBranch(
                                    branch,
                                    branchCfg.copyWith(
                                      accounts: _addAccountName(
                                        branchCfg.accounts,
                                        name,
                                      ),
                                    ),
                                  ),
                                ),
                                itemBuilder: (_) => [
                                  for (final name in savedNames)
                                    PopupMenuItem(
                                      value: name,
                                      child: Text(name),
                                    ),
                                ],
                              ),
                          ],
                        ),
                        if (branchCfg.accounts.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              for (final acc in branchCfg.accounts)
                                InputChip(
                                  label: Text(acc),
                                  onDeleted: () => _saveSitInstitutes(
                                    _sitInstitutesConfig.withBranch(
                                      branch,
                                      branchCfg.copyWith(
                                        accounts: _removeAccountName(
                                          branchCfg.accounts,
                                          acc,
                                        ),
                                      ),
                                    ),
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
    );
  }

  Widget _nhatKySelector() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DropdownButtonFormField<int?>(
            initialValue: _nhatKyConfig.designatedHallLevel,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Võ trường chỉ định (Nhất kỵ)',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            items: [
              const DropdownMenuItem<int?>(
                value: null,
                child: Text('Tự động theo thứ tự', overflow: TextOverflow.ellipsis),
              ),
              for (final entry in NhatKyConfig.hallNames.entries)
                DropdownMenuItem<int?>(
                  value: entry.key,
                  child: Text(entry.value, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (value) => _saveNhatKy(
              value == null
                  ? _nhatKyConfig.copyWith(clearDesignatedHallLevel: true)
                  : _nhatKyConfig.copyWith(designatedHallLevel: value),
            ),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<NhatKyOrder>(
            initialValue: _nhatKyConfig.hallOrder,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Chọn võ trường',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            items: [
              for (final order in NhatKyOrder.values)
                DropdownMenuItem(
                  value: order,
                  child: Text('Võ trường ${order.label.toLowerCase()}',
                      overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (value) {
              if (value != null) {
                _saveNhatKy(_nhatKyConfig.copyWith(hallOrder: value));
              }
            },
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<NhatKyOrder>(
            initialValue: _nhatKyConfig.retainerOrder,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Chọn môn khách',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            items: [
              for (final order in NhatKyOrder.values)
                DropdownMenuItem(
                  value: order,
                  child: Text('Tư chất ${order.label.toLowerCase()}',
                      overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (value) {
              if (value != null) {
                _saveNhatKy(_nhatKyConfig.copyWith(retainerOrder: value));
              }
            },
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _nhatKyRetainerController,
            decoration: const InputDecoration(
              labelText: 'Môn khách chỉ định (để trống nếu tự chọn)',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            onChanged: (value) => _saveNhatKy(
              _nhatKyConfig.copyWith(designatedRetainer: value.trim()),
            ),
          ),
        ],
      ),
    );
  }

  Widget _prisonModeSelector() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: DropdownButtonFormField<PrisonMode>(
        initialValue: _prisonMode,
        isExpanded: true,
        decoration: const InputDecoration(
          labelText: 'Chế độ đánh Nhà lao',
          border: OutlineInputBorder(),
          isDense: true,
        ),
        items: [
          for (final mode in PrisonMode.values)
            DropdownMenuItem(
              value: mode,
              child: Text(mode.label, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (value) async {
          if (value == null) return;
          setState(() => _prisonMode = value);
          scheduler.prisonMode = value;
          await scheduler.save();
        },
      ),
    );
  }

  Future<void> _loadAttemptLimits() async {
    final preferences = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _attemptPreferences = preferences;
      for (final entry in _attemptInputs.entries) {
        final value = preferences.getInt('attempt_limit:${entry.key}');
        if (value != null) entry.value.text = value.toString();
      }
    });
  }

  Widget _attemptLimitField(String task, TextEditingController controller) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: TextFormField(
        controller: controller,
        enabled: _attemptPreferences != null,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: const InputDecoration(
          labelText: 'Số lượt muốn thực hiện',
        ),
        autovalidateMode: AutovalidateMode.onUserInteraction,
        validator: (text) {
          final count = int.tryParse(text ?? '');
          return count == null || count < 1
              ? 'Nhập số lượt lớn hơn 0'
              : null;
        },
        onChanged: (text) async {
          final preferences = _attemptPreferences!;
          final key = 'attempt_limit:$task';
          final count = int.tryParse(text);
          final saved = count != null && count >= 1
              ? await preferences.setInt(key, count)
              : await preferences.remove(key);
          if (!saved && mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Không lưu được số lượt.')),
            );
          }
        },
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    channel.setMethodCallHandler((call) async {
      if (call.method == 'onOverlayCommand') {
        final cmd = call.arguments as String?;
        if (cmd == 'start') {
          await _startAuto();
        } else if (cmd == 'stop') {
          stopAuto();
        } else if (cmd != null && cmd.startsWith('find_seat:')) {
          await _startOverlaySeatSearch(cmd.substring('find_seat:'.length));
        }
      }
    });
    loadProfiles();
    _loadAttemptLimits();
    loadProgress();
    checkAccessibility();
    _accessibilityRetryTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted && !accessibilityEnabled) checkAccessibility();
    });
    checkOverlay();
    checkScreenCapturePermission();
  }

  @override
  void dispose() {
    _accessibilityRetryTimer?.cancel();
    channel.setMethodCallHandler(null);
    gameEngine.stop();
    scheduler.stop();
    for (final controller in _attemptInputs.values) {
      controller.dispose();
    }
    _nhatKyRetainerController.dispose();
    for (final controller in _instituteAccInputs.values) {
      controller.dispose();
    }
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      checkAccessibility();
      checkOverlay();
      checkScreenCapturePermission();
    }
  }

  final GlobalKey tapTestKey = GlobalKey();
  int tapTestCount = 0;

  Future<void> testAutoTap() async {
    final target = tapTestKey.currentContext;
    if (target == null) return;

    final box = target.findRenderObject() as RenderBox;
    final center = box.localToGlobal(
      box.size.center(Offset.zero),
    );
    final ratio = MediaQuery.of(context).devicePixelRatio;

    try {
      final accepted = await channel.invokeMethod<bool>(
        'tap',
        {
          'x': center.dx * ratio,
          'y': center.dy * ratio,
        },
      );

      if (!mounted) return;

      if (accepted != true) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Tap request failed'),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error: $e')),
      );
    }
  }
  Future<void> checkAccessibility() async {
    try {
      final enabled = await channel.invokeMethod<bool>(
        'isAccessibilityEnabled',
      );

      if (!mounted) return;

      setState(() {
        accessibilityEnabled = enabled ?? false;
      });
    } on PlatformException {
      if (!mounted) return;
      setState(() {
        accessibilityEnabled = false;
      });
    } on MissingPluginException {
      if (!mounted) return;
      setState(() {
        accessibilityEnabled = false;
      });
    }
  }

  Future<void> checkOverlay() async {
    try {
      final allowed = await channel.invokeMethod<bool>('canDrawOverlays') ?? false;
      final visible = await channel.invokeMethod<bool>('isOverlayVisible') ?? false;
      if (!mounted) return;
      setState(() {
        canDrawOverlays = allowed;
        overlayVisible = visible;
      });
    } on PlatformException {
      if (!mounted) return;
      setState(() {
        canDrawOverlays = false;
        overlayVisible = false;
      });
    } on MissingPluginException {
      if (!mounted) return;
      setState(() {
        canDrawOverlays = false;
        overlayVisible = false;
      });
    }
  }

  Future<void> toggleOverlay() async {
    try {
      if (!canDrawOverlays) {
        await channel.invokeMethod('openOverlaySettings');
        return;
      }
      if (overlayVisible) {
        await channel.invokeMethod('hideOverlay');
      } else {
        await channel.invokeMethod('showOverlay');
        await _syncOverlayStatus();
      }
      await checkOverlay();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Lỗi nút nổi: $e')),
      );
    }
  }

  Future<void> checkScreenCapturePermission() async {
    try {
      final needed = await channel.invokeMethod<bool>(
            'needsScreenCapturePermission',
          ) ??
          false;
      if (!mounted) return;
      setState(() {
        needsScreenCapturePermission = needed;
      });
    } on PlatformException {
      if (!mounted) return;
      setState(() {
        needsScreenCapturePermission = false;
      });
    } on MissingPluginException {
      if (!mounted) return;
      setState(() {
        needsScreenCapturePermission = false;
      });
    }
  }

  Future<void> requestScreenCapturePermission() async {
    try {
      await channel.invokeMethod<bool>('requestScreenCapturePermission');
      await checkScreenCapturePermission();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Lỗi quyền chụp màn hình: $e')),
      );
    }
  }

  Future<void> openAccessibilitySettings() async {
    try {
      await channel.invokeMethod('openAccessibilitySettings');
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Lỗi: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'TLQLG',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        backgroundColor: const Color(0xFF8B6508),
        foregroundColor: Colors.white,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            color: const Color(0xFFFFF3D6),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'TRUNG TÂM ĐIỀU KHIỂN',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    accessibilityEnabled
                        ? 'Trợ năng: Đã kết nối'
                        : 'Trợ năng: Chưa kết nối',
                    style: TextStyle(
                      color: accessibilityEnabled
                          ? Colors.green
                          : Colors.red,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 10),
                  ElevatedButton(
                    onPressed: openAccessibilitySettings,
                    child: const Text('CÀI ĐẶT TRỢ NĂNG'),
                  ),
                  ElevatedButton(
                    onPressed: accessibilityEnabled
                        ? testAutoTap
                        : null,
                    child: const Text('TEST AUTO TAP'),
                  ),
                  OutlinedButton(
                    key: tapTestKey,
                    onPressed: () {
                      setState(() {
                        tapTestCount++;
                      });
                    },
                    child: Text('Tap count: $tapTestCount'),
                  ),
                  ElevatedButton(
                    onPressed: accessibilityEnabled
                        ? () async {
                            final messenger = ScaffoldMessenger.of(context);
                            try {
                              final lines = await channel.invokeListMethod<String>(
                                'testGameOCR',
                              ).timeout(const Duration(seconds: 30));

                              if (!context.mounted) return;

                              await showDialog<void>(
                                context: context,
                                builder: (context) => AlertDialog(
                                  title: Text('OCR: ${lines?.length ?? 0}'),
                                  content: SingleChildScrollView(
                                    child: SelectableText(
                                      lines?.join('\n') ?? 'No text detected',
                                    ),
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () => Navigator.pop(context),
                                      child: const Text('OK'),
                                    ),
                                  ],
                                ),
                              );
                            } catch (e) {
                              if (!mounted) return;
                              messenger.showSnackBar(
                                SnackBar(content: Text('Lỗi OCR: $e')),
                              );
                            }
                          }
                        : null,
                    child: const Text('KIỂM THỬ OCR'),
                  ),
                  TextButton(
                    onPressed: () {
                      checkAccessibility();
                      checkOverlay();
                      checkScreenCapturePermission();
                    },
                    child: const Text('Kiểm tra kết nối'),
                  ),
                  if (needsScreenCapturePermission)
                    OutlinedButton.icon(
                      onPressed: requestScreenCapturePermission,
                      icon: const Icon(Icons.screenshot),
                      label: const Text('CẤP QUYỀN CHỤP MÀN HÌNH (ANDROID < 11)'),
                    ),
                  OutlinedButton.icon(
                    onPressed: toggleOverlay,
                    icon: Icon(
                      overlayVisible ? Icons.layers_clear : Icons.layers,
                    ),
                    label: Text(
                      !canDrawOverlays
                          ? 'CẤP QUYỀN NÚT NỔI TRÊN GAME'
                          : overlayVisible
                              ? 'ẨN NÚT NỔI TRÊN GAME'
                              : 'BẬT NÚT NỔI TRÊN GAME',
                    ),
                  ),
                  FilledButton(
                    onPressed: accessibilityEnabled && !_autoBusy ? _startAuto : null,
                    child: const Text('Chạy AUTO'),
                  ),
                  if (_autoBusy)
                    OutlinedButton(onPressed: stopAuto, child: const Text('Dừng AUTO')),
                  if (_autoMessage != null)
                    Text(
                      _autoMessage!,
                      style: const TextStyle(color: Color(0xFF35270E)),
                    ),
                  if (scheduler.activeTask != null) Text(scheduler.activeTask!),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          buildProfiles(),
          const SizedBox(height: 16),
          const Text(
            'DANH SÁCH NHIỆM VỤ',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          for (final task in tasks.entries)
            Card(
              child: Column(
                children: [
                  SwitchListTile(
                    secondary: const Icon(
                      Icons.task_alt,
                      color: Color(0xFF8B6508),
                    ),
                    title: Text(task.key),
                    subtitle: (task.key == 'Bảng xếp hạng' ||
                            task.key == 'Hòm thư' ||
                            task.key == 'Thư viện' ||
                            task.key == 'Trưng thu quan phủ' ||
                            task.key == 'Tự ngồi phủ' ||
                            task.key == 'Tự ngồi quan/thư/thương' ||
                            task.key == 'Nhất kỵ đương thiên')
                        ? const Text('Tùy chọn mới (tự động nhận & ngồi)')
                        : null,
                    value: task.value,
                    onChanged: (value) {
                      setState(() => tasks[task.key] = value);
                    },
                  ),
                  if (task.value && _attemptInputs.containsKey(task.key))
                    _attemptLimitField(task.key, _attemptInputs[task.key]!),
                  if (task.value && task.key == 'Nhà lao')
                    _prisonModeSelector(),
                  if (task.value && task.key == 'Tự ngồi phủ')
                    _sitPhuSelector(),
                  if (task.value && task.key == 'Tự ngồi quan/thư/thương')
                    _sitInstitutesSelector(),
                  if (task.value && task.key == 'Nhất kỵ đương thiên')
                    _nhatKySelector(),
                ],
              ),
            ),
        ],
      ),
    );
  }
}








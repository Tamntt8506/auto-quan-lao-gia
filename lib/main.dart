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
      title: 'Auto Quan',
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

  final scheduler = AutoScheduler();
  final gameEngine = GameEngine();

  Future<void> loadProgress() async {
    await scheduler.load();
    if (mounted) setState(() {});
  }

  void stopAuto() {
    gameEngine.stop();
    scheduler.stop();
    if (mounted) setState(() {});
  }

  bool _autoBusy = false;
  String? _autoMessage;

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
    const supported = {'Phủ trạch', 'Binh khố', 'Hoàng cung', 'Lưu đày', 'Nhà lao', 'Thăm hỏi', 'Tàng Kinh Các', 'Thảo phạt', 'Thông thương'};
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
    gameEngine.reset();
    try {
      await scheduler.load();
      if (gameEngine.cancelled) return;
      if (!await gameEngine.openGame()) {
        if (mounted) setState(() => _autoMessage = 'Không mở được game.');
        return;
      }
      if (gameEngine.cancelled) return;
      await scheduler.run(
        profiles: selectedProfiles,
        tasks: selectedTasks,
        requestedLimits: requestedLimits,
        login: (profile) async {
          final outcome = await gameEngine.loginRecognizedProfile(profile);
          final issue = gameEngine.loginIssue;
          if (mounted && outcome == TaskOutcome.uncertain && issue != null) {
            setState(() => _autoMessage = issue);
          }
          return outcome;
        },
        execute: (profile, task, limit) => switch (task) {
          'Phủ trạch' => gameEngine.runEstate(
            tapGameBack: gameEngine.tapGameBack,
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
          'Nhà lao' => gameEngine.runPrison(
            ensureQuickEducation: gameEngine.ensureQuickEducation,
            tapGameBack: gameEngine.tapGameBack,
          ),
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
          _ => throw StateError('Unsupported task: $task'),
        },
        onUpdate: () {
          if (mounted) setState(() {});
        },
      );
    } on Exception {
      if (mounted) {
        setState(() {
          _autoMessage = gameEngine.loginIssue ??
              'Dừng AUTO vì không xác nhận được màn hình.';
        });
      }
    } finally {
      if (mounted) setState(() => _autoBusy = false);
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
    'Binh khố': true,
    'Hoàng cung': true,
    'Lưu đày': true,
    'Thông thương': true,
    'Nhà lao': true,
    'Thăm hỏi': true,
    'Tàng Kinh Các': true,
    'Thảo phạt': true,
  };

  final _attemptInputs = {
    for (final task in AutoScheduler.configurableLimits)
      task: TextEditingController(),
  };
  SharedPreferences? _attemptPreferences;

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
    loadProfiles();
    _loadAttemptLimits();
    loadProgress();
    checkAccessibility();
  }

  @override
  void dispose() {
    gameEngine.stop();
    scheduler.stop();
    for (final controller in _attemptInputs.values) {
      controller.dispose();
    }
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      checkAccessibility();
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
          'AUTO QUAN LÃO GIA',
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
                            try {
                              final lines = await channel.invokeListMethod<String>(
                                'testGameOCR',
                              ).timeout(const Duration(seconds: 30));

                              if (!mounted) return;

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
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('Lỗi OCR: $e')),
                              );
                            }
                          }
                        : null,
                    child: const Text('KIỂM THỬ OCR'),
                  ),
                  TextButton(
                    onPressed: checkAccessibility,
                    child: const Text('Kiểm tra kết nối'),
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
                    value: task.value,
                    onChanged: (value) {
                      setState(() => tasks[task.key] = value);
                    },
                  ),
                  if (task.value && _attemptInputs.containsKey(task.key))
                    _attemptLimitField(task.key, _attemptInputs[task.key]!),
                ],
              ),
            ),
        ],
      ),
    );
  }
}








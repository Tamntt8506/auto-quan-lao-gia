import 'game_engine.dart';
import 'auto_scheduler.dart';
import 'remote_dashboard.dart';
import 'profile_editor.dart';
import 'account_profile.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    loadProfiles();
    loadProgress();
    checkAccessibility();
  }

  @override
  void dispose() {
    gameEngine.stop();
    scheduler.stop();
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
                  const Text(
                    'Tự động hóa: Đang phát triển',
                  ),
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
          ...tasks.entries.map(
            (task) => Card(
              child: SwitchListTile(
                secondary: const Icon(
                  Icons.task_alt,
                  color: Color(0xFF8B6508),
                ),
                title: Text(task.key),
                value: task.value,
                onChanged: (value) {
                  setState(() {
                    tasks[task.key] = value;
                  });
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}








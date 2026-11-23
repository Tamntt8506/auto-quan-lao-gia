
import 'package:material_ui/material_ui.dart';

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
      home: const HomePage(),
    );
  }
}

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  final List<String> tasks = const [
    'Phủ trạch',
    'Binh khố',
    'Hoàng cung',
    'Lưu đày',
    'Thông thương',
    'Nhà lao',
    'Thăm hỏi',
    'Tàng Kinh Các',
    'Thảo phạt',
  ];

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
            child: const Padding(
              padding: EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'TRUNG TÂM ĐIỀU KHIỂN',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  SizedBox(height: 10),
                  Text('Trạng thái: Chưa kết nối trò chơi'),
                  Text('Tài khoản: Chưa chọn'),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'DANH SÁCH NHIỆM VỤ',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          ...tasks.map(
                (task) => Card(
              child: ListTile(
                leading: const Icon(Icons.task_alt, color: Color(0xFF8B6508)),
                title: Text(task),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Đã chọn nhiệm vụ: $task')),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

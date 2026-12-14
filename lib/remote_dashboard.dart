import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'account_profile.dart';
import 'auto_scheduler.dart';
import 'companion_tools.dart';

/// Implement this interface with an authenticated transport before enabling remote commands.
abstract class RemoteTransport {
  Stream<RemoteSnapshot> watch();
  Future<void> command(String deviceId, String action);
}
class RemoteSnapshot {
  final String deviceId, name, status;
  final DateTime lastSeen;
  final List<String> progress;
  const RemoteSnapshot({required this.deviceId, required this.name,
    required this.status, required this.lastSeen, this.progress = const []});
}

/// Wrap the existing home screen, preserving its profile editor and accessibility controls.
class AutoModeShell extends StatefulWidget {
  final Widget executor;
  final RemoteTransport? transport;
  const AutoModeShell({super.key, required this.executor, this.transport});
  @override
  State<AutoModeShell> createState() => _AutoModeShellState();
}
class _AutoModeShellState extends State<AutoModeShell> {
  String? mode;
  bool loaded = false;
  int tab = 0;
  final tasks = <String>['Phủ trạch','Binh khố','Hoàng cung','Lưu đày','Thông thương','Nhà lao','Thăm hỏi','Tàng Kinh Các','Thư viện','Thảo phạt','Bảng xếp hạng','Hòm thư'];
  List<AccountProfile> profiles = [];
  AutoScheduler? scheduler;
  bool loadingProgress = false;
  bool progressLoadFailed = false;
  bool busy = false;
  @override
  void initState() { super.initState(); restore(); }
  Future<void> restore() async {
    final p = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() { mode = p.getString('auto_quan_mode'); loaded = true; });
  }
  Future<void> choose(String value) async {
    final p = await SharedPreferences.getInstance();
    if (!await p.setString('auto_quan_mode', value)) return;
    if (!mounted) return;
    setState(() { mode = value; tab = 0; });
  }
  Future<void> refreshLocal() async {
    if (loadingProgress) return;
    setState(() {
      loadingProgress = true;
      progressLoadFailed = false;
    });
    try {
      final data = await ProfileStorage.load();
      final saved = AutoScheduler();
      await saved.load();
      if (!mounted) return;
      setState(() {
        profiles = data;
        scheduler = saved;
      });
    } catch (_) {
      if (mounted) setState(() => progressLoadFailed = true);
    } finally {
      if (mounted) setState(() => loadingProgress = false);
    }
  }
  Widget panel(Widget child) => Card(child: Padding(padding: const EdgeInsets.all(16), child: child));
  Widget settings() => ListView(padding: const EdgeInsets.all(16), children: [
    panel(const ListTile(leading: Icon(Icons.timer), title: Text('Đăng nhập trùng'), subtitle: Text('Thử lại sau 60 phút • lưu tiến độ từng hồ sơ'))),
    panel(ListTile(leading: const Icon(Icons.swap_horiz), title: const Text('Đổi chế độ'), subtitle: Text(mode == 'executor' ? 'Thực thi' : 'Điều khiển từ xa'), onTap: () => choose(mode == 'executor' ? 'remote' : 'executor'))),
    panel(const ListTile(leading: Icon(Icons.security), title: Text('Bảo mật'), subtitle: Text('Không đồng bộ mật khẩu game. Kết nối từ xa cần xác thực.'))),
  ]);
  Widget remote() => StreamBuilder<RemoteSnapshot>(stream: widget.transport?.watch(), builder: (context, snapshot) {
    final d = snapshot.data;
    final online = d != null && !snapshot.hasError && DateTime.now().difference(d.lastSeen).inSeconds < 30;
    return ListView(padding: const EdgeInsets.all(16), children: [
      panel(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.desktop_windows), title: Text(d?.name ?? 'Chưa liên kết thiết bị'), subtitle: Text(online ? 'Có kết nối gần đây' : 'Ngoại tuyến / chưa xác minh')),
        Text(d?.status ?? 'Chưa có dữ liệu từ máy tính', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 16),
        if (tab == 0) Row(children: [
          Expanded(child: FilledButton(onPressed: online && !busy ? () => send(d!.deviceId, 'start') : null, child: const Text('Chạy'))),
          const SizedBox(width: 8), Expanded(child: OutlinedButton(onPressed: online && !busy ? () => send(d!.deviceId, 'pause') : null, child: const Text('Tạm dừng'))),
        ]),
        if (tab == 1) const Text('Ghép nối thiết bị sẽ được mở khi tích hợp dịch vụ xác thực.'),
      ])),
      if (tab != 1) for (final line in d?.progress ?? <String>[]) panel(Text(line)),
      if (widget.transport == null) const Padding(padding: EdgeInsets.all(12), child: Text('Chưa cấu hình kết nối từ xa. Không có lệnh nào được gửi.')),
    ]);
  });
  Future<void> send(String id, String action) async {
    setState(() => busy = true);
    try { await widget.transport!.command(id, action); if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Đã gửi lệnh; chờ thiết bị báo trạng thái.'))); }
    catch (_) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Không gửi được lệnh.'))); }
    finally { if (mounted) setState(() => busy = false); }
  }
  Widget localProgress() {
    final saved = scheduler;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        OutlinedButton.icon(
          onPressed: loadingProgress ? null : refreshLocal,
          icon: const Icon(Icons.refresh),
          label: const Text('Cập nhật tiến độ'),
        ),
        if (loadingProgress) const LinearProgressIndicator(),
        if (progressLoadFailed)
          const Text('Không tải được tiến độ. Hãy thử cập nhật lại.'),
        if (saved != null && profiles.isEmpty && !progressLoadFailed)
          const Text('Chưa có hồ sơ.'),
        if (saved != null && !progressLoadFailed)
          for (final profile in profiles) profileProgress(saved, profile),
      ],
    );
  }

  Widget profileProgress(AutoScheduler saved, AccountProfile profile) {
    final key = saved.key(profile);
    final counts = saved.confirmedAttempts[key] ?? const <String, int>{};
    final interrupted = saved.interrupted[key];
    final noFreeAttempts = saved.noFreeAttempts[key] ?? const <String>{};
    final waiting = saved.remaining(profile);
    final total = counts.entries
        .where((entry) => !entry.key.startsWith('Phủ trạch · '))
        .fold(0, (sum, entry) => sum + entry.value);

    return ExpansionTile(
      title: Text('${profile.username} · ${profile.serverCode}'),
      subtitle: Text(
        waiting > Duration.zero
            ? 'Chờ đăng nhập lại: ${(waiting.inSeconds + 59) ~/ 60} phút'
            : 'Tổng số lượt đã thực hiện: $total',
      ),
      children: [
        for (final task in {...tasks, ...counts.keys, ...noFreeAttempts})
          ListTile(
            dense: true,
            title: Text(task),
            subtitle: Text(
              [
                'Đã thực hiện: ${counts[task] ?? 0} lượt',
                if (interrupted == task) 'Lượt gần nhất chưa xác nhận kết quả',
                if (noFreeAttempts.contains(task)) 'Lần kiểm tra gần nhất: hết lượt miễn phí',
              ].join(' · '),
            ),
          ),
      ],
    );
  }
  @override
  Widget build(BuildContext context) {
    final theme = ThemeData(useMaterial3: true, brightness: Brightness.dark, colorSchemeSeed: const Color(0xffDDB66B), scaffoldBackgroundColor: const Color(0xff10141C));
    return Theme(data: theme, child: !loaded ? const Scaffold(body: Center(child: CircularProgressIndicator())) : mode == null ? Scaffold(body: SafeArea(child: Center(child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(24), children: [
      const Icon(Icons.workspace_premium, size: 64, color: Color(0xffDDB66B)),
      const Text('AUTO QUAN LÃO GIA', textAlign: TextAlign.center, style: TextStyle(fontSize: 24, color: Color(0xffDDB66B))),
      const SizedBox(height: 24),
      panel(ListTile(leading: const Icon(Icons.smart_toy), title: const Text('CHẾ ĐỘ THỰC THI'), subtitle: const Text('Chạy game trên thiết bị này'), onTap: () => choose('executor'))),
      panel(ListTile(leading: const Icon(Icons.phone_android), title: const Text('CHẾ ĐỘ ĐIỀU KHIỂN'), subtitle: const Text('Quản lý thiết bị từ xa'), onTap: () => choose('remote'))),
    ])))) : Scaffold(
      appBar: AppBar(title: Text(mode == 'executor' ? 'AUTO QUAN • Thực thi' : 'AUTO QUAN • Remote')),
      body: mode == 'executor' ? IndexedStack(index: tab, children: [widget.executor, const CompanionToolsPage(), localProgress(), settings()]) : tab == 3 ? settings() : remote(),
      bottomNavigationBar: NavigationBar(selectedIndex: tab, onDestinationSelected: (i) {setState(() => tab = i); if (mode == 'executor' && i == 2) refreshLocal();}, destinations: mode == 'executor' ? const [NavigationDestination(icon: Icon(Icons.smart_toy), label: 'Thực thi'), NavigationDestination(icon: Icon(Icons.calculate), label: 'Trợ lý'), NavigationDestination(icon: Icon(Icons.list_alt), label: 'Tiến độ'), NavigationDestination(icon: Icon(Icons.settings), label: 'Cài đặt')] : const [NavigationDestination(icon: Icon(Icons.dashboard), label: 'Tổng quan'), NavigationDestination(icon: Icon(Icons.monitor), label: 'Thiết bị'), NavigationDestination(icon: Icon(Icons.people), label: 'Hồ sơ'), NavigationDestination(icon: Icon(Icons.settings), label: 'Cài đặt')]),
    ));
  }
}

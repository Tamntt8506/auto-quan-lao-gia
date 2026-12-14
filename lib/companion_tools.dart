import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class CompanionCalculator {
  /// Estimates power gain from pills (đan dược) and aptitude books (sách tư chất).
  /// In Quan Lão Gia, each aptitude point scales roughly with retainer level.
  static ({int pillPower, int bookPower, int totalPower}) estimatePowerGain({
    required int retainerLevel,
    required int smallPills,
    required int mediumPills,
    required int largePills,
    required int aptitudeScrolls,
    required int successRatePercent,
  }) {
    final level = math.max(1, retainerLevel);
    final pillPower =
        smallPills * 100 + mediumPills * 500 + largePills * 2000;
    final expectedAptitude =
        (aptitudeScrolls * successRatePercent.clamp(0, 100) / 100.0);
    // Approximate per-aptitude attribute gain across mid/high levels.
    final factor = level * 15 + 50;
    final bookPower = (expectedAptitude * factor).round();
    return (
      pillPower: pillPower,
      bookPower: bookPower,
      totalPower: pillPower + bookPower,
    );
  }

  /// Estimates intimacy (Thân mật) and charm (Mị lực) points from gift items.
  static ({int intimacy, int charm}) estimateConfidantGain({
    required int jadeHairpin, // +1 thân mật
    required int emeraldRing, // +2 thân mật
    required int goldLock, // +5 thân mật
    required int flowerSachet, // +1 mị lực
    required int silkFan, // +2 mị lực
    required int pearlBox, // +5 mị lực
  }) {
    final intimacy =
        jadeHairpin * 1 + emeraldRing * 2 + goldLock * 5;
    final charm =
        flowerSachet * 1 + silkFan * 2 + pearlBox * 5;
    return (intimacy: intimacy, charm: charm);
  }

  /// Computes safe campaign stages available without starving Thảo phạt troops.
  static ({int usableSoldiers, int safeStages}) estimateSafeCampaign({
    required int currentSoldiers,
    required int reserveForSuppression,
    required int avgCostPerStage,
  }) {
    final usable = math.max(0, currentSoldiers - reserveForSuppression);
    final cost = math.max(1, avgCostPerStage);
    return (usableSoldiers: usable, safeStages: usable ~/ cost);
  }

  /// Returns the duration until the next daily boss window (12:00 or 20:00 local time).
  static ({String label, Duration remaining, bool isActive}) nextDailyBoss(
    DateTime now,
  ) {
    final noonStart = DateTime(now.year, now.month, now.day, 12, 0);
    final noonEnd = DateTime(now.year, now.month, now.day, 14, 0);
    final eveningStart = DateTime(now.year, now.month, now.day, 20, 0);
    final eveningEnd = DateTime(now.year, now.month, now.day, 21, 0);

    if (!now.isBefore(noonStart) && now.isBefore(noonEnd)) {
      return (
        label: 'Phó bản trưa (12:00 - 14:00)',
        remaining: noonEnd.difference(now),
        isActive: true,
      );
    }
    if (!now.isBefore(eveningStart) && now.isBefore(eveningEnd)) {
      return (
        label: 'Phó bản tối (20:00 - 21:00)',
        remaining: eveningEnd.difference(now),
        isActive: true,
      );
    }
    if (now.isBefore(noonStart)) {
      return (
        label: 'Phó bản trưa (12:00)',
        remaining: noonStart.difference(now),
        isActive: false,
      );
    }
    if (now.isBefore(eveningStart)) {
      return (
        label: 'Phó bản tối (20:00)',
        remaining: eveningStart.difference(now),
        isActive: false,
      );
    }
    final tomorrowNoon = noonStart.add(const Duration(days: 1));
    return (
      label: 'Phó bản trưa ngày mai (12:00)',
      remaining: tomorrowNoon.difference(now),
      isActive: false,
    );
  }
}

class CompanionToolsPage extends StatefulWidget {
  const CompanionToolsPage({super.key});

  @override
  State<CompanionToolsPage> createState() => _CompanionToolsPageState();
}

class _CompanionToolsPageState extends State<CompanionToolsPage> {
  static const _timersKey = 'companion_timers_v1';
  static const _timerPresets = <({String id, String title, int minutes})>[
    (id: 'affairs', title: 'Chính vụ / Hoa An / Tri Kỷ', minutes: 30),
    (id: 'academy', title: 'Thư phòng (Học viện 3h)', minutes: 180),
    (id: 'visits', title: 'Hồi Thể lực Thăm hỏi', minutes: 30),
    (id: 'banquet', title: 'Yến hội Tửu lầu', minutes: 60),
  ];

  final Map<String, int> _timerEndMs = {};
  Timer? _ticker;

  // Power calculator controllers
  final _levelCtrl = TextEditingController(text: '250');
  final _smallPillCtrl = TextEditingController(text: '20');
  final _medPillCtrl = TextEditingController(text: '10');
  final _largePillCtrl = TextEditingController(text: '5');
  final _scrollCtrl = TextEditingController(text: '15');
  final _rateCtrl = TextEditingController(text: '60');

  // Confidant calculator controllers
  final _hairpinCtrl = TextEditingController(text: '10');
  final _ringCtrl = TextEditingController(text: '5');
  final _lockCtrl = TextEditingController(text: '2');
  final _sachetCtrl = TextEditingController(text: '10');
  final _fanCtrl = TextEditingController(text: '5');
  final _pearlCtrl = TextEditingController(text: '2');

  // Campaign safety calculator controllers (in thousands / exact numbers)
  final _soldiersCtrl = TextEditingController(text: '5000000');
  final _reserveCtrl = TextEditingController(text: '2000000');
  final _stageCostCtrl = TextEditingController(text: '120000');

  @override
  void initState() {
    super.initState();
    _loadTimers();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    for (final c in [
      _levelCtrl,
      _smallPillCtrl,
      _medPillCtrl,
      _largePillCtrl,
      _scrollCtrl,
      _rateCtrl,
      _hairpinCtrl,
      _ringCtrl,
      _lockCtrl,
      _sachetCtrl,
      _fanCtrl,
      _pearlCtrl,
      _soldiersCtrl,
      _reserveCtrl,
      _stageCostCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadTimers() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_timersKey);
    if (raw == null || !mounted) return;
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    setState(() {
      _timerEndMs.clear();
      for (final e in decoded.entries) {
        if (e.value is int) _timerEndMs[e.key] = e.value as int;
      }
    });
  }

  Future<void> _saveTimers() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_timersKey, jsonEncode(_timerEndMs));
  }

  Future<void> _startTimer(String id, int minutes) async {
    setState(() {
      _timerEndMs[id] =
          DateTime.now().add(Duration(minutes: minutes)).millisecondsSinceEpoch;
    });
    await _saveTimers();
  }

  Future<void> _clearTimer(String id) async {
    setState(() => _timerEndMs.remove(id));
    await _saveTimers();
  }

  int _num(TextEditingController c) => int.tryParse(c.text.trim()) ?? 0;

  String _formatDuration(Duration d) {
    final total = d.inSeconds < 0 ? 0 : d.inSeconds;
    final h = (total ~/ 3600).toString().padLeft(2, '0');
    final m = ((total % 3600) ~/ 60).toString().padLeft(2, '0');
    final s = (total % 60).toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  String _formatInt(int value) {
    final s = value.toString();
    final buf = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write('.');
      buf.write(s[i]);
    }
    return buf.toString();
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final boss = CompanionCalculator.nextDailyBoss(now);
    final power = CompanionCalculator.estimatePowerGain(
      retainerLevel: _num(_levelCtrl),
      smallPills: _num(_smallPillCtrl),
      mediumPills: _num(_medPillCtrl),
      largePills: _num(_largePillCtrl),
      aptitudeScrolls: _num(_scrollCtrl),
      successRatePercent: _num(_rateCtrl),
    );
    final confidant = CompanionCalculator.estimateConfidantGain(
      jadeHairpin: _num(_hairpinCtrl),
      emeraldRing: _num(_ringCtrl),
      goldLock: _num(_lockCtrl),
      flowerSachet: _num(_sachetCtrl),
      silkFan: _num(_fanCtrl),
      pearlBox: _num(_pearlCtrl),
    );
    final campaign = CompanionCalculator.estimateSafeCampaign(
      currentSoldiers: _num(_soldiersCtrl),
      reserveForSuppression: _num(_reserveCtrl),
      avgCostPerStage: _num(_stageCostCtrl),
    );

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.alarm, color: Color(0xffDDB66B)),
                    SizedBox(width: 8),
                    Text(
                      'ĐỒNG HỒ PHÓ BẢN & NHẮC VIỆC',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: boss.isActive
                        ? const Color(0x334CAF50)
                        : const Color(0x22DDB66B),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          boss.isActive
                              ? 'ĐANG MỞ: ${boss.label}'
                              : 'Sắp tới: ${boss.label}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      Text(
                        _formatDuration(boss.remaining),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Color(0xffDDB66B),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                for (final preset in _timerPresets) ...[
                  Builder(
                    builder: (context) {
                      final endMs = _timerEndMs[preset.id];
                      final remMs = endMs == null
                          ? 0
                          : endMs - now.millisecondsSinceEpoch;
                      final active = endMs != null && remMs > 0;
                      final done = endMs != null && remMs <= 0;
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(preset.title),
                        subtitle: Text(
                          active
                              ? 'Còn lại: ${_formatDuration(Duration(milliseconds: remMs))}'
                              : done
                                  ? 'Đã hồi xong! Hãy vào nhận hoặc chạy lại AUTO'
                                  : 'Chu kỳ ${preset.minutes} phút',
                          style: TextStyle(
                            color: done ? Colors.greenAccent : null,
                          ),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            FilledButton.tonal(
                              onPressed: () =>
                                  _startTimer(preset.id, preset.minutes),
                              child: Text(active ? 'Đặt lại' : 'Bắt đầu'),
                            ),
                            if (endMs != null)
                              IconButton(
                                icon: const Icon(Icons.close, size: 18),
                                onPressed: () => _clearTimer(preset.id),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.calculate, color: Color(0xffDDB66B)),
                    SizedBox(width: 8),
                    Text(
                      'MÁY TÍNH XUNG BẢNG THẾ LỰC',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: _numField(_levelCtrl, 'Cấp Môn Khách')),
                    const SizedBox(width: 8),
                    Expanded(child: _numField(_rateCtrl, 'Tỉ lệ sách (%)')),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: _numField(_smallPillCtrl, 'Đan nhỏ (+100)')),
                    const SizedBox(width: 8),
                    Expanded(child: _numField(_medPillCtrl, 'Đan vừa (+500)')),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: _numField(_largePillCtrl, 'Đan lớn (+2k)')),
                    const SizedBox(width: 8),
                    Expanded(child: _numField(_scrollCtrl, 'Quyển sách')),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  'Ước tính tăng thêm: +${_formatInt(power.totalPower)} Thế lực '
                  '(Đan: ${_formatInt(power.pillPower)} · Sách: ${_formatInt(power.bookPower)})',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Color(0xffDDB66B),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.favorite, color: Color(0xffDDB66B)),
                    SizedBox(width: 8),
                    Text(
                      'TÍNH THÂN MẬT & MỊ LỰC HỒNG NHAN',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: _numField(_hairpinCtrl, 'Trâm (+1 TM)')),
                    const SizedBox(width: 8),
                    Expanded(child: _numField(_ringCtrl, 'Nhẫn (+2 TM)')),
                    const SizedBox(width: 8),
                    Expanded(child: _numField(_lockCtrl, 'Khóa (+5 TM)')),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: _numField(_sachetCtrl, 'Túi thơm (+1 ML)')),
                    const SizedBox(width: 8),
                    Expanded(child: _numField(_fanCtrl, 'Quạt (+2 ML)')),
                    const SizedBox(width: 8),
                    Expanded(child: _numField(_pearlCtrl, 'Hộp ngọc (+5 ML)')),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  'Tổng cộng: +${_formatInt(confidant.intimacy)} Thân mật · '
                  '+${_formatInt(confidant.charm)} Mị lực',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Color(0xffDDB66B),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.shield, color: Color(0xffDDB66B)),
                    SizedBox(width: 8),
                    Text(
                      'DỰ TRÙ BINH LÍNH VƯỢT ẢI AN TOÀN',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                _numField(_soldiersCtrl, 'Binh lính hiện có'),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: _numField(_reserveCtrl, 'Giữ lại Thảo phạt')),
                    const SizedBox(width: 8),
                    Expanded(child: _numField(_stageCostCtrl, 'Hao quân / ải')),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  'Quân khả dụng: ${_formatInt(campaign.usableSoldiers)} · '
                  'Đánh an toàn tối đa ~${campaign.safeStages} ải nhỏ',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Color(0xffDDB66B),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        const Card(
          child: Padding(
            padding: EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'MẸO CHƠI HIỆU QUẢ',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                SizedBox(height: 8),
                Text('• Dồn Đan và Sách vào 1–2 Môn khách chủ lực để đi Ải, Nha môn và Phó bản tối ưu hơn rải đều.'),
                SizedBox(height: 4),
                Text('• Tích Đan, Sách, Túi quà Hồng nhân chờ đúng sự kiện Xung Bảng Thế Lực / Thân Mật để ăn mốc thưởng lớn.'),
                SizedBox(height: 4),
                Text('• Nên bật "Nút nổi trên màn hình game" ở tab Thực thi để tạm dừng/theo dõi AUTO ngay khi đang trong game.'),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _numField(TextEditingController controller, String label) {
    return TextField(
      controller: controller,
      keyboardType: TextInputType.number,
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
        labelText: label,
        isDense: true,
        border: const OutlineInputBorder(),
      ),
    );
  }
}

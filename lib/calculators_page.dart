import 'package:flutter/material.dart';

/// Pure calculation helpers for Ta Là Quan Lão Gia (inspired by QLG Auto Cloud).
class GameCalculators {
  /// Dame Võ = (Tư chất Võ × LV × 5.000 + Dame cộng thêm) × (1 + 5% nếu có Buff Đế)
  static double martialDamage({
    required double martialAptitude,
    required int level,
    double bonusDamage = 0,
    bool hasEmperorBuff = false,
  }) {
    final base = martialAptitude * level * 5000.0 + bonusDamage;
    return hasEmperorBuff ? base * 1.05 : base;
  }

  /// Thế Lực MK = (TC × (LV² + LV + 18) / 10 × (1 + %Buff) + Buff Đan) × (1 + %Từ đường)
  static double retainerPower({
    required double totalAptitude,
    required int level,
    double buffPercent = 0,
    double pillBonus = 0,
    double ancestralPercent = 0,
  }) {
    final levelFactor = (level * level + level + 18) / 10.0;
    final core = totalAptitude * levelFactor * (1 + buffPercent / 100.0) + pillBonus;
    return core * (1 + ancestralPercent / 100.0);
  }

  /// EXP Hồng Nhan / Lần Sủng Hạnh = Mị Lực × (Mị Lực × 0,01 + 1)
  static double confidantExpPerFavor(double charm) {
    if (charm <= 0) return 0;
    return charm * (charm * 0.01 + 1.0);
  }

  /// Hoạt lực mỗi Đan Thể Lực theo cấp VIP (VIP 0-2: 2, VIP 3-4: 3, VIP 5-6: 4, VIP 7+: 5).
  static int staminaPerPillForVip(int vipLevel) {
    if (vipLevel >= 7) return 5;
    if (vipLevel >= 5) return 4;
    if (vipLevel >= 3) return 3;
    return 2;
  }

  /// Tổng số bộ Nam Tước (và món lẻ) để nâng bậc Môn khách từ [fromRank] đến [toRank].
  /// 0: Chưa phong (LV100), 1: Nam tước (LV150), 2: Tử tước (LV200),
  /// 3: Bá tước (LV250), 4: Hầu tước (LV300), 5: Công tước (LV350),
  /// 6: Vương tước (LV400), 7: Hoàng tước (LV450), 8: Đế tước (LV500).
  static int baronSetsForRankUpgrade(int fromRank, int toRank) {
    if (toRank <= fromRank) return 0;
    // Mỗi bậc kế tiếp cần số bộ Nam Tước quy đổi tăng gấp 3 lần (1, 3, 9, 27, 81, 243, 729, 2187).
    const stepCostInBaronSets = [1, 3, 9, 27, 81, 243, 729, 2187];
    var total = 0;
    for (var rank = fromRank; rank < toRank && rank < stepCostInBaronSets.length; rank++) {
      if (rank >= 0) total += stepCostInBaronSets[rank];
    }
    return total;
  }

  /// Tỷ lệ thành công trung bình của Sách Tư Chất theo cấp sao kỹ năng (1..6 sao).
  static double bookSuccessRateForStars(int stars) => switch (stars) {
        1 => 1.0,
        2 => 0.50,
        3 => 0.3333,
        4 => 0.25,
        5 => 0.20,
        6 => 0.1667,
        _ => 0.20,
      };

  static String formatCompact(double value) {
    final absVal = value.abs();
    if (absVal >= 1e12) return '${(value / 1e12).toStringAsFixed(2)} Nghìn Tỷ';
    if (absVal >= 1e9) return '${(value / 1e9).toStringAsFixed(2)} Tỷ';
    if (absVal >= 1e6) return '${(value / 1e6).toStringAsFixed(2)} Triệu';
    if (absVal >= 1e3) return '${(value / 1e3).toStringAsFixed(1)} Nghìn';
    return value.toStringAsFixed(0);
  }
}

class CalculatorsPage extends StatefulWidget {
  const CalculatorsPage({super.key});

  @override
  State<CalculatorsPage> createState() => _CalculatorsPageState();
}

class _CalculatorsPageState extends State<CalculatorsPage> {
  int _section = 0;

  // 1. Thế Lực & Dame Võ
  final _tcVoCtrl = TextEditingController(text: '200');
  final _lvNowCtrl = TextEditingController(text: '400');
  final _lvTargetCtrl = TextEditingController(text: '450');
  final _bonusDameCtrl = TextEditingController(text: '0');
  final _totalTcCtrl = TextEditingController(text: '500');
  final _buffPctCtrl = TextEditingController(text: '100');
  final _pillBonusCtrl = TextEditingController(text: '0');
  final _ancestralPctCtrl = TextEditingController(text: '0');
  bool _emperorBuff = false;

  // 2. Đẻ Con & EXP Hồng Nhan
  final _charmCtrl = TextEditingController(text: '10000');
  final _favorCountCtrl = TextEditingController(text: '10');
  int _vipLevel = 3;
  int _heirLevel = 50;

  // 3. Tính nhanh (Đan / Sách TC / Y Phục)
  final _pillCountCtrl = TextEditingController(text: '100');
  int _pillValue = 5000;
  final _bookPointsCtrl = TextEditingController(text: '20');
  int _skillStars = 5;
  int _fromRank = 0;
  int _toRank = 5;

  static const _rankNames = [
    'Chưa phong (LV 100)',
    'Nam tước (LV 150)',
    'Tử tước (LV 200)',
    'Bá tước (LV 250)',
    'Hầu tước (LV 300)',
    'Công tước (LV 350)',
    'Vương tước (LV 400)',
    'Hoàng tước (LV 450)',
    'Đế tước (LV 500)',
  ];

  static const _heirTiers = <int, ({String name, int energy})>{
    30: (name: 'Thông Minh (LV 30)', energy: 60),
    40: (name: 'Kỳ Tài (LV 40)', energy: 100),
    50: (name: 'Thiên Tài (LV 50)', energy: 150),
    60: (name: 'Kỳ Nhân (LV 60)', energy: 210),
    70: (name: 'Đế Tài (LV 70)', energy: 280),
    80: (name: 'Quỷ Tài (LV 80)', energy: 360),
  };

  @override
  void dispose() {
    _tcVoCtrl.dispose();
    _lvNowCtrl.dispose();
    _lvTargetCtrl.dispose();
    _bonusDameCtrl.dispose();
    _totalTcCtrl.dispose();
    _buffPctCtrl.dispose();
    _pillBonusCtrl.dispose();
    _ancestralPctCtrl.dispose();
    _charmCtrl.dispose();
    _favorCountCtrl.dispose();
    _pillCountCtrl.dispose();
    _bookPointsCtrl.dispose();
    super.dispose();
  }

  double _num(TextEditingController c) =>
      double.tryParse(c.text.trim().replaceAll(',', '')) ?? 0;

  int _int(TextEditingController c) =>
      int.tryParse(c.text.trim().replaceAll(',', '')) ?? 0;

  Widget _card({required String title, required List<Widget> children}) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: Color(0xFFDDB66B),
              ),
            ),
            const SizedBox(height: 10),
            ...children,
          ],
        ),
      ),
    );
  }

  Widget _field(TextEditingController ctrl, String label, {String? suffix}) {
    return TextField(
      controller: ctrl,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        labelText: label,
        suffixText: suffix,
        border: const OutlineInputBorder(),
        isDense: true,
      ),
      onChanged: (_) => setState(() {}),
    );
  }

  Widget _resultRow(String label, String value, {Color? color}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Text(label, style: const TextStyle(color: Color(0xFF94A3B8))),
          ),
          const SizedBox(width: 8),
          Text(
            value,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: color ?? Colors.white,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPowerSection() {
    final tcVo = _num(_tcVoCtrl);
    final lvNow = _int(_lvNowCtrl).clamp(1, 600);
    final lvTarget = _int(_lvTargetCtrl).clamp(1, 600);
    final bonusDame = _num(_bonusDameCtrl);
    final totalTc = _num(_totalTcCtrl);
    final buffPct = _num(_buffPctCtrl);
    final pillBonus = _num(_pillBonusCtrl);
    final ancestralPct = _num(_ancestralPctCtrl);

    final dameNow = GameCalculators.martialDamage(
      martialAptitude: tcVo,
      level: lvNow,
      bonusDamage: bonusDame,
      hasEmperorBuff: _emperorBuff,
    );
    final dameTarget = GameCalculators.martialDamage(
      martialAptitude: tcVo,
      level: lvTarget,
      bonusDamage: bonusDame,
      hasEmperorBuff: _emperorBuff,
    );
    final powerNow = GameCalculators.retainerPower(
      totalAptitude: totalTc,
      level: lvNow,
      buffPercent: buffPct,
      pillBonus: pillBonus,
      ancestralPercent: ancestralPct,
    );
    final powerTarget = GameCalculators.retainerPower(
      totalAptitude: totalTc,
      level: lvTarget,
      buffPercent: buffPct,
      pillBonus: pillBonus,
      ancestralPercent: ancestralPct,
    );

    return Column(
      children: [
        _card(
          title: '1. Tính Dame Võ (Boss / Ải / Diễn Võ)',
          children: [
            Row(
              children: [
                Expanded(child: _field(_tcVoCtrl, 'Tư chất Võ')),
                const SizedBox(width: 8),
                Expanded(child: _field(_lvNowCtrl, 'LV hiện tại')),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(child: _field(_lvTargetCtrl, 'LV mục tiêu')),
                const SizedBox(width: 8),
                Expanded(child: _field(_bonusDameCtrl, 'Dame cộng thêm')),
              ],
            ),
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text('Có Buff Đế (+5% Dame Võ)'),
              value: _emperorBuff,
              onChanged: (v) => setState(() => _emperorBuff = v),
            ),
            const Divider(),
            _resultRow(
              'Dame Võ (LV $lvNow)',
              GameCalculators.formatCompact(dameNow),
              color: const Color(0xFF10B981),
            ),
            _resultRow(
              'Dame Võ (LV $lvTarget)',
              GameCalculators.formatCompact(dameTarget),
              color: const Color(0xFFDDB66B),
            ),
            _resultRow(
              'Chênh lệch khi úp LV',
              '+${GameCalculators.formatCompact(dameTarget - dameNow)}',
              color: const Color(0xFF818CF8),
            ),
          ],
        ),
        _card(
          title: '2. Tổng Thế Lực Môn Khách & So sánh Úp LV',
          children: [
            Row(
              children: [
                Expanded(child: _field(_totalTcCtrl, 'Tổng Tư chất')),
                const SizedBox(width: 8),
                Expanded(child: _field(_buffPctCtrl, 'Tổng % Buff', suffix: '%')),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(child: _field(_pillBonusCtrl, 'Thuộc tính Đan')),
                const SizedBox(width: 8),
                Expanded(
                  child: _field(_ancestralPctCtrl, 'Buff Từ Đường', suffix: '%'),
                ),
              ],
            ),
            const Divider(),
            _resultRow(
              'Thế Lực ở LV $lvNow',
              GameCalculators.formatCompact(powerNow),
              color: const Color(0xFF10B981),
            ),
            _resultRow(
              'Thế Lực ở LV $lvTarget',
              GameCalculators.formatCompact(powerTarget),
              color: const Color(0xFFDDB66B),
            ),
            _resultRow(
              'Tăng thêm khi úp LV',
              '+${GameCalculators.formatCompact(powerTarget - powerNow)}',
              color: const Color(0xFF818CF8),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildHeirAndConfidantSection() {
    final charm = _num(_charmCtrl);
    final favors = _int(_favorCountCtrl).clamp(1, 99999);
    final expPerFavor = GameCalculators.confidantExpPerFavor(charm);
    final totalExp = expPerFavor * favors;
    final staminaPillsForFavor = (favors / 3).ceil();

    final heirInfo = _heirTiers[_heirLevel]!;
    final hlPerPill = GameCalculators.staminaPerPillForVip(_vipLevel);
    final pillsNeededForHeir = (heirInfo.energy / hlPerPill).ceil();

    return Column(
      children: [
        _card(
          title: '1. EXP Hồng Nhan / Lần Sủng Hạnh',
          children: [
            Row(
              children: [
                Expanded(child: _field(_charmCtrl, 'Mị Lực Hồng Nhan')),
                const SizedBox(width: 8),
                Expanded(child: _field(_favorCountCtrl, 'Số lần sủng hạnh')),
              ],
            ),
            const Divider(),
            _resultRow(
              'EXP mỗi lần Sủng Hạnh',
              GameCalculators.formatCompact(expPerFavor),
              color: const Color(0xFF10B981),
            ),
            _resultRow(
              'Tổng EXP ($favors lần)',
              GameCalculators.formatCompact(totalExp),
              color: const Color(0xFFDDB66B),
            ),
            _resultRow(
              'Đan Thể Lực cần (1 đan = 3 lượt)',
              '$staminaPillsForFavor đan',
              color: const Color(0xFF818CF8),
            ),
          ],
        ),
        _card(
          title: '2. Đan Hoạt Lực Nuôi Con theo VIP',
          children: [
            DropdownButtonFormField<int>(
              initialValue: _vipLevel,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Cấp VIP tài khoản',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              items: const [
                DropdownMenuItem(value: 0, child: Text('VIP 0 – 2 (2 HL / đan)')),
                DropdownMenuItem(value: 3, child: Text('VIP 3 – 4 (3 HL / đan)')),
                DropdownMenuItem(value: 5, child: Text('VIP 5 – 6 (4 HL / đan)')),
                DropdownMenuItem(value: 7, child: Text('VIP 7+ (5 HL / đan)')),
              ],
              onChanged: (v) => setState(() => _vipLevel = v ?? 3),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<int>(
              initialValue: _heirLevel,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Bậc Hài Nhi mục tiêu',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              items: [
                for (final e in _heirTiers.entries)
                  DropdownMenuItem(value: e.key, child: Text(e.value.name)),
              ],
              onChanged: (v) => setState(() => _heirLevel = v ?? 50),
            ),
            const Divider(),
            _resultRow('Tổng Hoạt Lực ước tính', '${heirInfo.energy} HL'),
            _resultRow('Hồi mỗi Đan Hoạt Lực', '$hlPerPill HL / đan'),
            _resultRow(
              'Số Đan Hoạt Lực cần nuôi max',
              '$pillsNeededForHeir đan',
              color: const Color(0xFFDDB66B),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildQuickUtilitiesSection() {
    final pillCount = _int(_pillCountCtrl).clamp(0, 9999999);
    final ancestralPct = _num(_ancestralPctCtrl);
    final rawPower = pillCount * _pillValue.toDouble();
    final withAncestral = rawPower * (1 + ancestralPct / 100.0);

    final targetPoints = _int(_bookPointsCtrl).clamp(1, 99999);
    final rate = GameCalculators.bookSuccessRateForStars(_skillStars);
    final expectedBooks = (targetPoints / rate).ceil();

    final baronSets = GameCalculators.baronSetsForRankUpgrade(_fromRank, _toRank);
    final singleItems = baronSets * 3;

    return Column(
      children: [
        _card(
          title: '1. Quy đổi Đan Thuộc Tính → Thế Lực',
          children: [
            Row(
              children: [
                Expanded(child: _field(_pillCountCtrl, 'Số lượng Đan')),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownButtonFormField<int>(
                    initialValue: _pillValue,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Loại Đan',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: const [
                      DropdownMenuItem(value: 100, child: Text('Đan +100')),
                      DropdownMenuItem(value: 500, child: Text('Đan +500')),
                      DropdownMenuItem(value: 1000, child: Text('Đan +1.000')),
                      DropdownMenuItem(value: 5000, child: Text('Đan +5.000')),
                      DropdownMenuItem(value: 10000, child: Text('Đan +10.000')),
                    ],
                    onChanged: (v) => setState(() => _pillValue = v ?? 5000),
                  ),
                ),
              ],
            ),
            const Divider(),
            _resultRow('Thế Lực gốc', GameCalculators.formatCompact(rawPower)),
            _resultRow(
              'Có Buff Từ Đường (${ancestralPct.toStringAsFixed(0)}%)',
              GameCalculators.formatCompact(withAncestral),
              color: const Color(0xFF10B981),
            ),
          ],
        ),
        _card(
          title: '2. Ước tính Sách Tư Chất (1–6 sao)',
          children: [
            Row(
              children: [
                Expanded(child: _field(_bookPointsCtrl, 'Số lần cần lên TC')),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownButtonFormField<int>(
                    initialValue: _skillStars,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Cấp sao kỹ năng',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: [
                      for (var s = 1; s <= 6; s++)
                        DropdownMenuItem(
                          value: s,
                          child: Text(
                            '$s sao (${(GameCalculators.bookSuccessRateForStars(s) * 100).toStringAsFixed(0)}%)',
                          ),
                        ),
                    ],
                    onChanged: (v) => setState(() => _skillStars = v ?? 5),
                  ),
                ),
              ],
            ),
            const Divider(),
            _resultRow(
              'Sách Tư Chất trung bình cần',
              '$expectedBooks quyển',
              color: const Color(0xFFDDB66B),
            ),
          ],
        ),
        _card(
          title: '3. Bộ Y Phục Nâng Bậc Môn Khách',
          children: [
            DropdownButtonFormField<int>(
              initialValue: _fromRank,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Từ bậc hiện tại',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              items: [
                for (var i = 0; i < _rankNames.length - 1; i++)
                  DropdownMenuItem(value: i, child: Text(_rankNames[i])),
              ],
              onChanged: (v) {
                if (v == null) return;
                setState(() {
                  _fromRank = v;
                  if (_toRank <= _fromRank) _toRank = _fromRank + 1;
                });
              },
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<int>(
              initialValue: _toRank,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Đến bậc mục tiêu',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              items: [
                for (var i = 1; i < _rankNames.length; i++)
                  DropdownMenuItem(value: i, child: Text(_rankNames[i])),
              ],
              onChanged: (v) {
                if (v == null) return;
                setState(() => _toRank = v);
              },
            ),
            const Divider(),
            _resultRow(
              'Quy đổi Bộ Nam Tước (Áo+Mũ+Đai)',
              '$baronSets bộ',
              color: const Color(0xFFDDB66B),
            ),
            _resultRow(
              'Tổng số món lẻ Nam Tước',
              '$singleItems món',
              color: const Color(0xFF818CF8),
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        SegmentedButton<int>(
          segments: const [
            ButtonSegment(value: 0, label: Text('Thế Lực')),
            ButtonSegment(value: 1, label: Text('Con & HN')),
            ButtonSegment(value: 2, label: Text('Tính nhanh')),
          ],
          selected: {_section},
          onSelectionChanged: (set) => setState(() => _section = set.first),
        ),
        const SizedBox(height: 12),
        if (_section == 0) _buildPowerSection(),
        if (_section == 1) _buildHeirAndConfidantSection(),
        if (_section == 2) _buildQuickUtilitiesSection(),
      ],
    );
  }
}

import 'dart:convert';
import 'package:auto_quan/account_profile.dart';
import 'package:auto_quan/auto_scheduler.dart';
import 'package:auto_quan/main.dart';
import 'package:auto_quan/task_preset.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('TaskPresetStorage resolves 3-tier inheritance and persists cleanly', () async {
    const accMain = AccountProfile(
      username: 'acc_main',
      server: 552,
      group: 'Acc Chính',
    );
    const accClone = AccountProfile(
      username: 'acc_clone',
      server: 552,
      group: 'Acc Chính',
    );
    const accLoose = AccountProfile(
      username: 'acc_loose',
      server: 553,
    );

    const globalDefault = ProfileTaskPreset(
      tasks: {'Phủ trạch': true, 'Tự ngồi phủ': false},
      thaoPhatLimit: 10,
      sitPhuConfig: AutoSitPhuConfig(level: PhuEstateLevel.level4),
    );
    const groupPreset = ProfileTaskPreset(
      tasks: {'Phủ trạch': true, 'Tự ngồi phủ': true},
      thaoPhatLimit: 20,
      sitPhuConfig: AutoSitPhuConfig(level: PhuEstateLevel.level2),
    );
    const accountOverride = ProfileTaskPreset(
      tasks: {'Phủ trạch': true, 'Tự ngồi quan/thư/thương': true},
      thaoPhatLimit: 30,
      sitPhuConfig: AutoSitPhuConfig(level: PhuEstateLevel.level1),
    );

    await TaskPresetStorage.saveGroupPresets({'Acc Chính': groupPreset});
    await TaskPresetStorage.saveAccountPresets({
      TaskPresetStorage.accountKey(accMain): accountOverride,
    });

    final loadedGroups = await TaskPresetStorage.loadGroupPresets();
    final loadedAccs = await TaskPresetStorage.loadAccountPresets();

    final rMain = TaskPresetStorage.resolve(
      profile: accMain,
      globalDefault: globalDefault,
      groupPresets: loadedGroups,
      accountPresets: loadedAccs,
    );
    expect(rMain.source, 'account');
    expect(rMain.sourceLabel, 'Cài riêng');
    expect(rMain.preset.thaoPhatLimit, 30);
    expect(rMain.preset.sitPhuConfig.level, PhuEstateLevel.level1);

    final rClone = TaskPresetStorage.resolve(
      profile: accClone,
      globalDefault: globalDefault,
      groupPresets: loadedGroups,
      accountPresets: loadedAccs,
    );
    expect(rClone.source, 'group');
    expect(rClone.sourceLabel, 'Theo nhóm');
    expect(rClone.preset.thaoPhatLimit, 20);
    expect(rClone.preset.sitPhuConfig.level, PhuEstateLevel.level2);

    final rLoose = TaskPresetStorage.resolve(
      profile: accLoose,
      globalDefault: globalDefault,
      groupPresets: loadedGroups,
      accountPresets: loadedAccs,
    );
    expect(rLoose.source, 'default');
    expect(rLoose.sourceLabel, 'Mặc định');
    expect(rLoose.preset.thaoPhatLimit, 10);
  });

  testWidgets('Group Action Bar lets user configure per-group tasks independently', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      ProfileStorage.groupsKey: ['Acc Chính', 'Clone Cày'],
      ProfileStorage.key: jsonEncode([
        const AccountProfile(
          username: 'sophandoianh',
          server: 552,
          group: 'Acc Chính',
        ).toJson(),
        const AccountProfile(
          username: 'clone_01',
          server: 552,
          group: 'Clone Cày',
        ).toJson(),
      ]),
    });

    await tester.pumpWidget(const AutoQuanApp());
    await tester.pumpAndSettle();

    // Scroll to profiles section and select 'Acc Chính (1)' chip
    final groupChip = find.text('Acc Chính (1)');
    await tester.scrollUntilVisible(groupChip, 300, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(groupChip);
    await tester.pumpAndSettle();

    // Verify Group Action Bar buttons appear
    expect(find.text('Cài nhiệm vụ nhóm này'), findsOneWidget);
    expect(find.text('Chạy nhóm này'), findsOneWidget);
    expect(find.text('Đổi tên'), findsOneWidget);
    expect(find.text('Xóa nhóm'), findsOneWidget);

    // Open Group Task Config dialog & save custom preset
    await tester.tap(find.text('Cài nhiệm vụ nhóm này'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Cài nhiệm vụ nhóm: Acc Chính'), findsOneWidget);
    await tester.tap(find.text('Lưu cấu hình'));
    await tester.pumpAndSettle();

    // Account in Acc Chính now displays 'Theo nhóm' badge
    expect(find.textContaining('Theo nhóm ·'), findsOneWidget);
    expect(find.textContaining('Cấu hình riêng'), findsOneWidget);

    // Switch to 'Clone Cày (1)' -> still inherits 'Mặc định'
    await tester.tap(find.text('Clone Cày (1)'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Mặc định ·'), findsOneWidget);
  });

  test('24/7 cyclic scheduler divides runs/day into minutes and respects Golden-Hour Boss windows', () async {
    expect(AutoScheduler.intervalMinutesForRuns(4), 360);
    expect(AutoScheduler.intervalMinutesForRuns(6), 240);
    expect(AutoScheduler.intervalMinutesForRuns(10), 144);
    expect(AutoScheduler.intervalMinutesForRuns(24), 60);
    expect(AutoScheduler.intervalMinutesForRuns(48), 30);
    expect(AutoScheduler.formatInterval(10), '144 phút (2 giờ 24 phút)');

    // 00:05 VN belongs to previous logical day; 00:06 VN rolls over
    expect(
      AutoScheduler.logicalDayVn(DateTime.utc(2026, 6, 14, 17, 5)),
      '2026-06-14',
    );
    expect(
      AutoScheduler.logicalDayVn(DateTime.utc(2026, 6, 14, 17, 6)),
      '2026-06-15',
    );

    const prof = AccountProfile(username: 'sophandoianh', server: 552);
    final sched = AutoScheduler()
      ..autoScheduleEnabled = true
      ..globalRunsPerDay = 12; // 120 minutes/cycle
    final t0 = DateTime.utc(2026, 6, 15, 2, 0); // 09:00 VN Mon
    expect(sched.isDueForCycle(prof, runsPerDay: 12, utcNow: t0), isTrue);

    await sched.recordCycleCompleted(prof, t0);
    expect(sched.runsTodayFor(prof, t0), 1);
    // 60 minutes later -> not yet due (interval is 120 minutes)
    expect(
      sched.isDueForCycle(
        prof,
        runsPerDay: 12,
        utcNow: t0.add(const Duration(minutes: 60)),
      ),
      isFalse,
    );
    // 120 minutes later -> due again!
    expect(
      sched.isDueForCycle(
        prof,
        runsPerDay: 12,
        utcNow: t0.add(const Duration(minutes: 120)),
      ),
      isTrue,
    );

    // Golden-Hour Boss windows: 12:30 VN -> Mông Cổ; 20:30 VN Mon -> Cát Nhĩ Đan; 20:30 VN Sat -> Tam Phiên
    final mongCoUtc = DateTime.utc(2026, 6, 15, 5, 30); // 12:30 VN
    final catNhiDanUtc = DateTime.utc(2026, 6, 15, 13, 30); // 20:30 VN Mon
    final tamPhienUtc = DateTime.utc(2026, 6, 20, 13, 30); // 20:30 VN Sat

    expect(AutoScheduler.isMongCoWindowVn(mongCoUtc), isTrue);
    expect(AutoScheduler.isCatNhiDanWindowVn(catNhiDanUtc), isTrue);
    expect(AutoScheduler.eveningBossNameVn(catNhiDanUtc), 'Cát Nhĩ Đan');
    expect(AutoScheduler.eveningBossNameVn(tamPhienUtc), 'Tam Phiên');

    const bossTasks = {
      'Boss Mông Cổ (12h-14h)': true,
      'Boss Cát Nhĩ Đan (20h-21h)': true,
    };
    expect(
      sched.isGoldenHourBossDue(prof, tasks: bossTasks, utcNow: mongCoUtc),
      isTrue,
    );
    await sched.recordGoldenBossDone(prof, 'mongco', mongCoUtc);
    expect(
      sched.isGoldenHourBossDue(prof, tasks: bossTasks, utcNow: mongCoUtc),
      isFalse,
    );
  });
}

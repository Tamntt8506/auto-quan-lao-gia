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
}

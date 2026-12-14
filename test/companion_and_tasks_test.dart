import 'package:auto_quan/account_profile.dart';
import 'package:auto_quan/auto_scheduler.dart';
import 'package:auto_quan/companion_tools.dart';
import 'package:auto_quan/game_engine.dart';
import 'package:auto_quan/main.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('CompanionCalculator computes power, confidant, campaign, and boss timers', () {
    final power = CompanionCalculator.estimatePowerGain(
      retainerLevel: 200,
      smallPills: 10,
      mediumPills: 2,
      largePills: 1,
      aptitudeScrolls: 10,
      successRatePercent: 50,
    );
    expect(power.pillPower, 4000);
    expect(power.bookPower, 5 * (200 * 15 + 50));
    expect(power.totalPower, power.pillPower + power.bookPower);

    final confidant = CompanionCalculator.estimateConfidantGain(
      jadeHairpin: 3,
      emeraldRing: 2,
      goldLock: 1,
      flowerSachet: 4,
      silkFan: 3,
      pearlBox: 2,
    );
    expect(confidant.intimacy, 12);
    expect(confidant.charm, 20);

    final campaign = CompanionCalculator.estimateSafeCampaign(
      currentSoldiers: 5000000,
      reserveForSuppression: 2000000,
      avgCostPerStage: 150000,
    );
    expect(campaign.usableSoldiers, 3000000);
    expect(campaign.safeStages, 20);

    final noon = CompanionCalculator.nextDailyBoss(DateTime(2026, 12, 15, 12, 30));
    expect(noon.isActive, isTrue);
    expect(noon.remaining, const Duration(minutes: 90));

    final beforeEvening = CompanionCalculator.nextDailyBoss(DateTime(2026, 12, 15, 18, 0));
    expect(beforeEvening.isActive, isFalse);
    expect(beforeEvening.remaining, const Duration(hours: 2));
  });

  test('selectSavedAccount keeps overlap when 3+ rows visible and matches case-insensitively', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var swiped = false;
    var selected = false;
    Map<String, Object> label(String text, int left, int y) => {
      'text': text,
      'left': left,
      'right': left + 120,
      'top': y - 10,
      'bottom': y + 10,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return [
          label(swiped ? 'MyAccount01' : 'other1', 120, 600),
          label('Thời gian đăng nhập 1 giờ trước', 108, 635),
          label('other2', 120, 700),
          label('Thời gian đăng nhập 2 giờ trước', 108, 735),
          label('other3', 120, 800),
          label('Thời gian đăng nhập 3 giờ trước', 108, 835),
        ];
      }
      expect(call.method, 'gameGesture');
      if (!swiped) {
        expect(call.arguments['y'], 835);
        // 635 + (835 - 635) * 0.35 = 705
        expect(call.arguments['endY'], closeTo(705, 1));
        expect(call.arguments['holdAtEnd'], isTrue);
        swiped = true;
      } else {
        expect(call.arguments['y'], 600);
        selected = true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final ok = await GameEngine().selectSavedAccount(
      const AccountProfile(username: 'myaccount01', server: 1),
    );
    expect(ok, isTrue);
    expect(swiped, isTrue);
    expect(selected, isTrue);
  });

  test('collectRankingWorship worships available boards and returns to estate', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var worshipCount = 0;
    var step = 0;
    Map<String, Object> label(String text, int x, int y) => {
      'text': text,
      'left': x - 40,
      'right': x + 40,
      'top': y - 10,
      'bottom': y + 10,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (step) {
          0 => [label('Xuất Phủ', 500, 100), label('Phủ Trạch', 120, 1200), label('Kinh Thành', 240, 1200)],
          1 => [label('Về Phủ', 100, 100), label('Kinh Thành', 240, 100), label('Bảng xếp hạng', 300, 500)],
          2 => [label('Bảng xếp hạng', 280, 100), label('Mộ Bái', 280, 900)],
          3 => [label('Bảng xếp hạng', 280, 100), label('Đã Mộ Bái', 280, 900)],
          4 => [label('Về Phủ', 100, 100), label('Kinh Thành', 240, 100)],
          _ => [label('Xuất Phủ', 500, 100), label('Phủ Trạch', 120, 1200)],
        };
      }
      expect(call.method, 'gameGesture');
      if (step == 2) worshipCount++;
      step++;
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final res = await GameEngine().collectRankingWorship(
      tapGameBack: () async {
        step = 4;
        return true;
      },
    );
    expect(worshipCount, 1);
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 1);
  });

  test('collectDailyMail claims mail when Nhận Nhanh is present', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var step = 0;
    Map<String, Object> label(String text, int x, int y) => {
      'text': text,
      'left': x - 40,
      'right': x + 40,
      'top': y - 10,
      'bottom': y + 10,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (step) {
          0 => [label('Xuất Phủ', 500, 100), label('Phủ Trạch', 120, 1200), label('Thư', 60, 260)],
          1 => [label('Hòm thư', 280, 100), label('Nhận Nhanh', 280, 950)],
          2 => [label('Hòm thư', 280, 100), label('Chưa có thư', 280, 500)],
          _ => [label('Xuất Phủ', 500, 100), label('Phủ Trạch', 120, 1200)],
        };
      }
      expect(call.method, 'gameGesture');
      step++;
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final res = await GameEngine().collectDailyMail(
      tapGameBack: () async {
        step = 3;
        return true;
      },
    );
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 1);
  });

  test('runLibraryStudy claims finished study and assigns new study slots', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var step = 0;
    Map<String, Object> label(String text, int x, int y) => {
      'text': text,
      'left': x - 40,
      'right': x + 40,
      'top': y - 10,
      'bottom': y + 10,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (step) {
          0 => [
            label('Xuất Phủ', 500, 100),
            label('Phủ Trạch', 120, 1200),
            label('Thư Viện', 420, 620),
          ],
          1 => [
            label('Thư Viện', 280, 100),
            label('Nhận Nhanh', 280, 950),
            label('Học Nhanh', 450, 950),
          ],
          2 => [
            label('Thư Viện', 280, 100),
            label('Học Nhanh', 450, 950),
            label('Chọn Môn Khách', 200, 500),
          ],
          3 => [
            label('Thư Viện', 280, 100),
            label('02:59:55', 200, 500),
            label('Học Nhanh', 450, 950),
          ],
          _ => [
            label('Xuất Phủ', 500, 100),
            label('Phủ Trạch', 120, 1200),
          ],
        };
      }
      expect(call.method, 'gameGesture');
      step++;
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final res = await GameEngine().runLibraryStudy(
      tapGameBack: () async {
        step = 4;
        return true;
      },
    );
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 2);
  });

  test('runLibraryStudy returns noFreeAttempts when all slots are studying', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var step = 0;
    Map<String, Object> label(String text, int x, int y) => {
      'text': text,
      'left': x - 40,
      'right': x + 40,
      'top': y - 10,
      'bottom': y + 10,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (step) {
          0 => [
            label('Xuất Phủ', 500, 100),
            label('Phủ Trạch', 120, 1200),
            label('Thư Viện', 420, 620),
          ],
          1 => [
            label('Thư Viện', 280, 100),
            label('01:45:12', 200, 500),
            label('02:10:00', 400, 500),
          ],
          _ => [
            label('Xuất Phủ', 500, 100),
            label('Phủ Trạch', 120, 1200),
          ],
        };
      }
      expect(call.method, 'gameGesture');
      step++;
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final res = await GameEngine().runLibraryStudy(
      tapGameBack: () async {
        step = 2;
        return true;
      },
    );
    expect(res.outcome, TaskOutcome.noFreeAttempts);
    expect(res.confirmedAttempts, 0);
  });

  test('AutoScheduler resolves all 4 PrisonMode schedules across days', () async {
    SharedPreferences.setMockInitialValues({});
    const profile = AccountProfile(username: 'p1', server: 10);
    final day1 = DateTime(2026, 12, 15, 9, 0);
    final day2 = DateTime(2026, 12, 16, 9, 0);
    final day3 = DateTime(2026, 12, 17, 9, 0);

    // 1. 1 ngày 1 lần
    final s1 = AutoScheduler()..prisonMode = PrisonMode.everyDayFull;
    expect(s1.resolvePrisonPlan(profile, now: day1), (skip: false, maxPrisoners: null, cycleDay: 1));
    expect(s1.resolvePrisonPlan(profile, now: day2), (skip: false, maxPrisoners: null, cycleDay: 1));

    // 2. 2 ngày 1 lần (Ngày 1 nghỉ, Ngày 2 đánh hết, Ngày 3 nghỉ)
    final s2 = AutoScheduler()..prisonMode = PrisonMode.everyTwoDaysFull;
    final p2d1 = s2.resolvePrisonPlan(profile, now: day1);
    expect(p2d1.skip, isTrue);
    await s2.recordPrisonCycleStep(profile, cycleDay: p2d1.cycleDay, now: day1);
    expect(s2.resolvePrisonPlan(profile, now: day1).skip, isTrue);
    final p2d2 = s2.resolvePrisonPlan(profile, now: day2);
    expect(p2d2, (skip: false, maxPrisoners: null, cycleDay: 2));
    await s2.recordPrisonCycleStep(profile, cycleDay: p2d2.cycleDay, now: day2);
    expect(s2.resolvePrisonPlan(profile, now: day3).skip, isTrue);

    // 3. Ngày 1: 5 phạm nhân · Ngày 2: đánh hết
    final s3 = AutoScheduler()..prisonMode = PrisonMode.cycle5ThenFull;
    final p3d1 = s3.resolvePrisonPlan(profile, now: day1);
    expect(p3d1, (skip: false, maxPrisoners: 5, cycleDay: 1));
    await s3.recordPrisonCycleStep(profile, cycleDay: p3d1.cycleDay, now: day1);
    expect(s3.resolvePrisonPlan(profile, now: day1).skip, isTrue);
    final p3d2 = s3.resolvePrisonPlan(profile, now: day2);
    expect(p3d2, (skip: false, maxPrisoners: null, cycleDay: 2));
    await s3.recordPrisonCycleStep(profile, cycleDay: p3d2.cycleDay, now: day2);
    expect(s3.resolvePrisonPlan(profile, now: day3), (skip: false, maxPrisoners: 5, cycleDay: 1));

    // 4. Ngày 1: 7 phạm nhân · Ngày 2: đánh hết
    final s4 = AutoScheduler()..prisonMode = PrisonMode.cycle7ThenFull;
    final p4d1 = s4.resolvePrisonPlan(profile, now: day1);
    expect(p4d1, (skip: false, maxPrisoners: 7, cycleDay: 1));
    await s4.recordPrisonCycleStep(profile, cycleDay: p4d1.cycleDay, now: day1);
    expect(s4.resolvePrisonPlan(profile, now: day2), (skip: false, maxPrisoners: null, cycleDay: 2));
  });

  test('runPrison stops after maxPrisoners and returns to estate', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var renown = 500;
    var inPrison = false;
    var inCityAfterPrison = false;
    var backToEstate = false;
    Map<String, Object> label(String text, int x, int y) => {
      'text': text,
      'left': x - 40,
      'right': x + 40,
      'top': y - 10,
      'bottom': y + 10,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        if (backToEstate) {
          return [label('Xuất Phủ', 500, 100), label('Phủ Trạch', 120, 1200)];
        }
        if (inCityAfterPrison) {
          return [label('Về Phủ', 100, 100), label('Kinh Thành', 240, 100)];
        }
        if (!inPrison) {
          return [label('Về Phủ', 100, 100), label('Kinh Thành', 240, 100), label('Nhà lao', 300, 500)];
        }
        return [
          label('Nhà lao', 280, 100),
          label('Giáo dục Nhanh', 200, 900),
          label('Danh vọng hiện tại: $renown / 1000', 280, 200),
          label('Nhấp để trừng phạt', 280, 600),
          label('Phạm nhân: Tên cướp', 280, 700),
        ];
      }
      expect(call.method, 'gameGesture');
      if (inCityAfterPrison) {
        backToEstate = true;
      } else if (!inPrison) {
        inPrison = true;
      } else {
        renown -= 50;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final res = await GameEngine().runPrison(
      maxPrisoners: 5,
      ensureQuickEducation: (_) async => true,
      tapGameBack: () async {
        inCityAfterPrison = true;
        return true;
      },
    );
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 5);
    expect(renown, 250);
  });

  testWidgets('Executor shows overlay button and Trợ lý companion tab', (tester) async {
    SharedPreferences.setMockInitialValues({'auto_quan_mode': 'executor'});

    await tester.pumpWidget(const AutoQuanApp());
    await tester.pumpAndSettle();

    expect(find.text('CẤP QUYỀN NÚT NỔI TRÊN GAME'), findsOneWidget);
    expect(find.text('Trợ lý'), findsOneWidget);

    await tester.tap(find.text('Trợ lý'));
    await tester.pumpAndSettle();

    expect(find.text('ĐỒNG HỒ PHÓ BẢN & NHẮC VIỆC'), findsOneWidget);
    expect(find.text('MÁY TÍNH XUNG BẢNG THẾ LỰC'), findsOneWidget);
    final companionScroll = find
        .descendant(
          of: find.byType(CompanionToolsPage),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.text('TÍNH THÂN MẬT & MỊ LỰC HỒNG NHAN'),
      300,
      scrollable: companionScroll,
    );
    expect(find.text('TÍNH THÂN MẬT & MỊ LỰC HỒNG NHAN'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('DỰ TRÙ BINH LÍNH VƯỢT ẢI AN TOÀN'),
      300,
      scrollable: companionScroll,
    );
    expect(find.text('DỰ TRÙ BINH LÍNH VƯỢT ẢI AN TOÀN'), findsOneWidget);
  });
}

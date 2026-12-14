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

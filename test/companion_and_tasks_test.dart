import 'package:auto_quan/account_profile.dart';
import 'package:auto_quan/app_updater.dart';
import 'package:auto_quan/auto_scheduler.dart';
import 'package:auto_quan/game_engine.dart';
import 'package:auto_quan/game_vision.dart';
import 'package:auto_quan/main.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('foldVietnamese and matchesText handle missing OCR diacritics', () {
    final engine = GameEngine();
    expect(engine.foldVietnamese('Phủ Trạch'), 'phu trach');
    expect(engine.foldVietnamese('Đăng nhập tài khoản game'), 'dang nhap tai khoan game');
    expect(engine.matchesText('Xuat Phu', 'Xuất Phủ'), isTrue);
    expect(engine.matchesText('Doi tai khoan', 'Đổi tài khoản'), isTrue);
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

  test('runLibraryStudy remembers previously studying retainers and selects them', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var step = 0;
    final tappedY = <double>[];
    List<String>? savedRetainers;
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
            label('Vi Tiểu Bảo', 200, 460),
            label('Nhận Nhanh', 280, 950),
          ],
          2 => [
            label('Thư Viện', 280, 100),
            label('Học Nhanh', 450, 950),
            label('Chọn Môn Khách', 200, 500),
          ],
          3 => [
            label('Chọn Môn Khách', 280, 120),
            label('Hoa An', 160, 400),
            label('Học tập', 450, 400),
            label('Vi Tiểu Bảo', 160, 620),
            label('Học tập', 450, 620),
          ],
          4 => [
            label('Thư Viện', 280, 100),
            label('Vi Tiểu Bảo', 200, 460),
            label('02:59:55', 200, 500),
          ],
          _ => [
            label('Xuất Phủ', 500, 100),
            label('Phủ Trạch', 120, 1200),
          ],
        };
      }
      expect(call.method, 'gameGesture');
      tappedY.add((call.arguments['y'] as num).toDouble());
      step++;
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final res = await GameEngine().runLibraryStudy(
      tapGameBack: () async {
        step = 5;
        return true;
      },
      onRememberRetainers: (retainers) async {
        savedRetainers = retainers;
      },
    );
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 2);
    expect(savedRetainers, ['Vi Tiểu Bảo']);
    // Step 3 tapped Vi Tiểu Bảo's Học tập button at y=620, not Hoa An at y=400.
    expect(tappedY.contains(620), isTrue);
    expect(tappedY.contains(400), isFalse);
  });

  test('selectSavedAccount matches truncated long emails and clipped bottom rows', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    double? tappedY;
    Map<String, Object> label(String text, int left, int y) => {
      'text': text,
      'left': left,
      'right': left + 220,
      'top': y - 10,
      'bottom': y + 10,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return [
          label('daikalong', 135, 800),
          label('Thời gian đăng nhập 4 giờ trước', 135, 845),
          label('hd669915@gmail.com', 135, 920),
          label('Thời gian đăng nhập 10 giờ trước', 135, 965),
          label('ducthinhpham570@gmail...', 135, 1040),
        ];
      }
      expect(call.method, 'gameGesture');
      tappedY = (call.arguments['y'] as num).toDouble();
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final ok = await GameEngine().selectSavedAccount(
      const AccountProfile(username: 'ducthinhpham570@gmail.com', server: 565),
    );
    expect(ok, isTrue);
    expect(tappedY, 1040);
  });

  test('loginSavedProfile claims Bát Phương Lai Tài instead of disabling Thần Tài', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var step = 0;
    final tappedTexts = <String>[];
    Map<String, Object> label(String text, int x, int y) => {
      'text': text,
      'left': x - 60,
      'right': x + 60,
      'top': y - 12,
      'bottom': y + 12,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (step) {
          0 => [
            label('Bát Phương Lai Tài', 360, 1020),
            label('Tiền ít, vừa đủ giả giàu thôi!', 360, 1140),
            label('Hôm nay sẽ không nhận thêm nữa', 480, 1330),
          ],
          1 => [
            label('Sau khi chọn, đăng nhập hôm nay sẽ không nhận thưởng Thần Tài', 360, 760),
            label('Xác nhận', 210, 960),
            label('Hủy', 500, 960),
          ],
          _ => [
            label('Xuất Phủ', 665, 136),
            label('Phủ Trạch', 180, 1560),
          ],
        };
      }
      expect(call.method, 'gameGesture');
      final x = (call.arguments['x'] as num).toDouble();
      final y = (call.arguments['y'] as num).toDouble();
      if (step == 0) {
        expect(x, 360);
        expect(y, 1020);
        tappedTexts.add('packet');
      } else if (step == 1) {
        expect(x, 500);
        expect(y, 960);
        tappedTexts.add('cancel');
      }
      step++;
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final engine = GameEngine();
    final res = await engine.openAccountMenu(
      tapRecognizedAvatar: () async => false,
    );
    expect(res, isEmpty);
    expect(tappedTexts, ['packet', 'cancel']);
  });

  test('matchesText and tapRecognizedText handle stylized and merged OCR lines', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final taps = <double>[];
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      expect(call.method, 'gameGesture');
      taps.add((call.arguments['x'] as num).toDouble());
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final engine = GameEngine();
    expect(engine.matchesText('HoangCung', 'Hoàng Cung'), isTrue);
    expect(engine.matchesText('HoângCCung', 'Hoàng Cung'), isTrue);
    expect(engine.matchesText('The Vien', 'Thư Viện'), isTrue);
    expect(engine.matchesText('Biuk Kko', 'Binh Khố'), isTrue);
    expect(engine.matchesText('CàiĐặt', 'Cài Đặt'), isTrue);

    final playerFooter = GameText.fromMap({
      'text': 'Cài Đặt Cập:Nhật Thông Báo Tnh.Năng',
      'left': 45,
      'right': 470,
      'top': 1555,
      'bottom': 1585,
    });
    expect(await engine.tapRecognizedText([playerFooter], 'Cài đặt'), isTrue);
    expect(taps.single, lessThan(130));

    final cityFooter = GameText.fromMap({
      'text': 'Môn Khách Phủ Trạch Kinh Thành',
      'left': 5,
      'right': 355,
      'top': 1555,
      'bottom': 1585,
    });
    expect(await engine.tapRecognizedText([cityFooter], 'Kinh Thành'), isTrue);
    expect(taps.last, greaterThan(240));
  });

  test('collectImperialCourtReward claims Bổng lộc with merged footer and palace offset fallback', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var step = 0;
    final taps = <({double x, double y})>[];
    Map<String, Object> box(String text, int left, int right, int y) => {
      'text': text,
      'left': left,
      'right': right,
      'top': y - 20,
      'bottom': y + 20,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (step) {
          0 => [
            box('Xuất Phủ', 610, 710, 110),
            box('Môn Khách Phủ Trạch Kinh Thành', 5, 355, 1565),
          ],
          1 => [
            box('Về Phủ', 610, 710, 110),
            box('Môn Khách Phủ Trạch Kinh Thành', 5, 355, 1565),
            box('HoângCCung', 525, 645, 600),
          ],
          // First tap on HoângCCung text missed the palace; stay in Kinh Thành once.
          2 => [
            box('Về Phủ', 610, 710, 110),
            box('Môn Khách Phủ Trạch Kinh Thành', 5, 355, 1565),
            box('HoângCCung', 525, 645, 600),
          ],
          3 => [
            box('Thoát', 610, 710, 105),
            box('Điện Kim Loan', 70, 210, 1470),
          ],
          4 => [
            box('Điện Kim Loan', 260, 460, 105),
            box('Quan phẩm của tôi: Bát Hiền Vương', 20, 420, 1520),
            box('Bái', 580, 690, 1545),
          ],
          5 => [
            box('Điện Kim Loan', 260, 460, 105),
            box('Đã lĩnh', 580, 690, 1545),
          ],
          6 => [
            box('Thoát', 610, 710, 105),
            box('Điện Kim Loan', 70, 210, 1470),
          ],
          7 => [
            box('Về Phủ', 610, 710, 110),
            box('Môn Khách Phủ Trạch Kinh Thành', 5, 355, 1565),
          ],
          _ => [
            box('Xuất Phủ', 610, 710, 110),
            box('Môn Khách Phủ Trạch Kinh Thành', 5, 355, 1565),
          ],
        };
      }
      expect(call.method, 'gameGesture');
      taps.add((
        x: (call.arguments['x'] as num).toDouble(),
        y: (call.arguments['y'] as num).toDouble(),
      ));
      step++;
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final res = await GameEngine().collectImperialCourtReward(
      tapGameBack: () async {
        step = 6;
        return true;
      },
    );
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 1);
    // Fallback tap shifted down-left onto the palace building after step 1 missed.
    expect(taps[2].x, lessThan(taps[1].x));
    expect(taps[2].y, greaterThan(taps[1].y));
  });

  test('runGovernmentAffairs handles 1O/18 OCR and waits for lagging Chính Tích card', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var scanCount = 0;
    var remaining = 10;
    Map<String, Object> label(String text, int x, int y) => {
      'text': text,
      'left': x - 60,
      'right': x + 60,
      'top': y - 12,
      'bottom': y + 12,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        scanCount++;
        if (remaining == 0) {
          return [
            label('Xử lý chính vụ', 360, 100),
            label('Chựa có chính vụ cân xử ý', 360, 780),
            label('(Cách chính vụ lần sau: 00:24:49)', 360, 820),
          ];
        }
        final counterText = remaining == 10
            ? 'Sự kiện Chính Vụ 1O/18'
            : 'Sự kiện Chính Vụ $remaining/18';
        return [
          label('Xử lý chính vụ', 360, 100),
          label(counterText, 360, 1100),
          if (scanCount > 1) label('Chinh Tich+16', 360, 1400),
        ];
      }
      expect(call.method, 'gameGesture');
      expect(call.arguments['y'], 1400);
      remaining--;
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final engine = GameEngine();
    var returned = false;
    final res = await engine.runGovernmentAffairs(
      openGovernmentAffairs: () async => true,
      tapGameBack: () async {
        returned = true;
        messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
          if (call.method == 'scanGame') {
            return [label('Xuất Phủ', 660, 110), label('Phủ Trạch', 160, 1560)];
          }
          return true;
        });
        return true;
      },
    );
    expect(returned, isTrue);
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 10);
  });

  test('runEstate opens Hoa An, Tri Kỷ, and Hài Nhi when calligraphy OCR is missing', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var step = 0;
    Map<String, Object> label(String text, int x, int y) => {
      'text': text,
      'left': x - 60,
      'right': x + 60,
      'top': y - 12,
      'bottom': y + 12,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (step) {
          0 => [
            label('Xuất Phủ', 665, 110),
            label('Môn Khách Phủ Trạch Kinh Thành', 180, 1560),
            label('Sư gia', 110, 1060),
          ],
          1 => [
            label('Xử lý chính vụ', 360, 100),
            label('Chưa có chính vụ cần xử lý', 360, 780),
          ],
          2 => [
            label('Xuất Phủ', 665, 110),
            label('Môn Khách Phủ Trạch Kinh Thành', 180, 1560),
            label('Đại nhân có tư sản chờ xử lý', 340, 770),
          ],
          3 => [
            label('Kinh doanh tư sản', 360, 100),
            label('Kinh doanh', 550, 500),
            label('Trungthnu', 60, 1525),
            label('nhanh', 60, 1555),
          ],
          4 => [
            label('Kinh doanh tư sản', 360, 100),
            label('Hồi phục', 550, 500),
            label('Hồi phục', 550, 800),
            label('Hồi phục', 550, 1100),
          ],
          5 => [
            label('Xuất Phủ', 665, 110),
            label('Môn Khách Phủ Trạch Kinh Thành', 180, 1560),
          ],
          6 => [
            // "Đã kết giao" obscured by chat bubble on top-left
            label('Chưa kết giao', 260, 160),
            label('Tình cảm', 400, 160),
            label('Hồi phục 00:05:00', 100, 1500),
            label('Tinh lực: 00:05:00', 100, 1500),
          ],
          7 => [
            label('Xuất Phủ', 665, 110),
            label('Môn Khách Phủ Trạch Kinh Thành', 180, 1560),
          ],
          8 => [
            label('Hài nhi của tôi', 360, 100),
            label('Chỗ hiện tại: 5/10', 550, 1000),
            label('Hồi phục nhanh', 60, 1540),
          ],
          _ => [
            label('Xuất Phủ', 665, 110),
            label('Môn Khách Phủ Trạch Kinh Thành', 180, 1560),
          ],
        };
      }
      expect(call.method, 'gameGesture');
      step++;
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final engine = GameEngine();
    final res = await engine.runEstate(
      tapGameBack: () async {
        step++;
        return true;
      },
      recordActivity: (_, _) async {},
    );
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 1);
  });

  test('loginSavedProfile skips post-login avatar check and enters estate directly', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var step = 0;
    Map<String, Object> label(String text, int x, int y) => {
      'text': text,
      'left': x - 60,
      'right': x + 60,
      'top': y - 12,
      'bottom': y + 12,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (step) {
          0 => [
            label('tini01', 300, 720),
            label('Thời gian đăng nhập Vừa xong', 300, 755),
          ],
          1 => [
            label('Đăng nhập tài khoản game', 360, 540),
            label('tini01', 300, 720),
            label('Quên mật khẩu', 500, 910),
            label('Đăng nhập', 360, 1050),
          ],
          2 => [
            label('VNM-S563', 360, 1100),
            label('Vào Game', 360, 1200),
            label('Đổi tài khoản', 90, 1370),
          ],
          _ => [
            label('Xuất Phủ', 665, 110),
            label('Phủ Trạch', 160, 1560),
          ],
        };
      }
      expect(call.method, 'gameGesture');
      step++;
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final engine = GameEngine();
    final res = await engine.loginSavedProfile(
      const AccountProfile(username: 'tini01', server: 563, character: 'M. XO'),
      tapAvatar: () async => fail('Should not tap avatar after login'),
      tapGameLoginButton: (_) async => true,
      tapSavedAccountsArrow: (_) async => true,
      closePlayerSettings: () async => fail('Should not open player settings'),
      tapGameBack: () async => fail('Should not need back navigation'),
    );
    expect(res, TaskOutcome.completed);
    expect(engine.loginIssue, isNull);
  });

  testWidgets('Executor shows overlay button and 3 tabs without Trợ lý', (tester) async {
    SharedPreferences.setMockInitialValues({'auto_quan_mode': 'executor'});

    await tester.pumpWidget(const AutoQuanApp());
    await tester.pumpAndSettle();

    expect(find.text('CẤP QUYỀN NÚT NỔI TRÊN GAME'), findsOneWidget);
    expect(find.text('Trợ lý'), findsNothing);
    expect(find.text('Thực thi'), findsOneWidget);
    expect(find.text('Tiến độ'), findsOneWidget);
    expect(find.text('Cài đặt'), findsOneWidget);

    await tester.tap(find.text('Tiến độ'));
    await tester.pumpAndSettle();
    expect(find.text('Cập nhật tiến độ'), findsOneWidget);
  });

  test('openAccountMenu dismisses network lag popup and recovers from overlay hijack', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var step = 0;
    var systemBacks = 0;
    var avatarTries = 0;
    Map<String, Object> label(String text, int x, int y) => {
      'text': text,
      'left': x - 60,
      'right': x + 60,
      'top': y - 12,
      'bottom': y + 12,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      switch (call.method) {
        case 'systemBack':
          systemBacks++;
          step = 2;
          return true;
        case 'openGame':
          return true;
        case 'scanGame':
          if (step == 0) {
            return [
              label('Xuất Phủ', 665, 110),
              label('Phủ Trạch', 160, 1560),
              label('Liên kết mạng thất bại', 360, 800),
              label('Xác nhận', 360, 916),
              label('Test mạng', 620, 970),
            ];
          }
          if (step == 1 && avatarTries == 1) {
            throw PlatformException(
              code: 'SCAN_FAILED',
              details: 'GAME_NOT_FOREGROUND_BEFORE_CAPTURE',
            );
          }
          if (step <= 2) {
            return [label('Xuất Phủ', 665, 110), label('Phủ Trạch', 160, 1560)];
          }
          if (step == 3) {
            return [label('Thông tin người chơi', 360, 100), label('Cài đặt', 95, 1550)];
          }
          if (step == 4) {
            return [label('Thông tin tài khoản', 360, 480), label('Đổi server', 550, 805)];
          }
          if (step == 5) {
            return [label('Vào Game', 360, 1200), label('Đổi tài khoản', 90, 1385)];
          }
          return [label('Đăng nhập tài khoản game', 360, 695), label('Đăng nhập Google', 360, 890)];
        case 'gameGesture':
          step++;
          return true;
        default:
          return null;
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final engine = GameEngine();
    final form = await engine.openAccountMenu(
      tapRecognizedAvatar: () async {
        avatarTries++;
        if (avatarTries >= 2) step = 3;
        return true;
      },
    );
    expect(systemBacks, 1);
    expect(avatarTries, 2);
    expect(form, isNotEmpty);
  });

  test('collectRankingWorship pans Kinh Thành for Xếp Hạng and uses Bái nhanh', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var step = 0;
    var tappedSwipe = false;
    var backCount = 0;
    Map<String, Object> label(String text, int x, int y) => {
      'text': text,
      'left': x - 50,
      'right': x + 50,
      'top': y - 12,
      'bottom': y + 12,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (step) {
          0 => [
            label('Xuất Phủ', 665, 110),
            label('Phủ Trạch', 160, 1550),
            label('Kinh Thành', 295, 1550),
          ],
          1 => [
            label('Về Phủ', 665, 110),
            label('Kinh Thành', 295, 1550),
            label('Thư Viện', 360, 845),
          ],
          2 => [
            label('Về Phủ', 665, 110),
            label('Kinh Thành', 295, 1550),
            label('Xếp Hạng', 410, 1300),
          ],
          3 => [label('BXH', 360, 100), label('Server', 360, 580), label('Liên Server', 360, 910)],
          4 => [label('BXH Server', 360, 100), label('Bảng Thế Lực', 100, 180), label('Bái nhanh', 580, 1540)],
          5 => [label('BXH Server', 360, 100), label('Bảng Thế Lực', 100, 180), label('Đã Bái', 580, 1540)],
          6 => [label('BXH', 360, 100), label('Server', 360, 580), label('Liên Server', 360, 910)],
          7 => [label('BXH Liên Server', 360, 100), label('Thế Lực Liên Server', 100, 180), label('Bái nhanh', 580, 1540)],
          8 => [label('BXH Liên Server', 360, 100), label('Thế Lực Liên Server', 100, 180), label('Đã Bái', 580, 1540)],
          9 => [label('BXH', 360, 100), label('Server', 360, 580), label('Liên Server', 360, 910)],
          10 => [label('Về Phủ', 665, 110), label('Kinh Thành', 295, 1550)],
          _ => [label('Xuất Phủ', 665, 110), label('Phủ Trạch', 160, 1550)],
        };
      }
      expect(call.method, 'gameGesture');
      if (call.arguments['endX'] != null) tappedSwipe = true;
      step++;
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final res = await GameEngine().collectRankingWorship(
      tapGameBack: () async {
        backCount++;
        step = switch (backCount) {
          1 => 6,
          2 => 9,
          _ => 10,
        };
        return true;
      },
    );
    expect(tappedSwipe, isTrue);
    expect(backCount, 3);
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 2);
  });

  test('runLibraryStudy claims via Hoàn thành nhanh and assigns via Học tập nhanh + Xác định phái', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var step = 0;
    final taps = <String>[];
    Map<String, Object> label(String text, int x, int y) => {
      'text': text,
      'left': x - 50,
      'right': x + 50,
      'top': y - 12,
      'bottom': y + 12,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (step) {
          0 => [label('Xuất Phủ', 665, 110), label('Phủ Trạch', 160, 1550), label('Thư Viện', 360, 845)],
          1 => [
            label('Thư Viện', 360, 100),
            label('Chỗ hiện tại: 10/10', 120, 170),
            label('Đã hoàn thành', 200, 620),
            label('Hoàn thành nhanh', 628, 300),
          ],
          2 => [
            label('Thư Viện', 360, 100),
            label('Chỗ hiện tại: 0/10', 120, 170),
            label('Học tập nhanh', 628, 300),
          ],
          3 => [
            label('Chọn môn khách', 360, 320),
            label('Chỗ đã phái: 10/10', 550, 420),
            label('Mông Chí', 280, 500),
            label('Xác định phái', 200, 1345),
            label('Hủy', 520, 1345),
          ],
          4 => [
            label('Thư Viện', 360, 100),
            label('Chỗ hiện tại: 10/10', 120, 170),
            label('Hoàn thành nhanh', 628, 300),
            label('02:59:59', 200, 620),
          ],
          _ => [label('Xuất Phủ', 665, 110), label('Phủ Trạch', 160, 1550)],
        };
      }
      expect(call.method, 'gameGesture');
      taps.add('${call.arguments['x']},${call.arguments['y']}');
      step++;
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final res = await GameEngine().runLibraryStudy(
      tapGameBack: () async {
        step = 5;
        return true;
      },
    );
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 2);
    expect(taps, contains('200.0,1345.0'));
  });

  test('collectDailyMail claims item inside Thư tín -> Nội dung thư -> Nhận', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var step = 0;
    var closedModal = 0;
    Map<String, Object> label(String text, int x, int y) => {
      'text': text,
      'left': x - 50,
      'right': x + 50,
      'top': y - 12,
      'bottom': y + 12,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (step) {
          0 => [label('Xuất Phủ', 665, 110), label('Phủ Trạch', 160, 1550), label('Hòm Thư', 65, 1185)],
          1 => [
            label('Thư tín', 360, 410),
            label('Thư hiện tại: 4/7', 360, 470),
            label('[Thông báo toàn Server]...', 390, 560),
          ],
          2 => [
            label('Nội dung thư', 360, 410),
            label('Nhận', 360, 1210),
          ],
          3 => [
            label('Thư tín', 360, 410),
            label('Thư hiện tại: 3/7', 360, 470),
          ],
          _ => [label('Xuất Phủ', 665, 110), label('Phủ Trạch', 160, 1550)],
        };
      }
      expect(call.method, 'gameGesture');
      step++;
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final res = await GameEngine().collectDailyMail(
      tapGameBack: () async => fail('Should close Thư tín dialog via closeDialog'),
      closeDialog: () async {
        closedModal++;
        step = 4;
        return true;
      },
    );
    expect(closedModal, 1);
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 1);
  });

  test('runGovernmentAffairs opens Sư gia even when Xuất Phủ is missing and footer tabs merge', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var step = 0;
    Map<String, Object> label(String text, int x, int y) => {
      'text': text,
      'left': x - 60,
      'right': x + 60,
      'top': y - 12,
      'bottom': y + 12,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (step) {
          0 => [
            label('Su gia', 110, 1020),
            label('Môn Khách Phủ Trạch Kinh Thành', 180, 1560),
            label('Xử lý chính vụ(37/12)', 220, 1410),
          ],
          1 => [
            label('Xử lý chính vụ', 360, 100),
            label('Sự kiện chính vụ: 1/18', 360, 420),
            label('Chính Tích+16', 360, 920),
          ],
          2 => [
            label('Xử lý chính vụ', 360, 100),
            label('Chưa có chính vụ cần xử lý', 360, 500),
          ],
          3 => [
            label('Su gia', 110, 1020),
            label('Hoa An', 340, 1000),
            label('Môn Khách Phủ Trạch Kinh Thành', 180, 1560),
          ],
          4 => [
            label('Kinh doanh tư sản', 360, 100),
            label('Hồi phục', 560, 480),
            label('Hồi phục', 560, 820),
            label('Hồi phục', 560, 1160),
          ],
          5 => [
            label('Su gia', 110, 1020),
            label('Tri Kỷ', 520, 1000),
            label('Môn Khách Phủ Trạch Kinh Thành', 180, 1560),
          ],
          6 => [
            label('Chưa kết giao', 260, 180),
            label('Tình cảm', 400, 180),
            label('Tinh lực: 00:10:00', 120, 1480),
            label('Hồi phục', 600, 1540),
          ],
          7 => [
            label('Su gia', 110, 1020),
            label('Hài Nhi', 600, 1170),
            label('Môn Khách Phủ Trạch Kinh Thành', 180, 1560),
          ],
          8 => [
            label('Hài nhi của tôi', 360, 100),
            label('Chỗ hiện tại: 5/10', 550, 1000),
            label('Hồi phục nhanh', 60, 1540),
          ],
          _ => [
            label('Su gia', 110, 1020),
            label('Môn Khách Phủ Trạch Kinh Thành', 180, 1560),
          ],
        };
      }
      expect(call.method, 'gameGesture');
      step++;
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final engine = GameEngine();
    final res = await engine.runEstate(
      tapGameBack: () async {
        step++;
        return true;
      },
      recordActivity: (_, _) async {},
    );
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 1);
  });

  test('openAccountMenu dismisses 8.1 version changelog slides before entering Phủ Trạch', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var step = 0;
    final taps = <({double x, double y})>[];
    Map<String, Object> label(String text, int x, int y) => {
      'text': text,
      'left': x - 60,
      'right': x + 60,
      'top': y - 12,
      'bottom': y + 12,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (step) {
          0 => [
            label('Xuất Phủ', 670, 60),
            label('Phủ Trạch', 220, 1560),
            label('8.1 Nội Dung Phiên Bản', 360, 390),
            label('Sau khi đọc tất cả nội dung có thể nhận thưởng', 360, 1375),
          ],
          1 => [
            label('Xuất Phủ', 670, 60),
            label('8.1 Nội Dung Phiên Bản', 360, 390),
            label('Vào Game', 360, 1205),
            label('Sau khi đọc tất cả nội dung có thể nhận thưởng', 360, 1375),
          ],
          2 => [
            label('Xuất Phủ', 670, 60),
            label('Phủ Trạch', 220, 1560),
          ],
          3 => [
            label('Thông tin người chơi', 360, 200),
            label('Cài đặt', 360, 1100),
          ],
          4 => [
            label('Thông tin tài khoản', 360, 200),
            label('Đổi server', 360, 900),
          ],
          5 => [
            label('Vào Game', 360, 1200),
            label('Đổi tài khoản', 90, 1385),
          ],
          _ => [
            label('Đăng nhập Google', 360, 900),
            label('Đăng nhập Facebook', 360, 760),
          ],
        };
      }
      if (call.method == 'gameGesture') {
        final args = call.arguments as Map;
        taps.add((
          x: (args['x'] as num).toDouble(),
          y: (args['y'] as num).toDouble(),
        ));
        step++;
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final engine = GameEngine();
    var avatarTapped = false;
    final screen = await engine.openAccountMenu(
      tapRecognizedAvatar: () async {
        avatarTapped = true;
        step++;
        return true;
      },
    );
    expect(avatarTapped, isTrue);
    expect(screen, isNotEmpty);
    expect(taps.length, 5);
    expect(taps[0].x, greaterThan(650));
    expect(taps[0].y, inInclusiveRange(700, 950));
    expect(taps[1].x, closeTo(360, 5));
    expect(taps[1].y, closeTo(1205, 5));
  });

  test('runEstate taps Tri Kỷ and Hài Nhi speech bubbles directly', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var step = 0;
    final taps = <({double x, double y})>[];
    Map<String, Object> label(String text, int x, int y) => {
      'text': text,
      'left': x - 60,
      'right': x + 60,
      'top': y - 11,
      'bottom': y + 11,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (step) {
          0 => [
            label('Su gia', 110, 1020),
            label('Môn Khách', 90, 1560),
            label('Phủ Trạch', 220, 1560),
            label('Kinh Thành', 360, 1560),
          ],
          1 => [
            label('Xử lý chính vụ', 360, 100),
            label('Chưa có chính vụ cần xử lý', 360, 500),
          ],
          2 => [
            label('Hoa An', 340, 1000),
            label('Môn Khách', 90, 1560),
            label('Phủ Trạch', 220, 1560),
            label('Kinh Thành', 360, 1560),
          ],
          3 => [
            label('Kinh doanh tư sản', 360, 100),
            label('Hồi phục', 560, 480),
            label('Hồi phục', 560, 820),
            label('Hồi phục', 560, 1160),
          ],
          4 => [
            label('Gió lớn rồi, mau', 530, 845),
            label('Tri Kỷ', 529, 1068),
            label('Môn Khách', 90, 1560),
            label('Phủ Trạch', 220, 1560),
            label('Kinh Thành', 360, 1560),
          ],
          5 => [
            label('Chưa kết giao', 260, 180),
            label('Tình cảm', 400, 180),
            label('Tinh lực: 00:10:00', 120, 1480),
            label('Hồi phục', 600, 1540),
          ],
          6 => [
            label('Phụ thân ~', 670, 1055),
            label('Hài Nhi', 600, 1170),
            label('Môn Khách', 90, 1560),
            label('Phủ Trạch', 220, 1560),
            label('Kinh Thành', 360, 1560),
          ],
          7 => [
            label('Hài nhi của tôi', 360, 100),
            label('Chỗ hiện tại: 5/10', 550, 1000),
            label('Hồi phục nhanh', 60, 1540),
          ],
          _ => [
            label('Su gia', 110, 1020),
            label('Môn Khách', 90, 1560),
            label('Phủ Trạch', 220, 1560),
            label('Kinh Thành', 360, 1560),
          ],
        };
      }
      if (call.method == 'gameGesture') {
        final args = call.arguments as Map;
        taps.add((
          x: (args['x'] as num).toDouble(),
          y: (args['y'] as num).toDouble(),
        ));
        step++;
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final engine = GameEngine();
    final res = await engine.runEstate(
      tapGameBack: () async {
        step++;
        return true;
      },
      recordActivity: (_, _) async {},
    );
    expect(res.outcome, TaskOutcome.noFreeAttempts);
    expect(taps.any((t) => (t.x - 530).abs() < 1 && (t.y - 845).abs() < 1), isTrue);
    expect(taps.any((t) => (t.x - 670).abs() < 1 && (t.y - 1055).abs() < 1), isTrue);
  });

  test('openAccountMenu retries avatar tap when first attempt stays in Phủ Trạch', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var step = 0;
    Map<String, Object> label(String text, int x, int y) => {
      'text': text,
      'left': x - 60,
      'right': x + 60,
      'top': y - 12,
      'bottom': y + 12,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (step) {
          0 || 1 => [label('Xuất Phủ', 670, 60), label('Phủ Trạch', 220, 1560)],
          2 => [label('Thông tin người chơi', 360, 200), label('Cài đặt', 95, 1550)],
          3 => [label('Thông tin tài khoản', 360, 200), label('Đổi server', 550, 805)],
          4 => [label('Vào Game', 360, 1200), label('Đổi tài khoản', 90, 1385)],
          _ => [label('Đăng nhập Google', 360, 900), label('Đăng nhập Facebook', 360, 760)],
        };
      }
      if (call.method == 'gameGesture') {
        step++;
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final engine = GameEngine();
    var avatarTries = 0;
    final screen = await engine.openAccountMenu(
      tapRecognizedAvatar: () async {
        avatarTries++;
        step = avatarTries >= 2 ? 2 : 1;
        return true;
      },
    );
    expect(avatarTries, 2);
    expect(screen, isNotEmpty);
  });

  test('runConfidants handles merged tabs, checkbox glyph, and two-line Truyền gọi nhanh', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var step = 0;
    final taps = <({double x, double y})>[];
    Map<String, Object> label(String text, int x, int y, {int w = 120, int h = 24}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - h ~/ 2,
      'bottom': y + h ~/ 2,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (step) {
          0 => [
            label('Đã kết giao Chưa kết giao Tình cảm', 280, 110, w: 420),
            label('Tinh lực: 9 / 9', 105, 1525, w: 180),
            label('Truyền gọi nhanh v', 120, 1560, w: 200),
            label('Truyền gọi', 635, 1542, w: 130, h: 20),
            label('nhanh', 635, 1566, w: 90, h: 20),
          ],
          1 => [
            label('Truyền gọi nhanh sẽ không sinh con, có tiếp tục không?', 360, 770, w: 500),
            label('Xác nhận', 270, 915),
            label('Hủy', 530, 915),
          ],
          2 => [
            label('Truyền gọi nhanh không sinh con', 360, 220, w: 360),
            label('EXP tri kỷ +2741', 210, 500, w: 200),
          ],
          3 => [
            label('Đã kết giao Chưa kết giao Tình cảm', 280, 110, w: 420),
            label('Tinh lực: 00:29:30', 110, 1525, w: 180),
            label('Hồi phục sức lực', 635, 1554, w: 130),
          ],
          _ => [
            label('Xuất Phủ', 665, 110),
            label('Môn Khách Phủ Trạch Kinh Thành', 180, 1560),
          ],
        };
      }
      if (call.method == 'gameGesture') {
        final args = call.arguments as Map;
        taps.add((x: (args['x'] as num).toDouble(), y: (args['y'] as num).toDouble()));
        step++;
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final engine = GameEngine();
    final res = await engine.runConfidants(
      openConfidants: () async => true,
      tapGameBack: () async {
        step++;
        return true;
      },
    );
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 9);
    expect(taps[0].x, closeTo(635, 2));
    expect(taps[0].y, closeTo(1554, 4));
  });

  test('runConfidants falls back to fixed button area and runVisits tolerates checkbox glyph', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var step = 0;
    final taps = <({double x, double y})>[];
    Map<String, Object> label(String text, int x, int y, {int w = 120, int h = 24}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - h ~/ 2,
      'bottom': y + h ~/ 2,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (step) {
          0 => [
            label('Chưa kết giao Tình cảm', 340, 110, w: 300),
            label('Tri Kỷ hết duyên: 0', 590, 210, w: 220),
            label('Tinh lực: 3 / 9', 105, 1525, w: 180),
            label('Truyền gọi nhanh v', 120, 1560, w: 200),
          ],
          1 => [
            label('Chưa kết giao Tình cảm', 340, 110, w: 300),
            label('Tinh lực: 00:29:30', 110, 1525, w: 180),
            label('Hồi phục sức lực', 635, 1554, w: 130),
          ],
          _ => [
            label('Xuất Phủ', 665, 110),
            label('Môn Khách Phủ Trạch Kinh Thành', 180, 1560),
          ],
        };
      }
      if (call.method == 'gameGesture') {
        final args = call.arguments as Map;
        taps.add((x: (args['x'] as num).toDouble(), y: (args['y'] as num).toDouble()));
        step++;
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final engine = GameEngine();
    final conf = await engine.runConfidants(
      openConfidants: () async => true,
      tapGameBack: () async {
        step++;
        return true;
      },
    );
    expect(conf.outcome, TaskOutcome.completed);
    expect(conf.confirmedAttempts, 3);
    expect(taps[0].x, greaterThan(600));
    expect(taps[0].y, inInclusiveRange(1535, 1575));
  });

  test('openAccountMenu uses 2x systemBack + Xác định when preferQuickBackExit is true', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var backs = 0;
    var confirmedExit = false;
    Map<String, Object> label(String text, int x, int y) => {
      'text': text,
      'left': x - 60,
      'right': x + 60,
      'top': y - 12,
      'bottom': y + 12,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      switch (call.method) {
        case 'systemBack':
          backs++;
          return true;
        case 'scanGame':
          if (backs == 0) {
            return [label('Xuất Phủ', 670, 60), label('Phủ Trạch', 220, 1560)];
          }
          if (!confirmedExit) {
            return [
              label('Xuất Phủ', 670, 60),
              label('Có muốn trở về giao diện chọn server?', 360, 815),
              label('Xác định', 270, 915),
              label('Huỷ', 530, 915),
            ];
          }
          if (confirmedExit) {
            return [label('Đăng nhập Google', 360, 900), label('Đăng nhập Facebook', 360, 760)];
          }
          return [];
        case 'gameGesture':
          confirmedExit = true;
          return true;
        default:
          return true;
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final engine = GameEngine();
    var avatarCalled = false;
    final form = await engine.openAccountMenu(
      tapRecognizedAvatar: () async {
        avatarCalled = true;
        return false;
      },
      preferQuickBackExit: true,
    );
    expect(backs, 1);
    expect(confirmedExit, isTrue);
    expect(avatarCalled, isFalse);
    expect(form, isNotEmpty);
  });

  test('recoverToEstate cancels return-to-server dialog with Hủy and returns to estate', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var cancelledExit = false;
    Map<String, Object> label(String text, int x, int y) => {
      'text': text,
      'left': x - 60,
      'right': x + 60,
      'top': y - 12,
      'bottom': y + 12,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        if (!cancelledExit) {
          return [
            label('Xuất Phủ', 670, 60),
            label('Phủ Trạch', 220, 1560),
            label('Có muốn trở về giao diện chọn server?', 360, 815),
            label('Xác định', 270, 915),
            label('Huỷ', 530, 915),
          ];
        }
        return [label('Xuất Phủ', 670, 60), label('Phủ Trạch', 220, 1560)];
      }
      if (call.method == 'gameGesture') {
        expect(call.arguments['x'], closeTo(530, 2));
        cancelledExit = true;
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final engine = GameEngine();
    final recovered = await engine.recoverToEstate(
      tapGameBack: () async => true,
      closeDialog: () async => false,
    );
    expect(cancelledExit, isTrue);
    expect(recovered, isTrue);
  });

  test('runVisits taps blank space to dismiss completion overlay before checking stamina', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var step = 0;
    final taps = <({double x, double y})>[];
    Map<String, Object> label(String text, int x, int y, {int w = 120}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - 12,
      'bottom': y + 12,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (step) {
          0 => [
            label('Về Phủ', 665, 110),
            label('Kinh Thành', 360, 1560),
            label('Thăm hỏi', 520, 900),
          ],
          1 => [
            label('Thăm hỏi', 360, 100),
            label('Thể lực: 5/5', 110, 1500),
            label('Thăm nhanh v', 120, 1555, w: 180),
            label('Thăm nhanh', 620, 1555, w: 150),
          ],
          2 => [
            label('Chúc mừng nhận được', 360, 260, w: 280),
          ],
          3 => [
            label('Thăm hỏi', 360, 100),
            label('Thể lực: 00:29:45', 110, 1500),
            label('Hồi phục thể lực', 620, 1555, w: 160),
            label('Thăm nhanh v', 120, 1555, w: 180),
          ],
          4 => [
            label('Về Phủ', 665, 110),
            label('Kinh Thành', 360, 1560),
          ],
          _ => [
            label('Xuất Phủ', 665, 110),
            label('Phủ Trạch', 220, 1560),
          ],
        };
      }
      if (call.method == 'gameGesture') {
        final args = call.arguments as Map;
        taps.add((x: (args['x'] as num).toDouble(), y: (args['y'] as num).toDouble()));
        step++;
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final engine = GameEngine();
    final res = await engine.runVisits(
      tapGameBack: () async {
        step++;
        return true;
      },
    );
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 5);
    expect(taps[2].x, closeTo(620, 2));
    expect(taps[2].y, closeTo(1555 * 0.90, 2));
  });

  test('craftFreeEquipment dismisses reward via description line when gold title misses OCR', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var step = 0;
    final taps = <({double x, double y})>[];
    Map<String, Object> label(String text, int x, int y, {int w = 140}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - 12,
      'bottom': y + 12,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (step) {
          0 => [
            label('Về Phủ', 665, 110),
            label('Kinh Thành', 360, 1560),
            label('Binh Khố', 560, 960),
          ],
          1 => [
            label('Binh Khố', 360, 70),
            label('Chế tạo 1 lần', 310, 1465),
            label('Chế tạo 10 lần', 570, 1465),
            label('Miễn phí hôm nay: 1/1', 310, 1540),
          ],
          2 => [
            label('Binh Khố', 360, 70),
            label('*Đồ bảo hộ có thể mặc và có hiệu lực trong chi tiết Môn Khách', 360, 1060, w: 620),
            label('Chế tạo 1 lần', 310, 1465),
            label('Chế tạo 10 lần', 570, 1465),
            label('Miễn phí hôm nay: 0/1', 310, 1540),
          ],
          3 => [
            label('Binh Khố', 360, 70),
            label('Chế tạo 1 lần', 310, 1465),
            label('Chế tạo 10 lần', 570, 1465),
            label('Miễn phí hôm nay: 0/1', 310, 1540),
          ],
          4 => [
            label('Về Phủ', 665, 110),
            label('Kinh Thành', 360, 1560),
          ],
          _ => [
            label('Xuất Phủ', 665, 110),
            label('Phủ Trạch', 220, 1560),
          ],
        };
      }
      if (call.method == 'gameGesture') {
        final args = call.arguments as Map;
        taps.add((x: (args['x'] as num).toDouble(), y: (args['y'] as num).toDouble()));
        step++;
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final engine = GameEngine();
    final res = await engine.craftFreeEquipment(
      limit: 3,
      tapGameBack: () async {
        step++;
        return true;
      },
    );
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 1);
    expect(taps[2].x, closeTo(360, 5));
    expect(taps[2].y, inInclusiveRange(1100, 1300));
  });

  test('loginSavedProfile selects OCR-garbled saved row and accepts clipped input box email', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var step = 0;
    Map<String, Object> label(String text, int x, int y, {int w = 220}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - 12,
      'bottom': y + 12,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (step) {
          0 => [
            label('Đăng nhập tài khoản game', 360, 538),
            label('ducthinhpham57O@gmai1.com', 330, 825, w: 380),
            label('Thời gian đăng nhập 8 giờ trước', 330, 860, w: 360),
          ],
          1 => [
            label('Đăng nhập tài khoản game', 360, 538),
            label('ducthinhpham570@gm', 330, 712, w: 320),
            label('Quên mật khẩu', 480, 930),
            label('Đăng nhập', 360, 1050),
          ],
          2 => [
            label('VNM-S565', 360, 1080),
            label('Vào Game', 360, 1190),
          ],
          _ => [
            label('Xuất Phủ', 665, 110),
            label('Phủ Trạch', 220, 1560),
          ],
        };
      }
      if (call.method == 'gameGesture') {
        step++;
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final engine = GameEngine();
    final outcome = await engine.loginSavedProfile(
      const AccountProfile(username: 'ducthinhpham570@gmail.com', server: 565),
      tapAvatar: () async => true,
      tapGameLoginButton: (_) async => true,
      tapSavedAccountsArrow: (_) async => true,
    );
    expect(outcome, TaskOutcome.completed);
  });

  test('openAccountMenu dismisses exit-game and server-list dialogs without systemBack', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var step = 0;
    var backCount = 0;
    final taps = <({double x, double y})>[];
    Map<String, Object> label(String text, int x, int y, {int w = 160}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - 14,
      'bottom': y + 14,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (step) {
          0 => [
            label('Nhắc', 360, 620),
            label('Bạn có thực sự muốn thoát game?', 360, 740, w: 380),
            label('Hủy', 240, 880, w: 100),
            label('Xác nhận', 480, 880, w: 120),
          ],
          1 => [
            label('Danh Sách Server', 360, 396),
            label('Danh sách Server', 360, 454),
            label('Server của tôi', 145, 508),
          ],
          2 => [
            label('VNM-S563', 360, 1080),
            label('Vào Game', 360, 1190),
            label('Đổi tài khoản', 80, 1380),
          ],
          _ => [
            label('Đăng nhập Facebook', 360, 800, w: 280),
            label('Đăng nhập Google', 360, 900, w: 280),
          ],
        };
      }
      if (call.method == 'systemBack') {
        backCount++;
        return true;
      }
      if (call.method == 'gameGesture') {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        taps.add((x: (args['x'] as num).toDouble(), y: (args['y'] as num).toDouble()));
        step++;
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final engine = GameEngine();
    final picker = await engine.openAccountMenu(
      tapRecognizedAvatar: () async => true,
      preferQuickBackExit: true,
    );
    expect(backCount, 0);
    expect(picker.any((e) => e.text == 'Đăng nhập Google'), isTrue);
    expect(taps[0].x, closeTo(240, 2)); // Hủy exit dialog
    expect(taps[1].x, closeTo(664.5, 5)); // Red X on Danh sách Server
    expect(taps[2].x, closeTo(80, 2)); // Đổi tài khoản
  });

  test('selectServerAndEnter accepts Đố Sever OCR and clan-tagged character name', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var step = 0;
    Map<String, Object> label(String text, int x, int y, {int w = 160}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - 12,
      'bottom': y + 12,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (step) {
          0 => [
            label('VNM-S563', 360, 1085),
            label('Đố Sever', 525, 1085, w: 100),
            label('Vào Game', 360, 1190),
          ],
          1 || 2 => [
            label('Danh sách Server', 360, 454),
            label('Server của tôi', 145, 508),
            label('VNM-S565', 435, 630, w: 110),
            label('『H』 Tống Ân', 330, 660, w: 180),
          ],
          _ => [
            label('VNM-S565', 360, 1085),
            label('Vào Game', 360, 1190),
          ],
        };
      }
      if (call.method == 'gameGesture') {
        step++;
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final engine = GameEngine();
    final ok = await engine.selectServerAndEnter(
      const AccountProfile(
        username: 'ducthinhpham570@gmail.com',
        server: 565,
        character: 'Tống Ân',
      ),
    );
    expect(ok, isTrue);
  });

  test('recoverToEstate cancels exit dialog and returns false on Danh sách Server', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var step = 0;
    final taps = <({double x, double y})>[];
    Map<String, Object> label(String text, int x, int y, {int w = 160}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - 12,
      'bottom': y + 12,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return step == 0
            ? [
                label('Bạn có thực sự muốn thoát game?', 360, 740, w: 360),
                label('Hủy', 240, 880, w: 100),
              ]
            : [
                label('Danh sách Server', 360, 454),
                label('Server của tôi', 145, 508),
              ];
      }
      if (call.method == 'gameGesture') {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        taps.add((x: (args['x'] as num).toDouble(), y: (args['y'] as num).toDouble()));
        step++;
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final ok = await GameEngine().recoverToEstate(
      tapGameBack: () async => false,
      closeDialog: () async => false,
    );
    expect(ok, isFalse);
    expect(taps.length, 1);
    expect(taps.single.x, closeTo(240, 2));
  });

  test('openAccountMenu dismisses 3-day promo banner even when Xuất Phủ is hidden', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var step = 0;
    final taps = <({double x, double y})>[];
    Map<String, Object> label(String text, int x, int y, {int w = 160}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - 14,
      'bottom': y + 14,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return step == 0
            ? [
                label('3 ngày sau nhắc lại', 530, 1292, w: 220),
              ]
            : [
                label('Xuất Phủ', 665, 110, w: 100),
                label('Phủ Trạch', 220, 1560, w: 120),
              ];
      }
      if (call.method == 'gameGesture') {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        taps.add((x: (args['x'] as num).toDouble(), y: (args['y'] as num).toDouble()));
        step++;
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    var avatarTapped = false;
    final res = await GameEngine().openAccountMenu(
      tapRecognizedAvatar: () async {
        avatarTapped = true;
        return false;
      },
    );
    expect(res, isEmpty);
    expect(avatarTapped, isTrue);
    expect(taps.single.x, closeTo(662.4, 2));
    expect(taps.single.y, closeTo(410.8, 2));
  });

  test('runEstate handles Hài Nhi OCR typo Hôjphục + nhanh cleanly as exhausted', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var state = 'estate';
    Map<String, Object> label(String text, int x, int y, {int w = 160}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - 12,
      'bottom': y + 12,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (state) {
          'estate' => [
            label('Xuất Phủ', 665, 110, w: 100),
            label('Phủ Trạch', 220, 1560, w: 120),
            label('Sư gia', 240, 900, w: 100),
            label('Hoa An', 360, 1000, w: 100),
            label('Gió lớn rồi, mau', 520, 845, w: 180),
            label('Phụ thân ~', 640, 1055, w: 140),
          ],
          'sg' => [
            label('Xử lý chính vụ', 360, 100),
            label('Chưa có chính vụ cần xử lý', 360, 500, w: 300),
          ],
          'ha' => [
            label('Kinh doanh tư sản', 360, 100),
            label('Hồi phục', 560, 480),
            label('Hồi phục', 560, 820),
            label('Hồi phục', 560, 1160),
          ],
          'tk' => [
            label('Chưa kết giao', 260, 180),
            label('Tình cảm', 400, 180),
            label('Tinh lực: 00:10:00', 120, 1480, w: 220),
            label('Hồi phục', 600, 1540),
          ],
          'hn' => [
            label('Hài nhi của tôi', 360, 105, w: 220),
            label('Chỗ hiện tại: 6/6', 580, 985, w: 180),
            label('Hôjphục', 70, 1525, w: 110),
            label('nhanh', 70, 1550, w: 80),
          ],
          _ => [
            label('Xuất Phủ', 665, 110, w: 100),
            label('Phủ Trạch', 220, 1560, w: 120),
          ],
        };
      }
      if (call.method == 'gameGesture') {
        final y = (call.arguments['y'] as num).toDouble();
        if (state == 'estate') {
          if ((y - 900).abs() < 30) {
            state = 'sg';
          } else if ((y - 1000).abs() < 30) {
            state = 'ha';
          } else if ((y - 845).abs() < 30) {
            state = 'tk';
          } else if ((y - 1055).abs() < 30) {
            state = 'hn';
          }
        }
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final engine = GameEngine();
    final res = await engine.runEstate(
      tapGameBack: () async {
        state = 'estate';
        return true;
      },
      recordActivity: (_, _) async {},
    );
    expect(res.outcome, TaskOutcome.noFreeAttempts);
    expect(res.confirmedAttempts, 0);
  });

  test('runQuickResourceTask drags slider thumb left from 100 and accepts Thảo phạt same Vòng thứ', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var step = 0;
    var draggedLeft = false;
    Map<String, Object> label(String text, int x, int y, {int w = 160}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - 12,
      'bottom': y + 12,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (step) {
          0 => [
            label('Về Phủ', 665, 110, w: 100),
            label('Kinh Thành', 250, 1560, w: 120),
            label('Thảo Phạt', 205, 845),
          ],
          1 => [
            label('Thảo phạt', 360, 110),
            label('Vòng thứ 1', 360, 300),
            label('Thảo phạt nhanh', 68, 1545),
          ],
          2 => [
            label('Thảo phạt nhanh', 360, 588, w: 220),
            label('Hãy chọn số lượt mà bạn muốn đẩy tới:', 310, 725, w: 420),
            label('100', 450, 800, w: 60),
            label('Binh lính tiêu hao: 5.283b/50.17b', 360, 915, w: 360),
            label('Thảo phạt', 360, 1020, w: 130),
          ],
          3 => [
            label('Thảo phạt nhanh', 360, 588, w: 220),
            label('Hãy chọn số lượt mà bạn muốn đẩy tới:', 310, 725, w: 420),
            label('1', 150, 800, w: 40),
            label('Binh lính tiêu hao: 780000/50.17b', 360, 915, w: 360),
            label('Thảo phạt', 360, 1020, w: 130),
          ],
          4 => [
            label('Thảo phạt nhanh 1 lượt phạm nhân', 360, 760, w: 340),
          ],
          5 => [
            label('Thảo phạt', 360, 110),
            label('Vòng thứ 1', 360, 300),
            label('Thảo phạt nhanh', 68, 1545),
          ],
          6 => [
            label('Về Phủ', 665, 110, w: 100),
            label('Kinh Thành', 250, 1560, w: 120),
          ],
          _ => [
            label('Xuất Phủ', 665, 110, w: 100),
            label('Phủ Trạch', 220, 1560, w: 120),
          ],
        };
      }
      if (call.method == 'gameGesture') {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        if (args['endX'] != null && (args['endX'] as num) < (args['x'] as num)) {
          draggedLeft = true;
        }
        step++;
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final engine = GameEngine();
    final res = await engine.runQuickResourceTask(
      task: 'Thảo phạt',
      limit: 1,
      tapGameBack: () async {
        step++;
        return true;
      },
    );
    expect(draggedLeft, isTrue);
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 1);
  });

  test('runVisits dismisses reward overlay even when Thể lực timer shows behind it', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var step = 0;
    final taps = <({double x, double y})>[];
    Map<String, Object> label(String text, int x, int y, {int w = 160}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - 12,
      'bottom': y + 12,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (step) {
          0 => [
            label('Về Phủ', 665, 110, w: 100),
            label('Kinh Thành', 250, 1560, w: 120),
            label('Thăm hỏi', 350, 835),
          ],
          1 => [
            label('Thăm hỏi', 360, 108),
            label('Thể lực: 7/7', 120, 1490, w: 180),
            label('Thăm nhanh', 190, 1545),
            label('Thăm nhanh', 605, 1540),
          ],
          2 => [
            label('Thăm hỏi', 360, 108),
            label('Ngân lượng + 38545063', 320, 510, w: 280),
            label('Từ Oanh Oanh Độ thân mật + 1', 340, 580, w: 320),
            label('Thể lực: 00:30:00', 140, 1490, w: 200),
            label('Thăm nhanh', 190, 1545),
            label('Hồi phục thể lực', 605, 1540),
          ],
          3 => [
            label('Thăm hỏi', 360, 108),
            label('Thể lực: 00:29:58', 140, 1490, w: 200),
            label('Thăm nhanh', 190, 1545),
            label('Hồi phục thể lực', 605, 1540),
          ],
          4 => [
            label('Về Phủ', 665, 110, w: 100),
            label('Kinh Thành', 250, 1560, w: 120),
          ],
          _ => [
            label('Xuất Phủ', 665, 110, w: 100),
            label('Phủ Trạch', 220, 1560, w: 120),
          ],
        };
      }
      if (call.method == 'gameGesture') {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        taps.add((x: (args['x'] as num).toDouble(), y: (args['y'] as num).toDouble()));
        step++;
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final engine = GameEngine();
    final res = await engine.runVisits(
      tapGameBack: () async {
        step++;
        return true;
      },
    );
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 7);
    expect(taps.any((t) => (t.x - 605).abs() < 3 && t.y < 1400), isTrue);
  });

  test('collectRankingWorship returns noFreeAttempts cleanly when dimmed Bái nhanh does not open reward', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var step = 0;
    Map<String, Object> label(String text, int x, int y, {int w = 160}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - 12,
      'bottom': y + 12,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (step) {
          0 => [
            label('Về Phủ', 665, 110, w: 100),
            label('Kinh Thành', 250, 1560, w: 120),
            label('Xếp Hạng', 515, 1300),
          ],
          1 || 2 => [
            label('BXH Server', 360, 100),
            label('Bảng Thế Lực', 100, 180),
            label('Bái nhanh', 600, 1550),
          ],
          3 => [
            label('Về Phủ', 665, 110, w: 100),
            label('Kinh Thành', 250, 1560, w: 120),
          ],
          _ => [
            label('Xuất Phủ', 665, 110, w: 100),
            label('Phủ Trạch', 220, 1560, w: 120),
          ],
        };
      }
      if (call.method == 'gameGesture') {
        step++;
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final res = await GameEngine().collectRankingWorship(
      tapGameBack: () async {
        step = 3;
        return true;
      },
    );
    expect(res.outcome, TaskOutcome.noFreeAttempts);
    expect(res.confirmedAttempts, 0);
  });

  test('matchesText and foldVietnamese handle macron Vē Phủ and live Kinh Thành OCR variants', () {
    final engine = GameEngine();
    expect(engine.foldVietnamese('Vē Phủ'), 've phu');
    expect(engine.matchesText('Vē Phủ', 'Về Phủ'), isTrue);
    expect(engine.matchesText('Tho Phat', 'Thảo Phạt'), isTrue);
    expect(engine.matchesText('PeuDay', 'Lưu Đày'), isTrue);
    expect(engine.matchesText('SThong Theong', 'Thông Thương'), isTrue);
    expect(engine.matchesText('ATkong Theong', 'Thông Thương'), isTrue);
    expect(engine.matchesText('Thong Thiomg', 'Thông Thương'), isTrue);
    expect(engine.matchesText('TàngKinkCac', 'Tàng Kinh Các'), isTrue);
    expect(engine.matchesText('TangKinkkCks', 'Tàng Kinh Các'), isTrue);
    expect(engine.matchesText('SThm Ho', 'Thăm Hỏi'), isTrue);
  });

  test('runConfidants parses pipe energy 7|7 and trailing dot on ngầu nhien.', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var step = 0;
    Map<String, Object> label(String text, int x, int y, {int w = 160}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - 12,
      'bottom': y + 12,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (step) {
          0 => [
            label('Đã kết giao', 90, 140),
            label('Tri kỷ hiện tại: 37', 330, 210),
            label('Tinh lực: 7|7', 90, 1490),
            label('Truyền gọi nhanh', 100, 1545),
            label('Truyền goi', 630, 1525),
            label('ngầu nhien.', 630, 1555),
          ],
          1 => [
            label('Đã kết giao', 90, 140),
            label('Tri kỷ hiện tại: 37', 330, 210),
            label('Tinh lực: 7|7', 90, 1490),
            label('Truyền gọi nhanh', 100, 1545),
            label('Truyền gọi nhanh', 630, 1540),
          ],
          2 => [
            label('Đã kết giao', 90, 140),
            label('Tri kỷ hiện tại: 37', 330, 210),
            label('Tinh lực: 00:15:00', 110, 1490),
            label('Hồi phục', 630, 1540),
          ],
          _ => [
            label('Xuất Phủ', 665, 110, w: 100),
            label('Phủ Trạch', 220, 1560, w: 120),
          ],
        };
      }
      if (call.method == 'gameGesture') {
        step++;
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final res = await GameEngine().runConfidants(
      openConfidants: () async => true,
      tapGameBack: () async {
        step = 3;
        return true;
      },
    );
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 7);
  });

  test('inviteLibraryTutor falls back to Kinh Thành tab when Xuất Phủ drops and matches TangKinkkCks + Vē Phủ', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var step = 0;
    Map<String, Object> label(String text, int x, int y, {int w = 160}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - 12,
      'bottom': y + 12,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (step) {
          0 => [
            label('HoaAn', 320, 920),
            label('Môn Khách', 60, 1560, w: 110),
            label('Phủ Trạch', 175, 1560, w: 110),
            label('Kinh Thành', 290, 1560, w: 110),
            label('Phụ Bản', 500, 1560, w: 100),
          ],
          1 => [
            label('Vē Phủ', 665, 110, w: 100),
            label('Kinh Thành', 290, 1560, w: 120),
            label('TangKinkkCks', 605, 775),
          ],
          2 => [
            label('Tàng Kinh Các', 360, 108),
            label('Phụ đạo', 360, 1480),
          ],
          3 => [
            label('Tàng Kinh Các', 360, 108),
            label('Đã mời đồng minh phụ đạo trong chat liên minh', 360, 800, w: 400),
          ],
          4 => [
            label('Vē Phủ', 665, 110, w: 100),
            label('Kinh Thành', 290, 1560, w: 120),
          ],
          _ => [
            label('Xuất Phủ', 665, 110, w: 100),
            label('Phủ Trạch', 175, 1560, w: 110),
          ],
        };
      }
      if (call.method == 'gameGesture') {
        step++;
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final res = await GameEngine().inviteLibraryTutor(
      tapGameBack: () async {
        step = 4;
        return true;
      },
    );
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 1);
  });

  test('runEstateBusiness accepts Trungthnu / nhanh with wider vertical gap', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var step = 0;
    Map<String, Object> label(String text, int x, int y, {int w = 140, int h = 20}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - h ~/ 2,
      'bottom': y + h ~/ 2,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (step) {
          0 => [
            label('Kinh doanh tư sản', 360, 110),
            label('Kinh doanh', 575, 495),
            label('Kinh doanh', 575, 845),
            label('Kinh doanh', 575, 1200),
            label('Trungthnu', 60, 1525, h: 12),
            label('nhanh', 62, 1556, h: 12),
          ],
          1 => [
            label('Kinh doanh tư sản', 360, 110),
            label('Hồi phục', 575, 495),
            label('Hồi phục', 575, 845),
            label('Hồi phục', 575, 1200),
          ],
          _ => [
            label('Xuất Phủ', 665, 110, w: 100),
            label('Phủ Trạch', 220, 1560, w: 120),
          ],
        };
      }
      if (call.method == 'gameGesture') {
        step++;
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final res = await GameEngine().runEstateBusiness(
      openEstateBusiness: () async => true,
      tapGameBack: () async {
        step = 2;
        return true;
      },
    );
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 1);
  });

  test('AutoScheduler persists sitPhuConfig and sitInstitutesConfig', () async {
    SharedPreferences.setMockInitialValues({});
    final s = AutoScheduler()
      ..sitPhuConfig = const AutoSitPhuConfig(
        level: PhuEstateLevel.level2,
        accounts: ['sophandoianh'],
      )
      ..sitInstitutesConfig = const AutoSitInstitutesConfig(
        quan: InstituteSeatBranchConfig(
          enabled: true,
          level: InstituteLevel.level5,
          accounts: ['sophandoianh'],
        ),
        thu: InstituteSeatBranchConfig(
          enabled: true,
          level: InstituteLevel.level4,
          accounts: ['acc2'],
        ),
        thuong: InstituteSeatBranchConfig(
          enabled: false,
          level: InstituteLevel.level6,
          accounts: [],
        ),
      );
    await s.save();

    final reloaded = AutoScheduler();
    await reloaded.load();
    expect(reloaded.sitPhuConfig.level, PhuEstateLevel.level2);
    expect(reloaded.sitPhuConfig.accounts, ['sophandoianh']);
    expect(
      reloaded.sitPhuConfig.matchesAccount(
        const AccountProfile(username: 'SOPHANDOIANH', server: 1),
      ),
      isTrue,
    );
    expect(reloaded.sitInstitutesConfig.quan.enabled, isTrue);
    expect(reloaded.sitInstitutesConfig.quan.level, InstituteLevel.level5);
    expect(reloaded.sitInstitutesConfig.thu.level, InstituteLevel.level4);
    expect(reloaded.sitInstitutesConfig.thuong.level, InstituteLevel.level6);
  });

  test('collectQuanPhuStrongholds opens Thông tin cứ điểm and taps Thu thập', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var step = 0;
    var backCount = 0;
    Map<String, Object> label(String text, int x, int y) => {
      'text': text,
      'left': x - 60,
      'right': x + 60,
      'top': y - 12,
      'bottom': y + 12,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (step) {
          0 => [label('Xuất Phủ', 665, 110), label('Phủ Trạch', 160, 1550)],
          1 => [label('Về Phủ', 665, 110), label('Kinh Thành', 295, 1550), label('Sứ Tiết Quan Phủ', 360, 720)],
          2 => [label('Sứ Tiết Quan Phủ', 360, 100), label('Thông tin cứ điểm', 560, 260)],
          3 => [label('Thông tin cứ điểm', 360, 220), label('Phủ đệ cấp 2', 220, 520), label('Thu thập', 540, 520)],
          4 => [label('Thông tin cứ điểm', 360, 220), label('Chưa có cứ điểm', 360, 620)],
          5 => [label('Sứ Tiết Quan Phủ', 360, 100), label('Thông tin cứ điểm', 560, 260)],
          6 => [label('Về Phủ', 665, 110), label('Kinh Thành', 295, 1550)],
          _ => [label('Xuất Phủ', 665, 110), label('Phủ Trạch', 160, 1550)],
        };
      }
      if (call.method == 'gameGesture') {
        step++;
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final res = await GameEngine().collectQuanPhuStrongholds(
      tapGameBack: () async {
        backCount++;
        step = step < 5 ? 5 : 6;
        return true;
      },
    );
    expect(backCount, greaterThanOrEqualTo(1));
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 1);
  });

  test('sitQuanPhuEstate skips unconfigured account and sits empty Phủ Đệ cấp 4 via real dropdown and modal', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var step = 0;
    Map<String, Object> label(String text, int x, int y) => {
      'text': text,
      'left': x - 40,
      'right': x + 40,
      'top': y - 12,
      'bottom': y + 12,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (step) {
          0 => [
            label('Quan Phủ', 360, 108),
            label('Phủ hiện tại: Không có Phủ Đệ', 520, 175),
            label('Tử Cấm Thành', 580, 286),
            label('[府邸Tranh đoạt] khí thế khôi hoằng', 360, 1545),
          ],
          1 => [
            label('Quan Phủ', 360, 108),
            label('Phủ Đệ cấp 1', 580, 485),
            label('Phủ Đệ cấp 4', 580, 630),
            label('Vượt qua số tầng', 580, 678),
          ],
          2 => [
            label('Quan Phủ', 360, 108),
            label('Phủ hiện tại: Không có Phủ Đệ', 520, 175),
            label('Phủ Đệ cấp 4', 580, 286),
            // Row 563 is empty (all 4 columns have no nameplate text).
            label('563', 16, 610),
            // Row 564 col 2 occupied.
            label('564', 16, 760),
            label('K quang Hưng', 265, 790),
            label('[府邸Tranh đoạt] thành công', 360, 1545),
          ],
          3 => [
            label('Phủ Đệ Cấp 4', 360, 315),
            label('Không có ai chiến lĩnh', 360, 912),
            label('Cướp đoạt', 360, 1185),
            label('Số lần cướp đoạt còn lại: 3/3', 360, 1245),
          ],
          4 => [
            label('Phủ Đệ Cấp 4', 360, 315),
            label('Người Chiếm Lĩnh', 360, 815),
            label('Gia Hân(S552)', 360, 912),
            label('Hiệu quả Phủ: mỗi 1 giờ hồi phục 20', 360, 1080),
          ],
          5 => [
            label('Quan Phủ', 360, 108),
            label('Phủ hiện tại: Phủ Đệ cấp 4', 520, 175),
          ],
          6 => [label('Xuất Phủ', 665, 110), label('Phủ Trạch', 160, 1550)],
          _ => [label('Xuất Phủ', 665, 110), label('Phủ Trạch', 160, 1550)],
        };
      }
      if (call.method == 'gameGesture') {
        step++;
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    const config = AutoSitPhuConfig(
      level: PhuEstateLevel.level4,
      accounts: ['sophandoianh'],
    );
    final skipped = await GameEngine().sitQuanPhuEstate(
      profile: const AccountProfile(username: 'otheracc', server: 1),
      config: config,
      tapGameBack: () async => fail('Should skip unconfigured account immediately'),
    );
    expect(skipped.outcome, TaskOutcome.noFreeAttempts);
    expect(skipped.confirmedAttempts, 0);

    final sat = await GameEngine().sitQuanPhuEstate(
      profile: const AccountProfile(username: 'sophandoianh', server: 552),
      config: config,
      tapGameBack: () async {
        step = 6;
        return true;
      },
    );
    expect(sat.outcome, TaskOutcome.completed);
    expect(sat.confirmedAttempts, 1);
  });

  test('sitQuanPhuInstitutes sits empty Thương Viện cấp 6 via real dropdown, dispatch, and no-buff confirm', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var step = 0;
    Map<String, Object> label(String text, int x, int y) => {
      'text': text,
      'left': x - 40,
      'right': x + 40,
      'top': y - 12,
      'bottom': y + 12,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (step) {
          0 => [
            label('Quan Phủ', 360, 108),
            label('Thương Viện', 245, 1418),
            label('Thư Viện', 385, 1418),
            label('Quan Viện', 525, 1418),
          ],
          1 => [
            label('Thương Viện', 360, 108),
            label('Tiền Trang', 580, 286),
            label('Lực hành động: 480/480', 180, 200),
          ],
          2 => [
            label('Thương Viện', 360, 108),
            label('Thương Viện cấp 1', 580, 380),
            label('Thương Viện cấp 6', 580, 607),
            label('Vượt qua số tầng', 580, 665),
          ],
          3 => [
            label('Thương Viện', 360, 108),
            label('Thương Viện cấp 6', 580, 286),
            label('791', 16, 875),
          ],
          4 => [
            label('Thương Viện Cấp 6', 360, 315),
            label('Không có ai chiến lĩnh', 360, 912),
            label('Cướp đoạt', 360, 1212),
            label('Tiêu hao lực hành động: 480/25', 360, 1265),
          ],
          5 => [
            label('Phái của tôi', 360, 325),
            label('Môn khách có thể phái: 31/32', 200, 385),
            label('Phái', 560, 816),
            label('Xác nhận phái', 195, 1356),
            label('Hủy', 525, 1356),
          ],
          6 => [
            label('Phái của tôi', 360, 325),
            label('Xác nhận phái', 195, 1356),
            label('Hủy', 525, 1356),
          ],
          7 => [
            label('Ngài chưa mua Buff chiến đấu, có muốn tiếp tục cướp đoạt?', 360, 800),
            label('Xác nhận', 215, 916),
            label('Hủy', 505, 916),
          ],
          8 => [
            label('Thương Viện Cấp 6', 360, 315),
            label('Người Chiếm Lĩnh', 360, 825),
            label('Gia Hân(S552)', 360, 915),
            label('Thời gian thu thập còn lại: 03:59:57', 360, 1165),
          ],
          9 => [
            label('Thương Viện', 360, 108),
            label('Lực hành động: 455/480', 180, 200),
          ],
          10 => [
            label('Quan Phủ', 360, 108),
            label('Thương Viện', 245, 1418),
            label('Quan Viện', 525, 1418),
          ],
          _ => [label('Xuất Phủ', 665, 110), label('Phủ Trạch', 160, 1550)],
        };
      }
      if (call.method == 'gameGesture') {
        step++;
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    const config = AutoSitInstitutesConfig(
      thuong: InstituteSeatBranchConfig(
        enabled: true,
        level: InstituteLevel.level6,
        accounts: [],
      ),
    );
    final res = await GameEngine().sitQuanPhuInstitutes(
      profile: const AccountProfile(username: 'sophandoianh', server: 552),
      config: config,
      tapGameBack: () async {
        step = 11;
        return true;
      },
    );
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 1);
  });

  testWidgets('Task list includes Trưng thu quan phủ, Tự ngồi phủ, and Tự ngồi quan/thư/thương', (tester) async {
    SharedPreferences.setMockInitialValues({'auto_quan_mode': 'executor'});

    await tester.pumpWidget(const AutoQuanApp());
    await tester.pumpAndSettle();

    final mainScroll = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('Tự ngồi quan/thư/thương'),
      400,
      scrollable: mainScroll,
    );
    expect(find.text('Trưng thu quan phủ'), findsOneWidget);
    expect(find.text('Tự ngồi phủ'), findsOneWidget);
    expect(find.text('Tự ngồi quan/thư/thương'), findsOneWidget);
  });

  test('dismisses Nhắc nhở Chương Kinh overlay over Phủ Trạch by tapping blank space', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var dismissed = false;
    var avatarReached = false;
    double? tappedX;
    double? tappedY;
    Map<String, Object> label(String text, int x, int y) => {
      'text': text,
      'left': x - 60,
      'right': x + 60,
      'top': y - 12,
      'bottom': y + 12,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return [
          label('Xuất Phủ', 646, 136),
          label('Môn Khách', 90, 1550),
          label('Phủ Trạch', 200, 1550),
          label('Kinh Thành', 320, 1550),
          if (!dismissed) ...[
            label('Nhắc nhở', 360, 710),
            label('[42 Chương Kinh] kỳ này sắp kết thúc', 360, 765),
            label('Đếm ngược kết thúc: 2 ngày 21 giờ', 360, 860),
          ],
        ];
      }
      expect(call.method, 'gameGesture');
      tappedX = (call.arguments['x'] as num).toDouble();
      tappedY = (call.arguments['y'] as num).toDouble();
      dismissed = true;
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final engine = GameEngine();
    await engine.openAccountMenu(
      tapRecognizedAvatar: () async {
        expect(dismissed, isTrue);
        avatarReached = true;
        return false;
      },
    );
    expect(avatarReached, isTrue);
    expect(tappedX, closeTo(396, 20));
    expect(tappedY, closeTo(549, 20));
  });

  test('AutoScheduler persists nhatKyConfig cleanly', () async {
    SharedPreferences.setMockInitialValues({});
    final scheduler = AutoScheduler();
    scheduler.nhatKyConfig = const NhatKyConfig(
      designatedRetainer: 'Hàn Tín',
      designatedHallLevel: 9,
      retainerOrder: NhatKyOrder.strongToWeak,
      hallOrder: NhatKyOrder.weakToStrong,
    );
    await scheduler.save();

    final reloaded = AutoScheduler();
    await reloaded.load();
    expect(reloaded.nhatKyConfig.designatedRetainer, 'Hàn Tín');
    expect(reloaded.nhatKyConfig.designatedHallLevel, 9);
    expect(reloaded.nhatKyConfig.retainerOrder, NhatKyOrder.strongToWeak);
    expect(reloaded.nhatKyConfig.hallOrder, NhatKyOrder.weakToStrong);
  });

  test('findQuanPhuSeatLocation locates enemy seats across Phủ and Viện', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var screenState = 0;
    Map<String, Object> label(String text, int x, int y) => {
      'text': text,
      'left': x - 40,
      'right': x + 40,
      'top': y - 12,
      'bottom': y + 12,
    };

    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (screenState) {
          0 => [
            label('Quan Phủ', 360, 105),
            label('Phủ Đệ cấp 1', 610, 285),
            label('14', 20, 620),
            label('CT- Kem', 280, 620),
            label('Thương Viện', 245, 1420),
            label('Thư Viện', 390, 1420),
            label('Quan Viện', 525, 1420),
          ],
          1 => [
            label('Quan Viện', 360, 105),
            label('Quan Viện cấp 3', 610, 285),
            label('287', 25, 420),
            label('CT- Kem', 450, 420),
            label('288', 25, 620),
            label('CT- Kem', 450, 620),
            label('289', 25, 820),
            label('CT- Kem', 280, 820),
          ],
          2 => [
            label('Quan Phủ', 360, 105),
            label('Thương Viện', 245, 1420),
            label('Thư Viện', 390, 1420),
            label('Quan Viện', 525, 1420),
          ],
          _ => [
            label('Thư Viện', 360, 105),
            label('Thư Viện cấp 2', 610, 285),
          ],
        };
      }
      if (call.method == 'gameGesture') {
        final x = (call.arguments['x'] as num).toDouble();
        final y = (call.arguments['y'] as num).toDouble();
        final endY = (call.arguments['endY'] as num?)?.toDouble();
        if (endY == null) {
          if (y > 1300 && x > 480) {
            screenState = 1;
          } else if (y < 200) {
            screenState = 2;
          } else if (y > 1300) {
            screenState = 3;
          }
        }
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final result = await GameEngine().findQuanPhuSeatLocation('CT- Kem');
    expect(result, contains('Phủ 14.2'));
    expect(result, contains('Quan dòng 287 đến 289'));
  });

  test('findQuanPhuSeatLocation jumps into Quan Viện cấp 3 dropdown and joins wrapped names', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var dropdownOpen = false;
    var tier3Selected = false;
    Map<String, Object> label(String text, int x, int y) => {
      'text': text,
      'left': x - 40,
      'right': x + 40,
      'top': y - 12,
      'bottom': y + 12,
    };

    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        if (dropdownOpen) {
          return [
            label('Quan Viện', 360, 105),
            label('Thiên Đô Điện Các', 605, 340),
            label('Quan Viện cấp 1', 605, 405),
            label('Quan Viện cấp 2', 605, 470),
            label('Quan Viện cấp 3', 605, 535),
            label('Vượt qua số tầng', 605, 650),
          ];
        }
        if (tier3Selected) {
          return [
            label('Quan Viện', 360, 105),
            label('Quan Viện cấp 3', 610, 285),
            label('287', 25, 520),
            label('Đại Vi-', 445, 512),
            label('ệt', 445, 534),
          ];
        }
        return [
          label('Quan Viện', 360, 105),
          label('Thiên Đô Điện Các', 610, 285),
        ];
      }
      if (call.method == 'gameGesture') {
        final x = (call.arguments['x'] as num).toDouble();
        final y = (call.arguments['y'] as num).toDouble();
        final endY = (call.arguments['endY'] as num?)?.toDouble();
        if (endY == null) {
          if (x > 540 && y >= 240 && y <= 320) {
            dropdownOpen = true;
          } else if (dropdownOpen && x > 500 && y >= 510 && y <= 560) {
            dropdownOpen = false;
            tier3Selected = true;
          } else if (dropdownOpen) {
            dropdownOpen = false;
          }
        }
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final result = await GameEngine().findQuanPhuSeatLocation('Đại Việt');
    expect(result, contains('Quan 287.3'));
  });

  test('runNhatKyDuongThien opens Phụ Bản -> Nhất Kỵ Đương Thiên -> Bộ Quân and challenges free attempt', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var step = 0;
    Map<String, Object> label(String text, int x, int y) => {
      'text': text,
      'left': x - 40,
      'right': x + 40,
      'top': y - 12,
      'bottom': y + 12,
    };

    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (step) {
          0 => [label('Xuất Phủ', 665, 110), label('Phủ Trạch', 160, 1550), label('Phụ Bản', 505, 1555)],
          1 => [label('Phụ Bản', 360, 105), label('Nhất Kỵ Đương Thiên', 360, 880)],
          2 => [label('Nhất Kỵ Đương Thiên', 360, 105), label('Số Môn Khách xuất chiến: 1/22', 360, 175), label('Bộ Quân', 460, 1210)],
          3 => [label('Thông tin thành trì', 360, 105), label('Bộ Quân', 360, 320), label('Khiêu chiến', 360, 1465)],
          4 => [label('Chiến thắng', 360, 620), label('Chúc mừng nhận được', 360, 740)],
          5 => [label('Nhất Kỵ Đương Thiên', 360, 105), label('Số Môn Khách xuất chiến: 0/22', 360, 175)],
          _ => [label('Xuất Phủ', 665, 110), label('Phủ Trạch', 160, 1550)],
        };
      }
      if (call.method == 'gameGesture') {
        step++;
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final res = await GameEngine().runNhatKyDuongThien(
      config: const NhatKyConfig(designatedHallLevel: 9),
      tapGameBack: () async {
        step++;
        return true;
      },
    );
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 1);
  });

  testWidgets('Task list includes Nhất kỵ đương thiên with options', (tester) async {
    SharedPreferences.setMockInitialValues({'auto_quan_mode': 'executor'});
    await tester.pumpWidget(const AutoQuanApp());
    await tester.pumpAndSettle();

    final mainScroll = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('Nhất kỵ đương thiên'),
      400,
      scrollable: mainScroll,
    );
    expect(find.text('Nhất kỵ đương thiên'), findsOneWidget);
  });

  test('loginSavedProfile ignores Đang tải Nhắc nhở tip and recognizes merged Phủ Trạch footer', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var step = 0;
    var postLoginScans = 0;
    var tappedOnLoading = false;
    Map<String, Object> label(String text, int x, int y) => {
      'text': text,
      'left': x - 60,
      'right': x + 60,
      'top': y - 14,
      'bottom': y + 14,
    };

    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        if (step == 0) {
          return [
            label('sophandoianh', 300, 720),
            label('Thời gian đăng nhập Vừa xong', 300, 755),
          ];
        }
        if (step == 1) {
          return [
            label('Đăng nhập tài khoản game', 360, 540),
            label('sophandoianh', 300, 720),
            label('Quên mật khẩu', 500, 910),
            label('Đăng nhập', 360, 1050),
          ];
        }
        if (step == 2) {
          return [
            label('VNM-S552', 360, 1100),
            label('Vào Game', 360, 1200),
            label('Đổi tài khoản', 90, 1370),
          ];
        }
        postLoginScans++;
        if (postLoginScans == 1) {
          return [
            label('Đang tải', 360, 1080),
            label('Nhắc nhở: Tổng tư chất Môn Khách là sức tấn công', 360, 1170),
          ];
        }
        return [
          label('Đạo Cụ', 65, 1260),
          label('Môn Khách Phủ Trạch Kinh', 190, 1580),
        ];
      }
      if (call.method == 'gameGesture') {
        if (step >= 3 && postLoginScans == 1) tappedOnLoading = true;
        step++;
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final engine = GameEngine();
    final outcome = await engine.loginSavedProfile(
      const AccountProfile(username: 'sophandoianh', server: 552),
      tapAvatar: () async => true,
      tapGameLoginButton: (_) async => true,
      tapSavedAccountsArrow: (_) async => true,
      closePlayerSettings: () async => true,
      tapGameBack: () async => true,
    );
    expect(outcome, TaskOutcome.completed);
    expect(engine.loginIssue, isNull);
    expect(tappedOnLoading, isFalse);
  });

  test('v1.0.75: dismisses generic opening Thông Báo popup without Hoạt Động Đặc Biệt', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var step = 0;
    final taps = <({double x, double y})>[];
    Map<String, Object> label(String text, int x, int y, {int w = 160}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - 12,
      'bottom': y + 12,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return step == 0
            ? [
                label('Thông Báo', 360, 380),
                label('Thông báo cập nhật phiên bản mới', 360, 520, w: 360),
                label('Xác nhận', 360, 1210, w: 140),
                label('Xuất Phủ', 665, 136, w: 100),
              ]
            : [
                label('Xuất Phủ', 665, 136, w: 100),
                label('Phủ Trạch', 220, 1560, w: 120),
              ];
      }
      if (call.method == 'gameGesture') {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        taps.add((x: (args['x'] as num).toDouble(), y: (args['y'] as num).toDouble()));
        step++;
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    var avatarTapped = false;
    await GameEngine().openAccountMenu(
      tapRecognizedAvatar: () async {
        avatarTapped = true;
        return false;
      },
    );
    expect(avatarTapped, isTrue);
    expect(taps, isNotEmpty);
    expect(taps.first.x, closeTo(360, 5));
    expect(taps.first.y, closeTo(1210, 5));
  });

  test('v1.0.75: runEstateBusiness claims individual Kinh doanh buttons when Trưng thu nhanh is absent', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var claimed = 0;
    var returned = false;
    Map<String, Object> label(String text, int x, int y) => {
      'text': text,
      'left': x - 60,
      'right': x + 60,
      'top': y - 12,
      'bottom': y + 12,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        if (returned) {
          return [label('Xuất Phủ', 665, 136), label('Phủ Trạch', 220, 1560)];
        }
        return [
          label('Kinh doanh tư sản', 360, 90),
          label(claimed >= 1 ? 'Hồi phục' : 'Kinh doanh', 575, 480),
          label(claimed >= 2 ? 'Hồi phục' : 'Kinh doanh', 575, 840),
          label(claimed >= 3 ? 'Hồi phục' : 'Kinh doanh', 575, 1200),
        ];
      }
      if (call.method == 'gameGesture') {
        claimed++;
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final res = await GameEngine().runEstateBusiness(
      openEstateBusiness: () async => true,
      tapGameBack: () async {
        returned = true;
        return true;
      },
    );
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 3);
  });

  test('v1.0.75: runGovernmentAffairs picks bottom choice even when floating Chính tích +16 toast overlaps', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var remaining = 2;
    var returned = false;
    final taps = <double>[];
    Map<String, Object> label(String text, int x, int y) => {
      'text': text,
      'left': x - 60,
      'right': x + 60,
      'top': y - 12,
      'bottom': y + 12,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        if (returned) {
          return [label('Xuất Phủ', 665, 136), label('Phủ Trạch', 220, 1560)];
        }
        if (remaining == 0) {
          return [
            label('Xử lý chính vụ', 360, 90),
            label('Chưa có chính vụ cần xử lý', 360, 1250),
          ];
        }
        return [
          label('Xử lý chính vụ', 360, 90),
          label('Sự kiện Chính Vụ $remaining/18', 360, 1200),
          label('Chính tích +16', 360, 1405),
          label('Chính Tích+16', 360, 1545),
        ];
      }
      if (call.method == 'gameGesture') {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        taps.add((args['y'] as num).toDouble());
        remaining--;
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final res = await GameEngine().runGovernmentAffairs(
      openGovernmentAffairs: () async => true,
      tapGameBack: () async {
        returned = true;
        return true;
      },
    );
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 2);
    expect(taps, everyElement(closeTo(1545, 2)));
  });

  test('v1.0.75: collectDailyMail skips Đã xem rows and claims more than 3 unread mails', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var state = 'estate';
    var unread = 5;
    Map<String, Object> label(String text, int x, int y) => {
      'text': text,
      'left': x - 60,
      'right': x + 60,
      'top': y - 12,
      'bottom': y + 12,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        if (state == 'estate') {
          return [
            label('Xuất Phủ', 665, 136),
            label('Phủ Trạch', 220, 1560),
            label('Hòm Thư', 60, 1180),
          ];
        }
        if (state == 'detail') {
          return [
            label('Nội dung thư', 360, 405),
            label('Nhận', 360, 1215),
          ];
        }
        return [
          label('Thư tín', 360, 405),
          label('Thư hiện tại: $unread/10', 360, 465),
          label('[Thông báo] Đã cũ', 380, 560),
          label('Đã xem', 590, 580),
          for (var i = 0; i < unread; i++)
            label('[Thông báo toàn Server] Quà #${i + 1}', 380, 720 + i * 140),
        ];
      }
      if (call.method == 'gameGesture') {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        final y = (args['y'] as num).toDouble();
        if (state == 'estate') {
          state = 'list';
        } else if (state == 'list') {
          if (y < 430) {
            state = 'estate';
          } else {
            state = 'detail';
          }
        } else if (state == 'detail') {
          if (y > 1100) {
            unread--;
            state = 'list';
          } else {
            state = 'list';
          }
        }
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final res = await GameEngine().collectDailyMail(
      tapGameBack: () async {
        state = 'estate';
        return true;
      },
      closeDialog: () async {
        state = state == 'detail' ? 'list' : 'estate';
        return true;
      },
    );
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 5);
    expect(unread, 0);
  });

  test('v1.0.75: recoverToEstate never calls systemBack when on Kinh Thành or Phụ Bản', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var inEstate = false;
    var systemBackCalled = false;
    Map<String, Object> label(String text, int x, int y) => {
      'text': text,
      'left': x - 60,
      'right': x + 60,
      'top': y - 12,
      'bottom': y + 12,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'systemBack') {
        systemBackCalled = true;
        return true;
      }
      if (call.method == 'scanGame') {
        return inEstate
            ? [label('Xuất Phủ', 665, 136), label('Phủ Trạch', 220, 1560)]
            : [
                label('Phụ Bản', 500, 1560),
                label('Phủ Trạch', 220, 1560),
                label('Kinh Thành', 320, 1560),
              ];
      }
      if (call.method == 'gameGesture') {
        inEstate = true;
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final ok = await GameEngine().recoverToEstate(
      tapGameBack: () async => false,
      closeDialog: () async => false,
    );
    expect(ok, isTrue);
    expect(systemBackCalled, isFalse);
  });

  test('v1.0.76: runLibraryStudy re-seats retainer when Chọn Môn Khách modal overlays Thư Viện header', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var state = 'library_empty';
    var returned = false;
    Map<String, Object> label(String text, int x, int y) => {
      'text': text,
      'left': x - 60,
      'right': x + 60,
      'top': y - 12,
      'bottom': y + 12,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        if (returned) {
          return [label('Xuất Phủ', 665, 136), label('Phủ Trạch', 220, 1560)];
        }
        if (state == 'library_empty') {
          return [
            label('Thư Viện', 360, 90),
            label('Hãy nhấp để phái Môn Khách đi học', 200, 560),
          ];
        }
        if (state == 'picker_overlay') {
          // Real in-game behavior: Thư Viện header remains visible behind dimmed Chọn Môn Khách modal!
          return [
            label('Thư Viện', 360, 90),
            label('Chọn Môn Khách', 360, 320),
            label('Hàn Tín', 220, 540),
            label('Phái', 560, 540),
          ];
        }
        return [
          label('Thư Viện', 360, 90),
          label('Hàn Tín', 200, 520),
          label('02:59:58', 200, 570),
        ];
      }
      if (call.method == 'gameGesture') {
        if (state == 'library_empty') {
          state = 'picker_overlay';
        } else if (state == 'picker_overlay') {
          state = 'library_studying';
        }
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final res = await GameEngine().runLibraryStudy(
      tapGameBack: () async {
        returned = true;
        return true;
      },
    );
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 1);
  });

  test('v1.0.76: runEstate retries Hoa An body coordinate when calligraphy label tap misses', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var opened = '';
    final taps = <({double x, double y})>[];
    Map<String, Object> label(String text, int x, int y) => {
      'text': text,
      'left': x - 40,
      'right': x + 40,
      'top': y - 12,
      'bottom': y + 12,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        if (opened == 'su_gia') {
          return [
            label('Xử lý chính vụ', 360, 90),
            label('Chưa có chính vụ cần xử lý', 360, 1250),
          ];
        }
        if (opened == 'hoa_an') {
          return [
            label('Kinh doanh tư sản', 360, 90),
            label('Hồi phục', 575, 480),
            label('Hồi phục', 575, 840),
            label('Hồi phục', 575, 1200),
          ];
        }
        if (opened == 'tri_ky') {
          return [
            label('Tri Kỷ', 360, 90),
            label('Đã kết giao', 140, 140),
            label('Chưa kết giao', 320, 140),
            label('Tình cảm', 500, 140),
            label('Tinh lực: 0/3', 200, 1520),
          ];
        }
        if (opened == 'hai_nhi') {
          return [
            label('Hài nhi của tôi', 360, 90),
            label('Chỗ hiện tại: 2/2', 560, 500),
            label('Hồi phục nhanh', 160, 1440),
          ];
        }
        return [
          label('Xuất Phủ', 665, 136),
          label('Hoa An', 245, 995),
          label('Phủ Trạch', 220, 1580),
        ];
      }
      if (call.method == 'gameGesture') {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        final x = (args['x'] as num).toDouble();
        final y = (args['y'] as num).toDouble();
        taps.add((x: x, y: y));
        if (x < 180) {
          opened = 'su_gia';
        } else if (x > 300 && x < 450) {
          // Only body tap (x ~ 338), NOT offset calligraphy label (x = 245), opens Hoa An!
          opened = 'hoa_an';
        } else if (x >= 450 && x < 600) {
          opened = 'tri_ky';
        } else if (x >= 600) {
          opened = 'hai_nhi';
        }
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final engine = GameEngine();
    final full = await engine.runEstate(
      tapGameBack: () async {
        opened = '';
        return true;
      },
      recordActivity: (_, _) async {},
    );
    expect(full.outcome, TaskOutcome.noFreeAttempts);
    // Verify it first tapped the label (x=245), detected Phủ Trạch didn't change, then tapped Hoa An's body (x~338)!
    expect(taps.any((t) => (t.x - 245).abs() < 5), isTrue);
    expect(taps.any((t) => t.x > 300 && t.x < 420), isTrue);
  });

  test('v1.0.77: collectDailyMail claims row directly below Đã xem and closes Thư tín via 90% X', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var state = 'estate';
    var claimed = false;
    final taps = <({double x, double y})>[];
    Map<String, Object> label(String text, int x, int y, {int w = 120}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - 12,
      'bottom': y + 12,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        if (state == 'estate') {
          return [
            label('Xuất Phủ', 665, 136, w: 100),
            label('Phủ Trạch', 220, 1560),
            label('Hòm Thư', 62, 1175),
          ];
        }
        if (state == 'detail') {
          return [
            label('Xuất Phủ', 665, 136, w: 100),
            label('Phủ Trạch', 220, 1560),
            label('Nội dung thư', 360, 408),
            label('Nhận', 360, 1215),
          ];
        }
        // Real layout: Xuất Phủ + Phủ Trạch stay visible behind dimmed Thư tín modal!
        // Row 1 Đã xem (y=635) is only 100px above Row 2 title (y=735) — must NOT hide Row 2!
        return [
          label('Xuất Phủ', 665, 136, w: 100),
          label('Phủ Trạch', 220, 1560),
          label('Thư tín', 360, 408),
          label('Thư hiện tại: ${claimed ? 0 : 1}/5', 360, 468),
          label('[Thông báo toàn Server]THÔNG BÁO C...', 400, 560, w: 320),
          label('Đã xem', 595, 635),
          label('[Thông báo toàn Server]THÔNG BÁO B...', 400, 735, w: 320),
          if (claimed) label('Đã xem', 595, 810),
        ];
      }
      if (call.method == 'gameGesture') {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        final x = (args['x'] as num).toDouble();
        final y = (args['y'] as num).toDouble();
        taps.add((x: x, y: y));
        if (state == 'estate') {
          state = 'list';
        } else if (state == 'list') {
          if (x > 600 && (y - 408).abs() < 30) {
            state = 'estate';
          } else if ((y - 735).abs() < 40) {
            state = 'detail';
          }
        } else if (state == 'detail') {
          if (y > 1100) {
            claimed = true;
            state = 'list';
          } else if (x > 600 && (y - 408).abs() < 30) {
            state = 'list';
          }
        }
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final res = await GameEngine().collectDailyMail(
      tapGameBack: () async => false,
      closeDialog: () async => false,
    );
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 1);
    expect(claimed, isTrue);
    // Verify it closed Thư tín via the real red X (~650, 408), NOT 467!
    expect(taps.last.x, greaterThan(600));
    expect(taps.last.y, closeTo(408, 10));
  });

  test('v1.0.78: tapGameLoginChoice taps OCR-matched Đăng nhập tài khoản even with Lần trước badge and no capture', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final taps = <({double x, double y})>[];
    Map<String, Object> label(String text, int x, int y) => {
      'text': text,
      'left': x - 120,
      'right': x + 120,
      'top': y - 16,
      'bottom': y + 16,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'captureGame') return null;
      if (call.method == 'gameGesture') {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        taps.add((x: (args['x'] as num).toDouble(), y: (args['y'] as num).toDouble()));
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final labels = [
      GameText.fromMap(label('Đăng nhập tài khoản', 340, 725)),
      GameText.fromMap(label('Đăng nhập Facebook', 360, 825)),
      GameText.fromMap(label('Đăng nhập Google', 360, 925)),
    ];
    final ok = await GameEngine().tapGameLoginChoice(labels);
    expect(ok, isTrue);
    expect(taps.single.x, closeTo(340, 5));
    expect(taps.single.y, closeTo(725, 5));
  });

  test('v1.0.79: loginSavedProfile matches person-icon prefix "& anhthi" and merged "Đăng ký Quên mật khẩu"', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var step = 0;
    var arrowTapped = false;
    final taps = <({double x, double y})>[];
    Map<String, Object> label(String text, int x, int y, {int w = 220}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - 16,
      'bottom': y + 16,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (step) {
          // Real Samsung A50 1080x2340 OCR: "& anhthi" already in input box + merged "Đăng ký Quên mật khẩu"!
          0 => [
            label('Đăng nhập tài khoản game', 539, 824, w: 460),
            label('& anhthi', 382, 1050, w: 180),
            label('Đăng ký Quên mật khẩu', 538, 1330, w: 480),
            label('Đăng nhập', 539, 1516, w: 220),
          ],
          1 => [
            label('VNM-S565 Đổi Server', 540, 1560, w: 360),
            label('Vào Game', 540, 1710, w: 260),
          ],
          _ => [
            label('Xuất Phủ', 990, 160, w: 140),
            label('Phủ Trạch', 270, 2240, w: 180),
          ],
        };
      }
      if (call.method == 'gameGesture') {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        taps.add((x: (args['x'] as num).toDouble(), y: (args['y'] as num).toDouble()));
        step++;
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final outcome = await GameEngine().loginSavedProfile(
      const AccountProfile(username: 'anhthi', server: 565),
      tapAvatar: () async => true,
      tapGameLoginButton: (_) async => true,
      tapSavedAccountsArrow: (_) async {
        arrowTapped = true;
        return true;
      },
      tapGameBack: () async => true,
    );
    expect(outcome, TaskOutcome.completed);
    // Already-selected fast path should skip opening the saved-account dropdown completely!
    expect(arrowTapped, isFalse);
    // First tap must hit Đăng nhập (539, 1516)!
    expect(taps.first.x, closeTo(539, 5));
    expect(taps.first.y, closeTo(1516, 5));
  });

  test('v1.0.80: clipped email "& dangnga766729a" matches and Thông tin người chơi closes to Vào Game', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var step = 0;
    var backTapped = false;
    Map<String, Object> label(String text, int x, int y, {int w = 220}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - 16,
      'bottom': y + 16,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (step) {
          0 => [
            label('Đăng nhập tài khoản game', 537, 822, w: 460),
            label('& dangnga766729a', 502, 1054, w: 320),
            label('Đăng ký Quên mật khẩu', 535, 1331, w: 480),
            label('Đăng nhập', 536, 1514, w: 220),
          ],
          1 => [
            label('Thông tin người chơi', 542, 154, w: 340),
            label('Trung Đế', 240, 290, w: 180),
            label('S557', 285, 1363, w: 120),
          ],
          2 => [
            label('VNM-S557', 537, 1612, w: 220),
            label('Đâ Sever', 800, 1610, w: 180),
            label('Vào Game', 540, 1754, w: 260),
          ],
          _ => [
            label('Xuất Phủ', 990, 160, w: 140),
            label('Phủ Trạch', 270, 2240, w: 180),
          ],
        };
      }
      if (call.method == 'gameGesture') {
        step++;
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final outcome = await GameEngine().loginSavedProfile(
      const AccountProfile(username: 'dangnga766729@gmail.com', server: 557),
      tapAvatar: () async => true,
      tapGameLoginButton: (_) async => true,
      tapSavedAccountsArrow: (_) async => true,
      tapGameBack: () async {
        backTapped = true;
        step = 2;
        return true;
      },
    );
    expect(outcome, TaskOutcome.completed);
    expect(backTapped, isTrue);
  });

  test('v1.0.80: collectDailyMail ignores "nhân" in "[Thư cá nhân]" / "Đại Nhân" and closes cleanly', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var stage = 0; // 0: estate, 1: mail list, 2: mail detail (text-only), 3: mail list, 4: estate
    final taps = <({double x, double y})>[];
    Map<String, Object> label(String text, int x, int y, {int w = 240}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - 16,
      'bottom': y + 16,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (stage) {
          0 || 4 => [
            label('Xuất Phủ', 990, 200, w: 140),
            label('Phủ Trạch', 270, 2280, w: 180),
            label('Hòm Thư', 90, 1725, w: 120),
          ],
          1 || 3 => [
            label('Xuất Phủ', 990, 200, w: 140),
            label('Thư tín', 540, 577, w: 220),
            label('Thư hiện tại: 1/7', 537, 667, w: 280),
            label('[Thư cá nhân]Tước đoạt bổng lộc', 530, 797, w: 500),
          ],
          _ => [
            label('Xuất Phủ', 990, 200, w: 140),
            label('Nội dung thư', 539, 579, w: 260),
            label('[Thư cá nhân]Tước đoạt bổng lộc', 373, 733, w: 500),
            label('Đại Nhân chưa tham gia nhiệm vụ Quốc Gia', 543, 840, w: 600),
          ],
        };
      }
      if (call.method == 'gameGesture') {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        final x = (args['x'] as num).toDouble();
        final y = (args['y'] as num).toDouble();
        taps.add((x: x, y: y));
        if (stage == 0) {
          stage = 1;
        } else if (stage == 1 && (y - 797).abs() < 40) {
          stage = 2;
        } else if (stage == 2 && x > 900 && (y - 579).abs() < 40) {
          stage = 3;
        } else if (stage == 3 && x > 900 && (y - 577).abs() < 40) {
          stage = 4;
        }
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final result = await GameEngine().collectDailyMail(
      tapGameBack: () async => false,
      closeDialog: () async => false,
    );
    expect(result.outcome, TaskOutcome.noFreeAttempts);
    expect(taps.length, 4); // open mail -> open row -> close detail X -> close list X
  });

  test('v1.0.80: recoverToEstate dismisses Chi tiết hoạt động modal blocking Thoát', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var stage = 0; // 0: Chi tiết hoạt động over Trận Chí Tôn, 1: Trận Chí Tôn, 2: Estate
    Map<String, Object> label(String text, int x, int y, {int w = 240}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - 16,
      'bottom': y + 16,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (stage) {
          0 => [
            label('Thoát', 957, 165, w: 140),
            label('Chủ đề HĐ: Giải Đấu Chí Tôn', 291, 522, w: 460),
            label('Thưởng cá nhân Thưởng server', 296, 855, w: 460),
          ],
          1 => [
            label('Trận Chí Tôn', 540, 165, w: 260),
            label('Thoát', 957, 165, w: 140),
          ],
          _ => [
            label('Xuất Phủ', 990, 200, w: 140),
            label('Phủ Trạch', 270, 2280, w: 180),
          ],
        };
      }
      if (call.method == 'gameGesture') {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        final x = (args['x'] as num).toDouble();
        final y = (args['y'] as num).toDouble();
        if (stage == 0 && x > 600 && y > 300 && y < 500) {
          stage = 1;
        } else if (stage == 1 && (x - 957).abs() < 40 && (y - 165).abs() < 40) {
          stage = 2;
        }
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final recovered = await GameEngine().recoverToEstate(
      tapGameBack: () async => false,
      closeDialog: () async => false,
    );
    expect(recovered, isTrue);
    expect(stage, 2);
  });

  test('v1.0.81: runEstate skips left-rail Tiểu Sư Gia "Sư Gia" line and taps real Sư Gia NPC', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var openedAffairs = false;
    final taps = <({double x, double y})>[];
    Map<String, Object> label(String text, int x, int y, {int w = 180}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - 16,
      'bottom': y + 16,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        if (openedAffairs) {
          return [
            label('Xử lý chính vụ', 540, 158),
            label('Chưa có chính vụ cần xử lý', 540, 1229, w: 420),
          ];
        }
        return [
          label('Xuất Phủ', 990, 200, w: 140),
          label('Môn Khách', 90, 2280, w: 140),
          label('Phủ Trạch', 270, 2280, w: 140),
          label('Kinh Thành', 450, 2280, w: 140),
          label('Có chính vụ đợi đại', 153, 1162, w: 220),
          label('Tiếugia', 130, 1530, w: 110),
          label('Sư Gia', 80, 1559, w: 110),
          label('Hòm Thư', 80, 1725, w: 110),
        ];
      }
      if (call.method == 'gameGesture') {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        final x = (args['x'] as num).toDouble();
        final y = (args['y'] as num).toDouble();
        taps.add((x: x, y: y));
        // Real Sư Gia NPC tap below speech bubble (~1258), NOT Tiểu Sư Gia (80, 1559)!
        if ((x - 153).abs() < 40 && (y - 1258).abs() < 50) {
          openedAffairs = true;
        }
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final engine = GameEngine();
    await engine.runEstate(
      recordActivity: (activity, _) async {
        if (activity == 'Chính vụ') engine.cancelled = true;
      },
      tapGameBack: () async {
        openedAffairs = false;
        return true;
      },
    );
    expect(taps.first.x, closeTo(153, 10));
    expect(taps.first.y, lessThan(1350)); // Never tapped Tiểu Sư Gia at y=1559!
  });

  test('v1.0.81: recoverToEstate dismisses expired Tiểu Sư Gia Xác nhận modal and AppUpdater compares semver', () async {
    expect(AppUpdater.isNewerVersion('1.0.82', '1.0.81'), isTrue);
    expect(AppUpdater.isNewerVersion('v1.0.82+5039', '1.0.81'), isTrue);
    expect(AppUpdater.isNewerVersion('1.0.81', '1.0.81'), isFalse);
    expect(AppUpdater.isNewerVersion('1.0.80', '1.0.81'), isFalse);
    expect(AppUpdater.isNewerVersion('1.1.0', '1.0.99'), isTrue);

    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var stage = 0; // 0: expired card Xác nhận modal, 1: Tiểu Sư Gia screen, 2: Estate
    Map<String, Object> label(String text, int x, int y, {int w = 220}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - 16,
      'bottom': y + 16,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (stage) {
          0 => [
            label('Têu Su Ga', 539, 163),
            label('Tự động lĩnh thưởng của thẻ Tháng/Quý/Năm đã hết hạn', 536, 1144, w: 680),
            label('Xác nhận', 540, 1360, w: 180),
          ],
          1 => [
            label('Têu Su Ga', 539, 163),
            label('Quy Tắc', 168, 174),
          ],
          _ => [
            label('Xuất Phủ', 990, 200, w: 140),
            label('Phủ Trạch', 270, 2280, w: 180),
          ],
        };
      }
      if (call.method == 'gameGesture') {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        final y = (args['y'] as num).toDouble();
        if (stage == 0 && (y - 1360).abs() < 40) {
          stage = 1;
        }
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final ok = await GameEngine().recoverToEstate(
      tapGameBack: () async {
        if (stage == 1) {
          stage = 2;
          return true;
        }
        return false;
      },
      closeDialog: () async => false,
    );
    expect(ok, isTrue);
    expect(stage, 2);
  });

  test('v1.0.82: runWelfareClaim skips Row-2 Phúc Lợi Quảng Cáo and recoverToEstate dismisses Thưởng Xem Quảng Cáo', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var stage = 0; // 0: Thưởng Xem Quảng Cáo overlay over Phủ Trạch, 1: clean Phủ Trạch, 2: Hoạt Động Phúc Lợi
    final taps = <({double x, double y})>[];
    Map<String, Object> label(String text, int x, int y, {int w = 160}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - 16,
      'bottom': y + 16,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (stage) {
          0 => [
            label('Xuất Phủ', 990, 200, w: 140),
            label('Thưởng Xem Quảng Cáo', 540, 895, w: 460),
            label('Xem quảng cáo', 540, 1450, w: 240),
            label('Phủ Trạch', 270, 2314, w: 180),
          ],
          1 => [
            label('Xuất Phủ', 990, 200, w: 140),
            label('Hoat Động', 544, 548, w: 150),
            label('Phúe Lợi', 545, 578, w: 140),
            label('Phúc Lợi', 528, 716, w: 140),
            label('QuÊng Cáo', 539, 754, w: 150),
            label('Phủ Trạch', 270, 2314, w: 180),
          ],
          2 => [
            label('Hoạt Động Phúc Lợi', 540, 165, w: 420),
            label('Nhận', 820, 720, w: 120),
          ],
          _ => [
            label('Hoạt Động Phúc Lợi', 540, 165, w: 420),
            label('Đã nhận', 820, 720, w: 140),
          ],
        };
      }
      if (call.method == 'gameGesture') {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        final x = (args['x'] as num).toDouble();
        final y = (args['y'] as num).toDouble();
        taps.add((x: x, y: y));
        if (stage == 0 && x > 800 && (y - 895).abs() < 60) {
          stage = 1;
        } else if (stage == 1 && y < 620 && (x - 545).abs() < 60) {
          stage = 2;
        } else if (stage == 2 && (x - 820).abs() < 80) {
          stage = 3;
        }
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final engine = GameEngine();
    final recovered = await engine.recoverToEstate(
      tapGameBack: () async => false,
      closeDialog: () async => false,
    );
    expect(recovered, isTrue);
    expect(stage, 1);

    final res = await engine.runWelfareClaim(
      tapGameBack: () async {
        stage = 1;
        return true;
      },
    );
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 1);
    expect(taps.any((p) => p.y > 680 && p.y < 780 && (p.x - 530).abs() < 60), isFalse);
  });

  test('v1.0.82: craftFreeEquipment handles "Chế tạo 1 ân" + "Miến phí hôm nay: 3/1"', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var freeLeft = 3;
    var inBinhKho = false;
    Map<String, Object> label(String text, int x, int y, {int w = 220}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - 16,
      'bottom': y + 16,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        if (!inBinhKho) {
          return [
            label('Về Phủ', 1009, 201, w: 120),
            label('Biuk Klo', 919, 1568, w: 160),
            label('Kinh Thành', 385, 2314, w: 180),
          ];
        }
        return [
          label('Binh Khổ', 538, 162, w: 220),
          label('Chế tạo 1 ân', 478, 2146, w: 220),
          label('Miến phí hôm nay: $freeLeft/1', 472, 2254, w: 320),
          label('Chế tạo 10 lân', 867, 2144, w: 240),
          label('97/10', 865, 2256, w: 120),
        ];
      }
      if (call.method == 'gameGesture') {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        final x = (args['x'] as num).toDouble();
        final y = (args['y'] as num).toDouble();
        if (!inBinhKho && (x - 919).abs() < 120 && (y - 1568).abs() < 120) {
          inBinhKho = true;
        } else if (inBinhKho && (x - 478).abs() < 120 && (y - 2146).abs() < 80) {
          freeLeft--;
        }
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final engine = GameEngine()..stayInCity = true;
    final res = await engine.craftFreeEquipment(
      limit: 3,
      tapGameBack: () async {
        inBinhKho = false;
        return true;
      },
    );
    expect(res.confirmedAttempts, 3);
    expect(freeLeft, 0);
  });

  test('v1.0.82: runLibraryStudy taps Thư Viện on Kinh Thành map instead of treating map as Thư Viện', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var inLibrary = false;
    var claimed = false;
    var tappedLibraryPlaque = false;
    Map<String, Object> label(String text, int x, int y, {int w = 200}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - 16,
      'bottom': y + 16,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        if (!inLibrary) {
          return [
            label('Về Phủ', 1009, 201, w: 120),
            label('Thu Viện', 551, 1209, w: 180),
            label('Kinh Thành', 385, 2314, w: 180),
          ];
        }
        return [
          label('Thư Viện', 540, 165, w: 220),
          if (!claimed) label('Hoàn thành', 540, 1400, w: 220),
          if (claimed) label('02:59:59', 540, 1400, w: 160),
        ];
      }
      if (call.method == 'gameGesture') {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        final x = (args['x'] as num).toDouble();
        final y = (args['y'] as num).toDouble();
        if (!inLibrary && (x - 551).abs() < 120 && (y - 1209).abs() < 120) {
          tappedLibraryPlaque = true;
          inLibrary = true;
        } else if (inLibrary && !claimed && (y - 1400).abs() < 80) {
          claimed = true;
        }
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final engine = GameEngine()..stayInCity = true;
    final res = await engine.runLibraryStudy(
      tapGameBack: () async {
        inLibrary = false;
        return true;
      },
    );
    expect(tappedLibraryPlaque, isTrue);
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 1);
  });

  test('v1.0.82: runGovernmentAffairs matches "Chính Tíh +16" and A50 Kinh Thành OCR aliases match', () async {
    final engine = GameEngine();
    expect(engine.matchesText('Kgûu Hiệu', 'Ngân Hiệu'), isTrue);
    expect(engine.matchesText('Mgan Hiệu', 'Ngân Hiệu'), isTrue);
    expect(engine.matchesText('Pien NMink', 'Liên Minh'), isTrue);
    expect(engine.matchesText('HoangOung', 'Hoàng Cung'), isTrue);
    expect(engine.matchesText('Biuk Klo', 'Binh Khố'), isTrue);
    expect(engine.matchesText('Buk Kuo', 'Binh Khố'), isTrue);
    expect(engine.matchesText('Nha Mow', 'Nha Môn'), isTrue);
    expect(engine.matchesText('Igân Hiệu', 'Ngân Hiệu'), isTrue);
    expect(engine.matchesText('2Pien Nlink', 'Liên Minh'), isTrue);
    expect(engine.matchesText('EXép Haug', 'Xếp Hạng'), isTrue);
    expect(engine.matchesText('Thio Phạt', 'Thảo Phạt'), isTrue);
    expect(engine.matchesText('Thong Thcomg', 'Thông Thương'), isTrue);
    expect(engine.matchesText('Chế tạo 1 ân', 'Chế tạo 1 lần'), isTrue);

    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var remaining = 1;
    var inAffairs = true;
    Map<String, Object> label(String text, int x, int y, {int w = 260}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - 16,
      'bottom': y + 16,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        if (!inAffairs) {
          return [
            label('Xuất Phủ', 990, 200, w: 140),
            label('Phủ Trạch', 270, 2314, w: 180),
          ];
        }
        return [
          label('Xử lý chính vụ', 540, 165),
          if (remaining > 0) ...[
            label('Sự kiện chính vụ: 1/18', 540, 420),
            label('Chính Tíh +16', 540, 1640),
          ] else
            label('Chưa có chính vụ cần xử lý', 540, 900),
        ];
      }
      if (call.method == 'gameGesture') {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        final y = (args['y'] as num).toDouble();
        if (inAffairs && (y - 1640).abs() < 60) {
          remaining = 0;
        }
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final res = await engine.runGovernmentAffairs(
      openGovernmentAffairs: () async => true,
      tapGameBack: () async {
        inAffairs = false;
        return true;
      },
    );
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 1);
  });

  test('v1.0.87: runLibraryStudy selects retainer checkboxes in Chọn môn khách when 0/6 and dispatches', () async {
    final engine = GameEngine();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var state = 'library_empty';
    var checkedBoxes = 0;
    var tappedConfirm = false;
    Map<String, Object> label(String text, int x, int y, {int w = 240}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - 16,
      'bottom': y + 16,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        if (state == 'city') {
          return [
            label('Về Phủ', 990, 200, w: 140),
            label('Kinh Thành', 270, 2316, w: 180),
          ];
        }
        if (state == 'estate') {
          return [
            label('Xuất Phủ', 990, 200, w: 140),
            label('Phủ Trạch', 270, 2316, w: 180),
          ];
        }
        if (state == 'modal') {
          return [
            label('Thư Viện', 540, 162, w: 160),
            label('Chỗ hiện tại: 0/6', 205, 256, w: 220),
            label('Chọn môn khách', 538, 437, w: 280),
            label('Chỗ đã phái: $checkedBoxes/2', 820, 603, w: 240),
            label('Hoa Mộc Lan', 398, 713),
            label('EXP kỹ năng: 13390', 443, 822),
            label('Kim Trọng', 380, 1017),
            label('EXP kỹ năng: 11927', 442, 1124),
            label('Xác định phái', 297, 1996, w: 220),
            label('Hủy', 783, 1996, w: 180),
          ];
        }
        if (state == 'library_studying') {
          return [
            label('Thư Viện', 540, 162, w: 160),
            label('Chỗ hiện tại: 2/2', 205, 256, w: 220),
            label('02:59:58', 299, 833, w: 140),
            label('02:59:58', 832, 833, w: 140),
          ];
        }
        return [
          label('Thư Viện', 540, 162, w: 160),
          label('Chỗ hiện tại: 0/2', 205, 256, w: 220),
          label('Học tập nhanh', 934, 505, w: 180),
          label('Hãy nhấp để phái Môn Khách đi học', 299, 833, w: 320),
          label('Hãy nhấp để phái Môn Khách đi học', 832, 833, w: 320),
        ];
      }
      if (call.method == 'gameGesture') {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        final x = (args['x'] as num).toDouble();
        final y = (args['y'] as num).toDouble();
        if (state == 'library_empty' && x > 850 && (y - 505).abs() < 40) {
          state = 'modal';
        } else if (state == 'modal') {
          if (x > 850 && ((y - 822).abs() < 40 || (y - 1124).abs() < 40)) {
            checkedBoxes++;
          } else if (x < 450 && y > 1900 && checkedBoxes > 0) {
            tappedConfirm = true;
            state = 'library_studying';
          }
        } else if (state == 'city' && x > 900 && y < 300) {
          state = 'estate';
        }
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final res = await engine.runLibraryStudy(
      tapGameBack: () async {
        state = 'city';
        return true;
      },
    );
    expect(checkedBoxes, 2);
    expect(tappedConfirm, isTrue);
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 1);
  });

  test('v1.0.87: recoverToEstate exits Chọn môn khách via Hủy fallback instead of tapping top-right empty border', () async {
    final engine = GameEngine();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var state = 'modal';
    final taps = <({double x, double y})>[];
    Map<String, Object> label(String text, int x, int y, {int w = 240}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - 16,
      'bottom': y + 16,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        if (state == 'modal') {
          // Simulate dim A50 frame where bottom "Hủy" text wasn't OCR'd at all!
          return [
            label('Thư Viện', 540, 163, w: 160),
            label('Chọn môn khách', 538, 437, w: 280),
            label('Hoa Mộc Lan', 398, 713),
            label('EXP kỹ năng: 13390', 443, 822),
            label('Ngụy Trung Hiền', 428, 1319),
            label('Cao Trường Cung', 420, 1625),
            label('Level kỹ năng: Biện Tài Lv167', 508, 1850),
          ];
        }
        if (state == 'library') {
          return [
            label('Thư Viện', 540, 163, w: 160),
            label('Chỗ hiện tại: 0/6', 205, 256, w: 220),
          ];
        }
        if (state == 'city') {
          return [
            label('Về Phủ', 990, 200, w: 140),
            label('Kinh Thành', 270, 2316, w: 180),
          ];
        }
        return [
          label('Xuất Phủ', 990, 200, w: 140),
          label('Phủ Trạch', 270, 2316, w: 180),
        ];
      }
      if (call.method == 'gameGesture') {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        final x = (args['x'] as num).toDouble();
        final y = (args['y'] as num).toDouble();
        taps.add((x: x, y: y));
        if (state == 'modal' && x > 650 && y > 1500) {
          state = 'library';
        } else if (state == 'city' && x > 900 && y < 300) {
          state = 'estate';
        }
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final ok = await engine.recoverToEstate(
      tapGameBack: () async {
        if (state == 'library') state = 'city';
        return true;
      },
      closeDialog: () async => false,
    );
    expect(ok, isTrue);
    expect(taps.first.y, greaterThan(1900));
  });

  test('v1.0.88: Thông Thương confirms when single-digit slider value is omitted by OCR', () async {
    final engine = GameEngine();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var stage = 'map';
    Map<String, Object> label(String text, int x, int y, {int w = 220}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - 16,
      'bottom': y + 16,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        if (stage == 'city') {
          return [
            label('Về Phủ', 990, 200, w: 140),
            label('Kinh Thành', 270, 2316, w: 180),
            label('Thông Thương', 224, 1164, w: 180),
          ];
        }
        if (stage == 'estate') {
          return [
            label('Xuất Phủ', 990, 200, w: 140),
            label('Phủ Trạch', 270, 2316, w: 180),
          ];
        }
        if (stage == 'modal') {
          // Exact A50 scan where digit "1" is not OCR'd between prompt and cost.
          return [
            label('Quy Tắc', 142, 166, w: 120),
            label('Thông Thương nhanh', 540, 887, w: 300),
            label('Hãy chọn cứ điểm muốn đẩy tới:', 363, 1090, w: 420),
            label('Tiêu hao Ngân lượng: 780000 /13.876b', 548, 1321, w: 440),
            label('Thông Thương', 539, 1529, w: 220),
            label('1.Triều Tiên', 555, 1671, w: 200),
            label('Thoát', 954, 166, w: 120),
          ];
        }
        if (stage == 'reward') {
          return [
            label('Thông thương thành công 1 quốc gia', 540, 1100, w: 460),
          ];
        }
        if (stage == 'map_after') {
          return [
            label('Quy Tắc', 142, 166, w: 120),
            label('2.Lưu Cầu', 555, 1671, w: 200),
            label('Thoát', 954, 166, w: 120),
          ];
        }
        return [
          label('Quy Tắc', 142, 166, w: 120),
          label('Thông', 93, 2209, w: 100),
          label('Thương', 95, 2249, w: 110),
          label('nhanh', 94, 2278, w: 100),
          label('1.Triều Tiên', 555, 1671, w: 200),
          label('Thoát', 954, 166, w: 120),
        ];
      }
      if (call.method == 'gameGesture') {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        final x = (args['x'] as num).toDouble();
        final y = (args['y'] as num).toDouble();
        if (stage == 'map' && x < 200 && y > 2150) {
          stage = 'modal';
        } else if (stage == 'modal' && (x - 539).abs() < 80 && (y - 1529).abs() < 50) {
          stage = 'reward';
        } else if (stage == 'reward') {
          stage = 'map_after';
        } else if (stage == 'map_after' && x > 900 && y < 220) {
          stage = 'city';
        } else if (stage == 'city' && x > 900 && y < 250) {
          stage = 'estate';
        }
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    // Start from city so _openCityTask enters map immediately.
    stage = 'city';
    // When tapping Thông Thương in city, enter map.
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        if (stage == 'city') {
          return [
            label('Về Phủ', 990, 200, w: 140),
            label('Kinh Thành', 270, 2316, w: 180),
            label('Thông Thương', 224, 1164, w: 180),
          ];
        }
        if (stage == 'estate') {
          return [
            label('Xuất Phủ', 990, 200, w: 140),
            label('Phủ Trạch', 270, 2316, w: 180),
          ];
        }
        if (stage == 'modal') {
          return [
            label('Quy Tắc', 142, 166, w: 120),
            label('Thông Thương nhanh', 540, 887, w: 300),
            label('Hãy chọn cứ điểm muốn đẩy tới:', 363, 1090, w: 420),
            label('Tiêu hao Ngân lượng: 780000 /13.876b', 548, 1321, w: 440),
            label('Thông Thương', 539, 1529, w: 220),
            label('1.Triều Tiên', 555, 1671, w: 200),
            label('Thoát', 954, 166, w: 120),
          ];
        }
        if (stage == 'reward') {
          return [label('Thông thương thành công 1 quốc gia', 540, 1100, w: 460)];
        }
        if (stage == 'map_after') {
          return [
            label('Quy Tắc', 142, 166, w: 120),
            label('2.Lưu Cầu', 555, 1671, w: 200),
            label('Thoát', 954, 166, w: 120),
          ];
        }
        return [
          label('Quy Tắc', 142, 166, w: 120),
          label('Thông', 93, 2209, w: 100),
          label('Thương', 95, 2249, w: 110),
          label('nhanh', 94, 2278, w: 100),
          label('1.Triều Tiên', 555, 1671, w: 200),
          label('Thoát', 954, 166, w: 120),
        ];
      }
      if (call.method == 'gameGesture') {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        final x = (args['x'] as num).toDouble();
        final y = (args['y'] as num).toDouble();
        if (stage == 'city' && x < 400 && y > 1000) {
          stage = 'map';
        } else if (stage == 'map' && x < 200 && y > 2150) {
          stage = 'modal';
        } else if (stage == 'modal' && (x - 539).abs() < 80 && (y - 1529).abs() < 50) {
          stage = 'reward';
        } else if (stage == 'reward') {
          stage = 'map_after';
        } else if (stage == 'map_after' && x > 900 && y < 220) {
          stage = 'city';
        } else if (stage == 'city' && x > 900 && y < 250) {
          stage = 'estate';
        }
        return true;
      }
      return true;
    });

    final res = await engine.runQuickResourceTask(
      task: 'Thông thương',
      limit: 1,
      tapGameBack: () async {
        stage = 'city';
        return true;
      },
    );
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 1);
  });

  test('v1.0.88: Ngân Hiệu dismisses tutorial, taps Phái Nhanh and Tiếp Đãi, and new A50 aliases match', () async {
    final engine = GameEngine();
    expect(engine.matchesText('Nhà Pao', 'Nhà Lao'), isTrue);
    expect(engine.matchesText('WXép Hawg', 'Xếp Hạng'), isTrue);
    expect(engine.matchesText('Thm Hfo', 'Thăm Hỏi'), isTrue);
    expect(engine.matchesText('SPien NMink', 'Liên Minh'), isTrue);
    expect(engine.matchesText('VKgân Hiệu', 'Ngân Hiệu'), isTrue);

    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var stage = 'city';
    var seated = false;
    var servesLeft = 2;
    Map<String, Object> label(String text, int x, int y, {int w = 220}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - 16,
      'bottom': y + 16,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        if (stage == 'city') {
          return [
            label('Về Phủ', 990, 200, w: 140),
            label('Kinh Thành', 270, 2316, w: 180),
            label('VKgân Hiệu', 441, 1677, w: 180),
          ];
        }
        if (stage == 'estate') {
          return [
            label('Xuất Phủ', 990, 200, w: 140),
            label('Phủ Trạch', 270, 2316, w: 180),
          ];
        }
        if (stage == 'tutorial') {
          return [
            label('Ngân Hiệu', 539, 165, w: 180),
            label('Chỗ sẽ dựa vào tổng độ thân mật của đại nhân', 530, 1390, w: 700),
            label('Nhấn để phái', 323, 1740, w: 180),
            label('Tiếp Đãi', 856, 1929, w: 160),
          ];
        }
        return [
          label('Ngân Hiệu', 539, 165, w: 180),
          label('Mở Rộng', 538, 1394, w: 160),
          label('Tiêu hao', 669, 1376, w: 140),
          label('1000 để mở rộng', 915, 1374, w: 220),
          if (!seated) label('Nhấn để phái', 323, 1740, w: 180),
          label('Phái Nhanh Đổi Thu Nhập', 238, 2052, w: 360),
          label('Mỗi lần tiếp đãi: Thu nhập x${seated ? 120 : 0}', 456, 2222, w: 420),
          label('Tiểp Đải', 854, 1926, w: 160),
          label('Số lần tiếp đãi: $servesLeft/12', 793, 1988, w: 280),
        ];
      }
      if (call.method == 'gameGesture') {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        final x = (args['x'] as num).toDouble();
        final y = (args['y'] as num).toDouble();
        if (stage == 'city' && x > 300 && y > 1500) {
          stage = 'tutorial';
        } else if (stage == 'tutorial') {
          stage = 'bank';
        } else if (stage == 'bank') {
          if (x < 220 && (y - 2052).abs() < 40) {
            seated = true;
          } else if (x > 750 && (y - 1926).abs() < 40 && servesLeft > 0) {
            servesLeft--;
          }
        } else if (stage == 'city' && x > 900 && y < 250) {
          stage = 'estate';
        }
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final res = await engine.runBankExchange(
      tapGameBack: () async {
        stage = 'city';
        return true;
      },
    );
    expect(seated, isTrue);
    expect(servesLeft, 0);
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 3);
  });

  test('v1.0.89: BXH Bái nhanh clears 3-card worship cutscene and Ngân Hiệu ignores background Tiêu hao wall text', () async {
    final engine = GameEngine();
    expect(engine.matchesText('Bik Kko', 'Binh Khố'), isTrue);
    expect(engine.matchesText('NlkaPao', 'Nhà Lao'), isTrue);
    expect(engine.matchesText('Tâo Pat', 'Thảo Phạt'), isTrue);
    expect(engine.matchesText('Nha Mo', 'Nha Môn'), isTrue);

    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var stage = 'bxh_server';
    var cutsceneStep = 0;
    Map<String, Object> label(String text, int x, int y, {int w = 220}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - 16,
      'bottom': y + 16,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        if (stage == 'city') {
          return [
            label('Về Phủ', 990, 200, w: 140),
            label('Kinh Thành', 270, 2316, w: 180),
            label('Xếp Hạng', 664, 1907, w: 180),
          ];
        }
        if (stage == 'estate') {
          return [
            label('Xuất Phủ', 990, 200, w: 140),
            label('Phủ Trạch', 270, 2316, w: 180),
          ];
        }
        if (stage == 'bxh_server') {
          return [
            label('BXH Server', 539, 170, w: 200),
            label('Tên người chơi', 356, 1072, w: 200),
            label('Bảng Thế Lực', 112, 265, w: 180),
            label('Bái nhanh', 882, 2265, w: 180),
          ];
        }
        if (stage == 'cutscene') {
          final titles = ['Bảng Thế Lực-46', 'Bảng Ải-44', 'Bảng Thân Mật-95'];
          return [
            label('Ngài và ta là quan triều đình, nhưng vẫn phải đồng tâm hiệp lực', 748, 470, w: 420),
            label(titles[cutsceneStep.clamp(0, 2)], 539, 1513, w: 260),
            label('S565', 537, 1637, w: 120),
            label('+20', 939, 562, w: 80),
          ];
        }
        return [
          label('BXH Server', 539, 170, w: 200),
          label('Tên người chơi', 356, 1072, w: 200),
          label('Đã bái', 882, 2265, w: 180),
        ];
      }
      if (call.method == 'gameGesture') {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        final x = (args['x'] as num).toDouble();
        final y = (args['y'] as num).toDouble();
        if (stage == 'city' && y > 1500) {
          stage = 'bxh_server';
        } else if (stage == 'bxh_server' && y > 2100) {
          stage = 'cutscene';
          cutsceneStep = 0;
        } else if (stage == 'cutscene') {
          cutsceneStep++;
          if (cutsceneStep >= 3) stage = 'bxh_done';
        } else if (stage == 'city' && x > 900 && y < 250) {
          stage = 'estate';
        }
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    stage = 'city';
    final res = await engine.collectRankingWorship(
      tapGameBack: () async {
        stage = 'city';
        return true;
      },
    );
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 1);
  });

  test('v1.0.90: recoverToEstate ignores Bát Phương Lai Tài VIP title badge inside BXH Server', () async {
    final engine = GameEngine();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var stage = 'bxh_server';
    var tappedBack = 0;
    Map<String, Object> label(String text, int x, int y, {int w = 220}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - 16,
      'bottom': y + 16,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        if (stage == 'bxh_server') {
          return [
            label('BXH Server', 539, 170, w: 200),
            label('Bảng Thế Lực', 112, 264, w: 180),
            label('Bát Phương Lai Tài', 530, 823, w: 260),
            label('Tên người chơi', 357, 1072, w: 200),
            label('Đã bái', 882, 2265, w: 180),
          ];
        }
        if (stage == 'bxh_hub') {
          return [
            label('BXH', 540, 163, w: 140),
            label('Server', 537, 898, w: 160),
            label('Liên Server', 538, 1446, w: 200),
          ];
        }
        if (stage == 'city') {
          return [
            label('Về Phủ', 990, 200, w: 140),
            label('Kinh Thành', 270, 2316, w: 180),
          ];
        }
        return [
          label('Xuất Phủ', 990, 200, w: 140),
          label('Phủ Trạch', 270, 2316, w: 180),
        ];
      }
      if (call.method == 'gameGesture') {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        final x = (args['x'] as num).toDouble();
        final y = (args['y'] as num).toDouble();
        if (stage == 'city' && x > 900 && y < 250) {
          stage = 'estate';
        }
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final ok = await engine.recoverToEstate(
      tapGameBack: () async {
        tappedBack++;
        if (stage == 'bxh_server') {
          stage = 'bxh_hub';
        } else if (stage == 'bxh_hub') {
          stage = 'city';
        }
        return true;
      },
      closeDialog: () async => false,
    );
    expect(ok, isTrue);
    expect(tappedBack, 2);
  });

  test('v1.0.91: selectSavedAccount matches "dangnga766729 @gmai.." and reverses upward when starting at bottom', () async {
    final engine = GameEngine();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var atTop = false;
    var tappedRowY = 0.0;
    Map<String, Object> label(String text, int x, int y, {int w = 360}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - 16,
      'bottom': y + 16,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        if (!atTop) {
          return [
            label('Đăng nhập tài khoản game', 539, 826),
            label('Xink.8504@gmail.com', 481, 1133),
            label('Thời gian đăng nhâp 2026', 497, 1203),
            label('Xink.8507@gmail.com', 481, 1279),
            label('Thời gian đảng nhập 2026', 497, 1352),
            label('lotiendat19@gmail.com', 494, 1427),
            label('Thời gian đăng nhập 2026', 497, 1502),
          ];
        }
        return [
          label('Đăng nhập tài khoản game', 539, 826),
          label('123xyz', 320, 1149),
          label('Thời gian đăng nhập 3 giờ', 499, 1225),
          label('dangnga766729 @gmai..', 513, 1448),
          label('Thời gian đăng nhập 12', 475, 1519),
        ];
      }
      if (call.method == 'gameGesture') {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        final y = (args['y'] as num).toDouble();
        final endY = (args['endY'] as num?)?.toDouble();
        if (endY != null && endY > y) {
          atTop = true;
        } else if (endY == null) {
          tappedRowY = y;
        }
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final ok = await engine.selectSavedAccount(
      const AccountProfile(
        username: 'dangnga766729@gmail.com',
        server: 565,
      ),
    );
    expect(ok, isTrue);
    expect(atTop, isTrue);
    expect(tappedRowY, closeTo(1448, 2));
  });

  test('v1.0.92: tapAccountFormSubmit matches "ăng nhập" on dangnga766729 form & stylized city aliases match A50 OCR', () async {
    final engine = GameEngine();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var tappedY = 0.0;
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'gameGesture') {
        tappedY = (Map<String, dynamic>.from(call.arguments as Map)['y'] as num).toDouble();
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    GameText item(String text, int x, int y, {int w = 220, int h = 36}) =>
        GameText.fromMap({
          'text': text,
          'left': x - w / 2,
          'right': x + w / 2,
          'top': y - h / 2,
          'bottom': y + h / 2,
        });
    final ok = await engine.tapAccountFormSubmit([
      item('Đắng nhập tài khoản game', 539, 826),
      item('2 dangnga766729@ v', 539, 1054),
      item('Đằng ký', 294, 1330),
      item('Quên mật khẩu', 697, 1330),
      item('ăng nhập', 562, 1516),
      item('Đăằng nhập', 541, 1755),
    ]);
    expect(ok, isTrue);
    expect(tappedY, closeTo(1516, 2));

    expect(engine.matchesText('Di, Va', 'Diễn Võ'), isTrue);
    expect(engine.matchesText('D. V', 'Diễn Võ'), isTrue);
    expect(engine.matchesText('SThám HHo', 'Thăm Hỏi'), isTrue);
    expect(engine.matchesText('Thm Hfoi', 'Thăm Hỏi'), isTrue);
    expect(engine.matchesText('Thám Hf6i', 'Thăm Hỏi'), isTrue);
    expect(engine.matchesText('Thio Phot', 'Thảo Phạt'), isTrue);
    expect(engine.matchesText('SPien lina', 'Liên Minh'), isTrue);
    expect(engine.matchesText('ILgan Hiệu', 'Ngân Hiệu'), isTrue);
    expect(engine.matchesText('Buk Kuo', 'Binh Khố'), isTrue);
    expect(engine.matchesText('Nlka MoW', 'Nha Môn'), isTrue);
  });

  test('v1.0.92: craftFreeEquipment recognizes "113/1 +" as 0 free turns immediately', () async {
    final engine = GameEngine();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var stage = 0;
    Map<String, Object> label(String text, int x, int y, {int w = 200, int h = 36}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - h ~/ 2,
      'bottom': y + h ~/ 2,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        if (stage == 0) {
          return [
            label('Về Phủ', 990, 200),
            label('Kinh Thành', 360, 2316),
            label('Binh Khố', 356, 1575),
          ];
        }
        if (stage == 1) {
          return [
            label('Binh khố', 540, 160),
            label('Chế tạo 1 lần', 478, 2146),
            label('Miễn phí hôm nay: 1/1', 478, 2250),
            label('Chế tạo 10 lần', 866, 2146),
            label('113/10', 866, 2256),
          ];
        }
        if (stage == 2) {
          return [
            label('Binh khố', 540, 160),
            label('Chế tạo 1 lần', 478, 2146),
            label('113/1 +', 506, 2253),
            label('Chế tạo 10 lần', 866, 2146),
            label('113/10', 866, 2256),
          ];
        }
        return [
          label('Về Phủ', 990, 200),
          label('Kinh Thành', 360, 2316),
        ];
      }
      if (call.method == 'gameGesture') {
        if (stage == 0) {
          stage = 1;
        } else if (stage == 1) {
          stage = 2;
        }
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));
    engine.stayInCity = true;

    final res = await engine.craftFreeEquipment(
      limit: 2,
      tapGameBack: () async {
        stage = 3;
        return true;
      },
    );
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 1);
  });

  test('v1.0.92: runResourceRoute advances turn 3->4 via cost jump when tiny digit 4 is not OCRd', () async {
    final engine = GameEngine();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var stage = 0;
    var confirmed = false;
    Map<String, Object> label(String text, int x, int y, {int w = 220, int h = 36}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - h ~/ 2,
      'bottom': y + h ~/ 2,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (stage) {
          0 => [label('Về Phủ', 990, 200), label('Kinh Thành', 360, 2316), label('Thông Thương', 430, 1160)],
          1 => [label('Quy Tắc', 140, 165), label('Thoát', 954, 166), label('1.Triều Tiên', 554, 1670), label('Thông Thương nhanh', 94, 2249)],
          2 => [
            label('Thông Thương nhanh', 540, 887),
            label('Hãy chọn cứ điểm muốn đẩy tới:', 363, 1090),
            label('3', 234, 1180, w: 30),
            label('Tiêu hao Ngân lượng: 2.6m/13.972b', 538, 1322),
            label('Thông Thương', 539, 1528),
          ],
          3 => [
            label('Thông Thương nhanh', 540, 887),
            label('Hãy chọn cứ điểm muốn đẩy tới:', 363, 1090),
            // Digit "4" intentionally omitted to simulate ML Kit missing tiny slider digit
            label('Tiêu hao Ngân lượng: 3.692m/13.972b', 542, 1322),
            label('Thông Thương', 535, 1530),
          ],
          4 => [label('Thông thương thành công 4 quốc gia', 540, 900)],
          5 => [label('Quy Tắc', 140, 165), label('Thoát', 954, 166), label('5.Nhật Bản', 554, 1670)],
          _ => [label('Về Phủ', 990, 200), label('Kinh Thành', 360, 2316)],
        };
      }
      if (call.method == 'gameGesture') {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        final y = (args['y'] as num).toDouble();
        if (stage == 3 && y > 1480 && y < 1580) confirmed = true;
        stage++;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));
    engine.stayInCity = true;

    final res = await engine.runQuickResourceTask(
      task: 'Thông thương',
      limit: 4,
      tapGameBack: () async => true,
    );
    expect(confirmed, isTrue);
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 4);
  });

  test('v1.0.92: runBankExchange dispatches confidant inside Chọn Tri Kỷ modal and then taps Tiếp Đãi', () async {
    final engine = GameEngine();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var stage = 0;
    var dispatchedInModal = false;
    var tappedServe = false;
    Map<String, Object> label(String text, int x, int y, {int w = 220, int h = 36}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - h ~/ 2,
      'bottom': y + h ~/ 2,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (stage) {
          0 => [label('Về Phủ', 990, 200), label('Kinh Thành', 360, 2316), label('Kgân Hiệu', 428, 1674)],
          1 => [
            label('Ngân Hiệu', 539, 166),
            label('Nhấn để phái', 322, 1738),
            label('Phái Nhanh Đổi Thu Nhập', 238, 2052, w: 380),
            label('Thu nhập hiện tại: 0', 394, 2161),
            label('Mỗi lần tiếp đãi: Thu nhậpx0', 456, 2222),
            label('Tiếp Đãi', 854, 1926),
            label('Số lần tiếp đãi: 12/12', 793, 1989),
          ],
          2 => [
            label('Ngân Hiệu', 539, 165),
            label('Chọn Tri Kỷ', 538, 481),
            label('Vương Thúy Kiều', 466, 707),
            label('Độ thân mật: 24133', 472, 757),
            label('Buff kinh doanh: 0%', 481, 796),
          ],
          3 => [
            label('Ngân Hiệu', 539, 166),
            label('Thu nhập hiện tại: 24.133k', 394, 2161),
            label('Mỗi lần tiếp đãi: Thu nhập x24.133k', 456, 2222),
            label('Tiếp Đãi', 854, 1926),
            label('Số lần tiếp đãi: 12/12', 793, 1989),
          ],
          4 => [
            label('Ngân Hiệu', 539, 166),
            label('Thu nhập hiện tại: 24.133k', 394, 2161),
            label('Tiếp Đãi', 854, 1926),
            label('Số lần tiếp đãi: 0/12', 793, 1989),
          ],
          _ => [label('Về Phủ', 990, 200), label('Kinh Thành', 360, 2316)],
        };
      }
      if (call.method == 'gameGesture') {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        final x = (args['x'] as num).toDouble();
        final y = (args['y'] as num).toDouble();
        if (stage == 0) {
          stage = 1;
        } else if (stage == 1) {
          stage = 2;
        } else if (stage == 2 && x > 800 && y > 700 && y < 850) {
          dispatchedInModal = true;
          stage = 3;
        } else if (stage == 3 && x > 750 && y > 1850) {
          tappedServe = true;
          stage = 4;
        }
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));
    engine.stayInCity = true;

    final res = await engine.runBankExchange(
      tapGameBack: () async {
        stage = 5;
        return true;
      },
    );
    expect(dispatchedInModal, isTrue);
    expect(tappedServe, isTrue);
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 2);
  });

  test('v1.0.93: Kinh Thành OCR variants (ThuVên, Tae Viện, Dt. V, Thao Phgt) match cleanly', () {
    final engine = GameEngine();
    expect(engine.matchesText('ThuVên', 'Thư Viện'), isTrue);
    expect(engine.matchesText('Tae Viện', 'Thư Viện'), isTrue);
    expect(engine.matchesText('Tau Vien', 'Thư Viện'), isTrue);
    expect(engine.matchesText('Thw Vien', 'Thư Viện'), isTrue);
    expect(engine.matchesText('Dt. V', 'Diễn Võ'), isTrue);
    expect(engine.matchesText('Di. V', 'Diễn Võ'), isTrue);
    expect(engine.matchesText('D. Va', 'Diễn Võ'), isTrue);
    expect(engine.matchesText('Thao Phgt', 'Thảo Phạt'), isTrue);
    expect(engine.matchesText('Theo Phgt', 'Thảo Phạt'), isTrue);
    expect(engine.matchesText('TRio Phạt', 'Thảo Phạt'), isTrue);
    expect(engine.matchesText('Tio Pot', 'Thảo Phạt'), isTrue);
  });

  test('v1.0.95: runYamen executes Truy bắt nhanh without buffs and exits cleanly on cooldown', () async {
    final engine = GameEngine();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var stage = 0;
    var tappedApprove = false;
    var tappedQuickArrest = false;
    var tappedBuffConfirm = false;
    var tappedNoBuffTopConfirm = false;
    var tappedFinish = false;
    Map<String, Object> label(String text, int x, int y, {int w = 220, int h = 36}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - h ~/ 2,
      'bottom': y + h ~/ 2,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (stage) {
          0 => [label('Về Phủ', 990, 200), label('Kinh Thành', 360, 2316), label('Nha Môn', 150, 1415)],
          1 => [
            label('Nha môn', 540, 165),
            label('BXH Tuần', 540, 400),
            label('Môn hạ Đại Nhân Lý Liên Anh tiến đến tham kiến!', 540, 1180, w: 600),
          ],
          2 => [
            label('Nha Môn', 540, 650),
            label('Bẩm Đại Nhân, có muốn truy bắt Môn Khách của M. 05?', 540, 1400, w: 700),
            label('1.Chuẩn tấu', 350, 1580),
            label('2.Bàn lại', 350, 1750),
          ],
          3 => [
            label('Truy bắt', 540, 165),
            label('Truy bắt nhanh', 925, 800),
            label('Bỏ qua chiến đấu', 800, 915),
          ],
          4 => [
            label('Truy bắt nhanh', 540, 600),
            label('Mời chọn Buff tự động mua trong chiến đấu', 540, 760, w: 600),
            label('(Mua 1 lần tiêu hao 20)', 540, 1400),
            label('Có muốn dùng Truy Bắt Nhanh', 540, 1540),
            label('Xác nhận', 310, 1810),
            label('Huỷ', 770, 1810),
          ],
          5 => [
            label('1.Chưa mua buff thuộc tính tức thời lần đầu', 540, 1100, w: 680),
            label('Có muốn tiếp tục chiến đấu', 540, 1210, w: 500),
            label('Xác nhận', 320, 1385),
            label('Hủy', 760, 1385),
            label('Xác nhận', 310, 1810),
          ],
          6 => [
            label('Chiến thắng', 540, 820),
            label('Xét Lại Luận Chiến', 320, 1385),
            label('Kết Thúc Luận Chiến', 745, 1385),
          ],
          7 => [
            label('Nha môn', 540, 165),
            label('00:59:42', 540, 1200),
          ],
          _ => [label('Về Phủ', 990, 200), label('Kinh Thành', 360, 2316)],
        };
      }
      if (call.method == 'gameGesture') {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        final y = (args['y'] as num).toDouble();
        if (stage == 0) {
          stage = 1;
        } else if (stage == 1) {
          stage = 2;
        } else if (stage == 2 && y > 1500 && y < 1650) {
          tappedApprove = true;
          stage = 3;
        } else if (stage == 3 && y > 750 && y < 860) {
          tappedQuickArrest = true;
          stage = 4;
        } else if (stage == 4 && y > 1750) {
          tappedBuffConfirm = true;
          stage = 5;
        } else if (stage == 5 && y > 1300 && y < 1450) {
          tappedNoBuffTopConfirm = true;
          stage = 6;
        } else if (stage == 6 && y > 1300 && y < 1450) {
          tappedFinish = true;
          stage = 7;
        }
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));
    engine.stayInCity = true;

    final res = await engine.runYamen(
      tapGameBack: () async {
        stage = 8;
        return true;
      },
    );
    expect(tappedApprove, isTrue);
    expect(tappedQuickArrest, isTrue);
    expect(tappedBuffConfirm, isTrue);
    expect(tappedNoBuffTopConfirm, isTrue);
    expect(tappedFinish, isTrue);
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 1);
  });

  test('v1.0.95: craftFreeEquipment crafts all stacked free turns (2/1 -> 1/1 -> 0/1) on 1080p spacing', () async {
    final engine = GameEngine();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var stage = 0;
    Map<String, Object> label(String text, int x, int y, {int w = 220, int h = 26}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - h ~/ 2,
      'bottom': y + h ~/ 2,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (stage) {
          0 => [label('Về Phủ', 990, 200), label('Kinh Thành', 360, 2316), label('Binh Khố', 520, 1550)],
          1 => [
            label('Binh Khố', 540, 165),
            label('Chế tạo 1 lần', 472, 2145, h: 26),
            label('Chế tạo 10 lần', 855, 2145, h: 26),
            // 115px below Chế tạo 1 lần (> 4 * 26 = 104px, previously missed!)
            label('Miễn phí hôm nay: 2/1', 472, 2260, w: 320, h: 30),
          ],
          2 => [
            label('Binh Khố', 540, 165),
            label('Nhận được Đồ bảo hộ', 540, 1100),
          ],
          3 => [
            label('Binh Khố', 540, 165),
            label('Chế tạo 1 lần', 472, 2145, h: 26),
            label('Chế tạo 10 lần', 855, 2145, h: 26),
            label('Miễn phí hôm nay: 1/1', 472, 2260, w: 320, h: 30),
          ],
          4 => [
            label('Binh Khố', 540, 165),
            label('Nhận được Đồ bảo hộ', 540, 1100),
          ],
          5 => [
            label('Binh Khố', 540, 165),
            label('Chế tạo 1 lần', 472, 2145, h: 26),
            label('Chế tạo 10 lần', 855, 2145, h: 26),
            label('97/1 +', 472, 2260, h: 30),
            label('97/10', 855, 2260, h: 30),
          ],
          _ => [label('Về Phủ', 990, 200), label('Kinh Thành', 360, 2316)],
        };
      }
      if (call.method == 'gameGesture') {
        stage++;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));
    engine.stayInCity = true;

    final res = await engine.craftFreeEquipment(
      limit: 3,
      tapGameBack: () async {
        stage = 6;
        return true;
      },
    );
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 2);
  });

  test('v1.0.95: runPrison tolerates OCR diacritic drops and borderline checkbox contrast', () async {
    final engine = GameEngine();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var stage = 0;
    Map<String, Object> label(String text, int x, int y, {int w = 220, int h = 36}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - h ~/ 2,
      'bottom': y + h ~/ 2,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (stage) {
          0 => [label('Về Phủ', 990, 200), label('Kinh Thành', 360, 2316), label('Nhà Lao', 660, 1220)],
          1 => [
            label('Nha Lao', 540, 165),
            label('Pham nhan 1', 540, 600),
            label('Giao duc Nhanh', 850, 1915),
            label('Danh vong hien tai: 8450/8450', 540, 2060),
          ],
          2 => [
            label('Nha Lao', 540, 165),
            label('Nhắp để trừng', 540, 980),
            label('Phạm nhan: Lưu Tam', 540, 1750),
            label('Giao duc Nhanh', 850, 1915),
            label('Danh vong hien tai: 8450/8450', 540, 2060),
          ],
          3 => [
            label('Nha Lao', 540, 165),
            label('Giao duc Nhanh', 850, 1915),
            label('Danh vong hien tai: 0/8450', 540, 2060),
          ],
          _ => [label('Về Phủ', 990, 200), label('Kinh Thành', 360, 2316)],
        };
      }
      if (call.method == 'gameGesture') {
        stage++;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));
    engine.stayInCity = true;

    final res = await engine.runPrison(
      ensureQuickEducation: (_) async => false,
      tapGameBack: () async {
        stage = 4;
        return true;
      },
    );
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 1);
  });

  test('v1.0.95: runQuickResourceTask handles 3-line stacked Thông/Thương/nhanh and split colored cost', () async {
    final engine = GameEngine();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var stage = 0;
    Map<String, Object> label(String text, int x, int y, {int w = 160, int h = 22}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - h ~/ 2,
      'bottom': y + h ~/ 2,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (stage) {
          0 => [label('Về Phủ', 990, 200), label('Kinh Thành', 360, 2316), label('Thông Thương', 200, 1170)],
          1 => [
            label('Quy Tắc', 140, 165),
            label('Thoát', 954, 166),
            label('1.Triều Tiên', 554, 1670),
            label('Thông', 95, 2210, w: 90, h: 22),
            label('Thương', 95, 2248, w: 100, h: 22),
            label('nhanh', 95, 2285, w: 80, h: 22),
          ],
          2 => [
            label('Thông Thương nhanh', 540, 887),
            label('Hãy chọn cứ điểm muốn đẩy tới:', 363, 1090, w: 480),
            label('1', 216, 1185, w: 30),
            // Split colored cost line: white label + green number + white stock
            label('Tiêu hao Ngân lượng:', 390, 1322, w: 300, h: 32),
            label('780000', 610, 1322, w: 120, h: 32),
            label('/20.622b', 740, 1322, w: 130, h: 32),
            label('Thông Thương', 539, 1528, w: 220, h: 36),
          ],
          3 => [label('Thông thương thành công 1 quốc gia', 540, 900)],
          4 => [label('Quy Tắc', 140, 165), label('Thoát', 954, 166), label('2.Nhật Bản', 554, 1670)],
          _ => [label('Về Phủ', 990, 200), label('Kinh Thành', 360, 2316)],
        };
      }
      if (call.method == 'gameGesture') {
        stage++;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));
    engine.stayInCity = true;

    final res = await engine.runQuickResourceTask(
      task: 'Thông thương',
      limit: 1,
      tapGameBack: () async => true,
    );
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 1);
  });

  test('v1.0.95: runLibraryStudy dispatches individual seat when golden Phái OCR is omitted & recoverToEstate closes X', () async {
    final engine = GameEngine();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var stage = 0;
    var tappedFallbackPhai = false;
    Map<String, Object> label(String text, int x, int y, {int w = 220, int h = 36}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - h ~/ 2,
      'bottom': y + h ~/ 2,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (stage) {
          0 => [label('Về Phủ', 990, 200), label('Kinh Thành', 360, 2316), label('Thư Viện', 540, 1200)],
          1 => [
            label('Thư Viện', 540, 163),
            label('Chỗ hiện tại: 2/9', 204, 257),
            label('Hãy nhấp để phái Môn Khách đi học', 300, 2240, w: 420),
          ],
          2 => [
            label('Thư Viện', 540, 163),
            label('Chọn môn khách', 538, 437),
            label('Lợi dự tính: EXP Thư Tịch+10', 420, 520, w: 450),
            label('Thời gian học: 3 giờ', 207, 562),
            label('Kim Trọng', 380, 715),
            label('Cấp: 405', 374, 764),
            label('EXP kỹ năng: 33856', 442, 819),
          ],
          3 => [
            label('Thư Viện', 540, 163),
            label('Chỗ hiện tại: 3/9', 204, 257),
            label('02:59:59', 300, 1800),
          ],
          _ => [label('Về Phủ', 990, 200), label('Kinh Thành', 360, 2316)],
        };
      }
      if (call.method == 'gameGesture') {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        final x = (args['x'] as num).toDouble();
        final y = (args['y'] as num).toDouble();
        if (stage == 2 && x > 820 && y > 730 && y < 840) {
          tappedFallbackPhai = true;
        }
        stage++;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));
    engine.stayInCity = true;

    final res = await engine.runLibraryStudy(
      tapGameBack: () async {
        stage = 4;
        return true;
      },
    );
    expect(tappedFallbackPhai, isTrue);
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 1);

    // Also verify recoverToEstate closes individual Chọn môn khách via top-right red X (~974, 437).
    var recStage = 0;
    var tappedRedX = false;
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (recStage) {
          0 => [
            label('Thư Viện', 540, 163),
            label('Chọn môn khách', 538, 437),
            label('Lợi dự tính: EXP Thư Tịch+10', 420, 520, w: 450),
            label('Thời gian học: 3 giờ', 207, 562),
          ],
          _ => [label('Xuất Phủ', 980, 200), label('Phủ Trạch', 240, 2316)],
        };
      }
      if (call.method == 'gameGesture') {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        final x = (args['x'] as num).toDouble();
        final y = (args['y'] as num).toDouble();
        if (x > 920 && (y - 437).abs() < 30) tappedRedX = true;
        recStage++;
      }
      return true;
    });
    final ok = await engine.recoverToEstate(
      tapGameBack: () async => true,
      closeDialog: () async => false,
    );
    expect(tappedRedX, isTrue);
    expect(ok, isTrue);
  });

  test('v1.0.95: Thông Thương from stage 11.Brunei targets 11+2-1=12 and runVisits handles 2-line Hồi phục / thể lực', () async {
    final engine = GameEngine();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var stage = 0;
    Map<String, Object> label(String text, int x, int y, {int w = 220, int h = 36}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - h ~/ 2,
      'bottom': y + h ~/ 2,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (stage) {
          0 => [label('Về Phủ', 990, 200), label('Kinh Thành', 360, 2316), label('Thông Thương', 430, 1160)],
          1 => [label('Quy Tắc', 140, 165), label('Thoát', 954, 166), label('11.Brunei', 217, 1883), label('Thông Thương nhanh', 94, 2249)],
          2 => [
            label('Thông Thương nhanh', 540, 887),
            label('Hãy chọn cứ điểm muốn đẩy tới:', 363, 1090),
            label('11', 221, 1180, w: 40),
            label('Tiêu hao Ngân lượng: 1.56m/20.607b', 542, 1322),
            label('Thông Thương', 540, 1530),
          ],
          3 => [
            label('Thông Thương nhanh', 540, 887),
            label('Hãy chọn cứ điểm muốn đẩy tới:', 363, 1090),
            label('12', 235, 1180, w: 40),
            label('Tiêu hao Ngân lượng: 3.2m/20.607b', 542, 1322),
            label('Thông Thương', 540, 1530),
          ],
          4 => [label('Thông thương thành công 2 quốc gia', 540, 900)],
          5 => [label('Quy Tắc', 140, 165), label('Thoát', 954, 166), label('13.Ấn Độ', 217, 1883)],
          _ => [label('Về Phủ', 990, 200), label('Kinh Thành', 360, 2316)],
        };
      }
      if (call.method == 'gameGesture') {
        stage++;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));
    engine.stayInCity = true;

    final tradeRes = await engine.runQuickResourceTask(
      task: 'Thông thương',
      limit: 2,
      tapGameBack: () async => true,
    );
    expect(tradeRes.outcome, TaskOutcome.completed);
    expect(tradeRes.confirmedAttempts, 2);

    // Also verify runVisits completes cleanly when exhausted button splits "Hồi phục" + "thể lực".
    var vStage = 0;
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (vStage) {
          0 => [label('Về Phủ', 990, 200), label('Kinh Thành', 360, 2316), label('Thăm Hỏi', 180, 1210)],
          1 => [
            label('Thăm hỏi', 540, 164),
            label('Thể lực: 3/3', 190, 2154),
            label('Thăm nhanh', 236, 2239, w: 160),
            label('Thăm nhanh', 885, 2239, w: 160),
          ],
          2 => [
            label('Thăm hỏi', 540, 164),
            label('Thể lực: 00:29:57', 190, 2154),
            label('Thăm nhanh', 236, 2239, w: 160),
            label('Hồi phục', 892, 2210),
            label('thể lực', 883, 2248),
          ],
          _ => [label('Về Phủ', 990, 200), label('Kinh Thành', 360, 2316)],
        };
      }
      if (call.method == 'gameGesture') {
        vStage++;
      }
      return true;
    });
    final visitRes = await engine.runVisits(
      tapGameBack: () async {
        vStage = 3;
        return true;
      },
    );
    expect(visitRes.outcome, TaskOutcome.completed);
    expect(visitRes.confirmedAttempts, 3);
  });

  test('v1.0.96: selectServerAndEnter handles clipped erver của tôi, saved-account OCR timestamps, and A50 Kinh Thành aliases', () async {
    final engine = GameEngine();
    // 1. Verify A50 calligraphy OCR aliases caught in live Cloud run.
    expect(engine.matchesText('Thdm Hoi', 'Thăm hỏi'), isTrue);
    expect(engine.matchesText('Thtm foi', 'Thăm hỏi'), isTrue);
    expect(engine.matchesText('Pien inli', 'Liên minh'), isTrue);
    expect(engine.matchesText('Nhàao', 'Nhà lao'), isTrue);
    expect(engine.matchesText('Xép Hag', 'Xếp Hạng'), isTrue);
    expect(engine.matchesText('Đạo Cụ,Xép Haug', 'Xếp Hạng'), isTrue);
    expect(engine.matchesText('Buk Khe', 'Binh khố'), isTrue);
    expect(engine.matchesText('Hoangung', 'Hoàng Cung'), isTrue);

    // 2. Verify selectServerAndEnter switches server even when "Server của tôi" is OCR-clipped to "erver của tôi".
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    Map<String, Object> label(String text, int x, int y, {int w = 140}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - 16,
      'bottom': y + 16,
    };
    var srvStage = 0;
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (srvStage) {
          0 => [
            label('VNM-S552', 538, 1612),
            label('Vào Game', 554, 1754),
            label('Đố Sever', 802, 1610),
          ],
          1 => [
            label('Danh sách Server', 538, 646),
            label('erver của tôi', 218, 722),
            label('Server đề cử', 219, 808),
            label('Nhiều hơn', 215, 893),
          ],
          2 => [
            label('Danh sách Server', 538, 646),
            label('erver của tôi', 218, 722),
            label('Cường', 419, 751),
            label('VNM-S565', 790, 745),
          ],
          _ => [
            label('VNM-S565', 538, 1612),
            label('Vào Game', 554, 1754),
            label('Đổi Server', 802, 1610),
          ],
        };
      }
      if (call.method == 'gameGesture') {
        srvStage++;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final ok = await engine.selectServerAndEnter(
      const AccountProfile(username: 'cuong26092007', server: 565),
    );
    expect(ok, isTrue);

    // 3. Verify selectSavedAccount scrolls & selects when ML Kit garbles timestamps + title accents.
    var accStage = 0;
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        if (accStage == 0) {
          return [
            label('Đắng nhập tài khoản game', 539, 826, w: 320),
            label('cuong26092007', 415, 1148),
            label('Thời gian đảng nhậâp Vừa', 486, 1224, w: 300),
            label('Mocqueanh', 369, 1299),
            label('Thời aian đăng nhâp 1 giờ', 497, 1373, w: 300),
          ];
        }
        return [
          label('Đắng nhập tài khoản game', 539, 826, w: 320),
          label('hachi191811', 415, 1148),
          label('Thi nian đăng nhân 7 qiờ', 505, 1224, w: 300),
        ];
      }
      if (call.method == 'gameGesture') {
        accStage++;
      }
      return true;
    });
    final picked = await engine.selectSavedAccount(
      const AccountProfile(username: 'hachi191811', server: 565),
    );
    expect(picked, isTrue);
  });

  test('v1.0.100: Thông thương parses 23.,986b + slider cap, Nhà lao recovers missing nameplate, Tàng Kinh Các geometric fallback + honest noFreeAttempts, Thảo phạt aliases', () async {
    final engine = GameEngine()..stayInCity = true;
    expect(engine.matchesText('Tho Phgt', 'Thảo phạt'), isTrue);
    expect(engine.matchesText('Thâo Pat', 'Thảo phạt'), isTrue);
    expect(engine.matchesText('Pien ink', 'Liên minh'), isTrue);
    expect(engine.matchesText('Pien inl', 'Liên minh'), isTrue);

    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    Map<String, Object> label(String text, int x, int y, {int w = 160, int h = 28}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - h ~/ 2,
      'bottom': y + h ~/ 2,
    };

    // 1. Thông thương: handles "23.,986b", trailing comma on "Thông Thương nhanh,",
    //    and confirms honestly when slider hits max cap at stage 25 (5 countries).
    var tradeStep = 0;
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        if (tradeStep == 0) {
          return [
            label('Về Phủ', 1016, 205),
            label('Kinh Thành', 420, 2317),
            label('Thong Thuomg', 413, 1163),
          ];
        }
        if (tradeStep == 1) {
          return [
            label('Quy Tắc', 143, 166),
            label('Thoát', 955, 169),
            label('21.Maldives', 557, 1940),
            label('Thông', 93, 2209),
            label('Thương', 95, 2249),
            label('nhanh', 96, 2280),
          ];
        }
        if (tradeStep == 2) {
          return [
            label('Thông Thương nhanh,', 540, 887, w: 260),
            label('Hãy chọn cứ điểm muốn đẩy tới:', 363, 1090, w: 320),
            label('25', 250, 1180, w: 40),
            label('Tiêu hao Ngân lượng: 6. 5m/23.,986b', 542, 1322, w: 400),
            label('Thông Thương', 541, 1531, w: 200),
          ];
        }
        if (tradeStep == 3) {
          // Stays capped at 25 after tapping "+"
          return [
            label('Thông Thương nhanh', 540, 887, w: 260),
            label('Hãy chọn cứ điểm muốn đẩy tới:', 363, 1090, w: 320),
            label('25', 250, 1180, w: 40),
            label('Tiêu hao Ngân lượng: 19.76m/23.,986b', 542, 1322, w: 400),
            label('Thông Thương', 541, 1531, w: 200),
          ];
        }
        if (tradeStep == 4) {
          return [
            label('Thông thương thành công 5 quốc gia', 540, 1100, w: 400),
          ];
        }
        if (tradeStep == 5) {
          return [
            label('Quy Tắc', 143, 166),
            label('Thoát', 955, 169),
            label('26.Egypt', 557, 1940),
          ];
        }
        return [
          label('Về Phủ', 1016, 205),
          label('Kinh Thành', 420, 2317),
        ];
      }
      if (call.method == 'gameGesture') {
        tradeStep++;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final tradeRes = await engine.runQuickResourceTask(
      task: 'Thông thương',
      limit: 10,
      tapGameBack: () async => true,
    );
    expect(tradeRes.outcome, TaskOutcome.completed);
    expect(tradeRes.confirmedAttempts, 5);

    // 2. Tàng Kinh Các: geometric fallback via Cục Bảo Vệ + honest noFreeAttempts on "Đã hết số lần".
    var libStep = 0;
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        if (libStep == 0) {
          return [
            label('Về Phủ', 700, 205),
            label('Kinh Thành', 420, 2317),
            label('Cụe Bảo Uệ', 649, 1741),
          ];
        }
        if (libStep == 1) {
          return [
            label('Tàng Kinh Các', 540, 163),
            label('Phụ đạo', 540, 2100),
          ];
        }
        if (libStep == 2) {
          return [
            label('Tàng Kinh Các', 540, 163),
            label('Đã hết số lần phụ đạo hôm nay', 540, 1200, w: 400),
          ];
        }
        return [
          label('Về Phủ', 1016, 205),
          label('Kinh Thành', 420, 2317),
        ];
      }
      if (call.method == 'gameGesture') {
        libStep++;
      }
      return true;
    });
    final libRes = await engine.inviteLibraryTutor(
      tapGameBack: () async {
        libStep++;
        return true;
      },
    );
    expect(libRes.outcome, TaskOutcome.noFreeAttempts);
    expect(libRes.confirmedAttempts, 0);

    // 3. Thảo phạt already past daily target (Vòng thứ 11 > limit 10) exits cleanly as noFreeAttempts.
    var tpStep = 0;
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        if (tpStep == 0) {
          return [
            label('Về Phủ', 1016, 205),
            label('Kinh Thành', 420, 2317),
            label('Thâo Phạt', 182, 1247),
          ];
        }
        if (tpStep == 1) {
          return [
            label('Thảo phạt', 539, 160),
            label('Vòng thứ 11', 536, 446),
            label('nhanh', 100, 2263),
          ];
        }
        return [
          label('Về Phủ', 1016, 205),
          label('Kinh Thành', 420, 2317),
        ];
      }
      if (call.method == 'gameGesture') {
        tpStep++;
      }
      return true;
    });
    final tpRes = await engine.runQuickResourceTask(
      task: 'Thảo phạt',
      limit: 10,
      tapGameBack: () async {
        tpStep++;
        return true;
      },
    );
    expect(tpRes.outcome, TaskOutcome.noFreeAttempts);
    expect(tpRes.confirmedAttempts, 0);
  });

  test('v1.0.104: NV Hàng Ngày claims quests, unlocked chests (10..140), NV thành tựu & avoids fake counts', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    Map<String, Object> label(String text, int x, int y, {int w = 120, int h = 36}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - h ~/ 2,
      'bottom': y + h ~/ 2,
    };

    var phase = 'home';
    var score = 0;
    final openedChests = <int>[];
    var achClaimed = false;

    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        if (phase == 'home') {
          return [
            label('Xuất Phủ', 1013, 203),
            label('Phủ Trạch', 254, 2316),
            label('Ngày', 78, 2064),
          ];
        }
        if (phase == 'daily') {
          return [
            label('Thường Ngày', 539, 168),
            label('NV Hàng Ngày', 119, 275),
            label('NV thành tựu', 354, 274),
            label('Độ sôi nổi hôm nay', 130, 386),
            label('$score', 130, 522),
            label('10 sôi nổi', 293, 505),
            label('30 sôi nổi 60 sôi nổi 100 sôi nổi 140 sôi nổi', 685, 505, w: 500),
            label('Nhận', 88, 2220),
            label('nhanh', 90, 2263),
          ];
        }
        if (phase == 'reward_popup') {
          return [
            label('Chúc mừng nhận được', 540, 900, w: 360),
            label('Xác nhận', 540, 1400),
          ];
        }
        if (phase == 'ach') {
          return [
            label('Thường Ngày', 539, 168),
            label('NV Hàng Ngày', 119, 275),
            label('NV thành tựu', 354, 274),
            if (!achClaimed) label('Nhận', 910, 820),
          ];
        }
      }
      if (call.method == 'gameGesture') {
        final x = (call.arguments['x'] as num).toDouble();
        final y = (call.arguments['y'] as num).toDouble();
        if (phase == 'home' && x < 150 && y > 1950) {
          phase = 'daily';
        } else if (phase == 'daily' && x < 150 && y > 2150) {
          // Tapped Nhận nhanh -> score jumps from 0 to 65 (unlocks 10, 30, 60 chests!)
          score = 65;
        } else if (phase == 'daily' && y > 380 && y < 520 && x > 220) {
          // Tapped one of the 5 chests
          openedChests.add(x.round());
          phase = 'reward_popup';
        } else if (phase == 'reward_popup') {
          phase = achClaimed ? 'ach' : 'daily';
        } else if (phase == 'daily' && x > 280 && x < 430 && y > 240 && y < 320) {
          phase = 'ach';
        } else if (phase == 'ach' && x > 800 && y > 760) {
          achClaimed = true;
          phase = 'reward_popup';
        }
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final engine = GameEngine();
    final res = await engine.runDailyQuestsAndAchievements(
      tapGameBack: () async {
        phase = 'home';
        return true;
      },
    );
    expect(res.outcome, TaskOutcome.completed);
    // 1 quick claim + 3 chests (10, 30, 60) + 1 achievement = 5 confirmed claims!
    expect(openedChests.length, 3);
    expect(achClaimed, isTrue);
    expect(res.confirmedAttempts, 5);
  });

  test('v1.0.104: Binh khố handles OCR drops (Chế tạo 1 ân / 10 ân) and crafts cleanly', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    Map<String, Object> label(String text, int x, int y, {int w = 160, int h = 36}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - h ~/ 2,
      'bottom': y + h ~/ 2,
    };

    var step = 0;
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        if (step == 0) {
          return [
            label('Về Phủ', 1016, 205),
            label('Kinh Thành', 420, 2317),
            label('Binh Khố', 480, 1570),
          ];
        }
        if (step == 1) {
          return [
            label('Binh Khố', 539, 163),
            label('Chế tạo 1 ân', 479, 2145),
            label('Miễn phí hôm nay: 1/1', 472, 2254, w: 300),
            label('Chế tạo 10 ân', 868, 2146),
            label('97/10t', 895, 2253),
          ];
        }
        if (step == 2) {
          return [
            label('Binh Khố', 539, 163),
            label('Chế tạo 1 ân', 479, 2145),
            label('97/1', 476, 2257),
            label('Chế tạo 10 ân', 868, 2146),
            label('97/10+', 895, 2253),
          ];
        }
        if (step == 3) {
          return [
            label('Về Phủ', 1016, 205),
            label('Kinh Thành', 420, 2317),
          ];
        }
        return [
          label('Xuất Phủ', 1013, 203),
          label('Phủ Trạch', 254, 2316),
        ];
      }
      if (call.method == 'gameGesture') {
        step++;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final engine = GameEngine();
    final res = await engine.craftFreeEquipment(
      limit: 3,
      tapGameBack: () async {
        step = 3;
        return true;
      },
    );
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 1);
  });

  test('v1.0.104: Thư viện retries Học tập nhanh if Thần tích banner swallows 1st tap', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    Map<String, Object> label(String text, int x, int y, {int w = 180, int h = 36}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - h ~/ 2,
      'bottom': y + h ~/ 2,
    };

    var quickTapCount = 0;
    var stage = 'library_toast';
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        if (stage == 'library_toast') {
          return [
            label('Thư Viện', 540, 163),
            label('Chỗ hiện tại: 0/9', 210, 255),
            label('Thần tích: Học không ngừng nghỉ', 540, 326, w: 420),
            label('Học tập nhanh', 934, 505),
          ];
        }
        if (stage == 'library_empty') {
          return [
            label('Thư Viện', 540, 163),
            label('Chỗ hiện tại: 0/9', 210, 255),
            label('Học tập nhanh', 934, 505),
            label('Hãy nhấp để phái Môn Khách đi học', 296, 833, w: 360),
          ];
        }
        if (stage == 'modal') {
          return [
            label('Chọn môn khách', 540, 280),
            label('Chỗ đã phái: 9/9', 540, 380),
            label('Xác định phái', 300, 2000),
            label('Hủy', 780, 2000),
          ];
        }
        if (stage == 'studying') {
          return [
            label('Thư Viện', 540, 163),
            label('Chỗ hiện tại: 9/9', 210, 255),
            label('02:59:58', 300, 833),
          ];
        }
        return [
          label('Xuất Phủ', 1013, 203),
          label('Phủ Trạch', 254, 2316),
        ];
      }
      if (call.method == 'gameGesture') {
        final x = (call.arguments['x'] as num).toDouble();
        final y = (call.arguments['y'] as num).toDouble();
        if (x > 800 && y > 450 && y < 560) {
          quickTapCount++;
          if (quickTapCount == 1) {
            // 1st tap swallowed by Thần tích banner -> still 0/9 empty seats!
            stage = 'library_empty';
          } else {
            // 2nd tap opens Chọn môn khách modal with 9/9 preselected!
            stage = 'modal';
          }
        } else if (stage == 'modal' && x < 500 && y > 1800) {
          stage = 'studying';
        }
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final engine = GameEngine();
    final res = await engine.runLibraryStudy(
      tapGameBack: () async {
        stage = 'home';
        return true;
      },
    );
    expect(quickTapCount, 2);
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 1);
  });

  test('v1.0.104: Tăng cấp môn khách upgrades lowest-level retainer safely and never taps Đề bạt', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    Map<String, Object> label(String text, int x, int y, {int w = 180, int h = 36}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - h ~/ 2,
      'bottom': y + h ~/ 2,
    };

    var screenState = 'home';
    var lowLevel = 1;
    var tappedDeBat = false;
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        if (screenState == 'home') {
          return [
            label('Xuất Phủ', 1013, 203),
            label('Phủ Trạch', 254, 2316),
            label('Môn Khách', 90, 2260),
          ];
        }
        return [
          label('Chi tiết Môn Khách', 540, 165, w: 300),
          label('DS Môn Khách', 120, 275),
          label('MK hiện tại: 52', 140, 345),
          label('Cấp: $lowLevel', 410, 490),
          label('Tăng cấp', 905, 490),
          label('Cấp: 100', 410, 990),
          label('Đề bạt', 905, 990),
          label('Tiêu hao: MAX', 650, 1080),
        ];
      }
      if (call.method == 'gameGesture') {
        final y = (call.arguments['y'] as num).toDouble();
        if (screenState == 'home' && y > 2100) {
          screenState = 'list';
        } else if (screenState == 'list' && y > 430 && y < 560) {
          lowLevel++;
        } else if (screenState == 'list' && y > 920 && y < 1050) {
          tappedDeBat = true;
        }
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final engine = GameEngine();
    final res = await engine.runRetainerLevelUp(
      limit: 3,
      tapGameBack: () async {
        screenState = 'home';
        return true;
      },
    );
    expect(tappedDeBat, isFalse);
    expect(lowLevel, 4);
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 3);
  });

  test('v1.0.104: Vượt ải runs Tuần Tra and stops cleanly when soldiers run low', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    Map<String, Object> label(String text, int x, int y, {int w = 180, int h = 36}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - h ~/ 2,
      'bottom': y + h ~/ 2,
    };

    var screenState = 'home';
    var soldiersB = 15.0;
    var enemyB = 6.7;
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        if (screenState == 'home') {
          return [
            label('Xuất Phủ', 1013, 203),
            label('Phủ Trạch', 254, 2316),
            label('Ải', 550, 2260, w: 80),
          ];
        }
        return [
          label('190. Khẩu Cung', 540, 165, w: 300),
          label('Binh lính: ${enemyB.toStringAsFixed(2)}b', 540, 415, w: 320),
          label('Tuần Tra', 855, 1765),
          label('Đấu Nhanh', 330, 1898),
          label('${soldiersB.toStringAsFixed(2)}b/5.82b', 875, 1900, w: 240),
          label('Tổn thất lính: 86%', 840, 2010, w: 260),
        ];
      }
      if (call.method == 'gameGesture') {
        final y = (call.arguments['y'] as num).toDouble();
        if (screenState == 'home' && y > 2100) {
          screenState = 'campaign';
        } else if (screenState == 'campaign' && y > 1650 && y < 1860) {
          soldiersB -= 5.82;
          enemyB -= 2.1;
        }
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final engine = GameEngine();
    final res = await engine.runCampaignStages(
      limit: 16,
      tapGameBack: () async {
        screenState = 'home';
        return true;
      },
    );
    // 15.0b -> 9.18b -> 3.36b (< 5.82b * 1.05): runs exactly 2 waves then stops safely!
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 2);
  });

  test('v1.0.105: openAccountMenu dismisses duplicate-login modal before tapping Đổi tài khoản', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    Map<String, Object> label(String text, int x, int y, {int w = 180, int h = 36}) => {
      'text': text,
      'left': x - w ~/ 2,
      'right': x + w ~/ 2,
      'top': y - h ~/ 2,
      'bottom': y + h ~/ 2,
    };

    var stage = 'blocked';
    final taps = <({double x, double y})>[];
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        if (stage == 'blocked') {
          return [
            label('Đại nhân đã đẳng nhập tại nơi khác!', 536, 1162, w: 500),
            label('Xác nhận', 541, 1339),
            label('Vào Game', 539, 1754),
            label('Đổi tài khoản', 115, 1995),
          ];
        }
        if (stage == 'entry') {
          return [
            label('Vào Game', 539, 1754),
            label('Đổi tài khoản', 115, 1995),
          ];
        }
        return [
          label('Đăng nhập tài khoản game', 540, 1200, w: 400),
          label('Đăng nhập Google', 540, 1400, w: 300),
        ];
      }
      if (call.method == 'gameGesture') {
        final x = (call.arguments['x'] as num).toDouble();
        final y = (call.arguments['y'] as num).toDouble();
        taps.add((x: x, y: y));
        if (stage == 'blocked' && (x - 541).abs() < 60 && (y - 1339).abs() < 60) {
          stage = 'entry';
        } else if (stage == 'entry' && (x - 115).abs() < 80 && (y - 1995).abs() < 80) {
          stage = 'picker';
        }
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final res = await GameEngine().openAccountMenu(
      tapRecognizedAvatar: () async => false,
    );
    expect(res, isNotEmpty);
    expect(taps.length, 2);
    expect(taps[0].x, 541); // Dismissed Xác nhận FIRST
    expect(taps[1].x, 115); // THEN tapped Đổi tài khoản
  });

  test('Samsung Game Booster Touch Protection auto-unlocks inside wait/scan loop', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var unlocked = false;
    Map<String, Object> label(String text, int x, int y) => {
      'text': text,
      'left': x - 120,
      'right': x + 120,
      'top': y - 16,
      'bottom': y + 16,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        if (!unlocked) {
          return [
            label('Kéo biểu tượng khóa để mở khóa', 540, 1100),
            label('Độ sáng', 260, 1600),
            label('Pin còn lại: 82%', 780, 1600),
          ];
        }
        return [
          label('Xuất Phủ', 980, 180),
          label('Phủ Trạch', 260, 2260),
        ];
      }
      if (call.method == 'gameGesture') {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        expect(args['endX'], greaterThan((args['x'] as num).toDouble()));
        expect(args['durationMs'], 450);
        unlocked = true;
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final engine = GameEngine();
    final items = await engine.safeScan();
    expect(unlocked, isTrue);
    expect(items.any((i) => i.text == 'Xuất Phủ'), isTrue);
  });

  test('isLoginProvider accepts OCR typos (dag iap goagle) and openAccountMenu handles V8.x splash', () async {
    final engine = GameEngine();
    final typoGoogle = GameText.fromMap({
      'text': 'dag iap goagle',
      'left': 200, 'right': 500, 'top': 1000, 'bottom': 1040,
    });
    expect(engine.isLoginProvider(typoGoogle, 'google'), isTrue);

    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var tappedSplash = false;
    Map<String, Object> label(String text, int x, int y) => {
      'text': text,
      'left': x - 80,
      'right': x + 80,
      'top': y - 16,
      'bottom': y + 16,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        if (!tappedSplash) {
          return [
            label('V8.2.1', 120, 100),
            label('Đăng nhập', 540, 1650),
          ];
        }
        return [
          label('Đăng nhập tài khoản game', 540, 900),
          label('Quên mật khẩu', 760, 1250),
        ];
      }
      if (call.method == 'gameGesture') {
        tappedSplash = true;
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final res = await engine.openAccountMenu(
      tapRecognizedAvatar: () async => false,
    );
    expect(tappedSplash, isTrue);
    expect(res.any((i) => i.text == 'Quên mật khẩu'), isTrue);
  });

  test('loginSavedProfile does not fall through to tapSavedAccountsArrow on non-login-form failure', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var arrowCalled = false;
    Map<String, Object> label(String text, int x, int y) => {
      'text': text,
      'left': x - 80,
      'right': x + 80,
      'top': y - 16,
      'bottom': y + 16,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        // Stuck on an unrecognized in-game sub-screen (Phụ Bản)
        return [
          label('Phụ Bản', 540, 140),
          label('Tranh Đoạt Tài Nguyên', 540, 620),
          label('Môn Khách', 90, 2260),
          label('Phủ Trạch', 260, 2260),
          label('Kinh Thành', 430, 2260),
        ];
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final engine = GameEngine();
    final res = await engine.loginSavedProfile(
      const AccountProfile(username: 'user1', server: 1),
      tapAvatar: () async => false,
      tapGameLoginButton: (_) async => false,
      tapSavedAccountsArrow: (_) async {
        arrowCalled = true;
        return false;
      },
      recoverToEstate: () async => false,
    );
    expect(res, TaskOutcome.uncertain);
    expect(arrowCalled, isFalse);
  });

  test('runCabinetAffairs opens Nội Các, processes free items, and exits cleanly', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var stage = 0;
    Map<String, Object> label(String text, int x, int y) => {
      'text': text,
      'left': x - 60,
      'right': x + 60,
      'top': y - 16,
      'bottom': y + 16,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (stage) {
          0 => [
            label('Về Phủ', 980, 180),
            label('Kinh Thành', 420, 2260),
            label('Nội Các', 320, 900),
          ],
          1 => [
            label('Nội Các', 540, 160),
            label('Xử lý', 820, 760),
          ],
          2 => [
            label('Chúc mừng nhận được', 540, 900),
            label('Xác nhận', 540, 1300),
          ],
          3 => [
            label('Nội Các', 540, 160),
            label('Đang xử lý 01:59:50', 540, 760),
          ],
          4 => [
            label('Về Phủ', 980, 180),
            label('Kinh Thành', 420, 2260),
          ],
          _ => [
            label('Xuất Phủ', 980, 180),
            label('Phủ Trạch', 260, 2260),
          ],
        };
      }
      if (call.method == 'gameGesture') {
        stage++;
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final engine = GameEngine();
    final res = await engine.runCabinetAffairs(
      tapGameBack: () async {
        stage = 4;
        return true;
      },
    );
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 1);
  });

  test('runVisits supports VIP0 direct Thăm fallback and split Thể lực: 2|5', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var stamina = 1;
    var stage = 'city';
    Map<String, Object> label(String text, int x, int y) => {
      'text': text,
      'left': x - 60,
      'right': x + 60,
      'top': y - 16,
      'bottom': y + 16,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        if (stage == 'city') {
          return [
            label('Về Phủ', 660, 100),
            label('Kinh Thành', 360, 1550),
            label('Thăm Hỏl', 500, 900),
          ];
        }
        if (stage == 'visit') {
          if (stamina > 0) {
            return [
              label('Thăm hỏi', 360, 100),
              label('Thể lực:', 90, 1480),
              label('$stamina|5', 220, 1480),
              label('Thăm', 600, 1520),
            ];
          }
          return [
            label('Thăm hỏi', 360, 100),
            label('00:29:59', 150, 1480),
            label('Hồi phục', 600, 1520),
          ];
        }
        if (stage == 'city_after') {
          return [
            label('Về Phủ', 660, 100),
            label('Kinh Thành', 360, 1550),
          ];
        }
        return [
          label('Xuất Phủ', 660, 100),
          label('Phủ Trạch', 160, 1550),
        ];
      }
      if (call.method == 'gameGesture') {
        if (stage == 'city') {
          stage = 'visit';
        } else if (stage == 'visit') {
          stamina--;
        } else if (stage == 'city_after') {
          stage = 'estate';
        }
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final engine = GameEngine();
    final res = await engine.runVisits(
      tapGameBack: () async {
        stage = 'city_after';
        return true;
      },
    );
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 1);
  });

  test('runResourceMines returns noFreeAttempts cleanly when Tranh Đoạt banner is absent', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var inFuBan = false;
    Map<String, Object> label(String text, int x, int y) => {
      'text': text,
      'left': x - 80,
      'right': x + 80,
      'top': y - 16,
      'bottom': y + 16,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        if (!inFuBan) {
          return [
            label('Xuất Phủ', 660, 100),
            label('Phủ Trạch', 160, 1550),
            label('Phụ Bản', 520, 1550),
          ];
        }
        return [
          label('Phụ Bản', 360, 100),
          label('Nhất Kỵ Đương Thiên', 360, 600),
          label('Phòng Ngự Địch', 360, 950),
        ];
      }
      if (call.method == 'gameGesture') {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        if (!inFuBan && args['endY'] == null) {
          inFuBan = true;
        }
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final res = await GameEngine().runResourceMines(
      zones: const [1, 2],
      tapGameBack: () async {
        inFuBan = false;
        return true;
      },
    );
    expect(res.outcome, TaskOutcome.noFreeAttempts);
    expect(res.confirmedAttempts, 0);
  });

  test('runCampaignStages ignores 1/5 stage counter and exits via Phủ Trạch tab', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var stage = 'home';
    var wave = 1;
    var rewardPending = false;
    var rewardTaps = 0;
    Map<String, Object> label(String text, int x, int y) => {
      'text': text,
      'left': x - 80,
      'right': x + 80,
      'top': y - 16,
      'bottom': y + 16,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        if (stage == 'home') {
          return [
            label('Xuất Phủ', 980, 180),
            label('Phủ Trạch', 260, 2260),
            label('Ải', 560, 2260),
          ];
        }
        if (rewardPending) {
          return [
            label('Chúc mừng nhận được', 540, 900),
            label('Xác nhận', 540, 1300),
          ];
        }
        return [
          label('1/5', 900, 320), // Top-right stage counter — MUST NOT abort!
          label('Binh lính: ${10 - wave}.00b', 540, 420),
          label('Tuần Tra', 855, 1765),
          label('50.00b/5.00b', 875, 1900),
          label('Tổn thất lính: 10%', 840, 2010),
        ];
      }
      if (call.method == 'gameGesture') {
        final y = (call.arguments['y'] as num).toDouble();
        if (stage == 'home' && y > 2100) {
          stage = 'campaign';
        } else if (rewardPending) {
          rewardTaps++;
          rewardPending = false;
          wave++;
        } else if (stage == 'campaign') {
          rewardPending = true;
        }
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final res = await GameEngine().runCampaignStages(
      limit: 1,
      tapGameBack: () async {
        stage = 'home';
        return true;
      },
    );
    expect(res.outcome, TaskOutcome.completed);
    expect(res.confirmedAttempts, 1);
    expect(rewardTaps, 1); // No double-tap after _dismissGenericReward
  });
}

import 'package:auto_quan/account_profile.dart';
import 'package:auto_quan/auto_scheduler.dart';
import 'package:auto_quan/calculators_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('Counts confirmed attempts and checks tasks again on a new run', () async {
    SharedPreferences.setMockInitialValues({});
    final scheduler = AutoScheduler();
    const profile = AccountProfile(username: 'test', server: 552);
    final checked = <String>[];

    Future<void> run(int affairsAttempts) => scheduler.run(
      profiles: [profile],
      tasks: ['Binh khố', 'Chính vụ'],
      login: (_) async => TaskOutcome.completed,
      execute: (_, task, maxAttempts) async {
        checked.add(task);
        return task == 'Binh khố'
            ? (outcome: TaskOutcome.noFreeAttempts, confirmedAttempts: 0)
            : (outcome: TaskOutcome.completed, confirmedAttempts: affairsAttempts);
      },
      onUpdate: () {},
    );

    await run(3);
    await run(2);
    final saved = AutoScheduler();
    await saved.load();
    final id = saved.key(profile);
    expect(checked, ['Binh khố', 'Chính vụ', 'Binh khố', 'Chính vụ']);
    expect(saved.confirmedAttempts[id], {'Chính vụ': 5});
    expect(saved.noFreeAttempts[id], {'Binh khố'});
    expect(saved.interrupted, isEmpty);
    expect(scheduler.status, 'Finished with skips');
  });
  test('Only verified same-day daily limits persist across runs', () async {
    SharedPreferences.setMockInitialValues({});
    const profile = AccountProfile(username: 'test', server: 552);
    final checked = <String>[];

    Future<void> run(String? day) async {
      final scheduler = AutoScheduler();
      await scheduler.load();
      await scheduler.run(
        profiles: [profile],
        tasks: ['Binh khố', 'Nhà lao', 'Phủ trạch', 'Thăm hỏi'],
        login: (_) async => TaskOutcome.completed,
        execute: (_, task, maxAttempts) async {
          checked.add(task);
          return task == 'Nhà lao'
              ? (outcome: TaskOutcome.noFreeAttempts, confirmedAttempts: 0)
              : (outcome: TaskOutcome.completed, confirmedAttempts: 3);
        },
        onUpdate: () {},
        verifiedGameDay: (_) => day,
      );
    }

    await run('first');
    expect(checked, ['Binh khố', 'Nhà lao', 'Phủ trạch', 'Thăm hỏi']);
    checked.clear();
    await run('first');
    expect(checked, ['Phủ trạch', 'Thăm hỏi']);
    checked.clear();
    await run('next');
    expect(checked, ['Binh khố', 'Nhà lao', 'Phủ trạch', 'Thăm hỏi']);
    checked.clear();
    await run(null);
    expect(checked, ['Binh khố', 'Nhà lao', 'Phủ trạch', 'Thăm hỏi']);
  });
  test('Passes the configured resource-based limits on every run', () async {
    SharedPreferences.setMockInitialValues({});
    final scheduler = AutoScheduler();
    const profile = AccountProfile(username: 'test', server: 552);
    final limitsSeen = <int?>[];

    Future<void> run(int trade, int suppression) => scheduler.run(
      profiles: [profile],
      tasks: ['Thông thương', 'Thảo phạt'],
      requestedLimits: {'Thông thương': trade, 'Thảo phạt': suppression},
      verifiedGameDay: (_) => 'same day',
      login: (_) async => TaskOutcome.completed,
      execute: (_, task, limit) async {
        limitsSeen.add(limit);
        return (outcome: TaskOutcome.completed, confirmedAttempts: limit!);
      },
      onUpdate: () {},
    );

    await run(20, 10);
    await run(20, 10);
    await run(125, 10);
    expect(limitsSeen, [20, 10, 20, 10, 125, 10]);
  });

  test('Skips failing task/login and continues to remaining tasks and profiles', () async {
    SharedPreferences.setMockInitialValues({});
    final scheduler = AutoScheduler();
    const p1 = AccountProfile(username: 'acc1', server: 563);
    const p2 = AccountProfile(username: 'acc2', server: 565);
    final executed = <String>[];
    var recoveries = 0;

    await scheduler.run(
      profiles: [p1, p2],
      tasks: ['Phủ trạch', 'Thăm hỏi'],
      login: (_) async => TaskOutcome.completed,
      recoverAfterFailure: () async {
        recoveries++;
        return true;
      },
      execute: (p, task, _) async {
        executed.add('${p.username}:$task');
        if (p.username == 'acc1' && task == 'Phủ trạch') {
          return (outcome: TaskOutcome.uncertain, confirmedAttempts: 1);
        }
        return (outcome: TaskOutcome.completed, confirmedAttempts: 2);
      },
      onUpdate: () {},
    );

    expect(executed, ['acc1:Phủ trạch', 'acc1:Thăm hỏi', 'acc2:Phủ trạch', 'acc2:Thăm hỏi']);
    expect(recoveries, 1);
    expect(scheduler.status, 'Finished with skips');
    expect(scheduler.skippedReasons, ['acc1 · Phủ trạch']);
  });

  test('Persists run logs, login conflict settings, and seat search history', () async {
    SharedPreferences.setMockInitialValues({});
    final scheduler = AutoScheduler();
    scheduler.loginConflictMode = LoginConflictMode.compete;
    scheduler.conflictWaitMinutes = 15;
    await scheduler.recordSeatSearch('Gia Hân', 'Phủ dòng 1');

    const profile = AccountProfile(username: 'sophandoianh', server: 552);
    await scheduler.run(
      profiles: [profile],
      tasks: ['Phủ trạch', 'Binh khố'],
      login: (_) async => TaskOutcome.completed,
      execute: (_, task, _) async => task == 'Phủ trạch'
          ? (outcome: TaskOutcome.completed, confirmedAttempts: 2)
          : (outcome: TaskOutcome.noFreeAttempts, confirmedAttempts: 0),
      onUpdate: () {},
    );

    final reloaded = AutoScheduler();
    await reloaded.load();
    expect(reloaded.loginConflictMode, LoginConflictMode.compete);
    expect(reloaded.conflictWaitMinutes, 15);
    expect(reloaded.seatSearchHistory.first.query, 'Gia Hân');
    expect(reloaded.seatSearchHistory.first.result, 'Phủ dòng 1');
    expect(reloaded.runLogs, isNotEmpty);
    expect(reloaded.runLogs.first.username, 'sophandoianh');
    expect(reloaded.runLogs.first.steps.length, 2);
  });

  test('parseBulkProfiles supports 2, 3, and 4 column formats and ignores passwords', () {
    final parsed = ProfileStorage.parseBulkProfiles(
      'acc1|552|Gia Hân\n'
      'acc2|secretpass|S563|Tư Hà Nội\n'
      'acc3|VNM-S565\n'
      'acc1|552|Duplicate',
      defaultServer: 550,
      group: 'Acc chính',
    );
    expect(parsed.length, 3);
    expect(parsed[0].username, 'acc1');
    expect(parsed[0].server, 552);
    expect(parsed[0].character, 'Gia Hân');
    expect(parsed[0].group, 'Acc chính');
    expect(parsed[1].username, 'acc2');
    expect(parsed[1].server, 563);
    expect(parsed[1].character, 'Tư Hà Nội');
    expect(parsed[2].username, 'acc3');
    expect(parsed[2].server, 565);
  });

  test('GameCalculators formulas match QLG game math', () {
    expect(
      GameCalculators.martialDamage(
        martialAptitude: 100,
        level: 400,
        bonusDamage: 1000000,
        hasEmperorBuff: true,
      ),
      closeTo(211050000, 0.01),
    );
    expect(
      GameCalculators.confidantExpPerFavor(10000),
      closeTo(1010000, 0.01),
    );
    expect(GameCalculators.staminaPerPillForVip(2), 2);
    expect(GameCalculators.staminaPerPillForVip(4), 3);
    expect(GameCalculators.staminaPerPillForVip(6), 4);
    expect(GameCalculators.staminaPerPillForVip(7), 5);
    expect(GameCalculators.baronSetsForRankUpgrade(0, 3), 13);
  });
}

import 'package:auto_quan/account_profile.dart';
import 'package:auto_quan/auto_scheduler.dart';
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
      execute: (_, task) async {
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
        execute: (_, task) async {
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
}

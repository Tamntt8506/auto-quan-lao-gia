import 'package:auto_quan/account_profile.dart';
import 'package:auto_quan/auto_scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('Skips exhausted free attempts and continues the queue', () async {
    SharedPreferences.setMockInitialValues({});
    final scheduler = AutoScheduler();
    const profile = AccountProfile(username: 'test', server: 552);
    final attempts = <String>[];
    await scheduler.run(
      profiles: [profile],
      tasks: ['Binh khố', 'Hoàng cung'],
      login: (_) async => TaskOutcome.completed,
      execute: (_, task) async {
        attempts.add(task);
        return task == 'Binh khố'
            ? TaskOutcome.noFreeAttempts
            : TaskOutcome.completed;
      },
      onUpdate: () {},
    );

    final saved = AutoScheduler();
    await saved.load();
    final id = saved.key(profile);
    expect(attempts, ['Binh khố', 'Hoàng cung']);
    expect(saved.completed[id], {'Hoàng cung'});
    expect(saved.noFreeAttempts[id], {'Binh khố'});
    expect(saved.interrupted, isEmpty);
    expect(scheduler.status, 'Finished with skips');
  });
}

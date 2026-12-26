import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/features/reminders/data/local_notifier.dart';
import 'package:inti/features/reminders/domain/reminders.dart';

import '../helpers/pump.dart';

class _Flaky extends NoopLocalNotifier {
  final plans = <int>[];
  bool fails = true;

  @override
  Future<void> replaceAll(List<Reminder> reminders) async {
    plans.add(reminders.length);
    if (fails) throw Exception('no se pudo');
  }
}

void main() {
  testWidgets('si programar falla, se intenta otra vez al volver', (t) async {
    final n = _Flaky();
    await pumpApp(
      t,
      prefs: {'push_enabled': true},
      overrides: [localNotifierProvider.overrideWithValue(n)],
    );
    t.takeException();
    final first = n.plans.length;
    n.fails = false;
    t.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(n.plans.length, greaterThan(first));
  });
}

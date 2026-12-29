import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/features/business/data/business_back_office.dart';
import 'package:inti/features/profile/data/push_prefs.dart';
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

/// Se demora en programar cada recordatorio, como el teléfono.
class _Slow extends NoopLocalNotifier {
  final phone = <int>{};

  @override
  Future<void> replaceAll(List<Reminder> reminders) async {
    await Future<void>.delayed(const Duration(milliseconds: 50));
    phone.clear();
    for (final r in reminders) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      phone.add(r.id);
    }
  }
}

/// No acepta una fecha que ya pasó, como el teléfono.
class _Strict extends NoopLocalNotifier {
  _Strict(this.now);

  final DateTime Function() now;
  final phone = <DateTime>[];

  @override
  Future<void> replaceAll(List<Reminder> reminders) async {
    phone.clear();
    for (final r in reminders) {
      if (r.when.isBefore(now())) throw ArgumentError('ya pasó');
      phone.add(r.when);
    }
  }
}

void main() {
  testWidgets('si pasa la hora de uno con la app abierta, quedan los demás', (
    t,
  ) async {
    var now = DateTime(2026, 10, 24, 8, 58);
    final n = _Strict(() => now);
    final container = await pumpApp(
      t,
      clock: () => now,
      prefs: {'push_enabled': true},
      overrides: [localNotifierProvider.overrideWithValue(n)],
    );
    final nine = DateTime(2026, 10, 24, 9);
    expect(n.phone, contains(nine));
    now = DateTime(2026, 10, 24, 9, 1);
    final later = container
        .read(billsProvider)
        .requireValue
        .firstWhere((b) => b.paidOn == null && b.due.isAfter(now));
    final bills = container.read(billsRepositoryProvider) as LocalBills;
    unawaited(bills.markPaid(later.id));
    await t.pumpAndSettle();
    expect(n.phone, isNotEmpty);
    expect(n.phone, isNot(contains(nine)));
  });

  testWidgets('dos cambios seguidos dejan solo el último plan', (t) async {
    final n = _Slow();
    final container = await pumpApp(
      t,
      prefs: {'push_enabled': true},
      overrides: [localNotifierProvider.overrideWithValue(n)],
    );
    await t.pump(const Duration(seconds: 5));
    final all = {...n.phone};
    expect(all, isNotEmpty);
    // Los apaga cuando todavía se estaban programando: no puede quedar ninguno.
    final prefs = container.read(pushPrefsProvider.notifier);
    for (final on in [false, true, false]) {
      unawaited(prefs.setEnabled(enabled: on));
      await t.pump(const Duration(milliseconds: 60));
    }
    // Cada espera corre en su propio cuadro.
    Future<void> settle() async {
      for (var i = 0; i < 60; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    await settle();
    expect(n.phone, isEmpty);
    unawaited(prefs.setEnabled(enabled: true));
    await settle();
    expect(n.phone, all);
  });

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

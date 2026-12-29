import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/features/reminders/data/local_notifier.dart';
import 'package:inti/features/reminders/domain/reminders.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';

import '../helpers/fake_phone.dart';
import '../helpers/fake_server.dart';

class _Phone extends NoopLocalNotifier {
  final planned = <DateTime>[];

  @override
  Future<void> replaceAll(List<Reminder> reminders) async => planned
    ..clear()
    ..addAll([for (final r in reminders) r.when]);
}

/// Con el servidor, todo pasa a la hora de Colombia aunque el teléfono esté en
/// otro país.
void main() {
  late FakeServer server;
  late FakePerson ana;
  late FakePhone phone;

  Future<void> arrange() async {
    server = FakeServer();
    ana = server.person();
    phone = FakePhone(server);
  }

  testWidgets('los recordatorios quedan para las 8 y las 9 de Colombia', (
    t,
  ) async {
    await arrange();
    ana.account(
      name: 'Bancolombia',
      institutionId: 'bancolombia',
      kind: 'credit_card',
      last4: '4521',
      statementBalance: 850000,
      minimumPayment: 180000,
      paymentDue: '2026-10-30',
    );
    await phone.signIn(ana);
    phone.prefs['push_enabled'] = true;
    final planned = _Phone();
    await phone.open(
      t,
      overrides: [localNotifierProvider.overrideWithValue(planned)],
    );
    await t.pumpAndSettle();
    // El instante exacto, y no "las 9" de donde esté el teléfono.
    expect(planned.planned, [
      DateTime.utc(2026, 10, 27, 14),
      DateTime.utc(2026, 10, 30, 13),
    ]);
    await phone.close(t);
  });

  testWidgets('un gasto de la noche sale en su día', (t) async {
    await arrange();
    final nequi = ana.account();
    ana.movement(
      nequi,
      32000,
      title: 'Cena',
      // Las 8:30 de la noche del 23. En UTC ya era 24.
      at: DateTime.utc(2026, 10, 24, 1, 30),
    );
    await phone.signIn(ana);
    final app = await phone.open(t);
    app.read(routerProvider).go(Routes.transactions);
    await t.pumpAndSettle();
    expect(find.textContaining('Ayer'), findsWidgets);
    expect(
      app.read(transactionsProvider).requireValue.single.date,
      DateTime(2026, 10, 23, 20, 30),
    );
    await phone.close(t);
  });

  testWidgets('el día cambia a la medianoche del reloj de la app', (t) async {
    await arrange();
    await phone.signIn(ana);
    var now = DateTime(2026, 10, 24, 23, 59, 50);
    final app = await phone.open(t, clock: () => now);
    expect(app.read(nowProvider).day, 24);
    now = DateTime(2026, 10, 25, 0, 0, 2);
    await t.pump(const Duration(seconds: 12));
    expect(app.read(nowProvider).day, 25);
    await phone.close(t);
  });
}

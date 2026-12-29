import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/data/latency.dart';
import 'package:inti/core/data/one_step.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/storage/prefs.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/commitments/data/open_commitments.dart';
import 'package:inti/features/commitments/domain/commitment.dart';
import 'package:inti/features/commitments/domain/open_commitments.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/pump.dart';

/// Movimientos que no dejan borrar mientras [deletes] sea `false`.
class _Movements extends MockTransactionsRepository {
  _Movements() : super(now: () => testNow, latency: Duration.zero);

  bool deletes = true;

  @override
  Future<void> delete(String id) async {
    if (!deletes) throw Exception('sin red');
    await super.delete(id);
  }
}

final _rent = Commitment(
  id: 'arriendo',
  title: 'Arriendo',
  amount: 1200000,
  due: DateTime(2026, 11),
  ownership: Ownership.personal,
  kind: CommitmentKind.bill,
);

void main() {
  late _Movements movements;
  late ProviderContainer c;
  late CommitmentPayments payments;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    movements = _Movements();
    c = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(
          await SharedPreferences.getInstance(),
        ),
        clockProvider.overrideWithValue(() => testNow),
        mockLatencyProvider.overrideWithValue(Duration.zero),
        transactionsRepositoryProvider.overrideWithValue(movements),
      ],
    );
    addTearDown(c.dispose);
    payments = c.read(commitmentPaymentsProvider);
  });

  Future<Account> account(String id) async =>
      (await currentOf(c.read(accountsRepositoryProvider).watch()))
          .firstWhere((a) => a.id == id);

  Future<List<Transaction>> paid() async => [
    for (final t in await currentOf(movements.watch()))
      if (isCommitmentPayment(t.id)) t,
  ];

  /// Los meses que se deben, según lo que hay guardado.
  Future<List<DateTime>> owed([DateTime? now]) async => [
    for (final o in openCycles(
      _rent,
      transactions: await currentOf(movements.watch()),
      settled: c.read(settledPaymentsProvider),
      now: now ?? testNow,
    ))
      o.due,
  ];

  test('desde una cuenta anota el gasto; reabrirlo lo quita', () async {
    expect(await owed(), [DateTime(2026, 11)]);
    await payments.pay(_rent, from: await account('bancolombia'));
    final t = (await paid()).single;
    // El mes y el día van sin cero: con este id se sabe qué pagó.
    expect(t.id, 'pago-fijo-arriendo@2026-11-1');
    expect((t.amount, t.accountId), (1200000, 'bancolombia'));
    expect((await account('bancolombia')).balance, 2000000);
    expect(await owed(), [DateTime(2026, 12)]);

    await payments.reopen([_rent]);
    expect(await paid(), isEmpty);
    expect((await account('bancolombia')).balance, 3200000);
    expect(await owed(), [DateTime(2026, 11)]);
  });

  test('decirlo otra vez con otra cuenta lo descuenta una sola vez', () async {
    final (first, second) = (
      await account('bancolombia'),
      await account('nequi'),
    );
    await Future.wait([
      payments.pay(_rent, from: first),
      payments.pay(_rent, from: second),
    ]);
    expect((await paid()).single.accountId, 'nequi');
    expect((await account('bancolombia')).balance, 3200000);
    expect((await account('nequi')).balance, 850000 - 1200000);
  });

  test('si ya estaba en los movimientos, no anota otro gasto', () async {
    await payments.pay(_rent);
    expect(await paid(), isEmpty);
    expect(await owed(), [DateTime(2026, 12)]);
    await payments.reopen([_rent]);
    expect(await owed(), [DateTime(2026, 11)]);
  });

  test('varios meses vencidos se cierran y se reabren de una vez', () async {
    final now = DateTime(2027, 1, 5, 9);
    final late = [for (var n = 0; n < 3; n++) _rent.inMonths(n)];
    expect((await owed(now)).take(3), [for (final l in late) l.due]);
    await payments.close(late);
    expect(await owed(now), [DateTime(2027, 2)]);
    expect(await paid(), isEmpty);
    await payments.reopen(late);
    expect((await owed(now)).take(3), [for (final l in late) l.due]);
  });

  test('si el gasto no se puede quitar, el mes sigue pagado', () async {
    // Lo pagó con una cuenta y además dijo que ya estaba.
    await payments.pay(_rent, from: await account('bancolombia'));
    await payments.close([_rent]);
    movements.deletes = false;
    await expectLater(payments.reopen([_rent]), throwsException);
    expect(await paid(), hasLength(1));
    expect(c.read(settledPaymentsProvider), hasLength(1));
    expect(await owed(), [DateTime(2026, 12)]);
    movements.deletes = true;
    await payments.reopen([_rent]);
    expect(await paid(), isEmpty);
    expect(c.read(settledPaymentsProvider), isEmpty);
    expect((await account('bancolombia')).balance, 3200000);
  });
}

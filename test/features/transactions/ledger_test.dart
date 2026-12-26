import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/data/one_step.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/transactions/data/ledger.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:inti/features/transactions/domain/transfer_guess.dart';

DateTime _now() => DateTime(2026, 10, 24, 14, 45);
const _latency = Duration(milliseconds: 2);

/// Falla las próximas [failures] veces que se mueve un saldo.
class _Accounts extends MockAccountsRepository {
  _Accounts() : super(now: _now, latency: _latency);

  int failures = 0;

  void _maybeFail() {
    if (failures > 0) {
      failures--;
      throw Exception('sin red');
    }
  }

  @override
  Future<void> applyDelta(String accountId, int delta) {
    _maybeFail();
    return super.applyDelta(accountId, delta);
  }

  @override
  Future<void> revertDelta(String accountId, int delta) {
    _maybeFail();
    return super.revertDelta(accountId, delta);
  }
}

class _World {
  final accounts = _Accounts();
  final transactions = MockTransactionsRepository(now: _now, latency: _latency);
  late final ledger = Ledger(
    transactions: transactions,
    accounts: accounts,
    now: _now,
  );

  Future<List<Account>> all() => currentOf(accounts.watch());

  Future<Account> account(String id) async =>
      (await all()).firstWhere((a) => a.id == id);

  /// Lo que se puede dañar de una cuenta: saldo, corte y mínimo.
  Future<Map<String, (int, int?, int?)>> money() async => {
    for (final a in await all())
      a.id: (a.balance, a.statementBalance, a.minimumPayment),
  };

  Future<int> times(String id) async =>
      (await currentOf(transactions.watch())).where((t) => t.id == id).length;

  Future<Transaction> spend(String account, int amount) => ledger.record(
    kind: TransactionKind.expense,
    amount: amount,
    accountId: account,
    categoryId: Categories.other.id,
    ownership: Ownership.personal,
    title: 'Prueba',
  );
}

void main() {
  group('Deshacer deja todo como estaba', () {
    for (final account in ['bancolombia', 'nequi', 'visa', 'nu']) {
      for (final kind in [TransactionKind.expense, TransactionKind.income]) {
        test('${kind.label} en $account', () async {
          final w = _World();
          final before = await w.money();
          final tx = await w.ledger.record(
            kind: kind,
            amount: 100000,
            accountId: account,
            categoryId: Categories.other.id,
            ownership: Ownership.personal,
          );
          final after = await w.money();
          expect(after, isNot(before));

          await w.ledger.remove(tx);
          final undone = await w.money();
          // Un ingreso a una tarjeta también baja el mínimo, y de ese no
          // queda registro: es el único dato que no vuelve.
          expect(undone[account]!.$1, before[account]!.$1);
          expect(undone[account]!.$2, before[account]!.$2);
          if (kind == TransactionKind.expense) expect(undone, before);

          await w.ledger.restore(tx);
          expect((await w.money())[account]!.$1, after[account]!.$1);
        });
      }
    }

    test('una compra con tarjeta no cuenta como pago del corte', () async {
      final w = _World();
      final tx = await w.spend('visa', 100000);
      expect((await w.account('visa')).debt, 1420000);
      expect((await w.account('visa')).statementBalance, 1320000);
      await w.ledger.remove(tx);
      expect((await w.account('visa')).debt, 1320000);
      expect((await w.account('visa')).statementBalance, 1320000);
    });
  });

  group('Pedir dos veces lo mismo', () {
    test('deshacer un gasto dos veces lo quita una sola vez', () async {
      final w = _World();
      final before = await w.money();
      final tx = await w.spend('bancolombia', 50000);
      await Future.wait([w.ledger.remove(tx), w.ledger.remove(tx)]);
      await w.ledger.remove(tx);
      expect(await w.money(), before);
    });

    test('devolverlo dos veces no lo repite', () async {
      final w = _World();
      final tx = await w.spend('bancolombia', 50000);
      final after = await w.money();
      await w.ledger.remove(tx);
      await Future.wait([w.ledger.restore(tx), w.ledger.restore(tx)]);
      await w.ledger.restore(tx);
      expect(await w.money(), after);
      expect(await w.times(tx.id), 1);
    });
  });

  group('Si algo falla no queda nada a medias', () {
    test('al anotar', () async {
      final w = _World()..accounts.failures = 1;
      final before = await w.money();
      await expectLater(w.spend('nequi', 1000), throwsException);
      expect(await w.money(), before);
      expect(
        (await currentOf(w.transactions.watch()))
            .where((t) => t.title == 'Prueba'),
        isEmpty,
      );
    });

    test('al borrar: sigue ahí y se puede volver a intentar', () async {
      final w = _World();
      final before = await w.money();
      final tx = await w.spend('nequi', 1000);
      w.accounts.failures = 1;
      await expectLater(w.ledger.remove(tx), throwsException);
      expect(await w.times(tx.id), 1);
      await w.ledger.remove(tx);
      expect(await w.times(tx.id), 0);
      expect(await w.money(), before);
    });
  });

  group('Traslados', () {
    Future<Account> cash(_World w) => w.accounts.addManual(
      name: 'Efectivo',
      kind: AccountKind.cash,
      balance: 20000,
      ownership: Ownership.personal,
    );

    test(
      'un retiro del cajero sube el efectivo, y se puede deshacer',
      () async {
        final w = _World();
        final efectivo = await cash(w);
        // Lo trajo el banco: su saldo ya lo descuenta.
        final before = (await currentOf(w.transactions.watch()))
            .firstWhere((t) => t.id == 't8');
        final money = await w.money();
        final after = resolveTransfer(
          before,
          isTransfer: true,
          other: efectivo,
        );
        expect(after.isTransfer, isTrue);
        expect(after.counterpartId, efectivo.id);

        await w.ledger.change(before, after);
        expect((await w.account(efectivo.id)).balance, 20000 + before.amount);
        expect(
          (await w.account('bancolombia')).balance,
          money['bancolombia']!.$1,
        );

        // Repetirlo no lo suma otra vez.
        await w.ledger.change(before, after);
        expect((await w.account(efectivo.id)).balance, 20000 + before.amount);

        await w.ledger.change(after, before);
        expect(await w.money(), money);
      },
    );

    test('corregir a dónde llegó pasa la plata de una a otra', () async {
      final w = _World();
      final efectivo = await cash(w);
      final caja = await w.accounts.addManual(
        name: 'Caja fuerte',
        kind: AccountKind.cash,
        balance: 0,
        ownership: Ownership.personal,
      );
      final tx = await w.spend('nequi', 60000);
      final first = resolveTransfer(tx, isTransfer: true, other: efectivo);
      await w.ledger.change(tx, first);
      final second = first.copyWith(counterpartId: () => caja.id);
      await w.ledger.change(first, second);
      expect((await w.account(efectivo.id)).balance, 20000);
      expect((await w.account(caja.id)).balance, 60000);

      // Borrarlo devuelve las dos cuentas.
      await w.ledger.remove(second);
      expect((await w.account(caja.id)).balance, 0);
      expect((await w.account('nequi')).balance, 850000);
    });

    test('un ingreso marcado como traslado sigue siendo plata que llegó', () {
      final income = Transaction(
        id: 'i',
        title: 'Consignación',
        amount: 90000,
        kind: TransactionKind.income,
        accountId: 'nequi',
        categoryId: Categories.other.id,
        ownership: Ownership.personal,
        date: _now(),
      );
      final transfer = resolveTransfer(income, isTransfer: true);
      expect(transfer.signedAmount, 90000);
      expect(transfer.isIncome, isFalse);
      final back = resolveTransfer(transfer, isTransfer: false);
      expect(back.kind, TransactionKind.income);
    });
  });

  group('Tarjetas', () {
    const card = 'visa';

    test('pagar baja la deuda, el corte y el mínimo', () async {
      final w = _World();
      await w.accounts.applyDelta(card, 180000);
      final a = await w.account(card);
      expect(a.debt, 1140000);
      expect(a.statementBalance, 1140000);
      expect(a.minimumPayment, 0);
      expect(a.minimumCovered, isTrue);
    });

    test('pagar menos del mínimo deja el resto', () async {
      final w = _World();
      await w.accounts.applyDelta(card, 80000);
      expect((await w.account(card)).minimumPayment, 100000);
      expect((await w.account(card)).minimumCovered, isFalse);
    });
  });

  test('cambiar muchos movimientos es un solo cambio', () async {
    final w = _World();
    var emitted = 0;
    final sub = w.transactions.watch().listen((_) => emitted++);
    await Future<void>.delayed(_latency * 3);
    emitted = 0;
    final some = (await currentOf(w.transactions.watch()))
        .where((t) => t.accountId == 'nequi')
        .toList();
    await w.transactions.updateAll([
      for (final t in some) t.copyWith(ownership: Ownership.business),
    ]);
    await Future<void>.delayed(_latency * 3);
    expect(emitted, 1);
    expect(
      (await currentOf(w.transactions.watch()))
          .where((t) => t.accountId == 'nequi')
          .map((t) => t.ownership)
          .toSet(),
      {Ownership.business},
    );
    await sub.cancel();
  });
}

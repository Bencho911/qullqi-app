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

/// Guarda, pero las próximas [lost] veces la respuesta se pierde.
class _Transactions extends MockTransactionsRepository {
  _Transactions() : super(now: _now, latency: _latency);

  int lost = 0;

  @override
  Future<void> add(Transaction transaction) async {
    await super.add(transaction);
    if (lost-- > 0) throw Exception('se cortó la conexión');
  }
}

class _World {
  final accounts = _Accounts();
  final transactions = _Transactions();
  late final ledger = LocalLedger(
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
  group('Si se guardó y la respuesta se perdió', () {
    test('el saldo igual se mueve, una sola vez', () async {
      final w = _World();
      final before = (await w.account('nequi')).balance;
      w.transactions.lost = 1;
      final tx = await w.spend('nequi', 50000);
      expect(await w.times(tx.id), 1);
      expect((await w.account('nequi')).balance, before - 50000);
      await w.ledger.remove(tx);
      expect((await w.account('nequi')).balance, before);
    });

    test(
      'si tampoco se movió el saldo, no queda nada y se repite bien',
      () async {
        final w = _World();
        final before = (await w.account('nequi')).balance;
        Future<Transaction> send() => w.ledger.record(
          kind: TransactionKind.expense,
          amount: 50000,
          accountId: 'nequi',
          categoryId: Categories.other.id,
          ownership: Ownership.personal,
          requestId: 'uno',
        );
        w.transactions.lost = 1;
        w.accounts.failures = 1;
        await expectLater(send(), throwsException);
        expect(await w.times('m-uno'), 0);
        expect((await w.account('nequi')).balance, before);
        await send();
        expect(await w.times('m-uno'), 1);
        expect((await w.account('nequi')).balance, before - 50000);
      },
    );
  });

  group('Deshacer deja todo como estaba', () {
    test('también si la tarjeta quedó pagada de más', () async {
      final w = _World();
      final tx = await w.spend('nu', 600000);
      final debt = (await w.account('nu')).debt;
      // La pagó completa, y después borró ese gasto.
      await w.accounts.applyDelta('nu', debt);
      expect((await w.account('nu')).debt, 0);
      await w.ledger.remove(tx);
      final nu = await w.account('nu');
      expect(nu.debt, 0);
      expect(nu.netValue, 0);
      expect(nu.availableCredit, nu.creditLimit);
      await w.ledger.restore(tx);
      expect((await w.account('nu')).debt, 0);
    });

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

  group('Reintentar sin duplicar', () {
    Future<Transaction> send(_World w, String request, int amount) =>
        w.ledger.record(
          kind: TransactionKind.expense,
          amount: amount,
          accountId: 'nequi',
          categoryId: Categories.other.id,
          ownership: Ownership.personal,
          title: 'Prueba',
          requestId: request,
        );

    test('el mismo envío queda una vez y mueve la plata una vez', () async {
      final w = _World();
      final first = await send(w, 'a', 50000);
      // La respuesta se perdió y la persona vuelve a tocar el botón.
      final again = await send(w, 'a', 50000);
      expect(again.id, first.id);
      expect(await w.times(first.id), 1);
      expect((await w.account('nequi')).balance, 800000);
      // Otro gasto igual sí es otro gasto.
      final other = await send(w, 'b', 50000);
      expect(other.id, isNot(first.id));
      expect((await w.account('nequi')).balance, 750000);
    });

    test('aunque el primero todavía vaya en camino', () async {
      final w = _World();
      final both = await Future.wait([
        send(w, 'a', 50000),
        send(w, 'a', 50000),
      ]);
      expect(both.first.id, both.last.id);
      expect(await w.times(both.first.id), 1);
      expect((await w.account('nequi')).balance, 800000);
    });

    test('si la primera vez no quedó, la segunda sí', () async {
      final w = _World()..accounts.failures = 1;
      await expectLater(send(w, 'a', 50000), throwsException);
      final saved = await send(w, 'a', 50000);
      expect(await w.times(saved.id), 1);
      expect((await w.account('nequi')).balance, 800000);
    });

    test('un extracto enviado dos veces entra una', () async {
      final w = _World();
      final before = (await currentOf(w.transactions.watch())).length;
      final lines = [
        for (var i = 0; i < 3; i++)
          Transaction(
            id: 'x-1-$i',
            title: 'Compra $i',
            amount: 1000 + i,
            kind: TransactionKind.expense,
            accountId: 'nequi',
            categoryId: Categories.other.id,
            ownership: Ownership.personal,
            date: DateTime(2026, 9, 3),
            source: TransactionSource.imported,
          ),
      ];
      await w.transactions.addAll(lines);
      await w.transactions.addAll(lines);
      expect(await currentOf(w.transactions.watch()), hasLength(before + 3));
    });
  });

  group('Quitar muchos de una vez', () {
    Transaction imported(String id, {String title = 'Compra'}) => Transaction(
      id: id,
      title: title,
      amount: 30000,
      kind: TransactionKind.expense,
      accountId: 'nequi',
      categoryId: Categories.other.id,
      ownership: Ownership.personal,
      date: DateTime(2026, 9, 3),
      source: TransactionSource.imported,
    );

    test('salen todos en un solo cambio y nadie más se mueve', () async {
      final w = _World();
      final before = await w.money();
      final all = [for (var i = 0; i < 120; i++) imported('x$i')];
      await w.transactions.addAll(all);
      var emitted = 0;
      final sub = w.transactions.watch().listen((_) => emitted++);
      // Lo que ya había, que con el computador ocupado puede tardar.
      while (emitted == 0) {
        await Future<void>.delayed(_latency);
      }
      emitted = 0;
      await w.ledger.removeAll(all.map((t) => t.id));
      await Future<void>.delayed(_latency * 3);
      expect(emitted, 1);
      expect(
        (await currentOf(w.transactions.watch()))
            .where((t) => t.source == TransactionSource.imported),
        isEmpty,
      );
      // Un extracto nunca movió los saldos, y quitarlo tampoco.
      expect(await w.money(), before);
      // Pedirlo otra vez no hace nada.
      await w.ledger.removeAll(all.map((t) => t.id));
      expect(await w.money(), before);
      await sub.cancel();
    });

    test('lo que después se marcó como traslado devuelve su saldo', () async {
      final w = _World();
      final cash = await w.accounts.addManual(
        name: 'Efectivo',
        kind: AccountKind.cash,
        balance: 20000,
        ownership: Ownership.personal,
      );
      final a = imported('a');
      await w.transactions.addAll([a, imported('b')]);
      await w.ledger.change(
        a,
        resolveTransfer(a, isTransfer: true, other: cash),
      );
      expect((await w.account(cash.id)).balance, 50000);
      // Con los ids basta: se quitan como están ahora, no como llegaron.
      w.accounts.failures = 1;
      await expectLater(w.ledger.removeAll(['a', 'b']), throwsException);
      expect((await w.times('a'), await w.times('b')), (1, 1));
      expect((await w.account(cash.id)).balance, 50000);
      await w.ledger.removeAll(['a', 'b']);
      expect((await w.times('a'), await w.times('b')), (0, 0));
      expect((await w.account(cash.id)).balance, 20000);
    });

    test('lo que trajo el banco no se quita', () async {
      final w = _World();
      await expectLater(w.ledger.removeAll(['t1']), throwsStateError);
      expect(await w.times('t1'), 1);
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
    // Espera el cambio, no el reloj: con el computador ocupado tarda más.
    Future<void> heard() async {
      while (emitted == 0) {
        await Future<void>.delayed(_latency);
      }
    }

    await heard();
    emitted = 0;
    final some = (await currentOf(w.transactions.watch()))
        .where((t) => t.accountId == 'nequi')
        .toList();
    await w.transactions.updateAll([
      for (final t in some) t.copyWith(ownership: Ownership.business),
    ]);
    await heard();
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

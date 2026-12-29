import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/data/one_step.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/transactions/data/ledger.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

import '../../helpers/pump.dart';

DateTime _now() => testNow;

/// Un gasto de $50.000 que mueve el saldo de Nequi.
Transaction _expense(String id, {String accountId = 'nequi'}) => Transaction(
  id: id,
  title: 'Tienda',
  amount: 50000,
  kind: TransactionKind.expense,
  accountId: accountId,
  categoryId: 'mercado',
  ownership: Ownership.personal,
  date: testNow,
  source: TransactionSource.notice,
);

/// «Hoy tengo esto»: la persona corrige el saldo de una cuenta.
void main() {
  late MockAccountsRepository accounts;
  late MockTransactionsRepository transactions;
  late LocalLedger ledger;

  setUp(() {
    accounts = MockAccountsRepository(now: _now, latency: Duration.zero);
    transactions = MockTransactionsRepository(
      now: _now,
      latency: Duration.zero,
    );
    ledger = LocalLedger(
      transactions: transactions,
      accounts: accounts,
      now: _now,
    );
  });

  Future<Account> account(String id) async =>
      (await currentOf(accounts.watch())).firstWhere((a) => a.id == id);
  Future<int> balance(String id) async => (await account(id)).balance;

  test('queda el que dijo, al día de hoy, y las demás igual', () async {
    // Su permiso venció hace dos días.
    expect((await account('davivienda')).lastSync.isBefore(testNow), isTrue);
    await accounts.sayBalance('davivienda', 1900000);
    final said = await account('davivienda');
    expect((said.balance, said.lastSync), (1900000, testNow));
    expect(await balance('nequi'), 850000);
  });

  test(
    'de una tarjeta es la deuda, y del corte no falta más que eso',
    () async {
      Future<(int, int?)> card() async {
        final a = await account('visa');
        return (a.balance, a.statementBalance);
      }

      expect(await card(), (1320000, 1320000));
      await accounts.sayBalance('visa', 2000000);
      expect(await card(), (2000000, 1320000));
      await accounts.sayBalance('visa', 900000);
      expect(await card(), (900000, 900000));
      // Pagó de más: la tarjeta le quedó debiendo.
      await accounts.sayBalance('visa', -50000);
      expect(await card(), (-50000, 0));
    },
  );

  group('Lo que ya estaba anotado venía incluido', () {
    test('borrarlo, devolverlo o corregirlo no mueve el saldo', () async {
      final t = _expense('a');
      await ledger.post(t);
      await accounts.sayBalance('nequi', 700000);
      await ledger.remove(t);
      expect(await balance('nequi'), 700000);
      await ledger.restore(t);
      expect(await balance('nequi'), 700000);
      await ledger.change(t, t.copyWith(amount: 5000));
      expect(await balance('nequi'), 700000);
      await ledger.removeAll(['a']);
      expect(await balance('nequi'), 700000);
    });

    test('también lo que venía de antes de abrir la app', () async {
      final t = _expense('a');
      await transactions.add(t);
      await accounts.sayBalance('nequi', 700000);
      await ledger.change(t, t.copyWith(amount: 5000));
      await ledger.remove(t);
      expect(await balance('nequi'), 700000);
    });

    test(
      'lo que se anota después sí lo mueve, y borrarlo lo devuelve',
      () async {
        await ledger.post(_expense('antes'));
        await accounts.sayBalance('nequi', 700000);
        await ledger.post(_expense('después'));
        expect(await balance('nequi'), 650000);
        await ledger.removeAll(['antes', 'después']);
        expect(await balance('nequi'), 700000);
      },
    );

    test('pasarlo a otra cuenta solo cambia la otra', () async {
      final t = _expense('a');
      await ledger.post(t);
      await accounts.sayBalance('nequi', 700000);
      final moved = t.copyWith(accountId: 'daviplata');
      await ledger.change(t, moved);
      expect(await balance('nequi'), 700000);
      expect(await balance('daviplata'), 1400000);
      await ledger.change(moved, t);
      expect(await balance('nequi'), 700000);
      expect(await balance('daviplata'), 1450000);
    });

    test(
      'volver a pagar lo que se había deshecho cuenta en el de hoy',
      () async {
        final t = _expense('pago-fijo-gas@2026-11-1');
        await ledger.post(t);
        await ledger.remove(t);
        await accounts.sayBalance('nequi', 700000);
        await ledger.post(t);
        expect(await balance('nequi'), 650000);
      },
    );

    test('si se corrige otra vez, vale el último', () async {
      final t = _expense('a');
      await accounts.sayBalance('nequi', 700000);
      await ledger.post(t);
      await accounts.sayBalance('nequi', 640000);
      await ledger.remove(t);
      expect(await balance('nequi'), 640000);
    });
  });
}

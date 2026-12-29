import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/move_money/data/money_mover.dart';
import 'package:inti/features/move_money/domain/card_amounts.dart';
import 'package:inti/features/move_money/domain/move.dart';
import 'package:inti/features/transactions/data/ledger.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

void main() {
  final now = DateTime(2026, 10, 24, 14, 45);
  late MockAccountsRepository accounts;
  late MockTransactionsRepository transactions;
  late LocalLedger ledger;

  setUp(() {
    accounts = MockAccountsRepository(now: () => now, latency: Duration.zero);
    transactions = MockTransactionsRepository(
      now: () => now,
      latency: Duration.zero,
    );
    ledger = LocalLedger(
      transactions: transactions,
      accounts: accounts,
      now: () => now,
    );
  });

  Future<Map<String, Account>> snapshot() async => {
    for (final a in await accounts.watch().first) a.id: a,
  };

  group('Validación', () {
    test('cada problema se detecta antes de intentar', () async {
      final a = await snapshot();
      MoveProblem? v(String f, String t, int n) =>
          validateMove(from: a[f], to: a[t], amount: n);
      expect(v('nequi', 'bancolombia', 0), MoveProblem.noAmount);
      expect(v('nequi', 'nequi', 1000), MoveProblem.sameAccount);
      expect(v('visa', 'nequi', 1000), MoveProblem.sourceIsCard);
      expect(v('davivienda', 'nequi', 1000), MoveProblem.sourceDisconnected);
      expect(v('nequi', 'bancolombia', 900000), MoveProblem.insufficientFunds);
      expect(v('nu', 'visa', 1), MoveProblem.sourceIsCard);
      expect(v('bancolombia', 'nu', 500000), MoveProblem.overCardDebt);
      expect(v('nequi', 'bancolombia', 300000), isNull);
      // Daviplata (negocio) también tiene autorizado mover plata.
      expect(v('daviplata', 'nequi', 1000), isNull);
    });

    test('lo de la cuenta de origen se dice antes que el monto', () async {
      final a = await snapshot();
      expect(
        validateMove(from: a['davivienda'], to: a['nequi'], amount: 0),
        MoveProblem.sourceDisconnected,
      );
      expect(
        validateMove(from: null, to: a['nequi'], amount: 1000),
        MoveProblem.missingAccount,
      );
    });

    test('el mensaje trae la cifra para corregir', () async {
      final a = await snapshot();
      expect(
        moveProblemMessage(MoveProblem.insufficientFunds, from: a['nequi']),
        r'En Nequi hay $850.000. Baja el monto o elige otra cuenta.',
      );
    });

    test('el tope es por traslado, y así se dice', () async {
      final a = await snapshot();
      expect(
        moveProblemMessage(MoveProblem.overLimit),
        r'Desde Inti puedes mover hasta $5.000.000 por traslado. Para más, '
        'usa la app de tu banco.',
      );
      // Al pagar una tarjeta, todo dice pagar.
      expect(
        moveProblemMessage(MoveProblem.overLimit, to: a['visa']),
        r'Desde Inti puedes pagar hasta $5.000.000 de una vez. Para más, usa '
        'la app de tu banco.',
      );
      for (final p in MoveProblem.values) {
        expect(moveProblemMessage(p), isNot(contains('al día')));
      }
    });

    test('no deja pasar un traslado de más del tope', () {
      final rich = Account(
        id: 'x',
        institution: 'Banco',
        kind: AccountKind.savings,
        last4: '0000',
        ownership: Ownership.personal,
        balance: 9000000,
        status: ConnectionStatus.connected,
        lastSync: now,
        paymentsEnabled: true,
      );
      final other = Account(
        id: 'y',
        institution: 'Otro',
        kind: AccountKind.savings,
        last4: '1111',
        ownership: Ownership.personal,
        balance: 0,
        status: ConnectionStatus.connected,
        lastSync: now,
      );
      expect(
        validateMove(from: rich, to: other, amount: moveLimit + 1),
        MoveProblem.overLimit,
      );
      expect(validateMove(from: rich, to: other, amount: moveLimit), isNull);
    });

    test('a una cuenta que se lleva a mano no llega ningún banco', () async {
      final cash = await accounts.addManual(
        name: 'Efectivo',
        kind: AccountKind.cash,
        balance: 0,
        ownership: Ownership.personal,
      );
      final coop = await accounts.addManual(
        name: 'Confiar',
        kind: AccountKind.savings,
        balance: 0,
        ownership: Ownership.personal,
      );
      final a = await snapshot();
      // Se dice sin esperar al monto: con cualquiera es igual.
      for (final amount in [0, 100000]) {
        expect(
          validateMove(from: a['bancolombia'], to: cash, amount: amount),
          MoveProblem.destinationManual,
        );
      }
      expect(MoveProblem.destinationManual.blocksDestination, isTrue);
      expect(MoveProblem.destinationManual.blocksSource, isFalse);
      // El retiro ya queda anotado cuando lo trae el banco: no se promete otra
      // cosa ni se pide anotarlo dos veces.
      expect(
        moveProblemMessage(MoveProblem.destinationManual, to: cash),
        'Desde aquí no se manda plata a Efectivo. Saca del cajero: el retiro '
        'llega solo a Movimientos y ahí dices que fue un traslado a Efectivo.',
      );
      expect(
        moveProblemMessage(MoveProblem.destinationManual, to: coop),
        allOf(contains('app de tu banco'), isNot(contains('cajero'))),
      );
    });
  });

  group('El 4x1000 al mover todo', () {
    test('lo que se mueve y el impuesto caben justo en el saldo', () {
      expect(allButGmf(3200000), 3187251);
      expect(gmfOf(3187251), 12749);
      for (final balance in [0, 1, 249, 250, 251, 1000, 85400, 850000]) {
        final amount = allButGmf(balance);
        expect(amount + gmfOf(amount), lessThanOrEqualTo(balance));
        // Un peso más ya no cabría.
        expect(amount + 1 + gmfOf(amount + 1), greaterThan(balance));
      }
    });

    test('la orden avisa cuando lo que queda no alcanza', () async {
      final a = await snapshot();
      MoveOrder order(int amount) => MoveOrder(
        from: a['bancolombia']!,
        to: a['nequi']!,
        amount: amount,
        requestId: 'x',
      );
      expect(order(3200000).shortForGmf, isTrue);
      expect(order(3195000).shortForGmf, isTrue);
      expect(order(allButGmf(3200000)).shortForGmf, isFalse);
      expect(order(300000).shortForGmf, isFalse);
    });
  });

  group('Mover plata', () {
    MockMoneyMover mover() => MockMoneyMover(
      accounts: accounts,
      transactions: transactions,
      ledger: ledger,
      now: () => now,
      latency: Duration.zero,
    );

    test('entre cuentas: sale de una y llega a la otra', () async {
      final a = await snapshot();
      final r = await mover().move(
        from: a['nequi']!,
        to: a['bancolombia']!,
        amount: 300000,
      );
      expect(r.status, MoveStatus.done); // Nequi confirma al instante
      final b = await snapshot();
      expect(b['nequi']!.balance, 850000 - 300000);
      expect(b['bancolombia']!.balance, 3200000 + 300000);
      final txs = await transactions.watch().first;
      expect(txs.first.kind, TransactionKind.transfer);
      expect(txs.first.title, 'De Nequi a Bancolombia');
    });

    test('pagar una tarjeta baja la deuda y el corte', () async {
      final a = await snapshot();
      final r = await mover().move(
        from: a['bancolombia']!,
        to: a['visa']!,
        amount: 320000,
      );
      expect(r.status, MoveStatus.pending); // banco tradicional
      final b = await snapshot();
      expect(b['visa']!.debt, 1320000 - 320000);
      expect(b['visa']!.statementBalance, 1000000);
      expect(b['bancolombia']!.balance, 3200000 - 320000);
    });

    test('la misma orden, repetida, se ejecuta una sola vez', () async {
      final a = await snapshot();
      final bank = mover();
      Future<MoveResult> send() => bank.move(
        from: a['nequi']!,
        to: a['bancolombia']!,
        amount: 100000,
        requestId: 'orden-1',
      );
      final first = await send();
      final second = await send();
      expect(second.reference, first.reference);
      expect((await snapshot())['nequi']!.balance, 750000);
    });

    test('si se pierde la respuesta, la plata sí pudo salir', () async {
      final a = await snapshot();
      final bank = mover();
      Future<MoveResult> send() => bank.move(
        from: a['nequi']!,
        to: a['bancolombia']!,
        amount: 100014,
        requestId: 'orden-2',
      );
      await expectLater(send(), throwsA(isNot(isA<MoveNotSent>())));
      expect((await snapshot())['nequi']!.balance, 850000 - 100014);
      // Con el mismo número, volver a mandarla no la repite.
      expect((await send()).status, MoveStatus.done);
      expect((await snapshot())['nequi']!.balance, 850000 - 100014);
    });

    test('si no alcanza a salir, no se mueve nada', () async {
      final a = await snapshot();
      await expectLater(
        mover().move(from: a['nequi']!, to: a['bancolombia']!, amount: 100015),
        throwsA(isA<MoveNotSent>()),
      );
      expect((await snapshot())['nequi']!.balance, 850000);
    });

    test('a Efectivo ni se manda la orden', () async {
      final cash = await accounts.addManual(
        name: 'Efectivo',
        kind: AccountKind.cash,
        balance: 20000,
        ownership: Ownership.personal,
      );
      final a = await snapshot();
      await expectLater(
        mover().move(from: a['nequi']!, to: cash, amount: 100000),
        throwsA(isA<MoveNotSent>()),
      );
      final b = await snapshot();
      expect(b['nequi']!.balance, 850000);
      expect(b[cash.id]!.balance, 20000);
      expect(
        (await transactions.watch().first).where((t) => t.amount == 100000),
        isEmpty,
      );
    });

    test('si el banco rechaza no se mueve nada', () async {
      final a = await snapshot();
      final r = await mover().move(
        from: a['nequi']!,
        to: a['bancolombia']!,
        amount: 100013,
      );
      expect(r.status, MoveStatus.rejected);
      expect(r.reason, isNotEmpty);
      final b = await snapshot();
      expect(b['nequi']!.balance, 850000);
    });
  });

  group('Cuánto pagar de una tarjeta', () {
    Account card({int debt = 1000000, int? statement, int? minimum}) => Account(
      id: 'c',
      institution: 'Banco',
      kind: AccountKind.creditCard,
      last4: '1234',
      ownership: Ownership.personal,
      balance: debt,
      statementBalance: statement,
      minimumPayment: minimum,
      status: ConnectionStatus.connected,
      lastSync: now,
    );

    test('total y mínimo, y todo si debe más que lo de este mes', () {
      expect(cardAmounts(card(statement: 600000, minimum: 80000)), {
        CardAmount.total: 600000,
        CardAmount.minimum: 80000,
        CardAmount.everything: 1000000,
      });
    });

    test('no salen opciones que dicen lo mismo', () {
      expect(cardAmounts(card(statement: 1000000)), {
        CardAmount.total: 1000000,
      });
      // El mínimo no puede pasar de lo que falta.
      expect(cardAmounts(card(debt: 50000, statement: 50000, minimum: 80000)), {
        CardAmount.total: 50000,
      });
      expect(cardAmounts(card(debt: 0, statement: 0)), isEmpty);
    });

    test('ya pagó lo de este mes: queda pagar todo', () {
      expect(cardAmounts(card(statement: 0, minimum: 80000)), {
        CardAmount.everything: 1000000,
      });
    });

    test('con el mínimo cubierto ya no se ofrece pagarlo otra vez', () {
      final paid = card(statement: 600000, minimum: 80000).applyDelta(80000);
      expect(paid.minimumCovered, isTrue);
      expect(cardAmounts(paid), {
        CardAmount.total: 520000,
        CardAmount.everything: 920000,
      });
    });

    test('el mínimo de cada mes no baja por pagar el de este', () {
      final before = card(statement: 600000, minimum: 80000);
      final part = before.applyDelta(30000);
      expect(part.minimumPayment, 50000);
      expect(part.monthlyMinimum, 80000);
      final all = part.applyDelta(100000);
      expect(all.minimumPayment, 0);
      expect(all.monthlyMinimum, 80000);
      // Deshacer ese pago lo vuelve a pedir.
      expect(before.applyDelta(80000).revertDelta(80000).minimumPayment, 80000);
      // Si llegó en cero no se sabe cuánto pide: no se inventa que es cero.
      expect(card(statement: 600000, minimum: 0).monthlyMinimum, isNull);
    });

    test(
      'la orden dice cómo queda cada cuenta y cuánto puede costar',
      () async {
        final a = await snapshot();
        final order = MoveOrder(
          from: a['bancolombia']!,
          to: a['visa']!,
          amount: 320000,
          requestId: 'x',
        );
        expect(order.paysCard, isTrue);
        expect(order.fromAfter, 2880000);
        expect(order.toAfter, 1000000);
        expect(order.gmf, 1280);
      },
    );
  });

  group('Libro de movimientos manuales', () {
    test('un gasto baja el saldo y borrarlo lo devuelve', () async {
      final tx = await ledger.record(
        kind: TransactionKind.expense,
        amount: 50000,
        accountId: 'nequi',
        categoryId: 'mercado',
        ownership: Ownership.personal,
      );
      expect(tx.title, 'Mercado'); // sin comercio, usa la categoría
      expect(tx.canDelete, isTrue);
      expect((await snapshot())['nequi']!.balance, 800000);
      await ledger.remove(tx);
      expect((await snapshot())['nequi']!.balance, 850000);
    });

    test('un gasto con tarjeta sube la deuda', () async {
      await ledger.record(
        kind: TransactionKind.expense,
        amount: 80000,
        accountId: 'nu',
        categoryId: 'salidas',
        ownership: Ownership.personal,
        title: '  Crepes & Waffles ',
      );
      expect((await snapshot())['nu']!.debt, 530000);
      final txs = await transactions.watch().first;
      expect(txs.first.title, 'Crepes & Waffles');
    });

    test('un ingreso sube el saldo', () async {
      await ledger.record(
        kind: TransactionKind.income,
        amount: 200000,
        accountId: 'bancolombia',
        categoryId: 'honorarios',
        ownership: Ownership.personal,
      );
      expect((await snapshot())['bancolombia']!.balance, 3400000);
    });
  });
}

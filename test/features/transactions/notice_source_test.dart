import 'dart:async';

import 'package:flutter/material.dart' show Size;
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderContainer;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/data/one_step.dart';
import 'package:inti/core/money/currency.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/anomalies/domain/anomalies.dart';
import 'package:inti/features/recurring/domain/recurring.dart';
import 'package:inti/features/transactions/data/ledger.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/known_days.dart';
import 'package:inti/features/transactions/domain/merchant_history.dart';
import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:inti/features/transactions/domain/transfer_guess.dart';

import '../../helpers/actions.dart';
import '../../helpers/money_flows.dart';
import '../../helpers/pump.dart';

DateTime _now() => testNow;

/// Un gasto de Nequi que trajo un aviso.
Transaction _notice({
  String id = 'aviso-1',
  String title = 'Rappi',
  int amount = 50000,
  String categoryId = 'otros',
  DateTime? date,
  ForeignAmount? original,
}) => Transaction(
  id: id,
  title: title,
  amount: amount,
  kind: TransactionKind.expense,
  accountId: 'nequi',
  categoryId: categoryId,
  ownership: Ownership.personal,
  date: date ?? testNow,
  source: TransactionSource.notice,
  original: original,
);

class _World {
  final accounts = MockAccountsRepository(now: _now, latency: Duration.zero);
  final transactions = MockTransactionsRepository(
    now: _now,
    latency: Duration.zero,
  );
  late final ledger = LocalLedger(
    transactions: transactions,
    accounts: accounts,
    now: _now,
  );

  Future<int> balance(String id) async =>
      (await currentOf(accounts.watch())).firstWhere((a) => a.id == id).balance;

  Future<Transaction?> saved(String id) async =>
      (await currentOf(transactions.watch()))
          .where((t) => t.id == id)
          .firstOrNull;
}

void main() {
  group('Lo que trajo un aviso, en el libro', () {
    test('mueve el saldo, y borrarlo lo devuelve', () async {
      final w = _World();
      final t = _notice();
      await w.ledger.post(t);
      expect(await w.balance('nequi'), 800000);
      await w.ledger.remove(t);
      expect(await w.saved(t.id), isNull);
      expect(await w.balance('nequi'), 850000);
      await w.ledger.restore(t);
      expect(await w.balance('nequi'), 800000);
      await w.ledger.removeAll([t.id]);
      expect(await w.balance('nequi'), 850000);
    });

    test('si se leyó mal, corregirlo deja bien los saldos', () async {
      final w = _World();
      final t = _notice(amount: 5000000);
      await w.ledger.post(t);
      final right = t.copyWith(
        amount: 50000,
        title: 'Rappi Turbo',
        accountId: 'visa',
        date: DateTime(2026, 10, 23, 9),
      );
      await w.ledger.change(t, right);
      final saved = (await w.saved(t.id))!;
      expect(
        (saved.amount, saved.title, saved.accountId, saved.date),
        (50000, 'Rappi Turbo', 'visa', DateTime(2026, 10, 23, 9)),
      );
      expect(saved.source, TransactionSource.notice);
      expect(await w.balance('nequi'), 850000);
      expect(await w.balance('visa'), 1370000);
      // Y deshacerlo, como estaba.
      await w.ledger.change(right, t);
      expect(await w.balance('nequi'), 850000 - 5000000);
      expect(await w.balance('visa'), 1320000);
    });

    test('corregirlo no pisa lo que se cambió mientras tanto', () async {
      final w = _World();
      final t = _notice();
      await w.ledger.post(t);
      await Future.wait([
        w.ledger.change(t, t.copyWith(note: 'Con Laura')),
        w.ledger.change(t, t.copyWith(amount: 40000)),
        w.ledger.change(t, t.copyWith(categoryId: 'salidas')),
      ]);
      final saved = (await w.saved(t.id))!;
      expect(
        (saved.note, saved.amount, saved.categoryId),
        ('Con Laura', 40000, 'salidas'),
      );
      expect(await w.balance('nequi'), 810000);
    });

    test('un retiro que era para el efectivo mueve las dos puntas', () async {
      final w = _World();
      final cash = await w.accounts.addManual(
        name: 'Efectivo',
        kind: AccountKind.cash,
        balance: 20000,
        ownership: Ownership.personal,
      );
      final t = _notice(title: 'Retiro en cajero');
      await w.ledger.post(t);
      final transfer = resolveTransfer(t, isTransfer: true, other: cash);
      await w.ledger.change(t, transfer);
      expect(await w.balance('nequi'), 800000);
      expect(await w.balance(cash.id), 70000);
      await w.ledger.remove(transfer);
      expect(await w.balance('nequi'), 850000);
      expect(await w.balance(cash.id), 20000);
    });
  });

  test('se puede borrar, y no siempre dice dónde fue', () {
    expect(_notice().canDelete, isTrue);
    expect(_notice().hasMerchant, isTrue);
    expect(_notice(title: 'Transferencia a •1234').hasMerchant, isTrue);
    final purchases = [
      for (var d = 1; d <= 3; d++)
        _notice(id: 'a$d', title: 'Compra', date: DateTime(2026, 10, d)),
    ];
    expect(purchases.first.hasMerchant, isFalse);
    // "Tus 3 pagos aquí" juntaría compras de sitios distintos.
    expect(MerchantHistory.of(purchases.first, purchases), isNull);
  });

  group('Cuenta como lo que trae el banco', () {
    test('dos iguales son un posible cobro doble', () {
      final twice = [
        for (final h in [9, 10])
          _notice(id: 'a$h', date: DateTime(2026, 10, 24, h)),
      ];
      final found = detectAnomalies(twice, testNow).single;
      expect((found.kind, found.twin?.id), (AnomalyKind.duplicate, 'a9'));
      // Lo que anotó la persona y después avisó el banco es el mismo.
      final byHand = Transaction(
        id: 'm-1',
        title: 'Rappi',
        amount: 50000,
        kind: TransactionKind.expense,
        accountId: 'nequi',
        categoryId: 'otros',
        ownership: Ownership.personal,
        date: DateTime(2026, 10, 24, 9),
        source: TransactionSource.manual,
      );
      expect(detectAnomalies([byHand, twice.last], testNow), isEmpty);
    });

    test('uno muy alto se dice, si se sabe dónde fue', () {
      List<Anomaly> after(String title) => detectAnomalies([
        for (var d = 1; d <= 3; d++)
          _notice(
            id: 'a$d',
            title: title,
            amount: 30000,
            date: DateTime(2026, 10, d),
          ),
        _notice(title: title, amount: 300000),
      ], testNow);
      expect(after('Rappi').single.kind, AnomalyKind.unusual);
      // "Compra" no es un sitio: no hay con qué comparar.
      expect(after('Compra'), isEmpty);
    });

    test('lo que llega cada mes se repite', () {
      final found = detectRecurring([
        for (final m in [9, 10])
          _notice(
            id: 'a$m',
            title: 'Netflix',
            amount: 38900,
            categoryId: 'suscripciones',
            date: DateTime(2026, m, 20),
          ),
      ], testNow);
      expect(found.single.title, 'Netflix');
    });
  });

  group('De qué días se sabe', () {
    Account nequi(ConnectionStatus status, {DateTime? lastSync}) => Account(
      id: 'nequi',
      institution: 'Nequi',
      kind: AccountKind.wallet,
      last4: '',
      ownership: Ownership.personal,
      balance: 0,
      status: status,
      lastSync: lastSync ?? testNow,
    );
    // Se empezó a leer el 1 de octubre, y el último llegó el 5.
    final all = [
      for (final d in [1, 5])
        _notice(id: 'a$d', date: DateTime(2026, 10, d, 10)),
    ];
    KnownDays known(Account a) => KnownDays.of(all, testNow, accounts: [a]);
    final (first, last) = (DateTime(2026, 10), DateTime(2026, 10, 24));

    test('mientras el teléfono los lee, de todos desde el primero', () {
      final k = known(nequi(ConnectionStatus.connected));
      // Del 5 a hoy no hubo avisos: no gastó.
      expect(k.countIn(first, last), 24);
      expect(k.has(DateTime(2026, 9, 30)), isFalse);
    });

    test('si dejó de leerlos, hasta la última vez que los leyó', () {
      final k = known(
        nequi(
          ConnectionStatus.needsReconnect,
          lastSync: DateTime(2026, 10, 10, 8),
        ),
      );
      expect(k.countIn(first, last), 10);
      expect(k.lost('nequi', first, last), isTrue);
    });

    test('si ahora la lleva la persona, hasta el último aviso', () {
      final k = known(nequi(ConnectionStatus.manual));
      expect(k.countIn(first, last), 5);
      expect(k.lost('nequi', first, last), isTrue);
    });
  });

  group('El detalle', () {
    Future<ProviderContainer> open(WidgetTester tester, Transaction t) {
      final repo = MockTransactionsRepository(
        now: _now,
        latency: Duration.zero,
      );
      unawaited(repo.add(t));
      return openAt(
        tester,
        Routes.transaction(t.id),
        size: const Size(390, 1700),
        overrides: [transactionsRepositoryProvider.overrideWith((_) => repo)],
      );
    }

    testWidgets('dice de dónde salió, y deja eliminarlo y devolverlo', (
      tester,
    ) async {
      final container = await open(tester, _notice(title: 'Tienda Ruda'));
      expect(
        find.textContaining('Lo leímos en un aviso de tu banco.'),
        findsOneWidget,
      );
      expect(find.textContaining('pero no eliminarlo'), findsNothing);
      int balance() => accountOf(container, 'nequi').balance;
      final before = balance();
      await tapText(tester, 'Eliminar movimiento');
      expect(find.text('Eliminamos Tienda Ruda'), findsOneWidget);
      expect(balance(), before + 50000);
      await tapText(tester, 'Deshacer');
      expect(balance(), before);
    });

    testWidgets('una compra en dólares dice cuántos fueron', (tester) async {
      final container = await open(
        tester,
        _notice(
          title: 'Figma',
          amount: 70438,
          original: (currency: Currency.usd, amount: 17.18),
        ),
      );
      expect(find.text(r'−$70.438'), findsWidgets);
      expect(
        find.text(
          'Fueron USD 17,18, al cambio de ese día. '
          'Sábado, 24 de octubre, 14:45',
        ),
        findsOneWidget,
      );
      // Cambiarle algo no lo olvida.
      await tapText(tester, 'Categoría');
      await tapText(tester, 'Software');
      final saved = container
          .read(transactionsProvider)
          .requireValue
          .firstWhere((t) => t.id == 'aviso-1');
      expect(saved.categoryId, 'software');
      expect(saved.original, (currency: Currency.usd, amount: 17.18));
      expect(find.textContaining('Fueron USD 17,18'), findsOneWidget);
    });

    testWidgets('si no dice dónde fue, no ofrece una regla', (tester) async {
      await open(tester, _notice(title: 'Compra'));
      expect(find.text('Crear una regla con este comercio'), findsNothing);
      await tapText(tester, 'Categoría');
      expect(find.text('Usar siempre para este comercio'), findsNothing);
    });
  });
}

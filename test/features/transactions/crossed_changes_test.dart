import 'dart:async';
import 'dart:math';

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

/// Un servidor que contesta cuando quiere: a veces no guarda, y a veces guarda
/// y se pierde la respuesta.
class _Server extends MockTransactionsRepository {
  _Server(this._random, {this.failing = 0})
    : super(now: _now, latency: Duration.zero);

  final Random _random;

  /// Qué tan seguido falla, de 0 a 1.
  final double failing;
  bool failed = false;

  Future<void> _send(Future<void> Function() save) async {
    await Future<void>.delayed(Duration(microseconds: _random.nextInt(1500)));
    final fails = _random.nextDouble() < failing;
    if (fails) failed = true;
    if (!fails || _random.nextBool()) await save();
    if (fails) throw Exception('sin red');
  }

  @override
  Future<void> update(Transaction transaction) =>
      _send(() => super.update(transaction));

  @override
  Future<void> delete(String id) => _send(() => super.delete(id));
}

/// Un movimiento y dos cuentas que se llevan a mano, donde puede llegar.
class _World {
  _World(this.random, {double failing = 0})
    : server = _Server(random, failing: failing);

  final Random random;
  final _Server server;
  final accounts = MockAccountsRepository(now: _now, latency: Duration.zero);
  late final ledger = LocalLedger(
    transactions: server,
    accounts: accounts,
    now: _now,
  );
  late final Account cash;
  late final Account box;
  late final Map<String, int> _start;

  Future<Map<String, int>> _balances() async => {
    for (final a in await currentOf(accounts.watch())) a.id: a.balance,
  };

  Future<void> open(Transaction t) async {
    Future<Account> held(String name) => accounts.addManual(
      name: name,
      kind: AccountKind.cash,
      balance: 0,
      ownership: Ownership.personal,
    );
    cash = await held('Efectivo');
    box = await held('Caja');
    _start = await _balances();
    await ledger.post(t);
  }

  Future<Transaction?> saved(String id) async =>
      (await currentOf(server.watch())).where((t) => t.id == id).firstOrNull;

  /// Los saldos dicen lo mismo que el movimiento guardado.
  Future<void> expectBalanced(String id, {String? reason}) async {
    final t = await saved(id);
    expect(await _balances(), {
      for (final MapEntry(key: account, value: start) in _start.entries)
        account:
            start +
            (t == null
                ? 0
                : t.accountId == account
                ? (t.source == TransactionSource.manual ? t.signedAmount : 0)
                : t.isTransfer
                ? t.effectOn(account)
                : 0),
    }, reason: reason);
  }
}

Transaction _movement({
  TransactionKind kind = TransactionKind.expense,
  TransactionSource source = TransactionSource.synced,
}) => Transaction(
  id: 'x',
  title: 'Retiro',
  amount: 60000,
  kind: kind,
  accountId: 'nequi',
  categoryId: Categories.groceries.id,
  ownership: Ownership.personal,
  date: _now(),
  source: source,
);

void main() {
  group('Un cambio encima de otro, sin esperar', () {
    for (final kind in [TransactionKind.expense, TransactionKind.income]) {
      test('${kind.label}: corregirse deja la plata como estaba', () async {
        final w = _World(Random(1));
        final t = _movement(kind: kind);
        await w.open(t);
        final transfer = resolveTransfer(t, isTransfer: true, other: w.cash);
        await Future.wait([
          w.ledger.change(t, transfer),
          w.ledger.change(
            transfer,
            resolveTransfer(transfer, isTransfer: false),
          ),
        ]);
        expect((await w.saved('x'))!.kind, kind);
        await w.expectBalanced('x');
      });
    }

    test('un cambio no borra otro que ya iba en camino', () async {
      final w = _World(Random(2));
      final t = _movement();
      await w.open(t);
      // Dos pantallas distintas, cada una con lo que veía.
      await Future.wait([
        w.ledger.change(t, t.copyWith(note: 'Para la semana')),
        w.ledger.change(t, resolveTransfer(t, isTransfer: true, other: w.cash)),
        w.ledger.change(t, t.copyWith(ownership: Ownership.business)),
      ]);
      final saved = (await w.saved('x'))!;
      expect(
        (saved.note, saved.counterpartId, saved.ownership),
        ('Para la semana', w.cash.id, Ownership.business),
      );
      await w.expectBalanced('x');
    });

    test('lo que ya no está no se cambia, y se sabe', () async {
      final w = _World(Random(6));
      final t = _movement(source: TransactionSource.manual);
      await w.open(t);
      final gone = w.ledger.remove(t);
      await expectLater(
        w.ledger.change(t, t.copyWith(note: 'Para la semana')),
        throwsStateError,
      );
      await gone;
      expect(await w.saved('x'), isNull);
      await w.expectBalanced('x');
    });

    test('borrarlo devuelve lo que alcanzó a mover', () async {
      final w = _World(Random(3));
      final t = _movement(source: TransactionSource.manual);
      await w.open(t);
      final transfer = resolveTransfer(t, isTransfer: true, other: w.cash);
      await Future.wait([
        w.ledger.change(t, transfer),
        // La pantalla ya lo mostraba como traslado.
        w.ledger.remove(transfer),
      ]);
      expect(await w.saved('x'), isNull);
      await w.expectBalanced('x');
      await w.ledger.restore(transfer);
      await w.expectBalanced('x');
    });

    test('deshacer la importación espera a que termine el cambio', () async {
      final w = _World(Random(4));
      final t = _movement(source: TransactionSource.imported);
      await w.open(t);
      await Future.wait([
        w.ledger.change(t, resolveTransfer(t, isTransfer: true, other: w.cash)),
        w.ledger.removeAll(['x', 'otro']),
      ]);
      expect(await w.saved('x'), isNull);
      await w.expectBalanced('x');
    });

    test('anotar dos veces el mismo pago lo descuenta una', () async {
      final w = _World(Random(5));
      final t = _movement(source: TransactionSource.manual);
      await w.open(t);
      final other = Transaction(
        id: t.id,
        title: t.title,
        amount: t.amount,
        kind: t.kind,
        accountId: 'bancolombia',
        categoryId: t.categoryId,
        ownership: t.ownership,
        date: t.date,
        source: t.source,
      );
      await Future.wait([w.ledger.post(t), w.ledger.post(other)]);
      // Sale de la última cuenta que se dijo.
      expect((await w.saved('x'))!.accountId, 'bancolombia');
      await w.expectBalanced('x');
    });
  });

  test('muchos cambios al azar, con fallas, siempre cuadran', () async {
    Future<void> one(int seed) async {
      final random = Random(seed);
      final w = _World(random, failing: seed.isEven ? 0 : 0.2);
      final t = _movement(
        kind: random.nextBool()
            ? TransactionKind.expense
            : TransactionKind.income,
        source: random.nextBool()
            ? TransactionSource.manual
            : TransactionSource.synced,
      );
      await w.open(t);
      var asked = t;
      var removed = false;
      final steps = <String>[];
      final going = <Future<void>>[];
      // Una falla la sabe quien pidió el cambio: aquí solo importa cómo queda.
      void send(Future<void> asked) =>
          going.add(asked.then((_) {}, onError: (_) {}));
      void change(String what, Transaction next) {
        steps.add(what);
        send(w.ledger.change(asked, next));
        asked = next;
      }

      for (var i = 0; i < 3 + random.nextInt(6); i++) {
        switch (random.nextInt(removed ? 1 : 7)) {
          case 0 when removed:
            steps.add('devolver');
            send(w.ledger.restore(asked));
            removed = false;
          case 0 || 1:
            change(
              'a Efectivo',
              resolveTransfer(asked, isTransfer: true, other: w.cash),
            );
          case 2:
            change(
              'a Caja',
              resolveTransfer(asked, isTransfer: true, other: w.box),
            );
          case 3 || 4:
            change('no fue', resolveTransfer(asked, isTransfer: false));
          case 5:
            change('nota', asked.copyWith(note: 'nota $i'));
          case 6 when t.canDelete:
            steps.add('eliminar');
            send(w.ledger.remove(asked));
            removed = true;
        }
        await Future<void>.delayed(
          Duration(microseconds: random.nextInt(2500)),
        );
      }
      await Future.wait(going);
      final how = 'semilla $seed: ${steps.join(' > ')}';
      await w.expectBalanced('x', reason: how);
      if (w.server.failed) return;
      final saved = await w.saved('x');
      expect(saved == null, removed, reason: how);
      if (saved == null) return;
      expect(
        (saved.kind, saved.counterpartId, saved.note),
        (asked.kind, asked.counterpartId, asked.note),
        reason: how,
      );
    }

    for (var batch = 0; batch < 6; batch++) {
      await Future.wait([for (var i = 0; i < 60; i++) one(batch * 60 + i)]);
    }
  });

  group('La fila', () {
    test('cada pedido corre completo, en el orden en que se hizo', () async {
      final line = InLine();
      final done = <String>[];
      final slow = Completer<void>();
      final all = [
        line.run(() async {
          done.add('empieza a');
          await slow.future;
          done.add('termina a');
        }),
        line.run(() async => done.add('b')),
        line.run(() async => done.add('c')),
      ];
      await pumpEventQueue();
      expect(done, ['empieza a']);
      expect(line.busy, isTrue);
      slow.complete();
      await Future.wait(all);
      expect(done, ['empieza a', 'termina a', 'b', 'c']);
      expect(line.busy, isFalse);
    });

    test('un doble toque es un solo pedido; después de otro, ya no', () async {
      final line = InLine();
      var times = 0;
      Future<int> ask(String what) => line.run(() async {
        await pumpEventQueue(times: 2);
        return ++times;
      }, request: what);
      final twice = await Future.wait([ask('cobrar'), ask('cobrar')]);
      expect(twice, [1, 1]);
      // Cobrar, deshacer y cobrar otra vez son tres.
      final three = [ask('cobrar'), ask('deshacer'), ask('cobrar')];
      expect(await Future.wait(three), [2, 3, 4]);
      expect(await ask('cobrar'), 5);
    });

    test('si uno falla, el siguiente igual corre', () async {
      final line = InLine();
      final first = line.run<void>(() async => throw Exception('red'));
      final second = line.run(() async => 'listo');
      await expectLater(first, throwsException);
      expect(await second, 'listo');
    });
  });

  test(
    'si se pierde la respuesta, se mira si quedó antes de repetir',
    () async {
      var asked = 0;
      Future<void> ask() async {
        asked++;
        throw Exception('red');
      }

      await askOnce(ask, done: () async => true);
      await expectLater(askOnce(ask, done: () async => false), throwsException);
      // Tampoco se pudo mirar: es que no quedó.
      await expectLater(
        askOnce(ask, done: () async => throw Exception('red')),
        throwsException,
      );
      expect(asked, 3);
    },
  );
}

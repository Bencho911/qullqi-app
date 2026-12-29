import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/data/one_step.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/business/data/business_back_office.dart';
import 'package:inti/features/business/data/business_ledger.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/business/domain/bill.dart';
import 'package:inti/features/business/domain/business.dart';
import 'package:inti/features/business/domain/reconcile.dart';
import 'package:inti/features/sales/data/billing.dart';
import 'package:inti/features/sales/data/sales_repositories.dart';
import 'package:inti/features/sales/domain/sales.dart';
import 'package:inti/features/transactions/data/ledger.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:inti/features/transactions/domain/transfer_guess.dart';

DateTime _now() => DateTime(2026, 10, 24, 14, 45);

/// La red: contesta cuando quiere y falla en el envío [failsAt]. A veces no lo
/// guarda, y a veces lo guarda y se pierde la respuesta.
class _Net {
  _Net(this.random, {this.failsAt = -1});

  final Random random;
  final int failsAt;
  int _sent = 0;

  Future<void> send(Future<void> Function() save) async {
    final fails = _sent++ == failsAt;
    await Future<void>.delayed(Duration(microseconds: random.nextInt(1500)));
    if (!fails || random.nextBool()) await save();
    if (fails) throw Exception('sin red');
  }
}

class _Transactions extends MockTransactionsRepository {
  _Transactions(this.net) : super(now: _now, latency: Duration.zero);
  final _Net net;

  @override
  Future<void> add(Transaction transaction) =>
      net.send(() => super.add(transaction));
  @override
  Future<void> update(Transaction transaction) =>
      net.send(() => super.update(transaction));
  @override
  Future<void> delete(String id) => net.send(() => super.delete(id));
}

class _Invoices extends MockInvoicesRepository {
  _Invoices(this.net) : super(now: _now, latency: Duration.zero);
  final _Net net;

  @override
  Future<void> markPaid(String id, {DateTime? on}) =>
      net.send(() => super.markPaid(id, on: on));
  @override
  Future<void> reopen(String id) => net.send(() => super.reopen(id));
}

class _Bills extends MockBillsRepository {
  _Bills(this.net) : super(now: _now, latency: Duration.zero);
  final _Net net;

  @override
  Future<void> markPaid(String id, {DateTime? on}) =>
      net.send(() => super.markPaid(id, on: on));
  @override
  Future<void> reopen(String id) => net.send(() => super.reopen(id));
}

/// El negocio de demostración: la factura F-0041, el depósito que la paga y la
/// compra b-2. Más una cuenta que se lleva a mano.
class _World {
  _World({int seed = 1, int failsAt = -1})
    : net = _Net(Random(seed), failsAt: failsAt);

  final _Net net;
  late final transactions = _Transactions(net);
  late final invoices = _Invoices(net);
  late final bills = _Bills(net);
  final accounts = MockAccountsRepository(now: _now, latency: Duration.zero);
  final quotes = MockQuotesRepository(now: _now, latency: Duration.zero);
  final _line = InLine();
  late final ledger = LocalLedger(
    transactions: transactions,
    accounts: accounts,
    now: _now,
    line: _line,
  );
  late final business = LocalBusinessLedger(
    invoices: invoices,
    bills: bills,
    ledger: ledger,
    now: _now,
  );
  late final billing = LocalBilling(
    invoices: invoices,
    quotes: quotes,
    templates: MockInvoiceTemplatesRepository(
      now: _now,
      latency: Duration.zero,
    ),
    now: _now,
    line: _line,
  );
  late final Account cash;
  late final Map<String, int> _start;

  static const deposit = 't25';

  Future<void> open() async {
    cash = await accounts.addManual(
      name: 'Efectivo',
      kind: AccountKind.cash,
      balance: 0,
      ownership: Ownership.personal,
    );
    _start = await _balances();
  }

  Future<Map<String, int>> _balances() async => {
    for (final a in await currentOf(accounts.watch())) a.id: a.balance,
  };

  Future<Transaction?> movement(String id) async =>
      (await currentOf(transactions.watch()))
          .where((t) => t.id == id)
          .firstOrNull;
  Future<Invoice> get invoice async =>
      (await currentOf(invoices.watch())).firstWhere((i) => i.id == 'f-41');
  Future<Bill> get bill async =>
      (await currentOf(bills.watch())).firstWhere((b) => b.id == 'b-2');
  Future<ReconcileSuggestion> suggestion() async => ReconcileSuggestion(
    invoice: await invoice,
    deposit: (await movement(deposit))!,
    confidence: MatchConfidence.exact,
  );

  /// Lo que se debe, los movimientos y los saldos cuentan la misma historia.
  Future<void> expectCoherent([String? how]) async {
    final all = await currentOf(transactions.watch());
    final i = await invoice;
    final payments = all.where((t) => invoicesPaidBy(t, [i]).isNotEmpty);
    expect(payments, hasLength(i.paidOn == null ? 0 : 1), reason: how);
    final b = await bill;
    final paid = all.any((t) => t.id == billPaymentId(b.id));
    expect(b.paidOn != null, paid, reason: how);
    expect(await _balances(), {
      for (final MapEntry(key: id, value: start) in _start.entries)
        id: all
            .where(
              (t) =>
                  t.source == TransactionSource.manual ||
                  t.isTransfer && t.counterpartId == cash.id,
            )
            .fold<int>(
              start,
              (sum, t) => t.accountId == id
                  ? sum +
                        (t.source == TransactionSource.manual
                            ? t.signedAmount
                            : 0)
                  : sum + (id == cash.id ? t.effectOn(id) : 0),
            ),
    }, reason: how);
  }
}

void main() {
  group('Dos decisiones seguidas sobre lo mismo', () {
    test(
      'confirmar un depósito y pasarlo a personal: quedan las dos',
      () async {
        final w = _World();
        await w.open();
        final s = await w.suggestion();
        await Future.wait([
          w.business.confirm(s),
          // La otra pantalla no había visto la confirmación.
          w.ledger.change(
            s.deposit,
            s.deposit.copyWith(ownership: Ownership.personal),
          ),
        ]);
        final t = (await w.movement(_World.deposit))!;
        expect((t.ownership, t.note), (Ownership.personal, 'Factura F-0041'));
        expect((await w.invoice).paidOn, isNotNull);
        await w.expectCoherent();
      },
    );

    test('confirmarlo y decir que era un traslado: vuelve a deberse', () async {
      final w = _World();
      await w.open();
      final s = await w.suggestion();
      final confirmed = w.business.confirm(s);
      final reopened = await w.business.becameTransfer(
        s.deposit,
        resolveTransfer(s.deposit, isTransfer: true, other: w.cash),
      );
      await confirmed;
      expect(reopened.invoices.single.id, 'f-41');
      expect((await w.invoice).paidOn, isNull);
      await w.expectCoherent();
      await reopened.undo();
      expect((await w.invoice).paidOn, isNotNull);
      await w.expectCoherent();
    });

    test('un traslado ya no puede pagar una factura', () async {
      final w = _World();
      await w.open();
      final s = await w.suggestion();
      final moved = w.business.becameTransfer(
        s.deposit,
        resolveTransfer(s.deposit, isTransfer: true, other: w.cash),
      );
      await expectLater(w.business.confirm(s), throwsStateError);
      await moved;
      expect((await w.invoice).paidOn, isNull);
      await w.expectCoherent();
    });

    test('un depósito no paga dos facturas iguales', () async {
      final w = _World();
      await w.open();
      final twin = await w.invoices.create(
        client: (await w.invoice).client,
        base: (await w.invoice).base,
        chargesIva: (await w.invoice).chargesIva,
        due: DateTime(2026, 11, 20),
      );
      final s = await w.suggestion();
      // Mientras se guarda la primera, el depósito se ve libre y la app lo
      // ofrece también para la otra.
      final first = w.business.confirm(s);
      await expectLater(
        w.business.confirm(
          ReconcileSuggestion(
            invoice: twin,
            deposit: s.deposit,
            confidence: MatchConfidence.exact,
          ),
        ),
        throwsStateError,
      );
      await first;
      final other = (await currentOf(w.invoices.watch()))
          .firstWhere((i) => i.id == twin.id);
      expect(other.paidOn, isNull);
      expect((await w.movement(_World.deposit))!.note, 'Factura F-0041');
      await w.expectCoherent();
    });

    test('la nota no suelta la factura que se acaba de confirmar', () async {
      final w = _World();
      await w.open();
      final s = await w.suggestion();
      await Future.wait([
        w.business.confirm(s),
        w.business.writeNote(s.deposit, 'Llegó tarde'),
      ]);
      expect(
        (await w.movement(_World.deposit))!.note,
        'Llegó tarde. Factura F-0041',
      );
      await w.expectCoherent();
    });

    test('deshacer la confirmación no borra la nota que se escribió', () async {
      final w = _World();
      await w.open();
      final s = await w.suggestion();
      await w.business.confirm(s);
      // Escribe la nota y, antes de que se guarde, toca "Deshacer".
      await Future.wait([
        w.business.writeNote(s.deposit, 'Pagó con retraso'),
        w.business.undoConfirm(s),
      ]);
      expect((await w.movement(_World.deposit))!.note, 'Pagó con retraso');
      expect((await w.invoice).paidOn, isNull);
      await w.expectCoherent();
    });

    test('pagarle otra vez con otra cuenta: vale la última', () async {
      final w = _World();
      await w.open();
      await Future.wait([
        w.business.pay('b-2', accountId: 'nequi'),
        w.business.pay('b-2', accountId: 'bancolombia'),
      ]);
      expect(
        (await w.movement(billPaymentId('b-2')))!.accountId,
        'bancolombia',
      );
      await w.expectCoherent();
    });

    test('pagar lo que se está eliminando falla, y no saca plata', () async {
      final w = _World();
      await w.open();
      final b = await w.bill;
      final removed = w.business.removeBill(b);
      await expectLater(
        w.business.pay('b-2', accountId: 'nequi'),
        throwsStateError,
      );
      await w.business.restoreBill(await removed);
      expect(await w.movement(billPaymentId('b-2')), isNull);
      await w.expectCoherent();
    });

    test('lo eliminado vuelve como estaba, no como se veía', () async {
      final w = _World();
      await w.open();
      final seen = await w.bill;
      final paid = w.business.pay('b-2', accountId: 'nequi');
      final removed = await w.business.removeBill(seen);
      await paid;
      await w.business.restoreBill(removed);
      expect((await w.bill).paidOn, isNotNull);
      await w.expectCoherent();

      final quote = (await currentOf(w.quotes.watch()))
          .firstWhere((q) => q.status == QuoteStatus.sent);
      final accepted = w.billing.accept(quote.id);
      final gone = await w.billing.removeQuote(quote);
      expect(
        (gone.status, gone.invoiceId),
        (QuoteStatus.accepted, await accepted),
      );
    });

    test('ya se había deshecho: no se inventa un pago al volver', () async {
      final w = _World();
      await w.open();
      await w.business.pay('b-2', accountId: 'nequi');
      final paid = await w.bill;
      final undone = w.business.undoPay('b-2');
      final reopened = await w.business.stillOwedTo(paid);
      await undone;
      await expectLater(reopened.undo(), throwsStateError);
      expect((await w.bill).paidOn, isNull);
      await w.expectCoherent();
    });

    test('una factura no se elimina mientras se está cobrando', () async {
      final w = _World();
      await w.open();
      final i = await w.invoice;
      final collected = w.business.collect(i.id, accountId: 'nequi');
      final removed = await w.billing.remove(i);
      await collected;
      // Al devolverla vuelve pagada, con el ingreso que se anotó.
      expect(removed.invoice.paidOn, isNotNull);
      await w.billing.restore(removed);
      await w.expectCoherent();
    });
  });

  test('muchas decisiones al azar, con una falla en medio, cuadran', () async {
    Future<void> one(int seed) async {
      final random = Random(seed);
      final w = _World(
        seed: seed,
        failsAt: seed.isEven ? -1 : random.nextInt(9),
      );
      await w.open();
      final steps = <String>[];
      final going = <Future<void>>[];
      Future<void> Function()? undo;
      void send(String what, Future<Future<void> Function()?> Function() act) {
        steps.add(what);
        undo = null;
        going.add(
          // Una falla la sabe quien lo pidió: aquí importa cómo queda todo.
          act().then((back) => undo = back ?? undo, onError: (_) {}),
        );
      }

      for (var n = 0; n < 3 + random.nextInt(4); n++) {
        final i = await w.invoice;
        final b = await w.bill;
        final t = (await w.movement(_World.deposit))!;
        final account = ['nequi', 'bancolombia'][random.nextInt(2)];
        final options = <(String, Future<Future<void> Function()?> Function())>[
          if (undo case final back?)
            (
              'deshacer',
              () async {
                await back();
                return null;
              },
            ),
          if (i.paidOn == null && t.isIncome)
            (
              'confirmar',
              () async {
                final s = await w.suggestion();
                await w.business.confirm(s);
                return () => w.business.undoConfirm(s);
              },
            ),
          if (i.paidOn == null)
            (
              'cobrar',
              () async {
                await w.business.collect(i.id, accountId: account);
                return () => w.business.undoCollect(i.id);
              },
            ),
          if (i.paidOn != null)
            ('sin pagar', () async => (await w.business.stillOwed(i)).undo),
          if (t.isIncome)
            (
              'era un traslado',
              () async {
                final after = resolveTransfer(
                  t,
                  isTransfer: true,
                  other: w.cash,
                );
                return (await w.business.becameTransfer(t, after)).undo;
              },
            ),
          if (t.isTransfer)
            (
              'no era un traslado',
              () async {
                final after = resolveTransfer(t, isTransfer: false);
                await w.ledger.change(t, after);
                return () => w.ledger.change(after, t);
              },
            ),
          (
            'nota',
            () async {
              await w.business.writeNote(t, 'nota $n');
              return null;
            },
          ),
          if (b.paidOn == null)
            (
              'pagar',
              () async {
                await w.business.pay(b.id, accountId: account);
                return () => w.business.undoPay(b.id);
              },
            ),
          if (b.paidOn != null) ...[
            (
              'todavía le debo',
              () async => (await w.business.stillOwedTo(b)).undo,
            ),
            if (await w.movement(billPaymentId(b.id)) case final payment?)
              (
                'borrar el pago',
                () async => (await w.business.removeMovement(payment)).undo,
              ),
          ],
        ];
        final (what, act) = options[random.nextInt(options.length)];
        send(what, act);
        await Future<void>.delayed(
          Duration(microseconds: random.nextInt(3000)),
        );
      }
      await Future.wait(going);
      await w.expectCoherent('semilla $seed: ${steps.join(' > ')}');
    }

    for (var batch = 0; batch < 5; batch++) {
      await Future.wait([for (var i = 0; i < 60; i++) one(batch * 60 + i)]);
    }
  });
}

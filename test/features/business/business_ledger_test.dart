import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/data/one_step.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/business/data/business_back_office.dart';
import 'package:inti/features/business/data/business_ledger.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/business/domain/accountant.dart';
import 'package:inti/features/business/domain/bill.dart';
import 'package:inti/features/business/domain/business.dart';
import 'package:inti/features/business/domain/reconcile.dart';
import 'package:inti/features/transactions/data/ledger.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:inti/features/transactions/domain/transfer_guess.dart';

DateTime _now() => DateTime(2026, 10, 24, 14, 45);
const _latency = Duration(milliseconds: 4);

/// Falla las primeras [failures] veces que se marca algo como pagado, como si
/// se cayera la red a la mitad.
class _FlakyInvoices extends MockInvoicesRepository {
  _FlakyInvoices({this.failures = 0}) : super(now: _now, latency: _latency);

  int failures;
  bool reopens = true;

  @override
  Future<void> reopen(String id) async {
    if (!reopens) throw Exception('sin red');
    await super.reopen(id);
  }

  @override
  Future<void> markPaid(String id, {DateTime? on}) async {
    if (failures-- > 0) throw Exception('sin red');
    await super.markPaid(id, on: on);
  }
}

/// No deja borrar mientras [deletes] sea `false`.
class _FlakyTransactions extends MockTransactionsRepository {
  _FlakyTransactions() : super(now: _now, latency: _latency);

  bool deletes = true;

  @override
  Future<void> deleteAll(Set<String> ids) async {
    if (!deletes) throw Exception('sin red');
    await super.deleteAll(ids);
  }
}

class _FlakyBills extends MockBillsRepository {
  _FlakyBills({this.failures = 0}) : super(now: _now, latency: _latency);

  int failures;
  bool reopens = true;

  @override
  Future<void> reopen(String id) async {
    if (!reopens) throw Exception('sin red');
    await super.reopen(id);
  }

  @override
  Future<void> markPaid(String id, {DateTime? on}) async {
    if (failures-- > 0) throw Exception('sin red');
    await super.markPaid(id, on: on);
  }
}

/// Falla al mover el saldo las primeras [failures] veces.
class _FlakyAccounts extends MockAccountsRepository {
  _FlakyAccounts({this.failures = 0}) : super(now: _now, latency: _latency);

  int failures;

  @override
  Future<void> applyDelta(String accountId, int delta) async {
    if (failures-- > 0) throw Exception('sin red');
    await super.applyDelta(accountId, delta);
  }
}

/// El negocio de demostración, con lo que se necesite que falle.
class _World {
  _World({int invoices = 0, int bills = 0, int accounts = 0})
    : invoices = _FlakyInvoices(failures: invoices),
      bills = _FlakyBills(failures: bills),
      accounts = _FlakyAccounts(failures: accounts),
      transactions = _FlakyTransactions();

  final _FlakyInvoices invoices;
  final _FlakyBills bills;
  final _FlakyAccounts accounts;
  final _FlakyTransactions transactions;

  late final ledger = BusinessLedger(
    invoices: invoices,
    bills: bills,
    ledger: Ledger(transactions: transactions, accounts: accounts, now: _now),
    now: _now,
  );

  Future<Invoice> invoice(String id) async =>
      (await currentOf(invoices.watch())).firstWhere((i) => i.id == id);

  Future<Bill> bill(String id) async =>
      (await currentOf(bills.watch())).firstWhere((b) => b.id == id);

  Future<int> balance(String id) async =>
      (await currentOf(accounts.watch())).firstWhere((a) => a.id == id).balance;

  Future<List<Transaction>> movementsOf(int amount) async => [
    for (final t in await currentOf(transactions.watch()))
      if (t.amount == amount) t,
  ];
}

const _invoice = 'f-42';
const _invoiceTotal = 1785000;
const _bill = 'b-2';
const _billAmount = 180000;
const _account = 'davivienda';

void main() {
  group('Cobrar una factura', () {
    test('queda pagada, con un ingreso y el saldo arriba', () async {
      final w = _World();
      final before = await w.balance(_account);
      await w.ledger.collect(_invoice, accountId: _account);
      expect((await w.invoice(_invoice)).paidOn, isNotNull);
      final income = (await w.movementsOf(_invoiceTotal)).single;
      expect(income.kind, TransactionKind.income);
      expect(income.note, 'Factura F-0042');
      expect(await w.balance(_account), before + _invoiceTotal);
    });

    test('un doble toque la cobra una sola vez', () async {
      final w = _World();
      final before = await w.balance(_account);
      await Future.wait([
        w.ledger.collect(_invoice, accountId: _account),
        w.ledger.collect(_invoice, accountId: _account),
      ]);
      expect(await w.movementsOf(_invoiceTotal), hasLength(1));
      expect(await w.balance(_account), before + _invoiceTotal);
    });

    test('volver a cobrarla después no hace nada', () async {
      final w = _World();
      await w.ledger.collect(_invoice, accountId: _account);
      final after = await w.balance(_account);
      await w.ledger.collect(_invoice, accountId: _account);
      expect(await w.movementsOf(_invoiceTotal), hasLength(1));
      expect(await w.balance(_account), after);
    });

    test(
      'si falla al final no queda nada, y el reintento no duplica',
      () async {
        final w = _World(invoices: 1);
        final before = await w.balance(_account);
        await expectLater(
          w.ledger.collect(_invoice, accountId: _account),
          throwsException,
        );
        expect(await w.movementsOf(_invoiceTotal), isEmpty);
        expect(await w.balance(_account), before);
        expect((await w.invoice(_invoice)).paidOn, isNull);

        await w.ledger.collect(_invoice, accountId: _account);
        expect(await w.movementsOf(_invoiceTotal), hasLength(1));
        expect(await w.balance(_account), before + _invoiceTotal);
      },
    );

    test('si falla el saldo, el ingreso no queda suelto', () async {
      final w = _World(accounts: 1);
      await expectLater(
        w.ledger.collect(_invoice, accountId: _account),
        throwsException,
      );
      expect(await w.movementsOf(_invoiceTotal), isEmpty);
      expect((await w.invoice(_invoice)).paidOn, isNull);
    });

    test('deshacer la deja como estaba, y se puede volver a cobrar', () async {
      final w = _World();
      final before = await w.balance(_account);
      await w.ledger.collect(_invoice, accountId: _account);
      await w.ledger.undoCollect(_invoice);
      expect((await w.invoice(_invoice)).paidOn, isNull);
      expect(await w.movementsOf(_invoiceTotal), isEmpty);
      expect(await w.balance(_account), before);

      await w.ledger.collect(_invoice, accountId: _account);
      expect(await w.movementsOf(_invoiceTotal), hasLength(1));
      expect(await w.balance(_account), before + _invoiceTotal);
    });
  });

  group('Acciones cruzadas', () {
    test('deshacer mientras se guarda espera su turno y sí deshace', () async {
      final w = _World();
      final before = await w.balance(_account);
      await Future.wait([
        w.ledger.collect(_invoice, accountId: _account),
        w.ledger.undoCollect(_invoice),
      ]);
      expect((await w.invoice(_invoice)).paidOn, isNull);
      expect(await w.movementsOf(_invoiceTotal), isEmpty);
      expect(await w.balance(_account), before);
    });

    test('si la primera falla, la que esperaba igual se hace', () async {
      final once = OneAtATime();
      final done = <String>[];
      final first = once.run('f', 'cobrar', () async {
        await Future<void>.delayed(_latency);
        throw Exception('sin red');
      });
      final second = once.run('f', 'deshacer', () async => done.add('b'));
      await expectLater(first, throwsException);
      await second;
      expect(done, ['b']);
    });

    test('documentos distintos no se esperan', () async {
      final once = OneAtATime();
      final slow = Completer<void>();
      final first = once.run('f-1', 'cobrar', () => slow.future);
      await once.run('f-2', 'cobrar', () async {});
      slow.complete();
      await first;
    });
  });

  group('Confirmar un depósito', () {
    Future<ReconcileSuggestion> suggestion(_World w) async => suggestMatches(
      invoices: await currentOf(w.invoices.watch()),
      transactions: await currentOf(w.transactions.watch()),
      now: _now(),
    ).single;

    test(
      'paga la factura el día en que llegó y no crea otro ingreso',
      () async {
        final w = _World();
        final before = await w.balance(_account);
        final s = await suggestion(w);
        await Future.wait([w.ledger.confirm(s), w.ledger.confirm(s)]);
        final paid = await w.invoice('f-41');
        expect(paid.paidOn, s.deposit.date);
        final deposit = (await w.movementsOf(1071000)).single;
        expect(invoicesPaidBy(deposit, [paid]), [paid]);
        expect(await w.balance(_account), before);
      },
    );

    test('uno que ya nombraba la factura no la nombra dos veces', () async {
      final w = _World();
      final s = await suggestion(w);
      final named = s.deposit.copyWith(note: 'Llegó tarde. Factura F-0041');
      await w.transactions.update(named);
      await w.ledger.confirm(await suggestion(w));
      expect((await w.movementsOf(1071000)).single.note, named.note);
      expect((await w.invoice('f-41')).paidOn, s.deposit.date);
    });

    test('deshacer devuelve la factura y el depósito', () async {
      final w = _World();
      final s = await suggestion(w);
      await w.ledger.confirm(s);
      await w.ledger.undoConfirm(s);
      expect((await w.invoice('f-41')).paidOn, isNull);
      expect((await w.movementsOf(1071000)).single.note, isNull);
      expect((await suggestion(w)).id, s.id);
    });
  });

  group('El depósito era un traslado', () {
    Future<Transaction> paidDeposit(_World w) async {
      await w.ledger.confirm(
        suggestMatches(
          invoices: await currentOf(w.invoices.watch()),
          transactions: await currentOf(w.transactions.watch()),
          now: _now(),
        ).single,
      );
      return (await w.movementsOf(1071000)).single;
    }

    test('la factura vuelve a deberse, y deshacer deja todo igual', () async {
      final w = _World();
      final deposit = await paidDeposit(w);
      final noted = deposit.copyWith(note: 'Llegó tarde. Factura F-0041');
      await w.transactions.update(noted);
      final paidOn = (await w.invoice('f-41')).paidOn;
      final balance = await w.balance(_account);

      final reopened = await w.ledger.becameTransfer(
        noted,
        resolveTransfer(noted, isTransfer: true),
      );
      expect(reopened.invoices.single.id, 'f-41');
      expect((await w.invoice('f-41')).paidOn, isNull);
      final transfer = (await w.movementsOf(1071000)).single;
      expect(transfer.kind, TransactionKind.transfer);
      expect(transfer.note, 'Llegó tarde.');

      await reopened.undo();
      expect((await w.invoice('f-41')).paidOn, paidOn);
      expect((await w.movementsOf(1071000)).single.note, noted.note);
      expect(await w.balance(_account), balance);
    });

    test(
      'si la factura no se puede reabrir, sigue siendo un ingreso',
      () async {
        final w = _World();
        final deposit = await paidDeposit(w);
        w.invoices.reopens = false;
        await expectLater(
          w.ledger.becameTransfer(
            deposit,
            resolveTransfer(deposit, isTransfer: true),
          ),
          throwsException,
        );
        expect((await w.movementsOf(1071000)).single.isIncome, isTrue);
        expect((await w.invoice('f-41')).paidOn, isNotNull);
      },
    );
  });

  group('Pagarle a un proveedor', () {
    test('un doble toque lo paga una sola vez', () async {
      final w = _World();
      final before = await w.balance(_account);
      await Future.wait([
        w.ledger.pay(_bill, accountId: _account),
        w.ledger.pay(_bill, accountId: _account),
      ]);
      expect((await w.bill(_bill)).paidOn, isNotNull);
      expect(await w.movementsOf(_billAmount), hasLength(1));
      expect(await w.balance(_account), before - _billAmount);
    });

    test('si falla a la mitad, el reintento no duplica el gasto', () async {
      final w = _World(bills: 1);
      final before = await w.balance(_account);
      await expectLater(
        w.ledger.pay(_bill, accountId: _account),
        throwsException,
      );
      expect(await w.balance(_account), before);
      await w.ledger.pay(_bill, accountId: _account);
      expect(await w.movementsOf(_billAmount), hasLength(1));
      expect(await w.balance(_account), before - _billAmount);
    });

    test('deshacer lo deja pendiente y devuelve la plata', () async {
      final w = _World();
      final before = await w.balance(_account);
      await w.ledger.pay(_bill, accountId: _account);
      await w.ledger.undoPay(_bill);
      expect((await w.bill(_bill)).paidOn, isNull);
      expect(await w.movementsOf(_billAmount), isEmpty);
      expect(await w.balance(_account), before);
    });
  });

  group('Borrar el movimiento con que se pagó algo', () {
    test('la factura vuelve a deberse, y deshacer la deja igual', () async {
      final w = _World();
      final before = await w.balance(_account);
      await w.ledger.collect(_invoice, accountId: _account);
      final paidOn = (await w.invoice(_invoice)).paidOn;
      final income = (await w.movementsOf(_invoiceTotal)).single;

      final gone = await w.ledger.removeMovement(income);
      expect(gone.invoices.single.id, _invoice);
      expect(gone.bill, isNull);
      expect((await w.invoice(_invoice)).paidOn, isNull);
      expect(await w.movementsOf(_invoiceTotal), isEmpty);
      expect(await w.balance(_account), before);

      await gone.undo();
      expect((await w.invoice(_invoice)).paidOn, paidOn);
      expect(await w.movementsOf(_invoiceTotal), hasLength(1));
      expect(await w.balance(_account), before + _invoiceTotal);
    });

    test('al proveedor se le sigue debiendo, con la misma fecha', () async {
      final w = _World();
      final before = await w.balance(_account);
      await w.ledger.pay(_bill, accountId: _account);
      final paidOn = (await w.bill(_bill)).paidOn;
      final expense = (await w.movementsOf(_billAmount)).single;

      final gone = await w.ledger.removeMovement(expense);
      expect(gone.bill?.id, _bill);
      expect((await w.bill(_bill)).paidOn, isNull);
      expect(await w.balance(_account), before);

      await gone.undo();
      expect((await w.bill(_bill)).paidOn, paidOn);
      expect(await w.balance(_account), before - _billAmount);
    });

    test('uno que no pagó nada solo se borra', () async {
      final w = _World();
      final before = await w.balance(_account);
      final tx = await w.ledger.ledger.record(
        kind: TransactionKind.expense,
        amount: 12345,
        accountId: _account,
        categoryId: Categories.other.id,
        ownership: Ownership.business,
      );
      final gone = await w.ledger.removeMovement(tx);
      expect(gone.invoices, isEmpty);
      expect(gone.bill, isNull);
      expect(await w.movementsOf(12345), isEmpty);
      await gone.undo();
      expect(await w.movementsOf(12345), hasLength(1));
      expect(await w.balance(_account), before - 12345);
    });

    test('si no se puede volver a dejar pendiente, no se borra', () async {
      final w = _World();
      await w.ledger.pay(_bill, accountId: _account);
      final after = await w.balance(_account);
      final paidOn = (await w.bill(_bill)).paidOn;
      w.bills.reopens = false;
      await expectLater(
        w.ledger.removeMovement((await w.movementsOf(_billAmount)).single),
        throwsException,
      );
      expect((await w.bill(_bill)).paidOn, paidOn);
      expect(await w.movementsOf(_billAmount), hasLength(1));
      expect(await w.balance(_account), after);
    });
  });

  group('Deshacer una importación', () {
    const imported = ['x-1-0', 'x-1-1'];

    /// Trae un extracto con el depósito de una factura y un gasto, y confirma
    /// la factura con él.
    Future<Invoice> importAndConfirm(_World w) async {
      Transaction line(
        String id,
        String title,
        int amount,
        TransactionKind kind,
      ) => Transaction(
        id: id,
        title: title,
        amount: amount,
        kind: kind,
        accountId: _account,
        categoryId: Categories.other.id,
        ownership: Ownership.business,
        date: DateTime(2026, 10, 23),
        source: TransactionSource.imported,
      );
      await w.transactions.addAll([
        line(
          imported.first,
          'Estudio Alameda',
          _invoiceTotal,
          TransactionKind.income,
        ),
        line(imported.last, 'Papelería', 12345, TransactionKind.expense),
      ]);
      final s = suggestMatches(
        invoices: await currentOf(w.invoices.watch()),
        transactions: await currentOf(w.transactions.watch()),
        now: _now(),
      ).singleWhere((s) => s.invoice.id == _invoice);
      expect(s.deposit.id, imported.first);
      await w.ledger.confirm(s);
      return await w.invoice(_invoice);
    }

    Future<Iterable<String>> left(_World w) async =>
        (await currentOf(w.transactions.watch()))
            .map((t) => t.id)
            .where(imported.contains);

    test('la factura que se confirmó con ella vuelve a deberse', () async {
      final w = _World();
      final before = await w.balance(_account);
      final paid = await importAndConfirm(w);
      expect(paid.paidOn, DateTime(2026, 10, 23));

      final owed = await w.ledger.removeMovements(imported);
      expect(owed.map((i) => i.id), [_invoice]);
      expect((await w.invoice(_invoice)).paidOn, isNull);
      expect(await left(w), isEmpty);
      // Las demás pagadas siguen igual, y lo importado no toca el saldo.
      expect((await w.invoice('f-40')).paidOn, isNotNull);
      expect(await w.balance(_account), before);
    });

    test('si no se pueden borrar, la factura sigue pagada', () async {
      final w = _World();
      final paid = await importAndConfirm(w);
      w.transactions.deletes = false;
      await expectLater(w.ledger.removeMovements(imported), throwsException);
      expect((await w.invoice(_invoice)).paidOn, paid.paidOn);
      expect(await left(w), hasLength(2));

      // Y al volver a intentarlo, sí.
      w.transactions.deletes = true;
      expect(await w.ledger.removeMovements(imported), hasLength(1));
      expect(await left(w), isEmpty);
    });

    test('si la factura no se puede reabrir, no se borra nada', () async {
      final w = _World();
      final paid = await importAndConfirm(w);
      w.invoices.reopens = false;
      await expectLater(w.ledger.removeMovements(imported), throwsException);
      expect((await w.invoice(_invoice)).paidOn, paid.paidOn);
      expect(await left(w), hasLength(2));
    });

    test('un doble toque la deshace una vez', () async {
      final w = _World();
      await importAndConfirm(w);
      final both = await Future.wait([
        w.ledger.removeMovements(imported),
        w.ledger.removeMovements(imported),
      ]);
      expect([for (final owed in both) owed.length], [1, 1]);
      expect(await left(w), isEmpty);
    });
  });

  group('Lo que se dio por pagado y no lo estaba', () {
    test('la factura que se marcó a mano pierde su ingreso', () async {
      final w = _World();
      final before = await w.balance(_account);
      await w.ledger.collect(_invoice, accountId: _account);
      final paid = await w.invoice(_invoice);

      final again = await w.ledger.stillOwed(paid);
      expect((await w.invoice(_invoice)).paidOn, isNull);
      expect(await w.movementsOf(_invoiceTotal), isEmpty);
      expect(await w.balance(_account), before);

      await again.undo();
      expect((await w.invoice(_invoice)).paidOn, paid.paidOn);
      expect(await w.movementsOf(_invoiceTotal), hasLength(1));
      expect(await w.balance(_account), before + _invoiceTotal);
    });

    test(
      'el depósito del banco se queda, sin el nombre de la factura',
      () async {
        final w = _World();
        final before = await w.balance(_account);
        final s = suggestMatches(
          invoices: await currentOf(w.invoices.watch()),
          transactions: await currentOf(w.transactions.watch()),
          now: _now(),
        ).single;
        await w.ledger.confirm(s);

        final again = await w.ledger.stillOwed(await w.invoice('f-41'));
        expect((await w.invoice('f-41')).paidOn, isNull);
        expect((await w.movementsOf(1071000)).single.note, isNull);
        expect(await w.balance(_account), before);

        await again.undo();
        expect((await w.invoice('f-41')).paidOn, s.deposit.date);
        expect((await w.movementsOf(1071000)).single.note, 'Factura F-0041');
      },
    );

    test('la que se pagó sin movimiento también vuelve', () async {
      final w = _World();
      final paid = await w.bill('b-0');
      final again = await w.ledger.stillOwedTo(paid);
      expect((await w.bill('b-0')).paidOn, isNull);
      await again.undo();
      expect((await w.bill('b-0')).paidOn, paid.paidOn);
    });

    Invoice i(String number) => Invoice(
      id: number,
      client: 'Tienda Ruda',
      number: number,
      base: 1,
      chargesIva: false,
      issued: _now(),
      due: _now(),
    );

    test('la nota nombra cada factura una sola vez', () {
      expect(withPaymentNote(null, i('FE-12')), 'Factura FE-12');
      expect(withPaymentNote('Abono', i('FE-12')), 'Abono. Factura FE-12');
      expect(withPaymentNote('Factura FE-12', i('FE-12')), 'Factura FE-12');
      expect(
        withPaymentNote('Factura FE-123', i('FE-12')),
        'Factura FE-123. Factura FE-12',
      );
    });

    test('al quitar la nota, lo demás que decía se queda', () {
      expect(withoutPaymentNote('Factura FE-12', i('FE-12')), '');
      expect(withoutPaymentNote('Abono. Factura FE-12', i('FE-12')), 'Abono.');
      expect(
        withoutPaymentNote('Factura FE-12. Factura FE-123', i('FE-12')),
        'Factura FE-123',
      );
      expect(
        withoutPaymentNote('Factura FE-123', i('FE-12')),
        'Factura FE-123',
      );
    });
  });

  group('El archivo del contador', () {
    Future<AccountantExport> october(_World w) async => buildAccountantExport(
      invoices: await currentOf(w.invoices.watch()),
      bills: await currentOf(w.bills.watch()),
      transactions: await currentOf(w.transactions.watch()),
      period: ExportPeriod.thisMonth,
      now: _now(),
    );

    String row(List<String> cells) => cells.join(';');

    /// Lo que da sumar la columna Total de esos tipos, como en Excel.
    int total(AccountantExport file, Set<String> types) {
      final rows = [for (final l in file.csv.split('\n')) l.split(';')];
      final column = rows.first.indexOf('Total');
      return rows
          .skip(1)
          .where((r) => types.contains(r.first))
          .fold(0, (s, r) => s + int.parse(r[column]));
    }

    test('ventas e ingresos sin factura suman lo que entró', () async {
      final w = _World();
      // Lo de octubre quedó pagado: una factura a mano y otra con su depósito.
      await w.ledger.collect(_invoice, accountId: _account);
      final deposit = suggestMatches(
        invoices: await currentOf(w.invoices.watch()),
        transactions: await currentOf(w.transactions.watch()),
        now: _now(),
      ).single;
      await w.ledger.confirm(deposit);
      await w.ledger.pay('b-2', accountId: _account);
      await w.ledger.pay('b-1', accountId: _account);

      final file = await october(w);
      final month = BusinessMonth.of(
        await currentOf(w.invoices.watch()),
        await currentOf(w.transactions.watch()),
        _now(),
      );
      expect(month.income, 7206000);
      expect(total(file, {'venta', 'ingreso'}), month.income);
      expect(total(file, {'pago recibido', 'ingreso'}), month.income);
      expect(month.expense, 772000);
      expect(total(file, {'compra', 'gasto'}), month.expense);
      expect(total(file, {'pago hecho', 'gasto'}), month.expense);
    });

    test('cada pago dice a qué factura o compra corresponde', () async {
      final w = _World();
      await w.ledger.collect(_invoice, accountId: _account);
      await w.ledger.pay(_bill, accountId: _account);
      final lines = (await october(w)).csv.split('\n');
      expect(
        lines,
        contains(
          row([
            'pago recibido',
            '2026-10-24',
            '',
            'Pago Estudio Alameda S.A.S.',
            'Estudio Alameda S.A.S.',
            'Honorarios',
            '',
            '',
            '1785000',
            'registrado',
            'Factura F-0042',
          ]),
        ),
      );
      expect(
        lines,
        contains(
          row([
            'pago hecho',
            '2026-10-24',
            '',
            'Papelería El Norte',
            'Papelería El Norte',
            'Otros',
            '',
            '',
            '180000',
            'registrado',
            'Papelería El Norte: Insumos de oficina',
          ]),
        ),
      );
      // La compra va el día en que se hizo, con su vencimiento aparte.
      expect(
        lines,
        contains(
          row([
            'compra',
            '2026-10-21',
            '2026-11-05',
            'Diseño de empaques',
            'Diseño Gráfico Andino',
            'Otros',
            '',
            '',
            '450000',
            'por pagar',
            '',
          ]),
        ),
      );
    });

    test('la venta lleva el número y la fecha de la factura real', () async {
      final w = _World();
      await w.invoices.create(
        client: 'Tienda Ruda',
        concept: 'Logo',
        number: 'FE-1284',
        base: 1000000,
        chargesIva: true,
        issued: DateTime(2026, 10, 2),
        due: DateTime(2026, 11),
      );
      expect(
        (await october(w)).csv.split('\n'),
        contains(
          row([
            'venta',
            '2026-10-02',
            '2026-11-01',
            'Factura FE-1284: Logo',
            'Tienda Ruda',
            '',
            '1000000',
            '190000',
            '1190000',
            'por cobrar',
            '',
          ]),
        ),
      );
    });

    test('sin la factura, su pago vuelve a ser un ingreso', () async {
      final w = _World();
      await w.ledger.collect(_invoice, accountId: _account);
      await w.invoices.delete(_invoice);
      final file = await october(w);
      expect(file.csv, isNot(contains('pago recibido')));
      expect(total(file, {'ingreso'}), 5421000 + _invoiceTotal);
    });

    test('el pago de una factura de otro mes también lo dice', () async {
      final w = _World();
      final old = await w.invoices.create(
        client: 'Tienda Ruda',
        concept: 'Logo',
        number: 'FE-77',
        base: 300000,
        chargesIva: false,
        issued: DateTime(2026, 8, 3),
        due: DateTime(2026, 9, 2),
      );
      await w.ledger.collect(old.id, accountId: _account);
      final lines = (await october(w)).csv.split('\n');
      expect(lines.where((l) => l.startsWith('venta;2026-08')), isEmpty);
      expect(
        lines.singleWhere((l) => l.endsWith(';Factura FE-77')),
        startsWith('pago recibido;2026-10-24;'),
      );
    });
  });

  group('Repositorios', () {
    test('marcar pagado lo que ya lo está no cambia la fecha', () async {
      final w = _World();
      final paidOn = (await w.invoice('f-40')).paidOn;
      await w.invoices.markPaid('f-40');
      expect((await w.invoice('f-40')).paidOn, paidOn);
      final billPaidOn = (await w.bill('b-0')).paidOn;
      await w.bills.markPaid('b-0');
      expect((await w.bill('b-0')).paidOn, billPaidOn);
    });

    test('repetir una solicitud devuelve la misma factura', () async {
      final w = _World();
      Future<Invoice> create() => w.invoices.create(
        client: 'Tienda Ruda',
        concept: ' Empaques ',
        base: 100000,
        chargesIva: false,
        due: DateTime(2026, 11, 8),
        requestId: 'uno',
      );
      final first = await create();
      final again = await create();
      expect(first.concept, 'Empaques');
      expect(again.id, first.id);
      expect(await currentOf(w.invoices.watch()), hasLength(4));
    });

    test('lo eliminado se puede devolver una sola vez', () async {
      final w = _World();
      final invoice = await w.invoice(_invoice);
      await w.invoices.delete(_invoice);
      await w.invoices.restore(invoice);
      await w.invoices.restore(invoice);
      expect(await currentOf(w.invoices.watch()), hasLength(3));

      final bill = await w.bill(_bill);
      await w.bills.delete(_bill);
      await w.bills.restore(bill);
      await w.bills.restore(bill);
      expect(await currentOf(w.bills.watch()), hasLength(3));
    });
  });
}

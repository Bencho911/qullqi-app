import 'dart:async';

import 'package:flutter/material.dart' show TextField;
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderContainer;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/routes.dart';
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
import 'package:inti/features/home/domain/forecast.dart';
import 'package:inti/features/home/domain/money_summary.dart';
import 'package:inti/features/transactions/data/ledger.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/known_days.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

import '../../helpers/actions.dart';
import '../../helpers/pump.dart';
import 'support.dart';

Invoice _invoice(String id, String number, {DateTime? paidOn}) => Invoice(
  id: id,
  client: 'Tienda Ruda',
  number: number,
  base: 1000000,
  chargesIva: true,
  issued: DateTime(2026, 10),
  due: DateTime(2026, 10, 31),
  paidOn: paidOn,
);

/// Un depósito o un gasto del negocio que trajo el banco, con lo que pagó.
Transaction _paid(
  TransactionKind kind, {
  int amount = 1190000,
  String? note,
  String? invoiceId,
  String? billId,
}) => Transaction(
  id: 'aviso-1',
  title: 'Transferencia Tienda Ruda',
  amount: amount,
  kind: kind,
  accountId: 'davivienda',
  categoryId: 'honorarios',
  ownership: Ownership.business,
  date: DateTime(2026, 10, 22, 9, 40),
  note: note,
  source: TransactionSource.notice,
  invoiceId: invoiceId,
  billId: billId,
);

/// El servidor dice qué pagó cada movimiento. Sin él, lo dicen su nota y su id.
void main() {
  group('La factura que pagó un depósito', () {
    test('es la que dice, aunque otra lleve el mismo número', () {
      final both = [_invoice('1', 'FE-12'), _invoice('2', 'FE-12')];
      Iterable<String> paid({String? invoiceId, String? note}) =>
          invoicesPaidBy(
            _paid(TransactionKind.income, invoiceId: invoiceId, note: note),
            both,
          ).map((i) => i.id);
      expect(paid(note: 'Factura FE-12'), ['1', '2']);
      expect(paid(note: 'Factura FE-12', invoiceId: '2'), ['2']);
      expect(paid(invoiceId: '1'), ['1']);
      // La que no está en la lista no se cambia por otra parecida.
      expect(paid(note: 'Factura FE-12', invoiceId: '3'), isEmpty);
      expect(
        invoicesPaidBy(_paid(TransactionKind.expense, invoiceId: '1'), both),
        isEmpty,
      );
    });

    test('no se ofrece para otra igual, aunque la nota no diga nada', () {
      final open = _invoice('2', 'FE-13');
      List<ReconcileSuggestion> offered({String? invoiceId}) => suggestMatches(
        invoices: [
          _invoice('1', 'FE-12', paidOn: DateTime(2026, 10, 22)),
          open,
        ],
        transactions: [_paid(TransactionKind.income, invoiceId: invoiceId)],
        now: testNow,
      );
      expect(offered().single.invoice.id, '2');
      expect(offered(invoiceId: '1'), isEmpty);
    });

    /// El detalle del depósito que pagó la F-0040, con una nota de la persona
    /// que también la nombra.
    Future<ProviderContainer> open(WidgetTester tester, String route) {
      final repo = MockTransactionsRepository(
        now: () => testNow,
        latency: Duration.zero,
      );
      unawaited(
        repo.add(
          _paid(
            TransactionKind.income,
            amount: 2380000,
            note: 'Factura F-0040 con descuento.',
            invoiceId: 'f-40',
          ),
        ),
      );
      return openRoute(
        tester,
        route,
        overrides: [transactionsRepositoryProvider.overrideWith((_) => repo)],
      );
    }

    testWidgets('la nota es de la persona, y se guarda como la escribe', (
      tester,
    ) async {
      final container = await open(tester, Routes.transaction('aviso-1'));
      expect(find.text('Pagó la factura F-0040'), findsOneWidget);
      final field = find.byType(TextField);
      String written() => tester.widget<TextField>(field).controller!.text;
      expect(written(), 'Factura F-0040 con descuento.');

      await writeIn(tester, 'Nota', 'Factura F-0040, llegó tarde');
      await tapText(tester, 'Guardar nota');
      expect(find.text('Guardamos la nota'), findsOneWidget);
      expect(written(), 'Factura F-0040, llegó tarde');
      final saved = container
          .read(transactionsProvider)
          .requireValue
          .firstWhere((t) => t.id == 'aviso-1');
      expect(saved.note, 'Factura F-0040, llegó tarde');
      expect(saved.invoiceId, 'f-40');
      expect(find.text('Pagó la factura F-0040'), findsOneWidget);
    });

    testWidgets('la factura muestra con qué se pagó', (tester) async {
      await open(tester, Routes.invoice('f-40'));
      expect(find.text('Transferencia Tienda Ruda'), findsOneWidget);
    });
  });

  group('La compra que pagó un gasto', () {
    final expense = _paid(
      TransactionKind.expense,
      amount: 320000,
      billId: 'b-0',
    );

    test('es la que dice o, sin eso, la de "ya le pagué"', () {
      expect(paidBillId(expense), 'b-0');
      final byHand = Transaction(
        id: billPaymentId('b-2'),
        title: 'Papelería El Norte',
        amount: 180000,
        kind: TransactionKind.expense,
        accountId: 'davivienda',
        categoryId: 'otros',
        ownership: Ownership.business,
        date: testNow,
        source: TransactionSource.manual,
      );
      expect(paidBillId(byHand), 'b-2');
      expect(paidBillId(_paid(TransactionKind.expense)), isNull);
    });

    test('sale con su proveedor en el archivo del contador', () async {
      final file = buildAccountantExport(
        invoices: const [],
        bills: await currentOf(
          MockBillsRepository(
            now: () => testNow,
            latency: Duration.zero,
          ).watch(),
        ),
        transactions: [expense],
        period: ExportPeriod.thisMonth,
        now: testNow,
      );
      final row = file.csv
          .split('\n')
          .singleWhere((l) => l.contains('Transferencia Tienda Ruda'));
      expect(row, startsWith('pago hecho;2026-10-22;'));
      expect(row, endsWith(';Hosting Colombia: Plan anual'));
    });

    test('no cuenta en lo que se gasta un día típico', () {
      MonthForecast after(Transaction t) => MonthForecast.compute(
        summary: const MoneySummary(
          liquid: 1000000,
          committed: 0,
          netWorth: 1000000,
          payments: [],
        ),
        transactions: [t],
        fixedKeys: const {},
        known: KnownDays.since(DateTime(2026, 7, 3)),
        now: testNow,
      );
      expect(after(expense).typicalDaily, 0);
      expect(
        after(_paid(TransactionKind.expense, amount: 300000)).typicalDaily,
        10000,
      );
    });

    test('vuelve a deberse si se borra ese gasto', () async {
      final accounts = MockAccountsRepository(
        now: () => testNow,
        latency: Duration.zero,
      );
      final transactions = MockTransactionsRepository(
        now: () => testNow,
        latency: Duration.zero,
      );
      final bills = MockBillsRepository(
        now: () => testNow,
        latency: Duration.zero,
      );
      final business = LocalBusinessLedger(
        invoices: MockInvoicesRepository(
          now: () => testNow,
          latency: Duration.zero,
        ),
        bills: bills,
        ledger: LocalLedger(
          transactions: transactions,
          accounts: accounts,
          now: () => testNow,
        ),
        now: () => testNow,
      );
      Future<DateTime?> paidOn() async =>
          (await currentOf(bills.watch()))
              .firstWhere((b) => b.id == 'b-0')
              .paidOn;
      final before = await paidOn();
      expect(before, isNotNull);
      await transactions.add(expense);
      final reopened = await business.removeMovement(expense);
      expect(reopened.bill?.supplier, 'Hosting Colombia');
      expect(await paidOn(), isNull);
      await reopened.undo();
      expect(await paidOn(), before);
    });
  });
}

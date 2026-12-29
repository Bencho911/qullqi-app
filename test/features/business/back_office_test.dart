import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/business/data/business_back_office.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/business/domain/accountant.dart';
import 'package:inti/features/business/domain/bill.dart';
import 'package:inti/features/business/domain/reconcile.dart';
import 'package:inti/features/commitments/domain/commitment.dart';
import 'package:inti/features/notifications/data/notices.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

import '../../helpers/actions.dart';
import '../../helpers/audit.dart';
import '../../helpers/pump.dart';
import 'support.dart';

Transaction deposit(
  String id,
  String title,
  int amount,
  DateTime date, {
  Ownership ownership = Ownership.business,
  String? note,
}) => Transaction(
  id: id,
  title: title,
  amount: amount,
  kind: TransactionKind.income,
  accountId: 'davivienda',
  categoryId: 'honorarios',
  ownership: ownership,
  date: date,
  note: note,
);

/// Quitar el acceso espera a [gate].
class _NoNetwork extends MockAccountantRepository {
  _NoNetwork() : super(now: () => testNow, latency: Duration.zero);

  final gate = Completer<void>();

  @override
  Future<void> revoke(String id) => gate.future;
}

/// Deja pasar el instante en que un toque tardío no responde la siguiente.
Future<void> settleQuestion(WidgetTester tester) =>
    tester.pump(AppMotion.reveal * 2);

void main() {
  final now = testNow;

  group('Depósitos que parecen un pago (cálculos)', () {
    final f = invoice('1', 'Café Origen S.A.S.', 900000, DateTime(2026, 10, 3));

    test('el mismo valor es coincidencia exacta', () {
      final s = suggestMatches(
        invoices: [f],
        transactions: [
          deposit('d', 'Transferencia', 1071000, DateTime(2026, 10, 22)),
        ],
        now: now,
      );
      expect(s, hasLength(1));
      expect(s.single.confidence, MatchConfidence.exact);
      expect(s.single.id, '1:d');
      expect(s.single.difference, 0);
      expect(s.single.namesClient, isFalse);
    });

    test('un valor parecido con el cliente en el nombre es "parecido"', () {
      final s = suggestMatches(
        invoices: [f],
        transactions: [
          deposit('d', 'Pago Cafe Origen', 1060000, DateTime(2026, 10, 22)),
        ],
        now: now,
      );
      expect(s.single.confidence, MatchConfidence.likely);
      expect(s.single.difference, -11000);
      expect(s.single.namesClient, isTrue);
    });

    test('un valor distinto y sin el cliente no coincide', () {
      expect(
        suggestMatches(
          invoices: [f],
          transactions: [
            deposit('d', 'Otro cliente', 800000, DateTime(2026, 10, 22)),
          ],
          now: now,
        ),
        isEmpty,
      );
    });

    test('un depósito anterior a la factura no cuenta', () {
      expect(
        suggestMatches(
          invoices: [f],
          transactions: [deposit('d', 'x', 1071000, DateTime(2026, 10, 2))],
          now: now,
        ),
        isEmpty,
      );
    });

    test('lo personal no cuenta y un depósito se usa una sola vez', () {
      final g = invoice('2', 'Otro S.A.S.', 900000, DateTime(2026, 10, 4));
      final s = suggestMatches(
        invoices: [f, g],
        transactions: [
          deposit(
            'p',
            'x',
            1071000,
            DateTime(2026, 10, 22),
            ownership: Ownership.personal,
          ),
          deposit('d', 'x', 1071000, DateTime(2026, 10, 22)),
        ],
        now: now,
      );
      // Solo hay un depósito del negocio con ese valor: gana la factura más
      // antigua.
      expect(s, hasLength(1));
      expect(s.single.invoice.id, '1');
    });

    test('el pago justo va a la que cuadra, no a la más vieja', () {
      final old = invoice('1', 'Café Origen', 1000000, DateTime(2026, 10, 4));
      final same = invoice('2', 'Café Origen', 1030000, DateTime(2026, 10, 14));
      final s = suggestMatches(
        invoices: [old, same],
        transactions: [
          deposit('d', 'Pago Café Origen', same.total, DateTime(2026, 10, 22)),
        ],
        now: now,
      );
      expect(s.single.invoice.id, '2');
      expect(s.single.confidence, MatchConfidence.exact);
    });

    test('con el mismo valor, gana la del cliente que nombra el banco', () {
      final other = invoice('1', 'Tienda Ruda', 900000, DateTime(2026, 10));
      final s = suggestMatches(
        invoices: [other, f],
        transactions: [
          deposit('d', 'Pago Cafe Origen', f.total, DateTime(2026, 10, 22)),
          deposit('e', 'Transferencia', f.total, DateTime(2026, 10, 23)),
        ],
        now: now,
      );
      expect(
        {for (final m in s) m.invoice.client: m.deposit.id},
        {'Tienda Ruda': 'e', 'Café Origen S.A.S.': 'd'},
      );
    });

    test('si se parece a dos, va a la de menor diferencia', () {
      final far = invoice('1', 'Café Origen', 1000000, DateTime(2026, 10, 4));
      final near = invoice('2', 'Café Origen', 1030000, DateTime(2026, 10, 5));
      final s = suggestMatches(
        invoices: [far, near],
        transactions: [
          deposit(
            'd',
            'Pago Café Origen',
            near.total - 5000,
            DateTime(2026, 10, 22),
          ),
        ],
        now: now,
      );
      expect(s.single.invoice.id, '2');
      expect(s.single.confidence, MatchConfidence.likely);
    });

    test('el cliente de cada mes: el primer pago es de la primera', () {
      final september = invoice('1', 'Studio Norte', 800000, DateTime(2026, 9));
      final october = invoice('2', 'Studio Norte', 800000, DateTime(2026, 10));
      final s = suggestMatches(
        invoices: [october, september],
        // Como llegan de los movimientos: el más reciente primero.
        transactions: [
          deposit('d2', 'Studio Norte', october.total, DateTime(2026, 10, 20)),
          deposit('d1', 'Studio Norte', october.total, DateTime(2026, 9, 20)),
        ],
        now: now,
      );
      expect([for (final m in s) m.id], ['1:d1', '2:d2']);
    });

    test('el que ya dice qué factura pagó es de esa, no de la más vieja', () {
      final september = invoice('1', 'Studio Norte', 800000, DateTime(2026, 9));
      final october = invoice('2', 'Studio Norte', 800000, DateTime(2026, 10));
      final s = suggestMatches(
        invoices: [september, october],
        transactions: [
          deposit(
            'd',
            'Pago Studio Norte',
            october.total,
            DateTime(2026, 10, 20),
            note: paymentNote(october),
          ),
        ],
        now: now,
      );
      expect(s.single.id, '2:d');
      expect(s.single.confidence, MatchConfidence.exact);
    });

    test('el depósito que ya pagó una factura no sirve para otra igual', () {
      final g = invoice('2', 'Café Origen S.A.S.', 900000, f.issued);
      final paid = f.paid(DateTime(2026, 10, 22));
      final d = deposit(
        'd',
        'Transferencia Café Origen',
        1071000,
        DateTime(2026, 10, 22),
        note: 'Llegó tarde. ${paymentNote(f)}',
      );
      expect(invoicesPaidBy(d, [f]), [f]);
      expect(
        suggestMatches(invoices: [paid, g], transactions: [d], now: now),
        isEmpty,
      );
    });

    test('el cobro que se está guardando no es una pista', () {
      // El ingreso ya se anotó y la factura todavía se debe. Tampoco sirve para
      // otra igual.
      final g = invoice('2', 'Café Origen S.A.S.', 900000, f.issued);
      final d = deposit(
        invoicePaymentId(f.id),
        'Pago Café Origen S.A.S.',
        1071000,
        now,
        note: paymentNote(f),
      );
      expect(
        suggestMatches(invoices: [f, g], transactions: [d], now: now),
        isEmpty,
      );
      // Esa factura se eliminó y se hizo otra vez: ahí sí puede ser su pago.
      expect(
        suggestMatches(invoices: [g], transactions: [d], now: now).single.id,
        '2:${d.id}',
      );
    });

    test('una factura pagada o una sugerencia descartada no vuelve', () {
      final paid = f.paid(DateTime(2026, 10, 20));
      final d = deposit('d', 'x', 1071000, DateTime(2026, 10, 22));
      expect(
        suggestMatches(invoices: [paid], transactions: [d], now: now),
        isEmpty,
      );
      expect(
        suggestMatches(
          invoices: [f],
          transactions: [d],
          now: now,
          dismissed: {'1:d'},
        ),
        isEmpty,
      );
    });
  });

  group('Pagos a proveedores (cálculos)', () {
    test('estado según la fecha', () {
      Bill due(DateTime day) => Bill(
        id: 'b',
        supplier: 'P',
        concept: 'C',
        amount: 1,
        due: day,
        categoryId: 'otros',
      );
      final b = due(DateTime(2026, 10, 25));
      expect(b.statusAt(now), BillStatus.pending);
      expect(due(DateTime(2026, 10, 23)).statusAt(now), BillStatus.overdue);
      expect(b.paid(now).statusAt(now), BillStatus.paid);
      expect(b.paid(now).reopened().statusAt(now), BillStatus.pending);
    });

    test('los pendientes bajan el disponible del negocio; los pagados no', () {
      final open = Bill(
        id: 'o',
        supplier: 'Proveedor',
        concept: 'Insumos',
        amount: 100000,
        due: DateTime(2026, 11),
        categoryId: 'otros',
      );
      final commitments = withBillCommitments(const [], [open, open.paid(now)]);
      expect(commitments, hasLength(1));
      expect(commitments.single.title, 'Proveedor: Insumos');
      expect(commitments.single.ownership, Ownership.business);
      expect(commitments.single.kind, CommitmentKind.bill);
    });
  });

  group('Archivo para el contador', () {
    test('arma ventas, compras y movimientos del periodo', () {
      final export = buildAccountantExport(
        invoices: [
          invoice('1', 'Café; Origen', 900000, DateTime(2026, 10, 3)),
          invoice('0', 'Antiguo', 100000, DateTime(2026, 8, 3)),
        ],
        bills: [
          Bill(
            id: 'b',
            supplier: 'Papelería',
            concept: 'Insumos "A"',
            amount: 180000,
            due: DateTime(2026, 10, 21),
            categoryId: 'otros',
          ),
        ],
        transactions: [
          deposit('d', '=Pago', 500000, DateTime(2026, 10, 20)),
          deposit(
            'p',
            'Personal',
            9000,
            DateTime(2026, 10, 20),
            ownership: Ownership.personal,
          ),
        ],
        period: ExportPeriod.thisMonth,
        now: now,
      );
      final lines = export.csv.split('\n');
      expect(lines.first, accountantCsvHeader);
      // Una venta, una compra y un ingreso; lo personal y lo de agosto no.
      expect((export.invoices, export.bills, export.movements), (1, 1, 1));
      expect(export.rows, 3);
      expect(lines, hasLength(4));
      // Todas las filas traen las mismas columnas que la cabecera.
      expect(lines[2].split(';'), hasLength(lines.first.split(';').length));
      // Las celdas con separador o comillas van entre comillas.
      expect(export.csv, contains('"Café; Origen"'));
      expect(export.csv, contains('"Insumos ""A"""'));
      // Y un nombre que parece fórmula queda como texto.
      expect(export.csv, contains("'=Pago"));
      // Del más antiguo al más reciente.
      expect(lines[1], startsWith('venta;2026-10-03'));
      expect(lines[3], startsWith('compra;2026-10-21'));
    });

    test('el año completo incluye lo de agosto', () {
      final export = buildAccountantExport(
        invoices: [invoice('0', 'Antiguo', 100000, DateTime(2026, 8, 3))],
        bills: const [],
        transactions: const [],
        period: ExportPeriod.thisYear,
        now: now,
      );
      expect(export.rows, 1);
    });

    test('enero ve diciembre como mes pasado', () {
      final jan = DateTime(2027, 1, 10);
      const last = ExportPeriod.lastMonth;
      expect(last.contains(DateTime(2026, 12, 5), jan), isTrue);
      expect(last.contains(DateTime(2027, 1, 5), jan), isFalse);
      expect(last.nameAt(jan), 'diciembre de 2026');
    });

    test('en enero también se puede el año que se cerró', () {
      final jan = DateTime(2027, 1, 10);
      const last = ExportPeriod.lastYear;
      expect(last.contains(DateTime(2026, 1, 5), jan), isTrue);
      expect(last.contains(DateTime(2026, 12, 31), jan), isTrue);
      expect(last.contains(DateTime(2027, 1, 5), jan), isFalse);
      expect(last.fileName(jan), 'inti-movimientos-2026.csv');
    });

    test('el nombre del archivo dice de cuándo es', () {
      expect(
        ExportPeriod.thisMonth.fileName(now),
        'inti-movimientos-octubre-2026.csv',
      );
      expect(ExportPeriod.thisYear.fileName(now), 'inti-movimientos-2026.csv');
    });
  });

  group('Pagos por confirmar (pantalla)', () {
    /// Tres facturas con su depósito, más el de Café Origen.
    FixedInvoices three() {
      final issued = DateTime(2026, 10, 19);
      final repo = MockInvoicesRepository(
        now: () => now,
        latency: Duration.zero,
      );
      unawaited(
        Future.wait([
          repo.restore(
            invoice('50', 'Anticipo', 2500000, issued, chargesIva: false),
          ),
          repo.restore(
            invoice('51', 'Asesoría', 1850000, issued, chargesIva: false),
          ),
        ]),
      );
      return _Live(repo);
    }

    testWidgets('pregunta por el depósito de Café Origen y dice por qué', (
      tester,
    ) async {
      await openRoute(tester, Routes.reconcile);
      expect(
        find.text(
          r'¿Este depósito de $1.071.000 es el pago de la factura F-0041 de '
          'Café Origen S.A.S.?',
        ),
        findsOneWidget,
      );
      expect(find.text('Es el mismo valor'), findsOneWidget);
      expect(find.text('Nombra a tu cliente'), findsOneWidget);
      // Si es una sola no hace falta contar.
      expect(find.text('1 de 1'), findsNothing);
      // Que algo coincida no es plata que entra: el visto no va en verde.
      final mark = tester.widget<LeadingIcon>(
        find.descendant(
          of: find.widgetWithText(RowTile, 'Es el mismo valor'),
          matching: find.byType(LeadingIcon),
        ),
      );
      expect(mark.tint, isNull);
    });

    testWidgets('el monto de la pregunta no se parte ni se deletrea', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await openRoute(
        tester,
        Routes.reconcile,
        size: const Size(320, 640),
        textScale: 2,
      );
      expect(await auditScreen(tester), isEmpty);
      expect(
        find.bySemanticsLabel(RegExp('^¿Este depósito de 1.071.000 pesos es')),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('decir que sí deja la factura pagada y cierra corto', (
      tester,
    ) async {
      final container = await openRoute(tester, Routes.reconcile);
      await tapText(tester, 'Sí, es este pago');
      expect(find.text('Una factura menos por cobrar'), findsOneWidget);
      final invoices = await invoicesOf(tester, container);
      expect(
        invoices.firstWhere((i) => i.number == 'F-0041').paidOn,
        isNotNull,
      );
    });

    testWidgets('responde una tras otra: la segunda no se queda pegada', (
      tester,
    ) async {
      final container = await openRoute(
        tester,
        Routes.reconcile,
        overrides: [three().asOverride],
      );
      expect(find.text('1 de 3'), findsOneWidget);
      await tapText(tester, 'Sí, es este pago');
      await settleQuestion(tester);
      expect(find.text('2 de 3'), findsOneWidget);
      expect(find.text('Confirmando…'), findsNothing);
      await tapText(tester, 'Sí, es este pago');
      await settleQuestion(tester);
      expect(find.text('3 de 3'), findsOneWidget);
      await tapText(tester, 'No es este pago');
      expect(find.text('2 facturas menos por cobrar'), findsOneWidget);
      expect(container.read(dismissedReconcileProvider), hasLength(1));
    });

    testWidgets('un doble toque no responde también la siguiente', (
      tester,
    ) async {
      final container = await openRoute(
        tester,
        Routes.reconcile,
        overrides: [three().asOverride],
      );
      final no = tester.getCenter(find.text('No es este pago'));
      await tester.tapAt(no);
      await tester.pump(const Duration(milliseconds: 120));
      await tester.tapAt(no);
      await tester.pumpAndSettle();
      expect(find.text('2 de 3'), findsOneWidget);
      expect(container.read(dismissedReconcileProvider), hasLength(1));
    });

    testWidgets('decir que no se recuerda, y se puede deshacer', (
      tester,
    ) async {
      final container = await openRoute(tester, Routes.reconcile);
      await tapText(tester, 'No es este pago');
      expect(find.text('Listo, ninguno era'), findsOneWidget);
      expect(
        container.read(dismissedReconcileProvider),
        contains(startsWith('f-41:')),
      );
      await tapText(tester, 'Deshacer');
      expect(find.text('Es el mismo valor'), findsOneWidget);
      expect(container.read(dismissedReconcileProvider), isEmpty);
    });

    testWidgets('sin depósitos parecidos no afirma que algo se confirmó', (
      tester,
    ) async {
      await openRoute(
        tester,
        Routes.reconcile,
        overrides: [FixedInvoices(() => Stream.value(const [])).asOverride],
      );
      expect(find.text('No hay pagos por confirmar'), findsOneWidget);
    });

    testWidgets('en la factura, confirmar es lo primero y no duplica', (
      tester,
    ) async {
      final container = await openRoute(tester, Routes.invoice('f-41'));
      expect(find.text('Parece que ya te pagó'), findsOneWidget);
      // Con un depósito a la vista, "Ya me pagaron" crearía otro ingreso.
      expect(find.text('Ya me pagaron'), findsNothing);
      await tapText(tester, 'Sí, es este pago');
      expect(find.text('Pagada el 22 de octubre.'), findsOneWidget);
      final txs = await read(
        tester,
        container.read(transactionsRepositoryProvider).watch(),
      );
      expect(txs.where((t) => t.amount == 1071000), hasLength(1));
    });

    testWidgets('en la factura, si no era, vuelve a lo de siempre', (
      tester,
    ) async {
      await openRoute(tester, Routes.invoice('f-41'));
      await tapText(tester, 'No es este pago');
      expect(find.text('Ya me pagaron'), findsOneWidget);
      await tapText(tester, 'Deshacer');
      expect(find.text('Sí, es este pago'), findsOneWidget);
    });
  });

  group('Pagos a proveedores (pantallas)', () {
    const paper = 'Papelería El Norte: Insumos de oficina';

    testWidgets('lo que debes, agrupado y con lo vencido primero', (
      tester,
    ) async {
      await openRoute(tester, Routes.bills);
      expect(find.text('Debes a proveedores'), findsOneWidget);
      expect(semanticsLabel('630.000 pesos'), findsOneWidget);
      expect(find.text('Vencidos  1'), findsOneWidget);
      expect(find.text('Por vencer  1'), findsOneWidget);
      expect(find.text('Pagados  1'), findsOneWidget);
    });

    testWidgets('pagarle lo deja pagado, y se puede deshacer', (tester) async {
      await openRoute(tester, Routes.bills);
      await tapText(tester, paper);
      await tapText(tester, 'Ya le pagué');
      expect(find.text('¿De qué cuenta salió la plata?'), findsOneWidget);
      await tapText(tester, 'Davivienda');
      expect(find.text(r'Salieron $180.000 de Davivienda'), findsOneWidget);
      expect(headline('450.000 pesos'), findsOneWidget);
      expect(find.text('Pagados  2'), findsOneWidget);
      await tapText(tester, 'Deshacer');
      expect(semanticsLabel('630.000 pesos'), findsOneWidget);
      expect(find.text('Vencidos  1'), findsOneWidget);
    });

    testWidgets('si se marcó por error, se devuelve aunque pase el tiempo', (
      tester,
    ) async {
      await openRoute(tester, Routes.bills);
      await tapText(tester, paper);
      await tapText(tester, 'Ya le pagué');
      await tapText(tester, 'Davivienda');
      await tester.pump(const Duration(seconds: 12));
      await tester.pumpAndSettle();
      expect(find.text('Pagados  2'), findsOneWidget);

      await tapText(tester, paper);
      await tapText(tester, 'Todavía no le he pagado');
      expect(
        find.text('El pago a Papelería El Norte vuelve a quedar pendiente'),
        findsOneWidget,
      );
      expect(semanticsLabel('630.000 pesos'), findsOneWidget);
      expect(find.text('Vencidos  1'), findsOneWidget);

      await tapText(tester, 'Deshacer');
      expect(headline('450.000 pesos'), findsOneWidget);
      expect(find.text('Pagados  2'), findsOneWidget);
    });

    testWidgets('mientras se guarda, la fila lo dice y no se puede repetir', (
      tester,
    ) async {
      final container = await openRoute(
        tester,
        Routes.bills,
        overrides: [slowBills()],
      );
      await tapText(tester, paper);
      await tapText(tester, 'Ya le pagué');
      await tester.tap(find.text('Davivienda'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Registrando el pago…'), findsOneWidget);
      await tester.tap(find.text(paper));
      await tester.pumpAndSettle();
      expect(find.text('Ya le pagué'), findsNothing);
      await serverReplies(tester);
      final txs = await read(
        tester,
        container.read(transactionsRepositoryProvider).watch(),
      );
      expect(txs.where((t) => t.amount == 180000), hasLength(1));
    });

    testWidgets('eliminarlo se puede deshacer y no habla de cuentas', (
      tester,
    ) async {
      await openRoute(tester, Routes.bills);
      await tapText(tester, paper);
      await tapText(tester, 'Eliminar este pago');
      expect(
        find.text('Eliminamos el pago a Papelería El Norte'),
        findsOneWidget,
      );
      expect(find.text(paper), findsNothing);
      await tapText(tester, 'Deshacer');
      expect(find.text(paper), findsOneWidget);
    });

    testWidgets('registrar uno valida y lo agrega', (tester) async {
      await openRoute(tester, Routes.newBill);
      await tester.tap(find.text('Registrar pago pendiente').last);
      await tester.pumpAndSettle();
      expect(find.text('Escribe el nombre del proveedor.'), findsOneWidget);
      expect(find.text('Escribe qué le compraste.'), findsOneWidget);
      expect(find.text('Escribe cuánto le debes.'), findsOneWidget);
      await writeIn(tester, '¿A quién le debes?', 'Taller Andino');
      await writeIn(tester, '¿Qué le compraste?', 'Mantenimiento');
      await writeIn(tester, '¿Cuánto le debes?', '250000');
      await tapText(tester, 'Otros');
      await tapText(tester, 'Hogar');
      await tester.tap(find.text('Registrar pago pendiente').last);
      await tester.pumpAndSettle();
      expect(
        find.text(r'Registramos que le debes $250.000 a Taller Andino'),
        findsOneWidget,
      );
    });

    testWidgets('con el negocio oculto solo ofrece las cuentas que se ven', (
      tester,
    ) async {
      await openRoute(
        tester,
        Routes.bills,
        overrides: [
          currentUserProvider.overrideWithValue(
            testUser.copyWith(hasBusiness: false),
          ),
        ],
      );
      await tapText(tester, paper);
      await tapText(tester, 'Ya le pagué');
      expect(find.text('Nequi'), findsOneWidget);
      expect(find.text('Davivienda'), findsNothing);
    });

    testWidgets('se puede anotar una compra de antes, ya vencida', (
      tester,
    ) async {
      final container = await openRoute(tester, Routes.newBill);
      await writeIn(tester, '¿A quién le debes?', 'Taller Andino');
      await writeIn(tester, '¿Qué le compraste?', 'Mantenimiento');
      await writeIn(tester, '¿Cuánto le debes?', '250000');
      await tapText(tester, 'Otra fecha', index: 0);
      await tapText(tester, '2');
      await tapText(tester, 'Elegir fecha');
      expect(find.text('Le compraste el 2 de octubre.'), findsOneWidget);
      expect(find.text('Venció el 17 de octubre.'), findsOneWidget);
      await tester.tap(find.text('Registrar pago pendiente').last);
      await tester.pumpAndSettle();
      final saved = (await read(
        tester,
        container.read(billsRepositoryProvider).watch(),
      )).first;
      expect(saved.boughtOn, DateTime(2026, 10, 2));
      expect(saved.due, DateTime(2026, 10, 17));

      await openOn(tester, container, Routes.bills);
      expect(find.text('Vencidos  2'), findsOneWidget);
      await tapText(tester, 'Taller Andino: Mantenimiento');
      expect(find.text('Le compraste el'), findsOneWidget);
      expect(find.text('2 de octubre'), findsOneWidget);
    });

    testWidgets('los vencidos llegan a los avisos', (tester) async {
      final container = await pumpApp(tester);
      final titles = container
          .read(noticesProvider)
          .requireValue
          .map((n) => n.title);
      expect(titles.any((t) => t.contains('Papelería El Norte')), isTrue);
      expect(titles, contains('Parece que Café Origen S.A.S. ya pagó'));
    });
  });

  group('Tu contador (pantalla)', () {
    testWidgets('si no se pudo quitar el acceso, lo dice aunque ya se salió', (
      tester,
    ) async {
      final repo = _NoNetwork();
      await openRoute(
        tester,
        Routes.accountant,
        overrides: [accountantRepositoryProvider.overrideWithValue(repo)],
      );
      await tapText(tester, 'contadora@\u200Bestudiocontable\u200B.co');
      await tapText(tester, 'Quitar el acceso');
      // Mientras se guarda, se ve.
      expect(find.text('Quitando el acceso…'), findsOneWidget);
      await goBack(tester);
      expect(find.text('Tu contador'), findsNothing);
      repo.gate.completeError(Exception('sin red'));
      await tester.pumpAndSettle();
      expect(
        find.text('No pudimos quitar el acceso. Intenta de nuevo.'),
        findsOneWidget,
      );
    });

    testWidgets('el año pasado se ofrece si hay algo de él', (tester) async {
      await openRoute(tester, Routes.accountant);
      expect(find.text('Año pasado'), findsNothing);
      await openRoute(
        tester,
        Routes.accountant,
        overrides: [
          transactionsProvider.overrideWith(
            (_) => Stream.value([
              deposit('d', 'Asesoría', 500000, DateTime(2025, 5, 3)),
            ]),
          ),
        ],
      );
      await tapText(tester, 'Año pasado');
      expect(
        find.descendant(
          of: find.widgetWithText(FactRow, 'Ingresos y gastos'),
          matching: find.text('1'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('dice quién ve el negocio, qué ve y hasta cuándo', (
      tester,
    ) async {
      await openRoute(tester, Routes.accountant);
      expect(find.textContaining('contadora@'), findsOneWidget);
      expect(find.text('Con acceso desde el 25 de agosto'), findsOneWidget);
      expect(find.text('Ve lo del negocio'), findsOneWidget);
      expect(find.text('No ve lo demás'), findsOneWidget);
      expect(find.text('Dura hasta que se lo quites'), findsOneWidget);
    });

    testWidgets('exporta un archivo de Excel con un nombre claro', (
      tester,
    ) async {
      final shared = SharedOut();
      await openRoute(
        tester,
        Routes.accountant,
        overrides: [shared.asOverride],
      );
      await tapText(tester, 'Mes pasado');
      await tapText(tester, 'Exportar a Excel');
      final file = shared.files.single;
      expect(file.name, 'inti-movimientos-septiembre-2026.csv');
      expect(file.mimeType, 'text/csv');
      expect(file.content, contains('Studio Norte'));
    });

    testWidgets('dice que un pago no se cuenta dos veces', (tester) async {
      await openRoute(tester, Routes.accountant);
      // Las dos compras de octubre, aunque una venza en noviembre.
      expect(
        find.descendant(
          of: find.widgetWithText(FactRow, 'Compras a proveedores'),
          matching: find.text('2'),
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining('a qué factura o compra corresponde'),
        findsOneWidget,
      );
    });

    testWidgets('no exporta mientras falte algo por cargar', (tester) async {
      final shared = SharedOut();
      await openRoute(
        tester,
        Routes.accountant,
        settle: false,
        overrides: [
          shared.asOverride,
          FixedBills(() => const Stream.empty()).asOverride,
        ],
      );
      expect(
        find.text('Cargamos todo para que el archivo salga completo.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Exportar a Excel'));
      await tester.pump();
      expect(shared.files, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('no exporta si una fuente falló, y deja reintentar', (
      tester,
    ) async {
      final shared = SharedOut();
      var works = false;
      await openRoute(
        tester,
        Routes.accountant,
        overrides: [
          shared.asOverride,
          FixedBills(
            () => works
                ? Stream.value(const [])
                : Stream.error(Exception('sin red')),
          ).asOverride,
        ],
      );
      expect(
        find.text('No pudimos cargar todo lo del negocio'),
        findsOneWidget,
      );
      // Un aviso como los demás, no uno rojo: no se perdió nada.
      expect(find.byType(SectionError), findsOneWidget);
      await tester.tap(find.text('Exportar a Excel'));
      await tester.pumpAndSettle();
      expect(shared.files, isEmpty);
      works = true;
      await tapText(tester, 'Reintentar');
      await tapText(tester, 'Exportar a Excel');
      expect(shared.files, hasLength(1));
    });

    testWidgets('invitar valida el correo y agrega a la persona', (
      tester,
    ) async {
      await openRoute(tester, Routes.accountant);
      await tapText(tester, 'Invitar a tu contador');
      await writeIn(tester, 'Correo de tu contador', 'no-es-correo');
      await tapText(tester, 'Invitar a ver el negocio');
      expect(
        find.text('Revisa el correo: le falta algo como @correo.com.'),
        findsOneWidget,
      );
      await writeIn(
        tester,
        'Correo de tu contador',
        'Contadora@estudiocontable.co',
      );
      expect(find.text('Esa persona ya está en la lista.'), findsOneWidget);
      await writeIn(tester, 'Correo de tu contador', 'nuevo@contador.co');
      await tapText(tester, 'Invitar a ver el negocio');
      expect(find.text('Invitaste a nuevo@contador.co'), findsOneWidget);
      expect(
        find.text('Invitación pendiente desde el 24 de octubre'),
        findsOneWidget,
      );
    });

    testWidgets(
      'con un correo escrito, cerrar la hoja pregunta',
      (tester) async {
        await openRoute(tester, Routes.accountant, size: phone);
        await tapText(tester, 'Invitar a tu contador');
        await writeIn(tester, 'Correo de tu contador', 'nuevo@contador.co');
        // Arrastrarla no la cierra: es un gesto que no pregunta.
        await tester.drag(
          find.text('Invitar a tu contador').last,
          const Offset(0, 500),
        );
        await tester.pumpAndSettle();
        expect(find.text('nuevo@contador.co'), findsOneWidget);
        // Tocar fuera sí, pero antes pregunta.
        await tester.tapAt(const Offset(200, 20));
        await tester.pumpAndSettle();
        expect(find.text('¿Descartar esta invitación?'), findsOneWidget);
        await tapText(tester, 'Seguir editando');
        expect(find.text('nuevo@contador.co'), findsOneWidget);
        // Y con la X, igual.
        await closeSheet(tester);
        await tapText(tester, 'Descartar invitación');
        expect(find.text('nuevo@contador.co'), findsNothing);
        expect(find.text('Quién puede ver tu negocio'), findsOneWidget);
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.android,
        TargetPlatform.iOS,
      }),
    );

    testWidgets('sin nada escrito, la hoja se cierra de una', (tester) async {
      await openRoute(tester, Routes.accountant);
      await tapText(tester, 'Invitar a tu contador');
      await closeSheet(tester);
      expect(find.text('Correo de tu contador'), findsNothing);
      expect(find.text('¿Descartar esta invitación?'), findsNothing);
    });

    testWidgets('quitar el acceso pide confirmar', (tester) async {
      await openRoute(tester, Routes.accountant);
      await tapNamed(tester, RegExp('^contadora@'));
      await tapText(tester, 'Quitar el acceso');
      expect(
        find.text('Quitamos el acceso de contadora@estudiocontable.co'),
        findsOneWidget,
      );
      expect(find.text('Con acceso desde el 25 de agosto'), findsNothing);
      expect(find.text('Por ahora, solo tú.'), findsOneWidget);
    });
  });

  group('Tu negocio (centro)', () {
    testWidgets('su cifra es lo que te deben y lleva a cada herramienta', (
      tester,
    ) async {
      await openRoute(tester, Routes.businessHub);
      expect(find.text('Te deben'), findsOneWidget);
      expect(semanticsLabel('2.856.000 pesos'), findsOneWidget);
      expect(find.text('2 sin pagar, 1 vencida'), findsOneWidget);
      for (final tool in [
        'Cotizaciones',
        'Facturas mensuales',
        'Enlaces de pago',
        'Contador',
        'Impuestos',
      ]) {
        expect(find.text(tool), findsOneWidget);
      }
      await tapText(tester, 'Cotizaciones');
      expect(find.text('Esperando respuesta'), findsOneWidget);
    });

    testWidgets('sin facturas no dice que están pagadas', (tester) async {
      await openRoute(
        tester,
        Routes.businessHub,
        overrides: [FixedInvoices(() => Stream.value(const [])).asOverride],
      );
      expect(find.text('Aún no registras facturas.'), findsOneWidget);
      expect(find.textContaining('Nadie te debe'), findsNothing);
    });

    testWidgets('con todas pagadas, sí', (tester) async {
      final paid = invoice('7', 'Tienda Ruda', 100000, now).paid(now);
      await openRoute(
        tester,
        Routes.businessHub,
        overrides: [
          FixedInvoices(() => Stream.value([paid])).asOverride,
        ],
      );
      expect(
        find.text('Nadie te debe: tus facturas están pagadas.'),
        findsOneWidget,
      );
    });

    testWidgets('mientras carga no afirma que no hay nada pendiente', (
      tester,
    ) async {
      await openRoute(
        tester,
        Routes.businessHub,
        settle: false,
        overrides: [FixedBills(() => const Stream.empty()).asOverride],
      );
      expect(find.text('Herramientas'), findsOneWidget);
      expect(find.text('Debes a proveedores'), findsNothing);
      expect(find.text(r'$0'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('si una fuente falla lo dice, y las herramientas siguen', (
      tester,
    ) async {
      await openRoute(
        tester,
        Routes.businessHub,
        overrides: [
          FixedBills(() => Stream.error(Exception('sin red'))).asOverride,
        ],
      );
      expect(
        find.text('No pudimos cargar las cuentas del negocio'),
        findsOneWidget,
      );
      expect(find.text('Debes a proveedores'), findsNothing);
      await tapText(tester, 'Cotizaciones');
      expect(find.text('Esperando respuesta'), findsOneWidget);
    });
  });

  group('Capturas y accesibilidad', () {
    final routes = <String, String>{
      'reconcile': Routes.reconcile,
      'bills': Routes.bills,
      'new_bill': Routes.newBill,
      'accountant': Routes.accountant,
      'hub': Routes.businessHub,
    };
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      for (final e in routes.entries) {
        testWidgets('${e.key} (${mode.name})', (tester) async {
          final handle = tester.ensureSemantics();
          await openRoute(tester, e.value, mode: mode);
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile('goldens/${e.key}_${mode.name}.png'),
          );
          await expectAccessible(tester);
          handle.dispose();
        });
      }
    }

    for (final e in routes.entries) {
      testWidgets('${e.key}: texto al 200 % no se rompe', (tester) async {
        await openRoute(tester, e.value, textScale: 2);
        expect(tester.takeException(), isNull);
      });
    }
  });
}

/// Las facturas de [repo], en vivo: lo que se confirma sale de la lista.
class _Live extends FixedInvoices {
  _Live(this.repo) : super(repo.watch);

  final MockInvoicesRepository repo;

  @override
  Future<void> markPaid(String id, {DateTime? on}) => repo.markPaid(id, on: on);
}

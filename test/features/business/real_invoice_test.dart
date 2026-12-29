import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/data/one_step.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/business/domain/business.dart';
import 'package:inti/features/business/domain/reconcile.dart';
import 'package:inti/features/business/domain/terms.dart';
import 'package:inti/features/business/presentation/invoice_detail_page.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

import '../../helpers/actions.dart';
import '../../helpers/pump.dart';
import 'support.dart';

/// La factura de verdad se hizo afuera, con su número y su fecha.
void main() {
  final now = testNow;
  const number = 'Número de tu factura (opcional)';

  Invoice real(String id, String number, {bool own = true, String? concept}) =>
      Invoice(
        id: id,
        client: 'Café Origen S.A.S.',
        number: number,
        ownNumber: own,
        concept: concept,
        base: 1000000,
        chargesIva: true,
        issued: DateTime(2026, 9, 20),
        due: DateTime(2026, 10, 20),
      );

  MockInvoicesRepository repo() =>
      MockInvoicesRepository(now: () => now, latency: Duration.zero);

  group('El número', () {
    test('se compara sin mayúsculas, espacios ni guiones', () {
      final all = [real('1', 'FE-1284')];
      expect(invoiceNumbered('fe 1284', all)?.id, '1');
      expect(invoiceNumbered('FE-128', all), isNull);
      // Sin número no hay con qué comparar.
      expect(invoiceNumbered(' - ', all), isNull);
    });

    test('el de Inti no se le nombra al cliente; el real, sí', () {
      expect(
        reminderText(real('1', 'FE-1284', concept: 'Logo'), now),
        'Hola. Te escribo por la factura FE-1284 de Logo por '
        r'$1.190.000, que venció el 20 de octubre. ¿Me ayudas a revisarla? Si '
        'ya la pagaste, mándame el comprobante y la doy por pagada. ¡Gracias!',
      );
      expect(
        reminderText(real('1', 'F-0043', own: false, concept: 'Logo'), now),
        contains(r'por la factura de Logo por $1.190.000,'),
      );
      expect(
        reminderText(real('1', 'F-0043', own: false), now),
        contains(r'por la factura por $1.190.000,'),
      );
    });

    test('con uno propio, la cuenta de Inti sigue donde iba', () async {
      final r = repo();
      Future<Invoice> create({String? number}) => r.create(
        client: 'Tienda Ruda',
        base: 100000,
        chargesIva: false,
        due: DateTime(2026, 11, 8),
        number: number,
      );
      final own = await create(number: ' SETP990000123 ');
      expect((own.number, own.ownNumber), ('SETP990000123', true));
      // Ya lo usó la persona: Inti pasa al que sigue.
      await create(number: 'F-0043');
      final next = await create(number: '  ');
      expect((next.number, next.ownNumber), ('F-0044', false));
      final ids = {for (final i in await currentOf(r.watch())) i.id};
      expect(ids, hasLength(6));
    });

    test('al eliminarla, su id no lo hereda otra factura', () async {
      final r = repo();
      Future<Invoice> create() => r.create(
        client: 'Tienda Ruda',
        base: 100000,
        chargesIva: false,
        due: DateTime(2026, 11, 8),
      );
      final first = await create();
      await r.delete(first.id);
      final second = await create();
      expect(second.id, isNot(first.id));
      await r.restore(first);
      expect(await currentOf(r.watch()), hasLength(5));
    });
  });

  group('Su pago', () {
    Transaction movement(
      String? note, {
      String id = 'd',
      TransactionKind kind = TransactionKind.income,
    }) => Transaction(
      id: id,
      title: 'Transferencia',
      amount: 1190000,
      kind: kind,
      accountId: 'davivienda',
      categoryId: 'honorarios',
      ownership: Ownership.business,
      date: DateTime(2026, 10, 22),
      note: note,
    );

    test('se reconoce con cualquier número, y no con uno parecido', () {
      final invoices = [real('1', 'FE-12'), real('2', 'FE-123')];
      Iterable<String> paid(String? note) =>
          invoicesPaidBy(movement(note), invoices).map((i) => i.id);
      expect(paid('Llegó tarde. Factura FE-12'), ['1']);
      expect(paid('Factura FE-123. Con recargo'), ['2']);
      expect(paid('Factura FE-12-3'), isEmpty);
      expect(paid('Arriendo'), isEmpty);
      expect(paid(null), isEmpty);
    });

    test('lo que anotó Inti se reconoce aunque se borre la nota', () {
      final i = real('1', 'FE-12');
      expect(invoicesPaidBy(movement(null, id: invoicePaymentId('1')), [i]), [
        i,
      ]);
    });

    test('un gasto que nombra la factura de un proveedor no es un pago', () {
      expect(
        invoicesPaidBy(
          movement('Factura FE-12', kind: TransactionKind.expense),
          [real('1', 'FE-12')],
        ),
        isEmpty,
      );
    });

    test('ya usado en una con número propio, no se propone para otra', () {
      final paid = real('1', 'FE-12').paid(DateTime(2026, 10, 22));
      expect(
        suggestMatches(
          invoices: [paid, real('2', 'FE-13')],
          transactions: [movement(paymentNote(paid))],
          now: now,
        ),
        isEmpty,
      );
    });
  });

  group('El plazo se cuenta desde su fecha', () {
    const usual = [0, 8, 15, 30];

    test('un plazo de los de siempre se vuelve a contar', () {
      expect(
        dueWhenMoved(
          DateTime(2026, 11, 23),
          was: DateTime(2026, 10, 24),
          to: DateTime(2026, 9),
          usual: usual,
        ),
        DateTime(2026, 10),
      );
    });

    test('una fecha del calendario se queda mientras sea posible', () {
      final chosen = DateTime(2026, 10, 27);
      DateTime moved(DateTime to) => dueWhenMoved(
        chosen,
        was: DateTime(2026, 10, 2),
        to: to,
        usual: usual,
      );
      expect(moved(DateTime(2026, 9, 5)), chosen);
      // Nada vence antes de hacerse: se conserva el plazo.
      expect(moved(DateTime(2026, 10, 28)), DateTime(2026, 11, 22));
    });
  });

  group('Si queda abierta de un día para otro', () {
    for (final (route, made, due) in [
      (Routes.newInvoice, 'La hiciste el', 'Vence el 24 de noviembre.'),
      (Routes.newBill, 'Le compraste el', 'Vence el 9 de noviembre.'),
    ]) {
      testWidgets('$route: "Hoy" es el de ahora', (tester) async {
        var today = testNow;
        final container = await openRoute(tester, route, clock: () => today);
        expect(find.textContaining('$made 24 de octubre.'), findsOneWidget);
        today = DateTime(2026, 10, 25, 8);
        container.read(nowProvider.notifier).refresh();
        await tester.pumpAndSettle();
        expect(find.textContaining('$made 25 de octubre.'), findsOneWidget);
        expect(find.textContaining(due), findsOneWidget);
        // La que la persona eligió no se mueve.
        await tapText(tester, 'Ayer', index: 0);
        today = DateTime(2026, 10, 26, 8);
        container.read(nowProvider.notifier).refresh();
        await tester.pumpAndSettle();
        expect(find.textContaining('$made 24 de octubre.'), findsOneWidget);
      });
    }

    for (final (route, says, days) in [
      (Routes.newQuote, 'Es válida hasta el', 8),
      (Routes.newPaymentLink, 'Sirve hasta el', 30),
    ]) {
      testWidgets('$route: los días se cuentan desde hoy', (tester) async {
        var today = testNow;
        final container = await openRoute(tester, route, clock: () => today);
        await tapText(tester, 'En $days días');
        String until(DateTime from) =>
            '$says ${Dates.dayMonth(daysAfter(from, days))}.';
        expect(find.textContaining(until(today)), findsOneWidget);
        today = DateTime(2026, 10, 25, 8);
        container.read(nowProvider.notifier).refresh();
        await tester.pumpAndSettle();
        expect(find.textContaining(until(today)), findsOneWidget);
      });
    }
  });

  group('Registrar la que ya se hizo', () {
    testWidgets('con su número y su fecha, aunque ya esté vencida', (
      tester,
    ) async {
      final shared = SharedOut();
      final container = await openRoute(
        tester,
        Routes.newInvoice,
        overrides: [shared.asOverride],
      );
      await writeIn(tester, '¿Quién es el cliente?', 'Tienda Ruda');
      await writeIn(tester, '¿Qué le cobras?', 'Logo');
      await writeIn(tester, 'Valor antes de IVA', '1000000');
      await writeIn(tester, number, 'FE-1284');
      expect(find.text('La hiciste el 24 de octubre.'), findsOneWidget);
      expect(find.text('Vence el 23 de noviembre.'), findsOneWidget);

      // Se hizo el 20 de agosto, a 30 días: ya se venció.
      await tapText(tester, 'Otra fecha', index: 0);
      await tapNamed(tester, 'Mes anterior');
      await tapNamed(tester, 'Mes anterior');
      await tapText(tester, '20');
      await tapText(tester, 'Elegir fecha');
      expect(
        find.text(
          'La hiciste el 20 de agosto. Su IVA va en el de julio y agosto.',
        ),
        findsOneWidget,
      );
      expect(find.text('A los 30 días'), findsOneWidget);
      expect(find.text('Venció el 19 de septiembre.'), findsOneWidget);

      await tester.tap(find.text('Registrar factura').last);
      await tester.pumpAndSettle();
      expect(find.text(r'Registramos FE-1284 por $1.190.000'), findsOneWidget);
      final saved = (await invoicesOf(tester, container)).first;
      expect((saved.number, saved.ownNumber), ('FE-1284', true));
      expect(saved.issued, DateTime(2026, 8, 20));
      expect(saved.due, DateTime(2026, 9, 19));
      expect(saved.statusAt(now), InvoiceStatus.overdue);

      // El mismo número en la lista, en su detalle y en el recordatorio.
      await openOn(tester, container, Routes.invoices);
      await tapText(tester, 'FE-1284. Venció hace 35 días');
      await tapText(tester, 'Recordarle');
      expect(
        shared.texts.single,
        contains('por la factura FE-1284 de Logo por'),
      );
      // Su IVA no se suma al de septiembre y octubre.
      await openOn(tester, container, Routes.iva);
      expect(find.text(r'$836.000'), findsOneWidget);
    });

    testWidgets('"Ayer" cuenta el plazo desde ayer', (tester) async {
      await openRoute(tester, Routes.newInvoice);
      expect(find.text('En 30 días'), findsOneWidget);
      await tapText(tester, 'Ayer');
      expect(find.text('La hiciste el 23 de octubre.'), findsOneWidget);
      expect(find.text('Vence el 22 de noviembre.'), findsOneWidget);
      await tapText(tester, 'El mismo día');
      expect(find.text('Venció el 23 de octubre.'), findsOneWidget);
    });

    testWidgets('escribir solo el número ya cuenta como algo por descartar', (
      tester,
    ) async {
      await openRoute(tester, Routes.newInvoice);
      await writeIn(tester, number, 'FE-1');
      await closeTask(tester);
      expect(find.text('¿Descartar esta factura?'), findsOneWidget);
    });
  });

  group('Un número repetido', () {
    Future<void> fill(WidgetTester tester) async {
      await writeIn(tester, '¿Quién es el cliente?', 'Tienda Ruda');
      await writeIn(tester, '¿Qué le cobras?', 'Logo');
      await writeIn(tester, 'Valor antes de IVA', '1000000');
      await writeIn(tester, number, 'f 0041');
    }

    testWidgets('se avisa al escribirlo y no se guarda sin confirmar', (
      tester,
    ) async {
      final container = await openRoute(tester, Routes.newInvoice);
      await fill(tester);
      expect(
        find.text(
          'Ya tienes una con ese número: la de Café Origen S.A.S. por '
          r'$1.071.000.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Registrar factura').last);
      await tester.pumpAndSettle();
      expect(find.text('¿Otra factura con el número F-0041?'), findsOneWidget);
      // Cerrar la hoja no registra nada, y corregir tampoco.
      await closeSheet(tester);
      expect(await invoicesOf(tester, container), hasLength(3));
      await tester.tap(find.text('Registrar factura').last);
      await tester.pumpAndSettle();
      await tapText(tester, 'Cambiar el número');
      expect(await invoicesOf(tester, container), hasLength(3));
      expect(find.text('Tienda Ruda'), findsOneWidget);

      await writeIn(tester, number, 'FE-1');
      expect(find.textContaining('Ya tienes una'), findsNothing);
      await tester.tap(find.text('Registrar factura').last);
      await tester.pumpAndSettle();
      expect(await invoicesOf(tester, container), hasLength(4));
    });

    testWidgets('si es a propósito, se puede registrar', (tester) async {
      final container = await openRoute(tester, Routes.newInvoice);
      await fill(tester);
      await tester.tap(find.text('Registrar factura').last);
      await tester.pumpAndSettle();
      await tapText(tester, 'Registrar otra con ese número');
      expect(await invoicesOf(tester, container), hasLength(4));
    });
  });

  group('Lo que ve el cliente', () {
    testWidgets('el enlace de pago no nombra el número de Inti', (
      tester,
    ) async {
      final shared = SharedOut();
      await openRoute(
        tester,
        Routes.newPaymentLinkFor('f-42'),
        overrides: [shared.asOverride],
      );
      expect(find.text('Asesoría de marca de octubre'), findsOneWidget);
      await tapText(tester, 'Crear y compartir enlace');
      expect(shared.texts.single, isNot(contains('F-0042')));
    });

    testWidgets('con número propio, el enlace sí lo lleva', (tester) async {
      await openRoute(
        tester,
        Routes.newPaymentLinkFor('1'),
        overrides: [
          FixedInvoices(() => Stream.value([real('1', 'FE-9')])).asOverride,
        ],
      );
      expect(
        tester.widget<TextField>(find.byType(TextField).first).controller!.text,
        'Factura FE-9',
      );
    });
  });
}

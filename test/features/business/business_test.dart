import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/business/domain/business.dart';
import 'package:inti/features/commitments/data/open_commitments.dart';
import 'package:inti/features/home/domain/home_data.dart';
import 'package:inti/features/home/domain/money_summary.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

import '../../helpers/actions.dart';
import '../../helpers/pump.dart';
import 'support.dart';

Future<void> openBusinessHome(
  WidgetTester tester, {
  ThemeMode mode = ThemeMode.light,
  Size size = const Size(390, 2300),
  double textScale = 1,
}) => pumpApp(
  tester,
  mode: mode,
  size: size,
  textScale: textScale,
  prefs: {'scope': 'business'},
);

void main() {
  final now = testNow;

  group('Cálculos', () {
    late List<Invoice> invoices;
    late List<Transaction> txs;
    setUpAll(() async {
      invoices = await MockInvoicesRepository(
        now: () => now,
        latency: Duration.zero,
      ).watch().first;
      txs = await MockTransactionsRepository(
        now: () => now,
        latency: Duration.zero,
      ).watch().first;
    });

    test('bimestre de IVA y su fecha de referencia', () {
      final p = ivaPeriod(now);
      expect(p.label, 'septiembre y octubre');
      expect(p.due, DateTime(2026, 11, ivaDueDay));
      expect(ivaPeriod(DateTime(2027, 1, 10)).label, 'enero y febrero');
      expect(ivaPeriod(DateTime(2026, 12, 3)).due, DateTime(2027, 1, 12));
    });

    test('estado de cada factura', () {
      Invoice f(String id) => invoices.firstWhere((i) => i.id == id);
      expect(f('f-42').statusAt(now), InvoiceStatus.pending);
      expect(f('f-41').statusAt(now), InvoiceStatus.overdue);
      expect(f('f-40').statusAt(now), InvoiceStatus.paid);
      expect(f('f-42').total, 1500000 + 285000);
      expect(f('f-40').reopened().paidOn, isNull);
    });

    test('IVA = el de las facturas − el de los gastos del negocio', () {
      final iva = IvaEstimate.of(invoices, txs, now);
      expect(iva.generated, 285000 + 171000 + 380000);
      expect(iva.deductible, (142000 * 0.19 / 1.19).round()); // Figma
      expect(iva.toPay, iva.generated - iva.deductible);
      expect(iva.inFavor, 0);
    });

    test('un saldo a favor no se paga', () {
      final iva = IvaEstimate.of(const [], txs, now);
      expect(iva.toPay, 0);
      expect(iva.inFavor, iva.deductible);
    });

    test('resumen del negocio en el mes', () {
      final m = BusinessMonth.of(invoices, txs, now);
      // Anticipo + asesoría + el depósito de Café Origen.
      expect(m.income, 2500000 + 1850000 + 1071000);
      expect(m.expense, 142000);
      expect(m.profit, 5279000);
      expect(m.receivable, 1785000 + 1071000);
      expect(m.openCount, 2);
      expect(m.overdueCount, 1);
    });
  });

  group('El negocio en el Inicio', () {
    testWidgets('primero lo que tiene plata o fecha', (tester) async {
      await openBusinessHome(tester);
      expect(find.text('1 pago por confirmar'), findsOneWidget);
      expect(find.text('Te deben'), findsOneWidget);
      expect(find.text('2 facturas, 1 vencida'), findsOneWidget);
      expect(find.text(r'$2.856.000'), findsOneWidget);
      expect(find.text('Debes a proveedores'), findsOneWidget);
      expect(find.text('2 pagos pendientes, 1 vencido'), findsOneWidget);
      expect(find.text(r'$630.000'), findsOneWidget);
      expect(find.text('Ganancia de octubre'), findsOneWidget);
      expect(find.text(r'$5.279.000'), findsOneWidget);
      expect(find.text('IVA de septiembre y octubre'), findsWidgets);
    });

    testWidgets('el IVA que ya pasó su fecha no se dice en futuro', (
      tester,
    ) async {
      await openRoute(
        tester,
        Routes.businessHub,
        clock: () => DateTime(2026, 11, 14, 9),
      );
      final day = Dates.whole('12 de noviembre');
      expect(find.text('Era hacia el $day'), findsOneWidget);
      expect(find.textContaining('Estimado, para el'), findsNothing);
    });

    testWidgets('cada herramienta abre desde ahí, sin otra pantalla en medio', (
      tester,
    ) async {
      await openBusinessHome(tester);
      for (final (tool, onScreen) in [
        ('Te deben', 'Registrar factura'),
        ('Debes a proveedores', 'Registrar pago pendiente'),
        ('1 pago por confirmar', 'Sí, es este pago'),
        ('IVA de septiembre y octubre', 'Cómo lo calculamos'),
        ('Cotizaciones', 'Crear cotización'),
        ('Facturas mensuales', 'Crear factura mensual'),
        ('Enlaces de pago', 'Crear enlace de pago'),
        ('Contador', 'Exportar a Excel'),
      ]) {
        await tapText(tester, tool);
        expect(find.text(onScreen), findsOneWidget, reason: tool);
        await goBack(tester);
      }
    });

    testWidgets('en Todo, la parte del negocio lleva a la vista Negocio', (
      tester,
    ) async {
      await pumpApp(tester, size: const Size(390, 2300));
      expect(find.text('Herramientas'), findsNothing);
      await tester.tap(semanticsLabel('Negocio: 2.217.672 pesos'));
      await tester.pumpAndSettle();
      expect(find.text('Herramientas'), findsOneWidget);
    });
  });

  group('Facturas', () {
    testWidgets('lo que te deben, agrupado por lo que falta', (tester) async {
      await openRoute(tester, Routes.invoices);
      expect(semanticsLabel('2.856.000 pesos'), findsOneWidget);
      expect(find.text('1 de 2 facturas ya se venció.'), findsOneWidget);
      expect(find.text('Vencidas  1'), findsOneWidget);
      expect(find.text('Por vencer  1'), findsOneWidget);
      expect(find.text('Pagadas  1'), findsOneWidget);
      expect(find.text('F-0041. Venció hace 4 días'), findsOneWidget);
      // Con tres facturas, un buscador solo estorba.
      expect(find.byType(TextField), findsNothing);
    });

    testWidgets('con muchas se puede buscar, y quitar la búsqueda', (
      tester,
    ) async {
      final many = [
        for (var i = 1; i <= 12; i++)
          invoice('$i', i == 7 ? 'Café Ñandú' : 'Cliente $i', 1000, now),
      ];
      await openRoute(
        tester,
        Routes.invoices,
        overrides: [FixedInvoices(() => Stream.value(many)).asOverride],
      );
      await tester.enterText(find.byType(TextField), 'nandu');
      await tester.pumpAndSettle();
      expect(find.text('Café Ñandú'), findsOneWidget);
      expect(find.text('Cliente 1'), findsNothing);
      await tester.enterText(find.byType(TextField), 'zapatos');
      await tester.pumpAndSettle();
      expect(
        find.text('Ninguna factura coincide con «zapatos».'),
        findsOneWidget,
      );
      await tapText(tester, 'Borrar búsqueda');
      expect(find.text('Cliente 1'), findsOneWidget);
    });

    testWidgets('con cientos, solo arma las filas que se ven', (tester) async {
      final hundreds = [
        for (var i = 1; i <= 400; i++)
          invoice(
            '$i',
            'Cliente $i',
            999999999,
            now.subtract(Duration(days: i % 60)),
          ),
      ];
      await openRoute(
        tester,
        Routes.invoices,
        size: phone,
        overrides: [FixedInvoices(() => Stream.value(hundreds)).asOverride],
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(RowTile).evaluate().length, lessThan(30));
    });

    testWidgets('sin ninguna, invita a registrar la primera', (tester) async {
      await openRoute(
        tester,
        Routes.invoices,
        overrides: [FixedInvoices(() => Stream.value(const [])).asOverride],
      );
      expect(find.text('Anota lo que te deben'), findsOneWidget);
      await tapText(tester, 'Registrar factura');
      expect(find.text('¿Quién es el cliente?'), findsOneWidget);
    });

    testWidgets('si falla, lo dice y deja reintentar', (tester) async {
      var works = false;
      final repo = MockInvoicesRepository(
        now: () => now,
        latency: Duration.zero,
      );
      await openRoute(
        tester,
        Routes.invoices,
        overrides: [
          FixedInvoices(
            () => works ? repo.watch() : Stream.error(Exception('sin red')),
          ).asOverride,
        ],
      );
      expect(find.text('No pudimos cargar tus facturas'), findsOneWidget);
      expect(find.text(r'$0'), findsNothing);
      works = true;
      await tapText(tester, 'Reintentar');
      expect(find.text('Vencidas  1'), findsOneWidget);
    });
  });

  group('Datos que no se pudieron actualizar', () {
    testWidgets('se conserva lo que ya se veía, y se dice', (tester) async {
      final source = StreamController<List<Invoice>>()
        ..add([invoice('7', 'Tienda Ruda', 100000, now)]);
      addTearDown(source.close);
      await openRoute(
        tester,
        Routes.invoices,
        overrides: [FixedInvoices(() => source.stream).asOverride],
      );
      expect(find.text('No pudimos actualizar tus facturas'), findsNothing);
      source.addError(Exception('sin red'));
      await tester.pumpAndSettle();
      expect(find.text('No pudimos actualizar tus facturas'), findsOneWidget);
      expect(find.widgetWithText(RowTile, 'Tienda Ruda'), findsOneWidget);
      expect(headline('119.000 pesos'), findsOneWidget);
    });
  });

  group('Varios bimestres de IVA por pagar', () {
    testWidgets('cada uno abre el suyo, y se paga ese', (tester) async {
      var now = DateTime(2026, 5, 20, 9);
      final container = await openRoute(
        tester,
        Routes.payments,
        size: const Size(390, 3600),
        clock: () => now,
      );
      final invoices = container.read(invoicesRepositoryProvider);
      for (final month in [5, 7, 9]) {
        now = DateTime(2026, month, 20, 9);
        unawaited(
          invoices.create(
            client: 'Tienda $month',
            base: month * 1000000,
            chargesIva: true,
            due: DateTime(2026, month + 1, 20),
          ),
        );
        await tester.pumpAndSettle();
      }
      now = testNow;
      container.read(nowProvider.notifier).refresh();
      await tester.pumpAndSettle();

      await tapText(tester, 'IVA de julio y agosto');
      expect(find.text('IVA estimado de julio y agosto'), findsOneWidget);
      expect(find.text('Tienda 7'), findsOneWidget);
      expect(find.text('También por pagar'), findsOneWidget);
      expect(find.text('IVA de mayo y junio'), findsOneWidget);
      expect(find.text('IVA de septiembre y octubre'), findsOneWidget);

      await tapText(tester, 'Ya lo pagué');
      await tapText(tester, 'Ya está en mis movimientos');
      expect(find.text('IVA de julio y agosto: pagado'), findsOneWidget);
      final open = container.read(openCommitmentsProvider).requireValue;
      final ids = [
        for (final c in open)
          if (c.id.startsWith('iva:')) c.id,
      ];
      expect(ids, isNot(contains('iva:2026-7')));
      expect(ids, contains('iva:2026-5'));

      // Y se llega a otro desde aquí.
      await tapText(tester, 'IVA de mayo y junio', index: 0);
      expect(find.text('IVA estimado de mayo y junio'), findsOneWidget);
    });
  });

  group('Cobrar una factura', () {
    testWidgets('elige la cuenta, crea el ingreso y sube la ganancia', (
      tester,
    ) async {
      await openBusinessHome(tester);
      await tapText(tester, 'Te deben');
      await tapText(tester, 'Estudio Alameda S.A.S.');
      expect(find.text('Vence en 4 días.'), findsOneWidget);
      await tapText(tester, 'Ya me pagaron');
      expect(find.text('¿A qué cuenta entró la plata?'), findsOneWidget);
      await tapText(tester, 'Daviplata');
      expect(find.text(r'Entraron $1.785.000 a Daviplata'), findsOneWidget);
      expect(find.text('Pagada el 24 de octubre.'), findsOneWidget);
      // Ya pagada: ni se cobra otra vez ni se recuerda.
      expect(find.text('Ya me pagaron'), findsNothing);
      expect(find.text('Recordarle'), findsNothing);
      expect(find.text('Pago Estudio Alameda S.A.S.'), findsOneWidget);
      await goBack(tester);
      expect(find.text('Por vencer  1'), findsNothing);
      await goBack(tester);
      expect(find.text(r'$7.064.000'), findsOneWidget);
    });

    testWidgets('se puede deshacer', (tester) async {
      final container = await openRoute(tester, Routes.invoice('f-42'));
      await tapText(tester, 'Ya me pagaron');
      await tapText(tester, 'Daviplata');
      await tapText(tester, 'Deshacer');
      expect(find.text('La factura F-0042 sigue sin pagar'), findsOneWidget);
      expect(find.text('Ya me pagaron'), findsOneWidget);
      final txs = await read(
        tester,
        container.read(transactionsRepositoryProvider).watch(),
      );
      expect(txs.where((t) => t.amount == 1785000), isEmpty);
    });

    testWidgets('si se marcó por error, se devuelve aunque pase el tiempo', (
      tester,
    ) async {
      final container = await openRoute(tester, Routes.invoice('f-42'));
      Future<int> income() async => (await read(
        tester,
        container.read(transactionsRepositoryProvider).watch(),
      )).where((t) => t.amount == 1785000).length;
      await tapText(tester, 'Ya me pagaron');
      await tapText(tester, 'Daviplata');
      await tester.pump(const Duration(seconds: 12));
      await tester.pumpAndSettle();
      expect(find.text('Deshacer'), findsNothing);

      await tapText(tester, 'Todavía no me pagan');
      expect(
        find.text('La factura F-0042 vuelve a quedar pendiente'),
        findsOneWidget,
      );
      expect(find.text('Ya me pagaron'), findsOneWidget);
      expect(await income(), 0);

      await tapText(tester, 'Deshacer');
      expect(find.text('Pagada el 24 de octubre.'), findsOneWidget);
      expect(await income(), 1);
    });

    testWidgets('cómo quedó se dice aunque ya no esté ahí', (tester) async {
      final container = await openRoute(
        tester,
        Routes.invoice('f-42'),
        overrides: [slowInvoices()],
      );
      await tapText(tester, 'Ya me pagaron');
      await tester.tap(find.text('Daviplata'));
      await tester.pump();
      container.read(routerProvider).pop();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.text('Factura F-0042'), findsNothing);
      expect(find.text(r'Entraron $1.785.000 a Daviplata'), findsOneWidget);
      await tapText(tester, 'Deshacer');
      expect(find.text('La factura F-0042 sigue sin pagar'), findsOneWidget);
    });

    testWidgets('mientras se guarda lo dice, y otro toque no hace nada', (
      tester,
    ) async {
      final container = await openRoute(
        tester,
        Routes.invoice('f-42'),
        overrides: [slowInvoices()],
      );
      await tapText(tester, 'Ya me pagaron');
      await tester.tap(find.text('Daviplata'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Registrando el pago…'), findsOneWidget);
      // El ingreso ya se anotó: no se pregunta si ese es el pago.
      expect(find.text('Parece que ya te pagó'), findsNothing);
      await tester.tap(find.text('Registrando el pago…'));
      await tester.pumpAndSettle();
      expect(find.text('¿A qué cuenta entró la plata?'), findsNothing);
      final txs = await read(
        tester,
        container.read(transactionsRepositoryProvider).watch(),
      );
      expect(txs.where((t) => t.amount == 1785000), hasLength(1));
    });

    testWidgets('el recordatorio va escrito y con sus datos', (tester) async {
      final shared = SharedOut();
      await openRoute(
        tester,
        Routes.invoice('f-42'),
        overrides: [shared.asOverride],
      );
      await tapText(tester, 'Recordarle');
      expect(
        shared.texts.single,
        'Hola. Te recuerdo la factura de Asesoría de marca de octubre por '
        r'$1.785.000, que vence el 28 de octubre. Si ya la pagaste, no tengas '
        'en cuenta este mensaje. ¡Gracias!',
      );
    });

    testWidgets('eliminarla se puede deshacer', (tester) async {
      await openRoute(tester, Routes.invoices);
      await tapText(tester, 'Estudio Alameda S.A.S.');
      await tapText(tester, 'Eliminar factura');
      expect(find.text('Eliminamos la factura F-0042'), findsOneWidget);
      expect(find.text('Estudio Alameda S.A.S.'), findsNothing);
      await tapText(tester, 'Deshacer');
      expect(find.text('Estudio Alameda S.A.S.'), findsOneWidget);
    });

    testWidgets('dice su número, y si es el de Inti', (tester) async {
      final container = await openRoute(tester, Routes.invoice('f-42'));
      expect(find.widgetWithText(FactRow, 'Número en Inti'), findsOneWidget);
      unawaited(
        container
            .read(invoicesRepositoryProvider)
            .create(
              client: 'Tienda Ruda',
              number: 'FE-1284',
              base: 100000,
              chargesIva: false,
              due: DateTime(2026, 11, 8),
            ),
      );
      await tester.pumpAndSettle();
      await openOn(tester, container, Routes.invoice('f-43'));
      expect(
        find.descendant(
          of: find.widgetWithText(FactRow, 'Número'),
          matching: find.text('FE-1284'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('una pagada dice cuándo se hizo y cuándo vencía', (
      tester,
    ) async {
      await openRoute(tester, Routes.invoice('f-40'));
      Finder fact(String label, String value) => find.descendant(
        of: find.widgetWithText(FactRow, label),
        matching: find.text(value),
      );
      expect(fact('La hiciste el', '20 de septiembre'), findsOneWidget);
      expect(fact('Vencía el', '5 de octubre'), findsOneWidget);
    });

    testWidgets('una de otro año dice el año', (tester) async {
      final old = invoice(
        '9',
        'Tienda Ruda',
        100000,
        DateTime(2025, 11, 3),
        due: DateTime(2025, 12, 3),
      );
      await openRoute(
        tester,
        Routes.invoice('9'),
        overrides: [
          FixedInvoices(() => Stream.value([old])).asOverride,
        ],
      );
      expect(find.text('3 de noviembre de 2025'), findsOneWidget);
      expect(find.text('3 de diciembre de 2025'), findsOneWidget);
    });

    testWidgets('una que ya no existe ofrece volver a la lista', (
      tester,
    ) async {
      await openRoute(tester, Routes.invoice('no-existe'));
      expect(find.text('Esta factura ya no está'), findsOneWidget);
      await tapText(tester, 'Ver facturas');
      expect(find.text('Te deben'), findsOneWidget);
    });
  });

  group('Registrar una factura', () {
    testWidgets('muestra el desglose mientras se escribe y la guarda', (
      tester,
    ) async {
      final container = await openRoute(tester, Routes.newInvoice);
      expect(find.textContaining('No se emite ante la DIAN'), findsOneWidget);
      await writeIn(tester, '¿Quién es el cliente?', 'Tienda Ruda');
      await writeIn(tester, '¿Qué le cobras?', 'Empaques');
      await writeIn(tester, 'Valor antes de IVA', '1000000');
      expect(find.text(r'Suma $190.000 al valor.'), findsOneWidget);
      expect(find.text(r'$1.190.000'), findsOneWidget);
      await tapText(tester, 'En 8 días');
      expect(find.text('Vence el 1 de noviembre.'), findsOneWidget);
      await tester.tap(find.text('Registrar factura').last);
      await tester.pumpAndSettle();
      expect(find.text(r'Registramos F-0043 por $1.190.000'), findsOneWidget);
      final saved = (await invoicesOf(tester, container)).first;
      expect(saved.client, 'Tienda Ruda');
      expect(saved.concept, 'Empaques');
      expect(saved.due, DateTime(2026, 11));
    });

    testWidgets('sin datos dice qué falta en cada campo', (tester) async {
      await openRoute(tester, Routes.newInvoice);
      await tester.tap(find.text('Registrar factura').last);
      await tester.pumpAndSettle();
      expect(find.text('Escribe el nombre de tu cliente.'), findsOneWidget);
      expect(find.text('Escribe qué le cobras.'), findsOneWidget);
      expect(find.text('Escribe cuánto le cobras.'), findsOneWidget);
    });

    testWidgets('un cliente que ya tienes se escribe con un toque', (
      tester,
    ) async {
      await openRoute(tester, Routes.newInvoice);
      await tapText(tester, 'Café Origen S.A.S.');
      final field = tester.widget<TextField>(find.byType(TextField).first);
      expect(field.controller!.text, 'Café Origen S.A.S.');
    });

    testWidgets('cambiar solo la fecha ya cuenta como algo por descartar', (
      tester,
    ) async {
      await openRoute(tester, Routes.newInvoice);
      // El de "¿Cuándo vence?": "¿Cuándo la hiciste?" ya dice hoy.
      await tapText(tester, 'Hoy', index: 1);
      await closeTask(tester);
      expect(find.text('¿Descartar esta factura?'), findsOneWidget);
    });

    testWidgets('otra fecha se elige con el calendario del teléfono', (
      tester,
    ) async {
      await openRoute(tester, Routes.newInvoice);
      await tapText(tester, 'Otra fecha', index: 1);
      await tapText(tester, '27');
      await tapText(tester, 'Elegir fecha');
      expect(find.text('Vence el 27 de noviembre.'), findsOneWidget);
    });
  });

  group('IVA', () {
    testWidgets('dice de dónde sale y que la fecha es de referencia', (
      tester,
    ) async {
      await openRoute(tester, Routes.iva);
      expect(find.text('IVA estimado de septiembre y octubre'), findsOneWidget);
      expect(semanticsLabel('813.328 pesos'), findsOneWidget);
      expect(find.text(r'$836.000'), findsOneWidget);
      expect(find.text(r'−$22.672'), findsOneWidget);
      expect(find.text('La fecha es de referencia'), findsOneWidget);
      expect(
        find.text(
          'Para pagar hacia el 12 de noviembre. Ya lo restamos de tu '
          'disponible.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('al oír sus facturas se sabe cuál cifra es el IVA', (
      tester,
    ) async {
      await openRoute(tester, Routes.iva);
      expect(
        semanticsLabel(
          'Estudio Alameda S.A.S. Factura F-0042 por 1.785.000 pesos. IVA: '
          '285.000 pesos',
        ),
        findsOneWidget,
      );
    });

    testWidgets('si faltan más de 30 días no dice que ya se restó', (
      tester,
    ) async {
      // El 12 de noviembre todavía está a 38 días.
      final october = DateTime(2026, 10, 5, 10);
      final container = await pumpApp(tester, clock: () => october);
      await tester.runAsync(() async {});
      await openOn(tester, container, Routes.iva);
      expect(
        find.textContaining('Lo restamos de tu disponible cuando falten 30'),
        findsOneWidget,
      );
      expect(find.textContaining('Ya lo restamos'), findsNothing);
    });

    testWidgets('cerrado el bimestre, se puede decir que ya se pagó', (
      tester,
    ) async {
      final november = DateTime(2026, 11, 5, 10);
      final container = await pumpApp(tester, clock: () => november);
      final before = container.read(homeDataProvider).requireValue;
      expect(
        before.summary.payments.where((p) => p.kind == PaymentKind.tax),
        isNotEmpty,
      );
      await openOn(tester, container, Routes.iva);
      expect(find.text('IVA de septiembre y octubre'), findsNothing);
      expect(find.text('IVA estimado de septiembre y octubre'), findsOneWidget);
      expect(find.text('IVA de noviembre y diciembre'), findsOneWidget);

      await tapText(tester, 'Ya lo pagué');
      await tapText(tester, 'Ya está en mis movimientos');
      expect(find.text('IVA de septiembre y octubre: pagado'), findsOneWidget);
      expect(
        find.text('IVA estimado de noviembre y diciembre'),
        findsOneWidget,
      );
      expect(
        container
            .read(homeDataProvider)
            .requireValue
            .summary
            .payments
            .where((p) => p.kind == PaymentKind.tax),
        isEmpty,
      );
      await tapText(tester, 'Deshacer');
      expect(find.text('IVA estimado de septiembre y octubre'), findsOneWidget);
    });

    testWidgets('si falta una fuente no muestra un IVA a medias', (
      tester,
    ) async {
      await openRoute(
        tester,
        Routes.iva,
        overrides: [
          FixedInvoices(() => Stream.error(Exception('sin red'))).asOverride,
        ],
      );
      expect(find.text('No pudimos cargar tu IVA'), findsOneWidget);
      expect(find.text('Cómo lo calculamos'), findsNothing);
    });
  });

  group('Capturas y accesibilidad', () {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('inicio del negocio (${mode.name})', (tester) async {
        final handle = tester.ensureSemantics();
        await openBusinessHome(tester, mode: mode);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/business_home_${mode.name}.png'),
        );
        await expectAccessible(tester);
        handle.dispose();
      });
    }

    for (final (name, route, size) in [
      ('invoices', Routes.invoices, phone),
      ('invoice_detail', Routes.invoice('f-42'), phone),
      // Enteras: la revisión de contraste también mide lo que tapa el pie.
      ('invoice_overdue', Routes.invoice('f-41'), const Size(390, 1000)),
      ('new_invoice', Routes.newInvoice, const Size(390, 1200)),
      ('iva', Routes.iva, phone),
    ]) {
      testWidgets(name, (tester) async {
        final handle = tester.ensureSemantics();
        await openRoute(tester, route, size: size);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/$name.png'),
        );
        await expectAccessible(tester);
        handle.dispose();
      });
    }

    testWidgets('negocio con texto al 200 %', (tester) async {
      await openBusinessHome(tester, textScale: 2, size: const Size(390, 4200));
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/business_home_text200.png'),
      );
    });
  });
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/share/share_service.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/sales/data/sales_repositories.dart';
import 'package:inti/features/sales/domain/sales.dart';
import 'package:inti/features/sales/presentation/quote_detail_page.dart';

import '../../helpers/actions.dart';
import '../../helpers/money_flows.dart' show push;
import '../../helpers/pump.dart';
import '../business/support.dart';

/// Un teléfono que no logra abrir las opciones para compartir.
class _NoShare extends SharedOut {
  @override
  Future<bool> text(String text, {String? subject, Rect? origin}) =>
      Future.error(Exception('sin opciones'));
}

/// Factura mensual de prueba.
InvoiceTemplate template({
  int day = 5,
  bool active = true,
  DateTime? activeSince,
  DateTime? lastIssued,
}) => InvoiceTemplate(
  id: 't',
  client: 'c',
  concept: 'x',
  base: 800000,
  chargesIva: true,
  dayOfMonth: day,
  termDays: 15,
  active: active,
  activeSince: activeSince,
  lastIssued: lastIssued,
);

/// Desactivar un enlace espera a [gate].
class _NoNetwork extends MockPaymentLinksRepository {
  _NoNetwork() : super(now: () => testNow, latency: Duration.zero);

  final gate = Completer<void>();

  @override
  Future<void> cancel(String id) => gate.future;
}

/// El teléfono no abre la hoja de compartir.
class _BrokenShare extends SharedOut {
  @override
  Future<bool> text(String text, {String? subject, Rect? origin}) async =>
      throw Exception('sin opciones');
}

void main() {
  final now = testNow;

  group('Cotizaciones (cálculos)', () {
    final quote = Quote(
      id: 'q',
      client: 'Cliente',
      number: 'C-0001',
      lines: const [
        QuoteLine(description: 'A', amount: 1800000, quantity: 3),
        QuoteLine(description: 'B', amount: 600000),
      ],
      chargesIva: true,
      issued: DateTime(2026, 10, 19),
      validUntil: DateTime(2026, 11, 3),
      status: QuoteStatus.sent,
    );

    test('suma productos o servicios e IVA', () {
      expect(quote.base, 2400000);
      expect(quote.iva, 456000);
      expect(quote.total, 2856000);
      expect(quote.lines.first.unitPrice, 600000);
      expect(quote.concept, 'A y B');
    });

    test('sin IVA, el total es el valor', () {
      final q = Quote(
        id: 'q',
        client: 'c',
        number: 'C-0002',
        lines: const [QuoteLine(description: 'A', amount: 1000)],
        chargesIva: false,
        issued: DateTime(2026, 10),
        validUntil: DateTime(2026, 11),
        status: QuoteStatus.draft,
      );
      expect(q.iva, 0);
      expect(q.total, 1000);
    });

    test('una enviada que pasó su fecha queda vencida', () {
      expect(quote.statusAt(DateTime(2026, 11)), QuoteStatus.sent);
      expect(quote.statusAt(DateTime(2026, 11, 4)), QuoteStatus.expired);
      // Una aceptada nunca se vence.
      expect(
        quote.copyWith(status: QuoteStatus.accepted).statusAt(DateTime(2027)),
        QuoteStatus.accepted,
      );
    });

    test('el mensaje para el cliente trae todo lo que hay que saber', () {
      expect(
        quoteText(quote),
        'Hola. Esta es la cotización C-0001 para Cliente:\n'
        '\n'
        r'A, 3 por $600.000: $1.800.000'
        '\n'
        r'B: $600.000'
        '\n'
        r'IVA del 19 %: $456.000'
        '\n'
        r'Total: $2.856.000'
        '\n\n'
        'Es válida hasta el 3 de noviembre. Si tienes dudas, escríbeme.',
      );
    });
  });

  group('Facturas mensuales (cálculos)', () {
    test('IVA y total', () {
      expect(template().iva, 152000);
      expect(template().total, 952000);
    });

    test('si el día ya pasó, la próxima es el mes siguiente', () {
      expect(template().nextIssue(now), DateTime(2026, 11, 5));
    });

    test('si el día aún no llega y no se ha registrado, es este mes', () {
      expect(template(day: 28).nextIssue(now), DateTime(2026, 10, 28));
      // Pero si ya se registró este mes, pasa al siguiente.
      expect(
        template(day: 28, lastIssued: DateTime(2026, 10, 20)).nextIssue(now),
        DateTime(2026, 11, 28),
      );
    });

    test('un día que el mes no tiene cae en su último día', () {
      expect(
        template(day: 31).nextIssue(DateTime(2027, 2, 3)),
        DateTime(2027, 2, 28),
      );
    });

    test('toca registrarla desde su día y hasta que se registre', () {
      expect(template().isDueAt(now), isTrue);
      expect(template(day: 28).isDueAt(now), isFalse);
      expect(template(day: 28).isDueAt(DateTime(2026, 10, 28)), isTrue);
      expect(template(active: false).isDueAt(now), isFalse);
      expect(template(lastIssued: DateTime(2026, 10, 5)).isDueAt(now), isFalse);
    });

    test('la que quedó sin registrar no se pierde al cambiar de mes', () {
      final t = template(day: 25, activeSince: DateTime(2026, 9, 20));
      DateTime month(int m, int d) => t.monthToRegister(DateTime(2026, m, d));
      expect(month(9, 30), DateTime(2026, 9));
      expect(month(10, 1), DateTime(2026, 9));
      expect(t.isDueAt(DateTime(2026, 10)), isTrue);
      // Hasta que llega el día de la siguiente.
      expect(month(10, 24), DateTime(2026, 9));
      expect(month(10, 25), DateTime(2026, 10));
      expect(monthsToRegister([t, template()], now), 'septiembre y octubre');
      // La que se registró, o la de antes de crearla o reanudarla, no falta.
      for (final other in [
        template(day: 25, lastIssued: DateTime(2026, 9, 25)),
        template(day: 25, activeSince: DateTime(2026, 9, 26)),
      ]) {
        expect(other.monthToRegister(now), DateTime(2026, 10));
      }
    });
  });

  group('Enlaces de pago (cálculos)', () {
    final link = PaymentLink(
      id: 'l',
      concept: 'x',
      amount: 1000,
      createdAt: DateTime(2026, 10, 20),
      expiresAt: DateTime(2026, 10, 30),
      status: PaymentLinkStatus.active,
      url: 'https://pago.inti.app/l/abc',
    );

    test('vence con la fecha', () {
      expect(link.statusAt(DateTime(2026, 10, 30)), PaymentLinkStatus.active);
      expect(link.statusAt(DateTime(2026, 10, 31)), PaymentLinkStatus.expired);
    });

    test('uno pagado o desactivado no cambia', () {
      expect(
        link.copyWith(status: PaymentLinkStatus.paid).statusAt(DateTime(2027)),
        PaymentLinkStatus.paid,
      );
    });
  });

  group('Repositorios', () {
    test('cotizaciones: numeración, envío y conversión', () async {
      final repo = MockQuotesRepository(now: () => now, latency: Duration.zero);
      final q = await repo.create(
        client: ' Nuevo ',
        lines: const [QuoteLine(description: 'A', amount: 100000)],
        chargesIva: true,
        validDays: 15,
        send: true,
      );
      expect(q.number, 'C-0004');
      expect(q.client, 'Nuevo');
      expect(q.status, QuoteStatus.sent);
      expect(q.validUntil, DateTime(2026, 11, 8));

      await repo.linkInvoice(q.id, 'f-99');
      final saved = (await repo.watch().first).firstWhere((x) => x.id == q.id);
      expect(saved.status, QuoteStatus.accepted);
      expect(saved.invoiceId, 'f-99');
    });

    test(
      'facturas mensuales: registrar marca el mes y pausar la apaga',
      () async {
        final repo = MockInvoiceTemplatesRepository(
          now: () => now,
          latency: Duration.zero,
        );
        final t = await repo.create(
          client: 'X',
          concept: 'Y',
          base: 500000,
          chargesIva: false,
          dayOfMonth: 10,
          termDays: 30,
        );
        expect(t.issuedThisMonth(now), isFalse);
        await repo.markIssued(t.id);
        await repo.setActive(t.id, active: false);
        final saved = (await repo.watch().first).firstWhere(
          (x) => x.id == t.id,
        );
        expect(saved.issuedThisMonth(now), isTrue);
        expect(saved.active, isFalse);
      },
    );

    test('enlaces: se crean activos y se desactivan', () async {
      final repo = MockPaymentLinksRepository(
        now: () => now,
        latency: Duration.zero,
      );
      final l = await repo.create(
        concept: 'Anticipo',
        amount: 250000,
        validDays: 7,
      );
      expect(l.status, PaymentLinkStatus.active);
      expect(l.url, startsWith('https://pago.inti.app/l/'));
      expect(l.expiresAt, DateTime(2026, 10, 31));
      await repo.cancel(l.id);
      // Uno que ya se pagó no se puede desactivar.
      await repo.cancel('pl-2');
      final all = await repo.watch().first;
      PaymentLinkStatus of(String id) =>
          all.firstWhere((x) => x.id == id).status;
      expect(of(l.id), PaymentLinkStatus.cancelled);
      expect(of('pl-2'), PaymentLinkStatus.paid);
    });
  });

  group('Cotizaciones (pantallas)', () {
    testWidgets('lista por estado, con lo que espera respuesta arriba', (
      tester,
    ) async {
      await openRoute(tester, Routes.quotes);
      expect(find.text('Esperando respuesta'), findsOneWidget);
      expect(headline('2.856.000 pesos'), findsOneWidget);
      expect(find.text('Por responder  1'), findsOneWidget);
      expect(find.text('Borradores  1'), findsOneWidget);
      expect(find.text('Rechazadas  1'), findsOneWidget);
      expect(find.text('C-0003. Vence en 10 días'), findsOneWidget);
    });

    testWidgets('aceptarla registra una sola factura y lleva a ella', (
      tester,
    ) async {
      final container = await openRoute(
        tester,
        Routes.quote('q-3'),
        overrides: [slowInvoices()],
      );
      expect(find.text('Estudio Alameda S.A.S.'), findsOneWidget);
      // Dos toques seguidos, antes de que la pantalla alcance a cambiar.
      final accept = tester.getCenter(find.text('El cliente la aceptó'));
      await tester.tapAt(accept);
      await tester.tapAt(accept);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Registrando la factura…'), findsOneWidget);
      await tester.tapAt(accept);
      await serverReplies(tester);
      expect(find.text('Registramos su factura'), findsOneWidget);
      expect(find.text('Diseño de marca y Manual de uso'), findsOneWidget);
      expect(find.text('Ya me pagaron'), findsOneWidget);
      final invoices = await invoicesOf(tester, container);
      expect(invoices.where((i) => i.base == 2400000), hasLength(1));
      // Al volver, la cotización dice que ya tiene factura.
      await goBack(tester);
      expect(find.text('Ver la factura'), findsOneWidget);
      expect(find.text('El cliente la aceptó'), findsNothing);
    });

    testWidgets('deshacer la aceptación vuelve a la cotización', (
      tester,
    ) async {
      final container = await openRoute(tester, Routes.quote('q-3'));
      await tapText(tester, 'El cliente la aceptó');
      expect(find.text('Ya me pagaron'), findsOneWidget);
      await tapText(tester, 'Deshacer');
      // La factura ya no existe: no se queda en ella.
      expect(find.text('Esta factura ya no está'), findsNothing);
      expect(find.text('El cliente la aceptó'), findsOneWidget);
      expect(
        find.text('La cotización sigue esperando respuesta'),
        findsOneWidget,
      );
      expect(await invoicesOf(tester, container), hasLength(3));
      await goBack(tester);
      expect(find.text('Disponible para gastar'), findsOneWidget);
    });

    testWidgets('con el lector y el teléfono acostado, al volver se sigue '
        'leyendo', (tester) async {
      final handle = tester.ensureSemantics();
      await openRoute(tester, Routes.quote('q-3'), size: const Size(844, 390));
      await tapText(tester, 'El cliente la aceptó');
      await goBack(tester);
      expect(tester.takeException(), isNull);
      expect(
        find.bySemanticsLabel('La aceptó y ya tiene su factura.'),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('si ya se había salido de la factura, deshacer no mueve nada', (
      tester,
    ) async {
      await openRoute(tester, Routes.quote('q-3'));
      await tapText(tester, 'El cliente la aceptó');
      await goBack(tester);
      expect(find.text('Ver la factura'), findsOneWidget);
      await tapText(tester, 'Deshacer');
      expect(find.text('El cliente la aceptó'), findsOneWidget);
    });

    testWidgets('eliminar su factura la deja otra vez esperando respuesta', (
      tester,
    ) async {
      await openRoute(tester, Routes.quote('q-3'));
      await tapText(tester, 'El cliente la aceptó');
      expect(
        find.text('Su cotización vuelve a esperar respuesta'),
        findsOneWidget,
      );
      await tapText(tester, 'Eliminar factura');
      expect(find.text('Eliminamos la factura F-0043'), findsOneWidget);
      expect(find.text('El cliente la aceptó'), findsOneWidget);
      expect(find.text('Ver la factura'), findsNothing);
      await tapText(tester, 'Deshacer');
      expect(find.text('Ver la factura'), findsOneWidget);
      await tapText(tester, 'Ver la factura');
      expect(find.text('Ya me pagaron'), findsOneWidget);
    });

    testWidgets('si ya se pagó, eliminarla dice qué se queda y qué cambia', (
      tester,
    ) async {
      await openRoute(tester, Routes.quote('q-3'));
      await tapText(tester, 'El cliente la aceptó');
      await tapText(tester, 'Ya me pagaron');
      await tapText(tester, 'Daviplata');
      expect(
        find.text(
          'El movimiento del pago se queda. Su cotización vuelve a esperar '
          'respuesta',
        ),
        findsOneWidget,
      );
    });

    testWidgets('un borrador se comparte y se marca como enviado', (
      tester,
    ) async {
      final shared = SharedOut();
      await openRoute(
        tester,
        Routes.quote('q-2'),
        overrides: [shared.asOverride],
      );
      await tapText(tester, 'Compartir cotización');
      expect(shared.texts.single, contains('Sitio web de 5 secciones'));
      // Compartir no prueba que la mandó: eso lo dice la persona.
      expect(find.textContaining('Es un borrador'), findsOneWidget);
      expect(
        find.text('¿Ya se la enviaste a Boutique Chapinero?'),
        findsOneWidget,
      );
      // Se responde en un solo sitio, el botón del pie, y el aviso no lo tapa.
      expect(find.text('Ya se la envié'), findsOneWidget);
      expect(find.text('Ya se la envié').hitTestable(), findsOneWidget);
      await tapText(tester, 'Ya se la envié');
      expect(find.text('Quedó como enviada'), findsOneWidget);
      expect(find.text('El cliente la aceptó'), findsOneWidget);
      await tapText(tester, 'Deshacer');
      expect(find.textContaining('Es un borrador'), findsOneWidget);
    });

    testWidgets('si no se pudo compartir, no pregunta si la envió', (
      tester,
    ) async {
      await openRoute(
        tester,
        Routes.quote('q-2'),
        overrides: [shareServiceProvider.overrideWithValue(_NoShare())],
      );
      await tapText(tester, 'Compartir cotización');
      expect(
        find.textContaining('No pudimos abrir las opciones'),
        findsOneWidget,
      );
      expect(find.textContaining('¿Ya se la enviaste'), findsNothing);
      expect(find.textContaining('Es un borrador'), findsOneWidget);
    });

    testWidgets('compartir una que ya se envió no pregunta nada', (
      tester,
    ) async {
      final shared = SharedOut();
      await openRoute(
        tester,
        Routes.quote('q-3'),
        overrides: [shared.asOverride],
      );
      await tapText(tester, 'Compartir cotización');
      expect(shared.texts, hasLength(1));
      expect(find.textContaining('¿Ya se la enviaste'), findsNothing);
    });

    testWidgets('dice cuándo se hizo', (tester) async {
      await openRoute(tester, Routes.quote('q-3'));
      expect(
        find.descendant(
          of: find.widgetWithText(FactRow, 'La hiciste el'),
          matching: find.text('19 de octubre'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('mientras guarda el rechazo no dice que la factura', (
      tester,
    ) async {
      final container = await pumpApp(
        tester,
        latency: const Duration(milliseconds: 700),
        settle: false,
      );
      await tester.pump(const Duration(seconds: 2));
      unawaited(container.read(routerProvider).push<void>(Routes.quote('q-3')));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      final reject = find.text('El cliente la rechazó');
      await tester.ensureVisible(reject);
      await tester.pump();
      await tester.tap(reject);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Guardando…'), findsOneWidget);
      expect(find.text('Registrando la factura…'), findsNothing);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('No la aceptó.'), findsOneWidget);
    });

    testWidgets('rechazarla se puede deshacer', (tester) async {
      await openRoute(tester, Routes.quote('q-3'));
      await tapText(tester, 'El cliente la rechazó');
      expect(find.text('No la aceptó.'), findsOneWidget);
      await tapText(tester, 'Deshacer');
      expect(find.text('El cliente la aceptó'), findsOneWidget);
    });

    testWidgets(
      'crear una valida, suma cantidades y deja el total a la vista',
      (tester) async {
        await openRoute(tester, Routes.newQuote, size: phone);
        await tester.tap(find.text('Crear cotización').last);
        await tester.pumpAndSettle();
        expect(find.text('Escribe el nombre de tu cliente.'), findsOneWidget);
        expect(find.text('Escribe qué es.'), findsOneWidget);
        expect(find.text('Escribe cuánto vale.'), findsOneWidget);
        await writeIn(tester, '¿Quién es el cliente?', 'Cliente Nuevo');
        await writeIn(tester, 'Producto o servicio', 'Logo');
        await writeIn(tester, 'Valor', '500000');
        await tapNamed(tester, 'Uno más');
        expect(find.text(r'2 por $500.000 son $1.000.000.'), findsOneWidget);
        expect(find.text(r'$1.190.000').hitTestable(), findsOneWidget);
        await tester.tap(find.text('Crear cotización').last);
        await tester.pumpAndSettle();
        expect(find.text('Creamos la cotización C-0004'), findsOneWidget);
        expect(find.textContaining('Es un borrador'), findsOneWidget);
        expect(find.text(r'2 por $500.000'), findsOneWidget);
      },
    );

    testWidgets('se pueden agregar y quitar productos o servicios', (
      tester,
    ) async {
      await openRoute(tester, Routes.newQuote);
      expect(find.text('Producto o servicio 2'), findsNothing);
      await writeIn(tester, 'Producto o servicio', 'Logo');
      await tapText(tester, 'Agregar otro');
      await writeIn(tester, 'Producto o servicio 2', 'Manual');
      await tapNamed(tester, 'Quitar producto o servicio 1');
      expect(find.text('Producto o servicio 2'), findsNothing);
      // Queda el que no se quitó, con lo que tenía escrito.
      expect(find.text('Manual'), findsOneWidget);
      expect(find.text('Logo'), findsNothing);
    });

    testWidgets('si la letra crece con el formulario abierto, el valor sigue', (
      tester,
    ) async {
      await openRoute(tester, Routes.newQuote);
      await writeIn(tester, 'Producto o servicio', 'Logo');
      await writeIn(tester, 'Valor', '100000');
      expect(find.text('100.000'), findsOneWidget);
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      expect(find.text('100.000'), findsOneWidget);
      expect(find.text('Logo'), findsOneWidget);
    });

    testWidgets('tocar dos veces quitar solo quita uno', (tester) async {
      await openRoute(tester, Routes.newQuote);
      await tapText(tester, 'Agregar otro');
      await tapText(tester, 'Agregar otro');
      final remove = find.byTooltip('Quitar producto o servicio 1');
      await tester.ensureVisible(remove);
      await tester.pumpAndSettle();
      // Los dos toques llegan antes de que la pantalla cambie.
      await tester.tap(remove);
      await tester.tap(remove);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Producto o servicio 2'), findsOneWidget);
      expect(find.text('Producto o servicio 3'), findsNothing);
    });

    testWidgets('la cantidad también se puede escribir', (tester) async {
      await openRoute(tester, Routes.newQuote);
      await writeIn(tester, 'Valor', '1000');
      await tester.enterText(
        find.descendant(
          of: semanticsLabel('Cantidad'),
          matching: find.byType(TextField),
        ),
        '120',
      );
      await tester.pumpAndSettle();
      expect(find.text(r'120 por $1.000 son $120.000.'), findsOneWidget);
    });

    testWidgets('una cantidad borrada vuelve a uno al salir del campo', (
      tester,
    ) async {
      await openRoute(tester, Routes.newQuote);
      final quantity = find.descendant(
        of: semanticsLabel('Cantidad'),
        matching: find.byType(TextField),
      );
      await tester.enterText(quantity, '');
      await writeIn(tester, 'Valor', '1000');
      expect(tester.widget<TextField>(quantity).controller!.text, '1');
      expect(find.textContaining(r'por $1.000 son'), findsNothing);
    });
  });

  group('Facturas mensuales (pantallas)', () {
    testWidgets('dice cuáles faltan y qué no hace Inti', (tester) async {
      await openRoute(tester, Routes.invoiceTemplates);
      expect(find.text('Studio Norte'), findsOneWidget);
      expect(headline('952.000 pesos'), findsOneWidget);
      expect(find.text('Registradas en octubre  1'), findsOneWidget);
      expect(find.text('La de octubre ya está registrada.'), findsOneWidget);
      expect(
        find.text('Mantenimiento web mensual. La próxima, el 5 de noviembre'),
        findsOneWidget,
      );
      expect(find.textContaining('no la emite ante la DIAN'), findsOneWidget);
      expect(find.textContaining('emitid'), findsNothing);
    });

    testWidgets('pausar y reanudar', (tester) async {
      await openRoute(tester, Routes.invoiceTemplates);
      await tapText(tester, 'Studio Norte');
      await tapText(tester, 'Pausar');
      expect(
        find.text('Pausamos la factura mensual de Studio Norte'),
        findsOneWidget,
      );
      expect(find.text('En pausa  1'), findsOneWidget);
      // En pausa no toca ninguna.
      expect(find.textContaining('La próxima'), findsNothing);
      await tapText(tester, 'Studio Norte');
      await tapText(tester, 'Reanudar');
      expect(find.text('Registradas en octubre  1'), findsOneWidget);
    });

    testWidgets('eliminarla se puede deshacer', (tester) async {
      await openRoute(tester, Routes.invoiceTemplates);
      await tapText(tester, 'Studio Norte');
      await tapText(tester, 'Eliminar factura mensual');
      expect(find.text('Escríbela una vez'), findsOneWidget);
      await tapText(tester, 'Deshacer');
      expect(find.text('Studio Norte'), findsOneWidget);
    });

    testWidgets('crear una y registrar la de este mes, una sola vez', (
      tester,
    ) async {
      final container = await openRoute(tester, Routes.newInvoiceTemplate);
      await tester.tap(find.text('Crear factura mensual').last);
      await tester.pumpAndSettle();
      expect(find.text('Escribe el nombre de tu cliente.'), findsOneWidget);
      await writeIn(tester, '¿Quién es el cliente?', 'Cliente Mensual');
      await writeIn(tester, '¿Qué le cobras cada mes?', 'Hosting');
      await writeIn(tester, 'Valor antes de IVA', '500000');
      await tester.tap(find.text('Crear factura mensual').last);
      await tester.pumpAndSettle();
      expect(
        find.text('Creamos la factura mensual de Cliente Mensual'),
        findsOneWidget,
      );
      await openOn(tester, container, Routes.invoiceTemplates);
      expect(find.text('Te falta registrar una de octubre.'), findsOneWidget);
      expect(find.text('Hosting. Tocaba el 5 de octubre'), findsOneWidget);
      await tapText(tester, 'Cliente Mensual');
      await tapText(tester, 'Registrar la de octubre');
      expect(
        find.text('Registramos la de octubre. Envíasela tú a Cliente Mensual'),
        findsOneWidget,
      );
      expect(find.text('Registradas en octubre  2'), findsOneWidget);
      // Ya registrada, no ofrece hacerlo otra vez.
      await tapText(tester, 'Cliente Mensual');
      expect(find.text('Registrar la de octubre'), findsNothing);
      await closeSheet(tester);
      final invoices = await invoicesOf(tester, container);
      final saved = invoices.where((i) => i.client == 'Cliente Mensual');
      expect(saved.single.concept, 'Hosting');
    });

    testWidgets('eliminar la del mes la deja otra vez por registrar', (
      tester,
    ) async {
      final templates = MockInvoiceTemplatesRepository(
        now: () => now,
        latency: Duration.zero,
      );
      await tester.runAsync(
        () => templates.create(
          client: 'Cliente Mensual',
          concept: 'Hosting',
          base: 500000,
          chargesIva: true,
          dayOfMonth: 5,
          termDays: 15,
        ),
      );
      await openRoute(
        tester,
        Routes.invoiceTemplates,
        overrides: [
          invoiceTemplatesRepositoryProvider.overrideWithValue(templates),
        ],
      );
      await tapText(tester, 'Cliente Mensual');
      await tapText(tester, 'Registrar la de octubre');
      expect(find.text('Registradas en octubre  2'), findsOneWidget);
      await tapText(tester, 'Ver factura');
      expect(
        find.text('La de octubre vuelve a quedar por registrar'),
        findsOneWidget,
      );
      await tapText(tester, 'Eliminar factura');
      expect(find.text('Por registrar en octubre  1'), findsOneWidget);
      await tapText(tester, 'Deshacer');
      expect(find.text('Registradas en octubre  2'), findsOneWidget);
    });

    testWidgets('eliminar la de un mes que ya pasó no dice que vuelve la de '
        'este', (tester) async {
      var today = DateTime(2027, 1, 26, 9);
      final templates = MockInvoiceTemplatesRepository(
        now: () => today,
        latency: Duration.zero,
      );
      await tester.runAsync(
        () => templates.create(
          client: 'Cliente Mensual',
          concept: 'Hosting',
          base: 500000,
          chargesIva: true,
          dayOfMonth: 25,
          termDays: 15,
        ),
      );
      final container = await openRoute(
        tester,
        Routes.invoiceTemplates,
        clock: () => today,
        overrides: [
          invoiceTemplatesRepositoryProvider.overrideWithValue(templates),
        ],
      );
      await tapText(tester, 'Cliente Mensual');
      await tapText(tester, 'Registrar la de enero');
      final january = (await invoicesOf(
        tester,
        container,
      )).firstWhere((i) => i.client == 'Cliente Mensual');
      await push(tester, container, Routes.invoice(january.id));
      expect(
        find.text('La de enero vuelve a quedar por registrar'),
        findsOneWidget,
      );
      // En febrero ya toca la de febrero, se elimine o no la de enero.
      today = DateTime(2027, 2, 26, 9);
      container.read(nowProvider.notifier).refresh();
      await tester.pumpAndSettle();
      expect(
        find.textContaining('vuelve a quedar por registrar'),
        findsNothing,
      );
      expect(
        find.text('Deja de contar en lo que te deben y en tu IVA'),
        findsOneWidget,
      );
    });

    testWidgets('la que ya tocaba también se ve en el negocio', (tester) async {
      final container = await openRoute(tester, Routes.newInvoiceTemplate);
      await writeIn(tester, '¿Quién es el cliente?', 'Cliente Mensual');
      await writeIn(tester, '¿Qué le cobras cada mes?', 'Hosting');
      await writeIn(tester, 'Valor antes de IVA', '500000');
      await tester.tap(find.text('Crear factura mensual').last);
      await tester.pumpAndSettle();
      await openOn(tester, container, Routes.businessHub);
      expect(find.text('1 factura mensual por registrar'), findsOneWidget);
      expect(find.text('La de octubre de Cliente Mensual'), findsOneWidget);
    });
  });

  group('Enlaces de pago (pantallas)', () {
    testWidgets('lista cada enlace y dice que aún no reciben pagos', (
      tester,
    ) async {
      await openRoute(tester, Routes.paymentLinks);
      expect(headline('1.000.000 pesos'), findsOneWidget);
      expect(find.text('Es un enlace y vence en 12 días.'), findsOneWidget);
      expect(find.text(paymentLinksNotYet), findsOneWidget);
      expect(find.text('Studio Norte. Pagado'), findsOneWidget);
      // El de hace 45 días ya se venció solo.
      expect(find.text('Venció hace 30 días'), findsOneWidget);
    });

    testWidgets('uno activo se comparte con su valor', (tester) async {
      final shared = SharedOut();
      await openRoute(
        tester,
        Routes.paymentLinks,
        overrides: [shared.asOverride],
      );
      await tapText(tester, 'Anticipo del sitio web');
      expect(find.text('https://pago.inti.app/l/qa7k2'), findsOneWidget);
      await tapText(tester, 'Compartir enlace');
      expect(
        shared.texts.single,
        r'Hola. Este es el enlace de Anticipo del sitio web por $1.000.000: '
        'https://pago.inti.app/l/qa7k2',
      );
    });

    testWidgets('si no se pudo compartir, la hoja se queda y lo dice', (
      tester,
    ) async {
      await openRoute(
        tester,
        Routes.paymentLinks,
        overrides: [shareServiceProvider.overrideWithValue(_BrokenShare())],
      );
      await tapText(tester, 'Anticipo del sitio web');
      await tapText(tester, 'Compartir enlace');
      expect(
        find
            .textContaining('No pudimos abrir las opciones para compartir')
            .hitTestable(),
        findsOneWidget,
      );
      expect(find.text('Compartir enlace').hitTestable(), findsOneWidget);
    });

    testWidgets('si no se pudo desactivar, lo dice aunque ya se salió', (
      tester,
    ) async {
      final repo = _NoNetwork();
      await openRoute(
        tester,
        Routes.paymentLinks,
        overrides: [paymentLinksRepositoryProvider.overrideWithValue(repo)],
      );
      await tapText(tester, 'Anticipo del sitio web');
      await tapText(tester, 'Desactivar enlace');
      await tapText(tester, 'Desactivar enlace');
      await goBack(tester);
      repo.gate.completeError(Exception('sin red'));
      await tester.pumpAndSettle();
      expect(
        find.text('No pudimos desactivar el enlace. Sigue activo.'),
        findsOneWidget,
      );
    });

    testWidgets('desactivarlo pide confirmar', (tester) async {
      await openRoute(tester, Routes.paymentLinks);
      await tapText(tester, 'Anticipo del sitio web');
      await tapText(tester, 'Desactivar enlace');
      expect(find.text('¿Desactivar este enlace?'), findsOneWidget);
      await tapText(tester, 'Desactivar enlace');
      expect(find.text('Desactivamos el enlace'), findsOneWidget);
      expect(find.text('Boutique Chapinero. Desactivado'), findsOneWidget);
    });

    testWidgets('si la factura no carga, lo dice con el cielo arriba', (
      tester,
    ) async {
      var works = false;
      final repo = MockInvoicesRepository(
        now: () => now,
        latency: Duration.zero,
      );
      await openRoute(
        tester,
        Routes.newPaymentLinkFor('f-42'),
        overrides: [
          FixedInvoices(
            () => works ? repo.watch() : Stream.error(Exception('sin red')),
          ).asOverride,
        ],
      );
      expect(find.text('No pudimos cargar la factura'), findsOneWidget);
      // Sin una franja blanca con título encima del paisaje.
      expect(tester.widget<AppPage>(find.byType(AppPage).last).sky, isTrue);
      works = true;
      await tapText(tester, 'Reintentar');
      expect(find.text('1.785.000'), findsOneWidget);
    });

    testWidgets('desde una factura parte con su valor y se comparte', (
      tester,
    ) async {
      final shared = SharedOut();
      await openRoute(
        tester,
        Routes.invoice('f-42'),
        overrides: [shared.asOverride],
      );
      await tapText(tester, 'Crear enlace de pago');
      expect(
        find.text(
          'Con el valor de la factura F-0042 de Estudio Alameda S.A.S.',
        ),
        findsOneWidget,
      );
      expect(find.text('1.785.000'), findsOneWidget);
      // Sin cambiar nada no hay nada que descartar.
      await tapText(tester, 'Crear y compartir enlace');
      expect(
        shared.texts.single,
        contains(r'Asesoría de marca de octubre por $1.785.000'),
      );
      // De vuelta en la factura, ya no ofrece crear otro.
      expect(find.text('Enlace de pago activo'), findsOneWidget);
      expect(find.text('Crear enlace de pago'), findsNothing);
    });
  });

  group('Capturas y accesibilidad', () {
    final routes = <String, String>{
      'quotes': Routes.quotes,
      'quote_detail': Routes.quote('q-3'),
      'new_quote': Routes.newQuote,
      'monthly': Routes.invoiceTemplates,
      'new_monthly': Routes.newInvoiceTemplate,
      'links': Routes.paymentLinks,
      'new_link': Routes.newPaymentLink,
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

import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderContainer;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/business/data/business_back_office.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/business/domain/bill.dart';
import 'package:inti/features/business/domain/business.dart';
import 'package:inti/features/sales/data/sales_repositories.dart';
import 'package:inti/features/sales/domain/sales.dart';

import '../../helpers/actions.dart';
import '../../helpers/pump.dart';
import '../business/support.dart';

/// Un servidor que guarda y pierde la respuesta la primera vez.
mixin _LostReply {
  bool _lost = false;

  Future<T> reply<T>(Future<T> Function() save) async {
    final saved = await save();
    if (_lost) return saved;
    _lost = true;
    throw Exception('se perdió la respuesta');
  }
}

DateTime _now() => testNow;

class _Invoices extends MockInvoicesRepository with _LostReply {
  _Invoices() : super(now: _now, latency: Duration.zero);

  @override
  Future<Invoice> create({
    required String client,
    required int base,
    required bool chargesIva,
    required DateTime due,
    String? concept,
    String? number,
    DateTime? issued,
    String? requestId,
  }) => reply(
    () => super.create(
      client: client,
      base: base,
      chargesIva: chargesIva,
      due: due,
      concept: concept,
      number: number,
      issued: issued,
      requestId: requestId,
    ),
  );
}

class _Bills extends MockBillsRepository with _LostReply {
  _Bills() : super(now: _now, latency: Duration.zero);

  @override
  Future<Bill> create({
    required String supplier,
    required String concept,
    required int amount,
    required DateTime due,
    required String categoryId,
    DateTime? boughtOn,
    String? requestId,
  }) => reply(
    () => super.create(
      supplier: supplier,
      concept: concept,
      amount: amount,
      due: due,
      categoryId: categoryId,
      boughtOn: boughtOn,
      requestId: requestId,
    ),
  );
}

class _Quotes extends MockQuotesRepository with _LostReply {
  _Quotes() : super(now: _now, latency: Duration.zero);

  @override
  Future<Quote> create({
    required String client,
    required List<QuoteLine> lines,
    required bool chargesIva,
    required int validDays,
    required bool send,
    String? requestId,
  }) => reply(
    () => super.create(
      client: client,
      lines: lines,
      chargesIva: chargesIva,
      validDays: validDays,
      send: send,
      requestId: requestId,
    ),
  );
}

class _Templates extends MockInvoiceTemplatesRepository with _LostReply {
  _Templates() : super(now: _now, latency: Duration.zero);

  @override
  Future<InvoiceTemplate> create({
    required String client,
    required String concept,
    required int base,
    required bool chargesIva,
    required int dayOfMonth,
    required int termDays,
    String? requestId,
  }) => reply(
    () => super.create(
      client: client,
      concept: concept,
      base: base,
      chargesIva: chargesIva,
      dayOfMonth: dayOfMonth,
      termDays: termDays,
      requestId: requestId,
    ),
  );
}

class _Links extends MockPaymentLinksRepository with _LostReply {
  _Links() : super(now: _now, latency: Duration.zero);

  @override
  Future<PaymentLink> create({
    required String concept,
    required int amount,
    required int validDays,
    String? client,
    String? invoiceId,
    String? requestId,
  }) => reply(
    () => super.create(
      concept: concept,
      amount: amount,
      validDays: validDays,
      client: client,
      invoiceId: invoiceId,
      requestId: requestId,
    ),
  );
}

/// Un formulario: cómo se llena, qué botón lo guarda y qué montos quedaron con
/// ese nombre.
typedef _Form = ({
  String route,
  String button,
  Override repository,
  Map<String, String> fields,
  String amountField,
  Future<List<int>> Function(WidgetTester t, ProviderContainer c) saved,
});

/// Si la respuesta se pierde después de guardar, la persona vuelve a tocar el
/// botón: lo que registró no puede quedar dos veces.
void main() {
  const client = '¿Quién es el cliente?';
  final forms = <String, _Form Function()>{
    'factura': () => (
      route: Routes.newInvoice,
      button: 'Registrar factura',
      repository: invoicesRepositoryProvider.overrideWithValue(_Invoices()),
      fields: {client: 'Tienda Ruda', '¿Qué le cobras?': 'Logo'},
      amountField: 'Valor antes de IVA',
      saved: (t, c) async => [
        for (final i in await invoicesOf(t, c))
          if (i.client == 'Tienda Ruda') i.base,
      ],
    ),
    'pago pendiente': () => (
      route: Routes.newBill,
      button: 'Registrar pago pendiente',
      repository: billsRepositoryProvider.overrideWithValue(_Bills()),
      fields: {'¿A quién le debes?': 'Taller', '¿Qué le compraste?': 'Tela'},
      amountField: '¿Cuánto le debes?',
      saved: (t, c) async => [
        for (final b in await read(t, c.read(billsRepositoryProvider).watch()))
          if (b.supplier == 'Taller') b.amount,
      ],
    ),
    'cotización': () => (
      route: Routes.newQuote,
      button: 'Crear cotización',
      repository: quotesRepositoryProvider.overrideWithValue(_Quotes()),
      fields: {client: 'Tienda Ruda', 'Producto o servicio': 'Logo'},
      amountField: 'Valor',
      saved: (t, c) async => [
        for (final q in await read(t, c.read(quotesRepositoryProvider).watch()))
          if (q.client == 'Tienda Ruda') q.base,
      ],
    ),
    'factura mensual': () => (
      route: Routes.newInvoiceTemplate,
      button: 'Crear factura mensual',
      repository: invoiceTemplatesRepositoryProvider.overrideWithValue(
        _Templates(),
      ),
      fields: {client: 'Tienda Ruda', '¿Qué le cobras cada mes?': 'Hosting'},
      amountField: 'Valor antes de IVA',
      saved: (t, c) async => [
        for (final m in await read(
          t,
          c.read(invoiceTemplatesRepositoryProvider).watch(),
        ))
          if (m.client == 'Tienda Ruda') m.base,
      ],
    ),
    'enlace de pago': () => (
      route: Routes.newPaymentLink,
      button: 'Crear y compartir enlace',
      repository: paymentLinksRepositoryProvider.overrideWithValue(_Links()),
      fields: {'¿Qué te van a pagar?': 'Anticipo del logo'},
      amountField: '¿Cuánto?',
      saved: (t, c) async => [
        for (final l in await read(
          t,
          c.read(paymentLinksRepositoryProvider).watch(),
        ))
          if (l.concept == 'Anticipo del logo') l.amount,
      ],
    ),
  };

  Future<void> save(WidgetTester tester, String button) async {
    await tester.tap(find.widgetWithText(AppButton, button).last);
    await tester.pumpAndSettle();
  }

  for (final MapEntry(key: name, value: make) in forms.entries) {
    testWidgets('$name: reintentar igual no la guarda dos veces', (
      tester,
    ) async {
      final f = make();
      final container = await openRoute(
        tester,
        f.route,
        overrides: [f.repository],
      );
      for (final MapEntry(key: label, value: text) in f.fields.entries) {
        await writeIn(tester, label, text);
      }
      await writeIn(tester, f.amountField, '1000000');
      await save(tester, f.button);
      expect(find.textContaining('Lo que escribiste sigue'), findsOneWidget);
      await save(tester, f.button);
      expect(await f.saved(tester, container), [1000000]);
    });

    testWidgets('$name: si se corrige el valor, vale el nuevo', (tester) async {
      final f = make();
      final container = await openRoute(
        tester,
        f.route,
        overrides: [f.repository],
      );
      for (final MapEntry(key: label, value: text) in f.fields.entries) {
        await writeIn(tester, label, text);
      }
      await writeIn(tester, f.amountField, '1000000');
      await save(tester, f.button);
      await writeIn(tester, f.amountField, '900000');
      await save(tester, f.button);
      // No devuelve la primera, con el valor que ya no es.
      expect((await f.saved(tester, container)).first, 900000);
    });
  }

  testWidgets(
    'factura con su número: al reintentar no pregunta por ella misma',
    (tester) async {
      final f = forms['factura']!();
      final container = await openRoute(
        tester,
        f.route,
        overrides: [f.repository],
      );
      for (final MapEntry(key: label, value: text) in f.fields.entries) {
        await writeIn(tester, label, text);
      }
      await writeIn(tester, f.amountField, '1000000');
      await writeIn(tester, 'Número de tu factura (opcional)', 'FE-1284');
      await save(tester, f.button);
      await save(tester, f.button);
      expect(find.textContaining('¿Otra factura con el número'), findsNothing);
      expect(find.text(r'Registramos FE-1284 por $1.190.000'), findsOneWidget);
      expect(await f.saved(tester, container), [1000000]);
    },
  );

  test('dos cotizaciones seguidas no comparten id con las de antes', () async {
    final repo = MockQuotesRepository(now: _now, latency: Duration.zero);
    for (var i = 0; i < 4; i++) {
      await repo.create(
        client: 'Cliente $i',
        lines: const [QuoteLine(description: 'Logo', amount: 1000)],
        chargesIva: false,
        validDays: 8,
        send: false,
      );
    }
    final ids = [for (final q in await repo.watch().first) q.id];
    expect(ids.toSet(), hasLength(ids.length));
  });
}

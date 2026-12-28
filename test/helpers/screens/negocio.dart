import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/share/share_service.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/business/data/business_back_office.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/business/domain/bill.dart';
import 'package:inti/features/business/domain/business.dart';
import 'package:inti/features/sales/data/sales_repositories.dart';
import 'package:inti/features/sales/domain/sales.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

import '../pump.dart';
import 'app_screen.dart';

/// El negocio: facturas, cotizaciones, proveedores e impuestos, con sus hojas y
/// sus estados.
final List<AppScreen> businessScreens = [
  // Impuestos.
  const AppScreen('49-impuestos', Routes.taxes),
  AppScreen(
    '49b-impuestos-documento',
    Routes.taxes,
    act: (t) => _tap(t, find.text('Agrega tu cédula o NIT')),
  ),
  AppScreen(
    '49c-impuestos-digito',
    Routes.taxes,
    act: (t) => _writeNit(t, '8001972684'),
  ),
  AppScreen(
    '49d-impuestos-digito-pregunta',
    Routes.taxes,
    act: (t) async {
      await _writeNit(t, '8001972684');
      await _tap(t, find.text('Ver mis fechas'));
    },
  ),
  AppScreen(
    '49e-impuestos-con-fechas',
    Routes.taxes,
    act: (t) async {
      await _writeNit(t, '800197268-4');
      await _tap(t, find.text('Ver mis fechas'));
    },
  ),
  AppScreen('49f-impuestos-oculto', Routes.taxes, overrides: [_noBusiness]),
  AppScreen(
    '49g-impuestos-falla',
    Routes.taxes,
    overrides: [_invoicesAre(_fails)],
  ),

  // Tu negocio.
  const AppScreen('75-negocio', Routes.businessHub),
  AppScreen(
    '75b-negocio-sin-facturas',
    Routes.businessHub,
    overrides: [_invoicesAre(_none)],
  ),
  AppScreen(
    '75c-negocio-falla',
    Routes.businessHub,
    overrides: [_billsAre(_fails)],
  ),
  AppScreen('75d-negocio-perdida', Routes.businessHub, overrides: [_loss]),
  AppScreen(
    '75e-negocio-demora',
    Routes.businessHub,
    overrides: [_billsAre(() => const Stream.empty())],
    act: (t) async {
      await t.pump(slowAfter + const Duration(seconds: 1));
      await t.pumpAndSettle();
    },
  ),

  // Facturas.
  const AppScreen('76-cobros', Routes.invoices),
  AppScreen(
    '76b-cobros-vacio',
    Routes.invoices,
    overrides: [_invoicesAre(_none)],
  ),
  AppScreen(
    '76c-cobros-sin-resultados',
    Routes.invoices,
    overrides: [_invoicesAre(() => Stream.value(_many))],
    act: (t) => _write(t, 0, 'zapatos'),
  ),
  AppScreen(
    '76d-cobros-cargando',
    Routes.invoices,
    settle: false,
    overrides: [_invoicesAre(() => const Stream.empty())],
    // Sin esperar a que termine, la pantalla necesita un cuadro más para abrir.
    act: (t) => t.pump(const Duration(milliseconds: 600)),
  ),
  AppScreen('77-cobro', Routes.invoice('f-42')),
  AppScreen('77b-cobro-por-confirmar', Routes.invoice('f-41')),
  AppScreen('77c-cobro-pagado', Routes.invoice('f-40')),
  AppScreen(
    '77d-cobro-cuenta',
    Routes.invoice('f-42'),
    act: (t) => _tap(t, find.text('Ya me pagaron')),
  ),
  AppScreen('77e-cobro-no-existe', Routes.invoice('no-existe')),
  const AppScreen('78-cobro-nuevo', Routes.newInvoice),
  AppScreen(
    '78b-cobro-nuevo-falta',
    Routes.newInvoice,
    act: (t) => _tap(t, find.text('Registrar factura').last),
  ),
  const AppScreen(
    '78c-cobro-nuevo-repetido',
    Routes.newInvoice,
    act: _repeatedNumber,
  ),
  AppScreen(
    '78d-cobro-nuevo-repetido-pregunta',
    Routes.newInvoice,
    act: (t) async {
      await _repeatedNumber(t);
      await _tap(t, find.text('Registrar factura').last);
    },
  ),
  const AppScreen('79-iva', Routes.iva),
  AppScreen(
    '79b-iva-fecha-pasada',
    Routes.iva,
    overrides: [nowProvider.overrideWith(_LateNovember.new)],
  ),

  // Cotizaciones.
  const AppScreen('80-cotizaciones', Routes.quotes),
  AppScreen(
    '80b-cotizaciones-vacio',
    Routes.quotes,
    overrides: [quotesRepositoryProvider.overrideWith((_) => _Quotes(_none))],
  ),
  AppScreen('81-cotizacion', Routes.quote('q-3')),
  AppScreen('81b-cotizacion-borrador', Routes.quote('q-2')),
  AppScreen(
    '81f-cotizacion-compartida',
    Routes.quote('q-2'),
    overrides: [shareServiceProvider.overrideWithValue(_Shared())],
    act: (t) => _tap(t, find.text('Compartir cotización')),
  ),
  AppScreen('81c-cotizacion-rechazada', Routes.quote('q-1')),
  AppScreen(
    '81d-cotizacion-aceptada',
    Routes.quote('q-3'),
    act: (t) async {
      await _tap(t, find.text('El cliente la aceptó'));
      await _tap(t, find.byType(BackButton));
    },
  ),
  AppScreen('81e-cotizacion-no-existe', Routes.quote('no-existe')),
  const AppScreen('82-cotizacion-nueva', Routes.newQuote),
  AppScreen(
    '82b-cotizacion-nueva-dos',
    Routes.newQuote,
    act: (t) async {
      await _write(t, 0, 'Tienda Ruda');
      await _write(t, 1, 'Diseño de marca');
      await _write(t, 3, '1800000');
      await _tap(t, find.text('Agregar otro'));
      await _tap(t, find.byTooltip('Uno más').last);
      await _tap(t, find.text('Crear cotización').last);
    },
  ),

  // Facturas mensuales.
  const AppScreen('83-facturas-recurrentes', Routes.invoiceTemplates),
  AppScreen(
    '83b-factura-recurrente-opciones',
    Routes.invoiceTemplates,
    act: (t) => _tap(t, find.text('Studio Norte')),
  ),
  AppScreen(
    '83c-facturas-recurrentes-vacio',
    Routes.invoiceTemplates,
    overrides: [
      invoiceTemplatesRepositoryProvider.overrideWith((_) => _Templates(_none)),
    ],
  ),
  const AppScreen('84-factura-recurrente-nueva', Routes.newInvoiceTemplate),

  // Enlaces de pago.
  const AppScreen('85-enlaces', Routes.paymentLinks),
  const AppScreen('85b-enlace', Routes.paymentLinks, act: _openLink),
  AppScreen(
    '85c-enlace-desactivar',
    Routes.paymentLinks,
    act: (t) async {
      await _openLink(t);
      await _tap(t, find.text('Desactivar enlace'));
    },
  ),
  const AppScreen('86-enlace-nuevo', Routes.newPaymentLink),
  AppScreen('86b-enlace-nuevo-de-factura', Routes.newPaymentLinkFor('f-42')),
  AppScreen(
    '86c-enlace-nuevo-falla',
    Routes.newPaymentLinkFor('f-42'),
    overrides: [_invoicesAre(_fails)],
  ),

  // Pagos por confirmar.
  const AppScreen('87-conciliar', Routes.reconcile),
  AppScreen(
    '87b-conciliar-listo',
    Routes.reconcile,
    act: (t) => _tap(t, find.text('Sí, es este pago')),
  ),
  AppScreen(
    '87c-conciliar-nada',
    Routes.reconcile,
    overrides: [_invoicesAre(_none)],
  ),

  // Proveedores.
  const AppScreen('88-por-pagar', Routes.bills),
  const AppScreen('88b-por-pagar-opciones', Routes.bills, act: _openBill),
  AppScreen(
    '88c-por-pagar-cuenta',
    Routes.bills,
    act: (t) async {
      await _openBill(t);
      await _tap(t, find.text('Ya le pagué'));
    },
  ),
  AppScreen('88d-por-pagar-vacio', Routes.bills, overrides: [_billsAre(_none)]),
  const AppScreen('89-por-pagar-nueva', Routes.newBill),
  AppScreen(
    '89b-por-pagar-tipo',
    Routes.newBill,
    act: (t) => _tap(t, find.text('Tipo de gasto')),
  ),

  // Contador.
  const AppScreen('90-contador', Routes.accountant),
  AppScreen(
    '90b-contador-invitar',
    Routes.accountant,
    act: (t) => _tap(t, find.text('Invitar a tu contador')),
  ),
  AppScreen(
    '90c-contador-quitar',
    Routes.accountant,
    act: (t) => _tap(t, find.bySemanticsLabel(RegExp('^contadora@'))),
  ),
  AppScreen(
    '90d-contador-falla',
    Routes.accountant,
    overrides: [_billsAre(_fails)],
  ),
];

/// Baja por la página hasta que aparece [f]. En un teléfono bajo o con letra
/// grande puede estar fuera de la vista, y ahí las pruebas no lo encuentran.
Future<void> _reach(WidgetTester t, Finder f) async {
  if (f.evaluate().isNotEmpty) return;
  await t.scrollUntilVisible(
    f,
    100,
    scrollable: find
        .descendant(
          of: find.byType(CustomScrollView).last,
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await t.pumpAndSettle();
}

Future<void> _tap(WidgetTester t, Finder f) async {
  await _reach(t, f);
  await tapOn(t, f);
}

/// Escribe en el campo número [index] de la pantalla que está al frente.
Future<void> _write(WidgetTester t, int index, String text) async {
  await _reach(t, find.byType(TextField));
  final field = find.byType(TextField).at(index);
  await t.ensureVisible(field);
  await t.enterText(field, text);
  await t.pumpAndSettle();
}

Future<void> _writeNit(WidgetTester t, String text) async {
  await _tap(t, find.text('Agrega tu cédula o NIT'));
  await _tap(t, find.text('NIT'));
  await _write(t, 0, text);
}

/// Una factura completa, con el número de otra.
Future<void> _repeatedNumber(WidgetTester t) async {
  await _write(t, 0, 'Tienda Ruda');
  await _write(t, 1, 'Logo');
  await _write(t, 2, '1000000');
  await _write(t, 3, 'F-0041');
}

Future<void> _openLink(WidgetTester t) =>
    _tap(t, find.text('Anticipo del sitio web'));

Future<void> _openBill(WidgetTester t) =>
    _tap(t, find.text('Papelería El Norte: Insumos de oficina'));

/// Con el negocio oculto desde el perfil.
final Override _noBusiness = currentUserProvider.overrideWithValue(
  testUser.copyWith(hasBusiness: false),
);

/// Ocho días después de la fecha de referencia del IVA.
class _LateNovember extends NowNotifier {
  @override
  DateTime build() => DateTime(2026, 11, 20, 9);
}

/// Un mes en que salió más de lo que entró, por miles de millones.
final Override _loss = transactionsProvider.overrideWith(
  (_) => Stream.value([
    for (final (id, amount, kind) in [
      ('salio', 4938786537, TransactionKind.expense),
      ('entro', 76053, TransactionKind.income),
    ])
      Transaction(
        id: id,
        title: 'Maquinaria',
        amount: amount,
        kind: kind,
        accountId: 'davivienda',
        categoryId: Categories.software.id,
        ownership: Ownership.business,
        date: DateTime(2026, 10, 20, 9),
      ),
  ]),
);

Stream<List<T>> _none<T>() => Stream.value(const []);
Stream<List<T>> _fails<T>() => Stream.error(Exception('sin red'));

/// Las suficientes para que haya buscador.
final List<Invoice> _many = [
  for (var i = 1; i <= 12; i++)
    Invoice(
      id: '$i',
      client: 'Cliente $i',
      number: 'F-00$i',
      base: 100000,
      chargesIva: true,
      issued: DateTime(2026, 10, i),
      due: DateTime(2026, 11, i),
    ),
];

Override _invoicesAre(Stream<List<Invoice>> Function() stream) =>
    invoicesRepositoryProvider.overrideWith((_) => _Invoices(stream));

Override _billsAre(Stream<List<Bill>> Function() stream) =>
    billsRepositoryProvider.overrideWith((_) => _Bills(stream));

/// Un teléfono que sí abre las opciones para compartir.
class _Shared implements ShareService {
  @override
  Future<bool> text(String text, {String? subject, Rect? origin}) async => true;

  @override
  Future<bool> file(
    String content, {
    required String name,
    required String mimeType,
    Rect? origin,
  }) async => true;
}

class _Invoices extends MockInvoicesRepository {
  _Invoices(this.stream) : super(now: () => testNow, latency: Duration.zero);

  final Stream<List<Invoice>> Function() stream;

  @override
  Stream<List<Invoice>> watch() => stream();
}

class _Bills extends MockBillsRepository {
  _Bills(this.stream) : super(now: () => testNow, latency: Duration.zero);

  final Stream<List<Bill>> Function() stream;

  @override
  Stream<List<Bill>> watch() => stream();
}

class _Quotes extends MockQuotesRepository {
  _Quotes(this.stream) : super(now: () => testNow, latency: Duration.zero);

  final Stream<List<Quote>> Function() stream;

  @override
  Stream<List<Quote>> watch() => stream();
}

class _Templates extends MockInvoiceTemplatesRepository {
  _Templates(this.stream) : super(now: () => testNow, latency: Duration.zero);

  final Stream<List<InvoiceTemplate>> Function() stream;

  @override
  Stream<List<InvoiceTemplate>> watch() => stream();
}

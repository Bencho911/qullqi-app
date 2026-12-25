import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';

import 'pump.dart';

/// Repositorio de cuentas con una respuesta fija, para ver cada estado.
class _FakeAccounts implements AccountsRepository {
  _FakeAccounts(this.stream);

  final Stream<List<Account>> stream;

  @override
  Stream<List<Account>> watch() => stream;

  @override
  Future<void> sync() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Override _accounts(Stream<List<Account>> Function() stream) =>
    accountsRepositoryProvider.overrideWith((_) => _FakeAccounts(stream()));

/// Una pantalla del inventario: a dónde ir y qué hacer antes de mirarla.
class AppScreen {
  const AppScreen(
    this.name,
    this.route, {
    this.extra,
    this.signedIn = true,
    this.lock = false,
    this.scope,
    this.overrides = const [],
    this.settle = true,
    this.act,
  });

  final String name;
  final String route;
  final Object? extra;
  final bool signedIn;
  final bool lock;
  final String? scope;
  final List<Override> overrides;

  /// `false` cuando hay una animación que no termina (cargas).
  final bool settle;
  final Future<void> Function(WidgetTester tester)? act;
}

Future<void> _tapFirst(WidgetTester tester, List<Finder> options) async {
  for (final f in options) {
    if (f.evaluate().isNotEmpty) {
      await tester.tap(f.first, warnIfMissed: false);
      await tester.pumpAndSettle();
      return;
    }
  }
}

/// Todas las pantallas de Inti. Las usan las capturas (`tool/`) y la revisión
/// de accesibilidad (`test/pantallas/`).
final List<AppScreen> screens = [
  // Acceso.
  const AppScreen('01-bienvenida', Routes.welcome, signedIn: false),
  const AppScreen('02-registro', Routes.signUp, signedIn: false),
  const AppScreen('03-registro-celular', Routes.signUpPhone, signedIn: false),
  const AppScreen(
    '04-registro-codigo',
    Routes.signUpCode,
    extra: '3105550142',
    signedIn: false,
  ),
  const AppScreen('05-crear-pin', Routes.createPin, signedIn: false),
  const AppScreen('06-ingresar', Routes.signIn, signedIn: false),
  const AppScreen('07-recuperar', Routes.resetPassword, signedIn: false),
  const AppScreen('08-desbloquear', Routes.home, lock: true),

  // Pestañas.
  const AppScreen('10-inicio-todo', Routes.home),
  const AppScreen('11-inicio-personal', Routes.home, scope: 'personal'),
  const AppScreen('12-inicio-negocio', Routes.home, scope: 'business'),
  AppScreen(
    '13-inicio-vacio',
    Routes.home,
    overrides: [_accounts(() => Stream.value(const []))],
  ),
  AppScreen(
    '14-inicio-error',
    Routes.home,
    overrides: [_accounts(() => Stream.error(Exception('sin conexión')))],
  ),
  AppScreen(
    '15-inicio-carga',
    Routes.home,
    settle: false,
    overrides: [_accounts(() => const Stream.empty())],
  ),
  const AppScreen('16-movimientos', Routes.transactions),
  const AppScreen('17-planes', Routes.planning),
  const AppScreen('17b-planes-pagos', Routes.payments),
  const AppScreen('17c-planes-presupuestos', Routes.budgets),
  const AppScreen('17d-planes-metas', Routes.goals),
  const AppScreen('18-cuentas', Routes.accounts),
  AppScreen(
    '19-cuentas-vacio',
    Routes.accounts,
    overrides: [_accounts(() => Stream.value(const []))],
  ),

  // Registrar y mover.
  AppScreen(
    '20-hoja-agregar',
    Routes.home,
    act: (t) => _tapFirst(t, [find.byTooltip('Registrar o mover plata')]),
  ),
  const AppScreen('21-gasto', Routes.addExpense),
  const AppScreen('22-ingreso', Routes.addIncome),
  const AppScreen('23-mover-plata', Routes.moveMoney),
  const AppScreen('24-escanear', Routes.scanReceipt),
  const AppScreen('25-importar-extracto', Routes.importStatement),
  AppScreen(
    '26-hoja-explicacion',
    Routes.home,
    act: (t) => _tapFirst(t, [find.byTooltip('Cómo lo calculamos')]),
  ),

  // Cuentas y movimientos.
  AppScreen('30-cuenta', Routes.account('bancolombia')),
  AppScreen(
    '30b-cuenta-movimientos',
    Routes.accountTransactions('bancolombia'),
  ),
  AppScreen('31-cuenta-reconectar', Routes.account('davivienda')),
  AppScreen('32-tarjeta', Routes.account('visa')),
  const AppScreen('33-conectar', Routes.connectAccount),
  const AppScreen('34-cuenta-manual', Routes.manualAccount),
  AppScreen('35-movimiento', Routes.transaction('t1')),
  AppScreen('36-movimiento-traslado', Routes.transaction('t7')),
  const AppScreen('37-traslados', Routes.reviewTransfers),
  AppScreen(
    '38-filtros',
    Routes.transactions,
    act: (t) => _tapFirst(t, [
      find.byTooltip(RegExp('^Filtr')),
      find.text('Filtros'),
      find.text('Filtrar'),
    ]),
  ),

  // Planes.
  AppScreen('40-presupuesto', Routes.budget('b-mercado')),
  const AppScreen('41-presupuesto-editor', Routes.budgetEditor),
  AppScreen('42-meta', Routes.goal('g-emergencia')),
  const AppScreen('43-meta-nueva', Routes.newGoal),
  AppScreen('44-meta-aportar', Routes.contribute('g-emergencia')),
  const AppScreen('45-recurrentes', Routes.recurring),
  const AppScreen('46-reglas', Routes.rules),
  const AppScreen('47-regla-nueva', Routes.newRule),
  const AppScreen('48-resumenes', Routes.summaries),
  AppScreen(
    '48b-resumen-categoria',
    Routes.categoryExpenses(
      'otros',
      DateTime(2026, 10),
      DateTime(2026, 10, 24),
    ),
  ),
  const AppScreen('49-impuestos', Routes.taxes),
  const AppScreen('50-patrimonio', Routes.netWorth),
  const AppScreen('51-plan-deudas', Routes.debtPlan),

  // Inversiones.
  const AppScreen('55-inversiones', Routes.investments),
  AppScreen('56-inversion', Routes.investment('cdt-bancolombia')),
  AppScreen('57-inversion-valor', Routes.updateInvestment('fondo-tyba')),
  const AppScreen('58-inversion-nueva', Routes.addInvestment),
  const AppScreen('59-inversion-conectar', Routes.connectInvestment),
  const AppScreen('60-simulador', Routes.simulator),

  // Compartir.
  const AppScreen('62-compartir', Routes.sharingHub),
  const AppScreen('63-grupos', Routes.groups),
  AppScreen('64-grupo', Routes.group('g-casa')),
  const AppScreen('65-grupo-nuevo', Routes.newGroup),
  AppScreen('66-grupo-gasto', Routes.addSharedExpense('g-casa')),
  const AppScreen('67-dividir', Routes.splitBill),
  const AppScreen('68-deudas', Routes.personDebts),
  const AppScreen('69-deuda-nueva', Routes.newDebt),
  const AppScreen('70-metas-compartidas', Routes.sharedGoals),
  AppScreen('71-meta-compartida', Routes.sharedGoal('sg-sai')),
  const AppScreen('72-meta-compartida-nueva', Routes.newSharedGoal),

  // Negocio.
  const AppScreen('75-negocio', Routes.businessHub),
  const AppScreen('76-cobros', Routes.invoices),
  AppScreen('77-cobro', Routes.invoice('f-42')),
  const AppScreen('78-cobro-nuevo', Routes.newInvoice),
  const AppScreen('79-iva', Routes.iva),
  const AppScreen('80-cotizaciones', Routes.quotes),
  AppScreen('81-cotizacion', Routes.quote('q-3')),
  const AppScreen('82-cotizacion-nueva', Routes.newQuote),
  const AppScreen('83-facturas-recurrentes', Routes.invoiceTemplates),
  const AppScreen('84-factura-recurrente-nueva', Routes.newInvoiceTemplate),
  const AppScreen('85-enlaces', Routes.paymentLinks),
  const AppScreen('86-enlace-nuevo', Routes.newPaymentLink),
  const AppScreen('87-conciliar', Routes.reconcile),
  const AppScreen('88-por-pagar', Routes.bills),
  const AppScreen('89-por-pagar-nueva', Routes.newBill),
  const AppScreen('90-contador', Routes.accountant),

  // Perfil.
  const AppScreen('92-perfil', Routes.profile),
  const AppScreen('93-perfil-datos', Routes.editProfile),
  const AppScreen('94-perfil-pin', Routes.changePin),
  const AppScreen('95-dispositivos', Routes.devices),
  const AppScreen('96-avisos-ajustes', Routes.notificationSettings),
  const AppScreen('97-notificaciones', Routes.notifications),
  const AppScreen('98-mis-datos', Routes.myData),
  const AppScreen('99-enlace-roto', '/no-existe'),
  const AppScreen('99b-galeria', Routes.gallery),
];

/// Monta la app en [screen] como se vería en ese teléfono, con sus áreas
/// seguras. Quien la llama debe restaurar la plataforma con [resetPlatform].
Future<void> openScreen(
  WidgetTester tester,
  AppScreen screen, {
  ThemeMode mode = ThemeMode.light,
  TargetPlatform platform = TargetPlatform.android,
  Size size = phone,
  double textScale = 1,
}) async {
  debugDefaultTargetPlatformOverride = platform;
  final ios = platform == TargetPlatform.iOS;
  final landscape = size.width > size.height;
  // Isla o cámara y gestos. En horizontal la cámara queda a un lado.
  final insets = FakeViewPadding(
    top: landscape ? 0 : (ios ? 59 : 36) * 2,
    bottom: (ios ? (landscape ? 21 : 34) : 24) * 2,
    left: landscape && size.height < 500 ? (ios ? 59 : 36) * 2 : 0,
    right: landscape && size.height < 500 && ios ? 59 * 2 : 0,
  );
  tester.view
    ..viewPadding = insets
    ..padding = insets;
  final container = await pumpApp(
    tester,
    mode: mode,
    size: size,
    textScale: textScale,
    signedIn: screen.signedIn,
    lockOnStart: screen.lock,
    overrides: screen.overrides,
    prefs: {'scope': ?screen.scope},
    settle: screen.settle,
  );
  final router = container.read(routerProvider);
  if (Routes.isTab(screen.route) || !screen.signedIn) {
    router.go(screen.route, extra: screen.extra);
  } else {
    unawaited(router.push<void>(screen.route, extra: screen.extra));
  }
  if (screen.settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump(const Duration(milliseconds: 400));
  }
  await screen.act?.call(tester);
}

void resetPlatform() => debugDefaultTargetPlatformOverride = null;

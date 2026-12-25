// Recorre todas las pantallas de la app y guarda una captura de cada una.
//
// No es parte de la suite (`flutter test` solo corre `test/`). Se usa así:
//
//   CAPTURAS=build/capturas flutter test tool/capturas_test.dart
//
// Variables opcionales:
//   CAPTURAS_TEMA    light | dark            (light)
//   CAPTURAS_SISTEMA android | ios           (android)
//   CAPTURAS_TAMANO  ancho x alto lógicos    (390x844)
//   CAPTURAS_TEXTO   escala del texto        (1)
//   CAPTURAS_SOLO    expresión para filtrar por nombre
//
// Se puede repartir en procesos con `--total-shards` y `--shard-index`.
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';

import '../test/helpers/pump.dart';

final Map<String, String> _env = Platform.environment;
final String _out = _env['CAPTURAS'] ?? 'build/capturas';
final ThemeMode _mode = _env['CAPTURAS_TEMA'] == 'dark'
    ? ThemeMode.dark
    : ThemeMode.light;
final TargetPlatform _platform = _env['CAPTURAS_SISTEMA'] == 'ios'
    ? TargetPlatform.iOS
    : TargetPlatform.android;
final double _scale = double.parse(_env['CAPTURAS_TEXTO'] ?? '1');
final Size _size = () {
  final p = (_env['CAPTURAS_TAMANO'] ?? '390x844').split('x');
  return Size(double.parse(p[0]), double.parse(p[1]));
}();
final RegExp _only = RegExp(_env['CAPTURAS_SOLO'] ?? '.');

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

/// Una captura: a dónde ir y qué hacer antes de tomarla.
class _Shot {
  const _Shot(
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

const _tabs = {
  Routes.home,
  Routes.transactions,
  Routes.planning,
  Routes.accounts,
};

Future<void> _tapFirst(WidgetTester tester, List<Finder> options) async {
  for (final f in options) {
    if (f.evaluate().isNotEmpty) {
      await tester.tap(f.first, warnIfMissed: false);
      await tester.pumpAndSettle();
      return;
    }
  }
}

final List<_Shot> _shots = [
  // Acceso.
  const _Shot('01-bienvenida', Routes.welcome, signedIn: false),
  const _Shot('02-registro', Routes.signUp, signedIn: false),
  const _Shot('03-registro-celular', Routes.signUpPhone, signedIn: false),
  const _Shot(
    '04-registro-codigo',
    Routes.signUpCode,
    extra: '3105550142',
    signedIn: false,
  ),
  const _Shot('05-crear-pin', Routes.createPin, signedIn: false),
  const _Shot('06-ingresar', Routes.signIn, signedIn: false),
  const _Shot('07-recuperar', Routes.resetPassword, signedIn: false),
  const _Shot('08-desbloquear', Routes.lock, lock: true),

  // Pestañas.
  const _Shot('10-inicio-todo', Routes.home),
  const _Shot('11-inicio-personal', Routes.home, scope: 'personal'),
  const _Shot('12-inicio-negocio', Routes.home, scope: 'business'),
  _Shot(
    '13-inicio-vacio',
    Routes.home,
    overrides: [_accounts(() => Stream.value(const []))],
  ),
  _Shot(
    '14-inicio-error',
    Routes.home,
    overrides: [_accounts(() => Stream.error(Exception('sin conexión')))],
  ),
  _Shot(
    '15-inicio-carga',
    Routes.home,
    settle: false,
    overrides: [_accounts(() => const Stream.empty())],
  ),
  const _Shot('16-movimientos', Routes.transactions),
  const _Shot('17-planes', Routes.planning),
  const _Shot('18-cuentas', Routes.accounts),
  _Shot(
    '19-cuentas-vacio',
    Routes.accounts,
    overrides: [_accounts(() => Stream.value(const []))],
  ),

  // Registrar y mover.
  _Shot(
    '20-hoja-agregar',
    Routes.home,
    act: (t) => _tapFirst(t, [find.byTooltip('Registrar o mover plata')]),
  ),
  const _Shot('21-gasto', Routes.addExpense),
  const _Shot('22-ingreso', Routes.addIncome),
  const _Shot('23-mover-plata', Routes.moveMoney),
  const _Shot('24-escanear', Routes.scanReceipt),
  const _Shot('25-importar-extracto', Routes.importStatement),
  _Shot(
    '26-hoja-explicacion',
    Routes.home,
    act: (t) => _tapFirst(t, [find.byTooltip('Cómo lo calculamos')]),
  ),

  // Cuentas y movimientos.
  _Shot('30-cuenta', Routes.account('bancolombia')),
  _Shot('31-cuenta-reconectar', Routes.account('davivienda')),
  _Shot('32-tarjeta', Routes.account('visa')),
  const _Shot('33-conectar', Routes.connectAccount),
  const _Shot('34-cuenta-manual', Routes.manualAccount),
  _Shot('35-movimiento', Routes.transaction('t1')),
  _Shot('36-movimiento-traslado', Routes.transaction('t7')),
  const _Shot('37-traslados', Routes.reviewTransfers),
  _Shot(
    '38-filtros',
    Routes.transactions,
    act: (t) => _tapFirst(t, [
      find.byTooltip(RegExp('^Filtr')),
      find.text('Filtros'),
      find.byIcon(Icons.tune_rounded),
    ]),
  ),

  // Planes.
  _Shot('40-presupuesto', Routes.budget('b-mercado')),
  const _Shot('41-presupuesto-editor', Routes.budgetEditor),
  _Shot('42-meta', Routes.goal('g-emergencia')),
  const _Shot('43-meta-nueva', Routes.newGoal),
  _Shot('44-meta-aportar', Routes.contribute('g-emergencia')),
  const _Shot('45-recurrentes', Routes.recurring),
  const _Shot('46-reglas', Routes.rules),
  const _Shot('47-regla-nueva', Routes.newRule),
  const _Shot('48-resumenes', Routes.summaries),
  const _Shot('49-impuestos', Routes.taxes),
  const _Shot('50-patrimonio', Routes.netWorth),
  const _Shot('51-plan-deudas', Routes.debtPlan),

  // Inversiones.
  const _Shot('55-inversiones', Routes.investments),
  _Shot('56-inversion', Routes.investment('cdt-bancolombia')),
  _Shot('57-inversion-valor', Routes.updateInvestment('fondo-tyba')),
  const _Shot('58-inversion-nueva', Routes.addInvestment),
  const _Shot('59-inversion-conectar', Routes.connectInvestment),
  const _Shot('60-simulador', Routes.simulator),

  // Compartir.
  const _Shot('62-compartir', Routes.sharingHub),
  const _Shot('63-grupos', Routes.groups),
  _Shot('64-grupo', Routes.group('g-casa')),
  const _Shot('65-grupo-nuevo', Routes.newGroup),
  _Shot('66-grupo-gasto', Routes.addSharedExpense('g-casa')),
  const _Shot('67-dividir', Routes.splitBill),
  const _Shot('68-deudas', Routes.personDebts),
  const _Shot('69-deuda-nueva', Routes.newDebt),
  const _Shot('70-metas-compartidas', Routes.sharedGoals),
  _Shot('71-meta-compartida', Routes.sharedGoal('sg-sai')),
  const _Shot('72-meta-compartida-nueva', Routes.newSharedGoal),

  // Negocio.
  const _Shot('75-negocio', Routes.businessHub),
  const _Shot('76-cobros', Routes.invoices),
  _Shot('77-cobro', Routes.invoice('f-42')),
  const _Shot('78-cobro-nuevo', Routes.newInvoice),
  const _Shot('79-iva', Routes.iva),
  const _Shot('80-cotizaciones', Routes.quotes),
  _Shot('81-cotizacion', Routes.quote('q-3')),
  const _Shot('82-cotizacion-nueva', Routes.newQuote),
  const _Shot('83-facturas-recurrentes', Routes.invoiceTemplates),
  const _Shot('84-factura-recurrente-nueva', Routes.newInvoiceTemplate),
  const _Shot('85-enlaces', Routes.paymentLinks),
  const _Shot('86-enlace-nuevo', Routes.newPaymentLink),
  const _Shot('87-conciliar', Routes.reconcile),
  const _Shot('88-por-pagar', Routes.bills),
  const _Shot('89-por-pagar-nueva', Routes.newBill),
  const _Shot('90-contador', Routes.accountant),

  // Perfil.
  const _Shot('92-perfil', Routes.profile),
  const _Shot('93-perfil-datos', Routes.editProfile),
  const _Shot('94-perfil-pin', Routes.changePin),
  const _Shot('95-dispositivos', Routes.devices),
  const _Shot('96-avisos-ajustes', Routes.notificationSettings),
  const _Shot('97-notificaciones', Routes.notifications),
  const _Shot('98-mis-datos', Routes.myData),
];

Future<void> _save(WidgetTester tester, String name) async {
  final view = tester.binding.renderViews.first;
  // La captura necesita la capa ya dibujada de toda la pantalla.
  final layer = view.debugLayer! as OffsetLayer;
  final image = await layer.toImage(view.paintBounds);
  final data = await tester.runAsync(
    () => image.toByteData(format: ui.ImageByteFormat.png),
  );
  image.dispose();
  File('$_out/$name.png')
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(data!.buffer.asUint8List());
}

void main() {
  for (final shot in _shots.where((s) => _only.hasMatch(s.name))) {
    testWidgets(shot.name, (tester) async {
      // Sombras reales (las pruebas las dibujan como bloques negros).
      debugDisableShadows = false;
      debugDefaultTargetPlatformOverride = _platform;
      final ios = _platform == TargetPlatform.iOS;
      try {
        // Áreas seguras de un teléfono real: isla o cámara, y gestos.
        tester.view
          ..viewPadding = FakeViewPadding(
            top: (ios ? 59 : 36) * 2,
            bottom: (ios ? 34 : 24) * 2,
          )
          ..padding = FakeViewPadding(
            top: (ios ? 59 : 36) * 2,
            bottom: (ios ? 34 : 24) * 2,
          );
        final container = await pumpApp(
          tester,
          mode: _mode,
          size: _size,
          textScale: _scale,
          signedIn: shot.signedIn,
          lockOnStart: shot.lock,
          overrides: shot.overrides,
          prefs: {'scope': ?shot.scope},
          settle: shot.settle,
        );
        final GoRouter router = container.read(routerProvider);
        if (_tabs.contains(shot.route) || !shot.signedIn || shot.lock) {
          router.go(shot.route, extra: shot.extra);
        } else {
          unawaited(router.push<void>(shot.route, extra: shot.extra));
        }
        if (shot.settle) {
          await tester.pumpAndSettle();
        } else {
          await tester.pump(const Duration(milliseconds: 400));
        }
        await shot.act?.call(tester);
        await _save(tester, shot.name);
      } finally {
        debugDisableShadows = true;
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }
}

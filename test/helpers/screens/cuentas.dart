import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/net/connection.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/accounts/domain/institution.dart';
import 'package:inti/features/accounts/presentation/widgets/connect_steps.dart';
import 'package:inti/features/investments/data/investments_repository.dart';
import 'package:inti/features/investments/domain/investment.dart';
import 'package:inti/features/investments/domain/investment_source.dart';
import 'package:inti/features/move_money/domain/move_preset.dart';

import '../pump.dart';
import 'app_screen.dart';

/// Cuentas, tarjetas, mover plata, inversiones y patrimonio.
final List<AppScreen> accountScreens = [
  const AppScreen('18-cuentas', Routes.accounts),
  AppScreen(
    '18b-cuentas-tarjeta-a-favor',
    Routes.accounts,
    overrides: [_accounts(withCredit)],
  ),
  AppScreen(
    '19-cuentas-vacio',
    Routes.accounts,
    overrides: [accountsAre(() => Stream.value(const []))],
  ),
  const AppScreen('23-mover-plata', Routes.moveMoney),
  AppScreen(
    '23b-mover-de-donde',
    Routes.moveMoney,
    overrides: [_accounts(withCash)],
    act: (t) => _reach(t, 'Desde'),
  ),
  AppScreen(
    '23c-mover-a-donde',
    Routes.moveMoney,
    overrides: [_accounts(withCash)],
    act: (t) => _reach(t, 'Hacia'),
  ),
  AppScreen(
    '23d-mover-a-efectivo',
    Routes.moveMoney,
    extra: const MovePreset(toId: 'manual-0'),
    overrides: [_accounts(withCash)],
  ),
  AppScreen(
    '23e-mover-todo',
    Routes.moveMoney,
    act: (t) => _reach(t, 'Mover todo el saldo'),
  ),
  AppScreen(
    '23f-mover-revisar',
    Routes.moveMoney,
    act: (t) async {
      await _type(t, '300000');
      await tapOn(t, find.text('Revisar'));
    },
  ),
  AppScreen(
    '23g-mover-revisar-completo',
    Routes.moveMoney,
    act: (t) async {
      await _reach(t, 'Mover todo el saldo');
      await _reach(t, 'Moverlo completo');
      await tapOn(t, find.text('Revisar'));
    },
  ),
  AppScreen(
    '23h-mover-en-camino',
    Routes.moveMoney,
    act: (t) async {
      await _type(t, '300000');
      await tapOn(t, find.text('Revisar'));
      await tapOn(t, find.text(r'Mover $300.000'));
      await _pin(t);
    },
  ),
  AppScreen(
    '23i-mover-sin-red',
    Routes.moveMoney,
    overrides: [_offline],
    act: (t) => _type(t, '300000'),
  ),
  AppScreen(
    '23j-mover-revisar-sin-red',
    Routes.moveMoney,
    overrides: [_offline],
    act: (t) async {
      await _type(t, '300000');
      await tapOn(t, find.text('Revisar'));
    },
  ),
  const AppScreen(
    '23k-pagar-tarjeta',
    Routes.moveMoney,
    extra: MovePreset(toId: 'visa'),
  ),
  AppScreen(
    '23l-pagar-tarjeta-cubierta',
    Routes.moveMoney,
    extra: const MovePreset(toId: 'visa'),
    overrides: [_accounts(withMinimumPaid)],
  ),
  AppScreen(
    '23m-mover-carga',
    Routes.moveMoney,
    settle: false,
    // Lo que tarda en abrirse la pantalla.
    act: (t) => t.pump(const Duration(seconds: 1)),
    overrides: [accountsAre(() => StreamController<List<Account>>().stream)],
  ),
  AppScreen('30-cuenta', Routes.account('bancolombia')),
  AppScreen(
    '30-cuenta-c-dueno',
    Routes.account('nequi'),
    act: (t) => tapOn(t, find.text('Es personal')),
  ),
  AppScreen(
    '30-cuenta-d-pasar-movimientos',
    Routes.account('nequi'),
    act: (t) async {
      await tapOn(t, find.text('Es personal'));
      await tapOn(t, find.text('Negocio'));
    },
  ),
  AppScreen(
    '30-cuenta-e-quitar',
    Routes.account('nequi'),
    act: (t) => tapOn(t, find.text('Quitar Nequi')),
  ),
  AppScreen('31-cuenta-reconectar', Routes.account('davivienda')),
  AppScreen('31b-reconectar', Routes.reconnect('davivienda')),
  AppScreen('32-tarjeta', Routes.account('visa')),
  AppScreen(
    '32b-tarjeta-cubierta',
    Routes.account('visa'),
    overrides: [_accounts(withMinimumPaid)],
  ),
  AppScreen(
    '32c-tarjeta-a-favor',
    Routes.account('visa'),
    overrides: [_accounts(withCredit)],
  ),
  const AppScreen('33-conectar', Routes.connectAccount),
  AppScreen(
    '33b-conectar-permiso',
    Routes.connectAccount,
    act: (t) => tapOn(t, find.text('BBVA')),
  ),
  AppScreen(
    '33c-conectada',
    Routes.connectAccount,
    act: (t) => _connect(t, 'BBVA'),
  ),
  AppScreen(
    '33g-conectada-y-a-mano',
    Routes.connectAccount,
    overrides: [_accounts(_withBbvaByHand)],
    act: (t) => _connect(t, 'BBVA'),
  ),
  AppScreen(
    '33d-conectar-falla',
    Routes.connectAccount,
    act: (t) => _connect(t, 'Lulo Bank'),
  ),
  AppScreen(
    '33e-conectar-no-se-sabe',
    Routes.connectAccount,
    overrides: [_accounts(SilentBank.new)],
    act: (t) async {
      await _connect(t, 'BBVA', wait: connectTimeout);
      await t.pumpAndSettle();
    },
  ),
  AppScreen(
    '33f-conectar-tarda',
    Routes.connectAccount,
    settle: false,
    overrides: [_accounts(SilentBank.new)],
    // Pasados unos segundos ofrece dejar de esperar.
    act: (t) async {
      await t.pumpAndSettle();
      await _connect(t, 'BBVA', wait: const Duration(seconds: 10));
    },
  ),
  const AppScreen('34-cuenta-manual', Routes.manualAccount),
  AppScreen(
    '34b-cuenta-manual-dolares',
    Routes.manualAccount,
    act: (t) async {
      await tapOn(t, find.text('Dólares'));
      await t.enterText(find.byType(EditableText).at(1), '300,50');
      await t.pumpAndSettle();
    },
  ),
  const AppScreen('50-patrimonio', Routes.netWorth),
  const AppScreen('51-plan-deudas', Routes.debtPlan),
  AppScreen(
    '51b-plan-otro-valor',
    Routes.debtPlan,
    act: (t) => _reach(t, 'Otro valor'),
  ),
  const AppScreen('55-inversiones', Routes.investments),
  AppScreen('56-inversion', Routes.investment('cdt-bancolombia')),
  AppScreen(
    '56b-inversion-vencida',
    Routes.investment('cdt-a-mano'),
    overrides: [_cdt(DateTime(2026, 10, 21))],
  ),
  AppScreen(
    '56c-inversion-renovar',
    Routes.investment('cdt-a-mano'),
    overrides: [_cdt(DateTime(2026, 10, 21))],
    act: (t) async {
      await _reach(t, 'Lo renové');
      await tapOn(t, find.text('Le puse plata nueva'));
    },
  ),
  AppScreen(
    '56d-inversion-sin-fecha',
    Routes.investment('cdt-a-mano'),
    overrides: [_cdt(null)],
  ),
  AppScreen('57-inversion-valor', Routes.updateInvestment('fondo-tyba')),
  const AppScreen('58-inversion-nueva', Routes.addInvestment),
  const AppScreen('59-inversion-conectar', Routes.connectInvestment),
  AppScreen(
    '59b-inversion-permiso',
    Routes.connectInvestment,
    act: (t) => tapOn(t, find.text('Porvenir')),
  ),
  AppScreen(
    '59c-inversion-conectada',
    Routes.connectInvestment,
    act: (t) => _connect(t, 'Davivienda'),
  ),
  AppScreen(
    '59d-inversion-no-se-sabe',
    Routes.connectInvestment,
    overrides: [
      investmentsRepositoryProvider.overrideWith((_) => _SilentFund()),
    ],
    act: (t) async {
      await _connect(t, 'Davivienda', wait: connectTimeout);
      await t.pumpAndSettle();
    },
  ),
  const AppScreen('60-simulador', Routes.simulator),
  AppScreen('60b-simulador-meta', Routes.simulatorForGoal('g-emergencia')),
];

/// Las cuentas de prueba, como las deje [create].
Override _accounts(AccountsRepository Function() create) =>
    accountsRepositoryProvider.overrideWith((_) => create());

MockAccountsRepository _bank() =>
    MockAccountsRepository(now: () => testNow, latency: Duration.zero);

/// Con plata en efectivo, que se lleva a mano (`manual-0`).
AccountsRepository withCash() {
  final repo = _bank();
  unawaited(
    repo.addManual(
      name: 'Efectivo',
      kind: AccountKind.cash,
      balance: 80000,
      ownership: Ownership.personal,
    ),
  );
  return repo;
}

/// La Visa con el mínimo de este mes ya pagado.
AccountsRepository withMinimumPaid() {
  final repo = _bank();
  unawaited(repo.applyDelta('visa', 180000));
  return repo;
}

/// Lleva a mano una cuenta de un banco que también se puede conectar.
AccountsRepository _withBbvaByHand() {
  final repo = _bank();
  unawaited(
    repo.addManual(
      name: 'BBVA nómina',
      kind: AccountKind.savings,
      balance: 850000,
      ownership: Ownership.personal,
    ),
  );
  return repo;
}

/// La Visa pagada de más: el banco le quedó debiendo a la persona.
AccountsRepository withCredit() {
  final repo = _bank();
  unawaited(repo.applyDelta('visa', 1500000));
  return repo;
}

/// Un banco que recibe la solicitud y no contesta.
class SilentBank extends MockAccountsRepository {
  SilentBank() : super(now: () => testNow, latency: Duration.zero);

  @override
  Future<Account> connect(
    Institution institution, {
    required bool payments,
    Ownership ownership = Ownership.personal,
    String? requestId,
  }) => Completer<Account>().future;

  @override
  Future<void> reconnect(String accountId) => Completer<void>().future;
}

class _SilentFund extends MockInvestmentsRepository {
  _SilentFund() : super(now: () => testNow, latency: Duration.zero);

  @override
  Future<List<Investment>> connect(
    InvestmentSource source, {
    Ownership ownership = Ownership.personal,
    String? requestId,
  }) => Completer<List<Investment>>().future;
}

/// Un CDT que se lleva a mano y vence [on].
Override _cdt(DateTime? on) =>
    investmentsRepositoryProvider.overrideWith((_) => _OneCdt(on));

class _OneCdt extends MockInvestmentsRepository {
  _OneCdt(this.on) : super(now: () => testNow, latency: Duration.zero);

  final DateTime? on;

  @override
  Stream<List<Investment>> watch() => Stream.value([
    Investment(
      id: 'cdt-a-mano',
      name: 'CDT Coopcentral',
      kind: InvestmentKind.cdt,
      ownership: Ownership.personal,
      institution: 'Coopcentral',
      invested: 5000000,
      value: 5120000,
      openedOn: DateTime(2026, 4, 21),
      maturity: on,
      annualRate: 0.105,
      status: ConnectionStatus.manual,
      lastSync: DateTime(2026, 10, 14),
    ),
  ]);
}

class _NoNetwork implements ConnectionMonitor {
  const _NoNetwork();

  @override
  Stream<bool> watch() => Stream.value(false);
}

final Override _offline = connectionMonitorProvider.overrideWithValue(
  const _NoNetwork(),
);

/// Toca [text]. En un teléfono pequeño queda más abajo, y lo que no se ve
/// todavía no existe para la prueba: hay que bajar a buscarlo.
Future<void> _reach(WidgetTester tester, String text) async {
  final f = find.text(text);
  if (f.evaluate().isEmpty) {
    final down = find.byWidgetPredicate(
      (w) =>
          w is Scrollable &&
          axisDirectionToAxis(w.axisDirection) == Axis.vertical,
    );
    await tester.scrollUntilVisible(f, 80, scrollable: down.last);
  }
  await tapOn(tester, f);
}

/// Toca las teclas de [digits]. En una pantalla muy baja el teclado también se
/// desplaza.
Future<void> _type(WidgetTester tester, String digits) async {
  for (final d in digits.split('')) {
    await tapOn(tester, find.bySemanticsLabel(d).last);
  }
}

Future<void> _pin(WidgetTester tester) async {
  await _type(tester, '123456');
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pumpAndSettle();
}

/// Elige el banco [name], autoriza y conecta. Con [wait], el banco no contesta
/// y se mira cómo va pasado ese tiempo.
Future<void> _connect(
  WidgetTester tester,
  String name, {
  Duration? wait,
}) async {
  await tapOn(tester, find.text(name));
  await tapOn(tester, find.byType(CheckMark));
  final button = find.widgetWithText(AppButton, 'Conectar $name');
  if (wait == null) return await tapOn(tester, button);
  await tester.tap(button.hitTestable().first);
  await tester.pump();
  await tester.pump(wait);
}

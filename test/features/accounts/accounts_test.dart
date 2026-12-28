import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderContainer;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/money/currency.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/accounts/domain/institution.dart';
import 'package:inti/features/accounts/presentation/account_view.dart';
import 'package:inti/features/accounts/presentation/data_age.dart';
import 'package:inti/features/investments/data/investments_repository.dart';
import 'package:inti/features/investments/domain/investment.dart';
import 'package:inti/features/move_money/presentation/move_money_page.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

import '../../helpers/actions.dart';
import '../../helpers/pump.dart';

Finder tab(String label) => find.bySemanticsLabel(RegExp('^$label, pestaña'));

const _tall = Size(390, 1900);

Future<ProviderContainer> openAccounts(
  WidgetTester tester, {
  ThemeMode mode = ThemeMode.light,
  double textScale = 1,
  Size size = _tall,
  Map<String, Object> prefs = const {},
  List<Override> overrides = const [],
}) async {
  final container = await pumpApp(
    tester,
    mode: mode,
    textScale: textScale,
    size: size,
    prefs: prefs,
    overrides: overrides,
  );
  container.read(routerProvider).go(Routes.accounts);
  await tester.pumpAndSettle();
  return container;
}

/// Abre [route] encima del Inicio, como en la app.
Future<ProviderContainer> openRoute(
  WidgetTester tester,
  String route, {
  Size size = _tall,
  Map<String, Object> prefs = const {},
  List<Override> overrides = const [],
}) async {
  final container = await pumpApp(
    tester,
    size: size,
    prefs: prefs,
    overrides: overrides,
  );
  unawaited(container.read(routerProvider).push<void>(route));
  await tester.pumpAndSettle();
  return container;
}

/// Repositorio de prueba que cuenta lo que se le pide y puede demorarse o
/// fallar.
class _Bank extends MockAccountsRepository {
  _Bank() : super(now: () => testNow, latency: Duration.zero);

  final List<String> calls = [];

  /// Si viene, la siguiente operación espera a que se complete.
  Completer<void>? hold;
  bool fail = false;

  Future<void> _answer(String call) async {
    calls.add(call);
    await hold?.future;
    if (fail) throw Exception('sin respuesta');
  }

  @override
  Future<Account> connect(
    Institution institution, {
    required bool payments,
    Ownership ownership = Ownership.personal,
    String? requestId,
  }) async {
    await _answer('connect ${institution.id} ${ownership.name}');
    return await super.connect(
      institution,
      payments: payments,
      ownership: ownership,
      requestId: requestId,
    );
  }

  @override
  Future<void> reconnect(String accountId) async {
    await _answer('reconnect $accountId');
    return await super.reconnect(accountId);
  }

  @override
  Future<Account> addManual({
    required String name,
    required AccountKind kind,
    required int balance,
    required Ownership ownership,
    String last4 = '',
    Currency currency = Currency.cop,
    String? requestId,
  }) async {
    await _answer('add $name');
    return await super.addManual(
      name: name,
      kind: kind,
      balance: balance,
      ownership: ownership,
      last4: last4,
      currency: currency,
      requestId: requestId,
    );
  }

  @override
  Future<void> remove(String accountId) async {
    await _answer('remove $accountId');
    return await super.remove(accountId);
  }

  @override
  Future<void> setPaymentsEnabled(
    String accountId, {
    required bool enabled,
  }) async {
    await _answer('payments $accountId $enabled');
    return await super.setPaymentsEnabled(accountId, enabled: enabled);
  }
}

Override _bank(AccountsRepository repo) =>
    accountsRepositoryProvider.overrideWith((_) => repo);

/// Lista fija de cuentas.
class _Fixed implements AccountsRepository {
  const _Fixed(this.items);

  final List<Account> items;

  @override
  Stream<List<Account>> watch() => Stream.value(items);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _BrokenInvestments implements InvestmentsRepository {
  @override
  Stream<List<Investment>> watch() => Stream.error(Exception('sin conexión'));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoInvestments implements InvestmentsRepository {
  @override
  Stream<List<Investment>> watch() => Stream.value(const []);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _BrokenTransactions implements TransactionsRepository {
  @override
  Stream<List<Transaction>> watch() => Stream.error(Exception('sin conexión'));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Account _account(
  String id,
  String name, {
  int balance = 100000,
  AccountKind kind = AccountKind.savings,
  Ownership ownership = Ownership.personal,
  ConnectionStatus status = ConnectionStatus.connected,
}) => Account(
  id: id,
  institution: name,
  kind: kind,
  last4: '1234',
  ownership: ownership,
  balance: balance,
  status: status,
  lastSync: testNow,
);

void main() {
  group('Repositorio', () {
    late MockAccountsRepository repo;
    setUp(
      () => repo = MockAccountsRepository(
        now: () => testNow,
        latency: Duration.zero,
      ),
    );

    test('conectar crea la cuenta con el permiso y el dueño pedidos', () async {
      final a = await repo.connect(
        Institutions.byId('bbva')!,
        payments: true,
        ownership: Ownership.business,
      );
      expect(a.institution, 'BBVA');
      expect(a.paymentsEnabled, isTrue);
      expect(a.ownership, Ownership.business);
      expect((await repo.watch().first).any((x) => x.id == a.id), isTrue);
    });

    test('si el banco no admite pagos, no se activan', () async {
      final a = await repo.connect(
        Institutions.byId('colpatria')!,
        payments: true,
      );
      expect(a.paymentsEnabled, isFalse);
    });

    test('un banco que no responde da un error explicable', () async {
      expect(
        () => repo.connect(Institutions.byId('lulo')!, payments: false),
        throwsA(isA<ConnectionFailure>()),
      );
    });

    test('reconectar deja la cuenta al día', () async {
      await repo.reconnect('davivienda');
      final d = (await repo.watch().first).firstWhere(
        (a) => a.id == 'davivienda',
      );
      expect(d.status, ConnectionStatus.connected);
      expect(d.lastSync, testNow);
    });

    test('una cuenta a mano no puede mover plata ni inventa dígitos', () async {
      final a = await repo.addManual(
        name: ' Efectivo ',
        kind: AccountKind.wallet,
        balance: 120000,
        ownership: Ownership.personal,
      );
      expect(a.institution, 'Efectivo');
      expect(a.isManual, isTrue);
      expect(a.paymentsEnabled, isFalse);
      expect(a.detail, 'Billetera');
    });

    test('quitarla la saca de la lista', () async {
      await repo.remove('nequi');
      expect((await repo.watch().first).any((a) => a.id == 'nequi'), isFalse);
    });

    test('repetir la misma solicitud no crea otra cuenta igual', () async {
      final bbva = Institutions.byId('bbva')!;
      final first = await repo.connect(bbva, payments: false, requestId: 'a');
      final again = await repo.connect(bbva, payments: false, requestId: 'a');
      expect(again.id, first.id);
      // Otra solicitud sí es otra cuenta: hay quien tiene dos en un banco.
      final other = await repo.connect(bbva, payments: false, requestId: 'b');
      expect(other.id, isNot(first.id));

      Future<Account> cash(String request) => repo.addManual(
        name: 'Efectivo',
        kind: AccountKind.cash,
        balance: 0,
        ownership: Ownership.personal,
        requestId: request,
      );
      expect((await cash('c')).id, (await cash('c')).id);
      expect(
        (await repo.watch().first).where((a) => a.institution == 'Efectivo'),
        hasLength(1),
      );
    });

    test('pasarla al negocio cambia dónde cuenta', () async {
      await repo.setOwnership('nequi', Ownership.business);
      final nequi = (await repo.watch().first).firstWhere(
        (a) => a.id == 'nequi',
      );
      expect(nequi.ownership, Ownership.business);
      expect(nequi.balance, 850000);
    });
  });

  group('Iniciales', () {
    Account named(String name) => _account('a', name);

    test('una o dos letras del nombre', () {
      expect(named('Confiar').initials, 'CO');
      expect(named('Banco Popular').initials, 'BP');
      expect(named('  Mi   caja ').initials, 'MC');
      expect(named('Ñapa').initials, 'ÑA');
      expect(named('X').initials, 'X');
    });

    test('un emoji no se parte por la mitad', () {
      for (final (name, initials) in [
        ('🏦 Ahorros', 'AH'),
        ('A😀', 'A'),
        ('👨‍👩‍👧 Casa', 'CA'),
        ('(Mi) caja', 'MC'),
        // Sin ninguna letra, las del tipo de cuenta.
        ('💰', 'AH'),
      ]) {
        expect(named(name).initials, initials, reason: name);
      }
    });
  });

  group('Cómo se nombra', () {
    test('el lector de pantalla no oye "••"', () {
      final card = _account('v', 'Bancolombia', kind: AccountKind.creditCard);
      expect(card.shortName, 'Tarjeta Bancolombia ••\u00A01234');
      expect(card.listName, 'Bancolombia ••\u00A01234');
      expect(card.spokenName, 'Tarjeta Bancolombia terminada en 1234');
      final savings = _account('a', 'Bancolombia');
      expect(savings.detail, 'Ahorros ••\u00A01234');
      expect(savings.spokenDetail, 'Ahorros terminada en 1234');
    });

    test('qué tan reciente es un dato', () {
      DateTime ago(Duration d) => testNow.subtract(d);
      expect(dataAge(testNow, testNow), 'de hace un momento');
      expect(
        dataAge(ago(const Duration(minutes: 5)), testNow),
        'de hace 5 min',
      );
      expect(dataAge(ago(const Duration(hours: 1)), testNow), 'de hace 1 hora');
      expect(
        dataAge(ago(const Duration(hours: 3)), testNow),
        'de hace 3 horas',
      );
      expect(dataAge(ago(const Duration(hours: 20)), testNow), 'de ayer');
      expect(
        dataAge(ago(const Duration(days: 2)), testNow),
        'del 22 de octubre',
      );
      // De otro año, con el año: "24 de octubre" sería el de hoy.
      expect(
        dataAge(DateTime(2025, 10, 24), testNow),
        'del 24 de octubre de 2025',
      );
    });
  });

  group('Pestaña Cuentas', () {
    testWidgets('patrimonio, lo que tienes, lo que debes y cada grupo', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await openAccounts(tester);
      // Cuentas (6.030.000) + inversiones (16.593.800).
      expect(find.text(r'$22.623.800'), findsOneWidget);
      expect(find.text(r'$24.393.800'), findsOneWidget);
      expect(find.bySemanticsLabel('Tienes: 24.393.800 pesos'), findsOne);
      expect(find.bySemanticsLabel('Debes: 1.770.000 pesos'), findsOne);
      for (final title in [
        'Tus cuentas',
        'Tarjetas',
        'Inversiones',
        'Con otras personas',
        'Agregar una cuenta',
      ]) {
        expect(find.text(title), findsOneWidget);
      }
      expect(find.bySemanticsLabel('En total 7.800.000 pesos'), findsOne);
      expect(find.text('6 inversiones'), findsOneWidget);
      expect(find.text(r'Te deben $75.000 y debes $190.000'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('tocar el patrimonio abre su historia', (tester) async {
      await openAccounts(tester);
      await tapText(tester, 'Ver cómo ha cambiado');
      expect(find.text('Lo que tienes'), findsOneWidget);
    });

    testWidgets('el permiso vencido dice de cuándo es el saldo y se resuelve '
        'desde la fila', (tester) async {
      await openAccounts(tester);
      expect(
        find.text('Venció el permiso. Saldo del 22 de octubre'),
        findsOneWidget,
      );
      await tapText(tester, 'Reconectar');
      expect(find.text('Reconectar Davivienda'), findsWidgets);
    });

    testWidgets('la vista Personal oculta lo del negocio', (tester) async {
      await openAccounts(tester, prefs: {'scope': 'personal'});
      expect(find.text('Davivienda'), findsNothing);
      expect(find.text('Nequi'), findsOneWidget);
    });

    testWidgets('en Negocio no se mezclan las deudas con personas', (
      tester,
    ) async {
      await openAccounts(tester, prefs: {'scope': 'business'});
      expect(find.text('Con otras personas'), findsOneWidget);
      expect(find.textContaining('Te deben'), findsNothing);
    });

    testWidgets('si las inversiones no cargan, el patrimonio se marca '
        'incompleto', (tester) async {
      await openAccounts(
        tester,
        overrides: [
          investmentsRepositoryProvider.overrideWith(
            (_) => _BrokenInvestments(),
          ),
        ],
      );
      expect(find.text('Patrimonio incompleto'), findsOneWidget);
      expect(find.text('Patrimonio'), findsNothing);
      expect(find.text('No pudimos cargar tus inversiones'), findsOneWidget);
      // Las cuentas siguen a la vista.
      expect(find.text('Bancolombia'), findsOneWidget);
    });

    testWidgets('sin nada ofrece conectar o empezar con efectivo', (
      tester,
    ) async {
      await openAccounts(
        tester,
        overrides: [
          _bank(const _Fixed([])),
          investmentsRepositoryProvider.overrideWith((_) => _NoInvestments()),
        ],
      );
      expect(find.text('Conectar un banco'), findsWidgets);
      expect(find.text('Patrimonio'), findsNothing);
      await tapText(tester, 'Empezar con efectivo');
      // El tipo y el nombre ya vienen puestos.
      expect(find.widgetWithText(TextField, 'Efectivo'), findsOneWidget);
    });

    testWidgets('sin cuentas en esta parte ofrece ver la otra', (tester) async {
      await openAccounts(
        tester,
        prefs: {'scope': 'business'},
        overrides: [
          _bank(_Fixed([_account('a', 'Nequi'), _account('b', 'Nu')])),
        ],
      );
      expect(find.text('No tienes cuentas en Negocio'), findsOneWidget);
      await tapText(tester, 'Ver Personal');
      expect(find.text('Nequi'), findsOneWidget);
    });

    testWidgets('un nombre larguísimo y mil millones no rompen la fila', (
      tester,
    ) async {
      await openAccounts(
        tester,
        size: const Size(320, 1400),
        overrides: [
          _bank(
            _Fixed([
              _account(
                'a',
                'Cooperativa Financiera de Antioquia y del Eje Cafetero',
                balance: 999999999,
              ),
            ]),
          ),
        ],
      );
      expect(tester.takeException(), isNull);
      expect(find.text(r'$999.999.999'), findsWidgets);
    });

    testWidgets('con 400 cuentas solo dibuja las que se ven', (tester) async {
      await openAccounts(
        tester,
        size: phone,
        overrides: [
          _bank(
            _Fixed([
              for (var i = 0; i < 400; i++) _account('a$i', 'Cuenta $i'),
            ]),
          ),
        ],
      );
      expect(find.textContaining('Cuenta ').evaluate().length, lessThan(40));
    });
  });

  group('Detalle de una cuenta', () {
    testWidgets('dice de cuándo es el saldo y lleva a sus movimientos', (
      tester,
    ) async {
      final container = await openRoute(tester, Routes.account('bancolombia'));
      expect(find.text('Saldo de hace 5 min'), findsOneWidget);
      expect(find.text('Starbucks Torre 72'), findsOneWidget);
      await tapText(tester, 'Ver todos');
      expect(
        container.read(routerProvider).state.uri.path,
        Routes.accountTransactions('bancolombia'),
      );
    });

    testWidgets('marca lo que se pagó con ella y es del negocio', (
      tester,
    ) async {
      final seed = MockTransactionsRepository(
        now: () => testNow,
        latency: Duration.zero,
      );
      final all = (await tester.runAsync(() => seed.watch().first))!;
      await openRoute(
        tester,
        Routes.account('bancolombia'),
        overrides: [
          transactionsProvider.overrideWith(
            (_) => Stream.value([
              for (final t in all)
                if (t.title.startsWith('Farmatodo'))
                  t.copyWith(ownership: Ownership.business)
                else
                  t,
            ]),
          ),
        ],
      );
      expect(find.widgetWithText(Tag, 'Negocio'), findsOneWidget);
      await tapText(tester, 'Ver todos');
      expect(find.widgetWithText(Tag, 'Negocio'), findsOneWidget);
      expect(
        find.textContaining(r'Incluye $63.200 del negocio.'),
        findsOneWidget,
      );
    });

    testWidgets('mover plata sale desde esta cuenta', (tester) async {
      await openRoute(tester, Routes.account('nequi'));
      await tapText(tester, 'Mover plata');
      final page = tester.widget<MoveMoneyPage>(find.byType(MoveMoneyPage));
      expect(page.preset?.fromId, 'nequi');
    });

    testWidgets('si los movimientos no cargan, no dice que no hay', (
      tester,
    ) async {
      await openRoute(
        tester,
        Routes.account('bancolombia'),
        overrides: [
          transactionsRepositoryProvider.overrideWith(
            (_) => _BrokenTransactions(),
          ),
        ],
      );
      expect(find.text('No pudimos cargar los movimientos'), findsOneWidget);
      expect(find.textContaining('Aún no hay'), findsNothing);
      expect(find.text('Reintentar'), findsOneWidget);
    });

    testWidgets('reconectar no vuelve a preguntar nada', (tester) async {
      await openRoute(tester, Routes.account('davivienda'));
      expect(find.text('Venció el permiso de Davivienda'), findsOneWidget);
      await tapText(tester, 'Reconectar Davivienda');
      expect(find.byType(CheckMark), findsNothing);
      await tester.tap(find.text('Reconectar Davivienda').last);
      await tester.pumpAndSettle();
      expect(find.text('Reconectamos Davivienda'), findsWidgets);
      await tapText(tester, 'Listo');
      expect(find.text('Venció el permiso de Davivienda'), findsNothing);
      expect(find.text('Saldo de hace un momento'), findsOneWidget);
    });

    testWidgets('permitir mover plata pide confirmar identidad', (
      tester,
    ) async {
      await openRoute(
        tester,
        Routes.account('daviplata'),
        prefs: {'biometrics_enabled': true},
      );
      await tapText(tester, 'Permitir mover plata');
      expect(find.textContaining('Ya no se puede mover'), findsOneWidget);
      expect(find.text('Mover plata'), findsNothing);
      await tapText(tester, 'Permitir mover plata');
      expect(find.text('Confirma que eres tú'), findsOneWidget);
      await tapText(tester, 'Usar huella o rostro');
      expect(find.textContaining('Ya puedes mover plata'), findsOneWidget);
    });

    testWidgets('el interruptor responde al dedo y vuelve si falla', (
      tester,
    ) async {
      final bank = _Bank()
        ..hold = Completer<void>()
        ..fail = true;
      await openRoute(
        tester,
        Routes.account('nequi'),
        overrides: [_bank(bank)],
      );
      bool on() => tester.widget<Switch>(find.byType(Switch)).value;
      expect(on(), isTrue);
      await tester.ensureVisible(find.byType(Switch));
      await tester.tap(find.byType(Switch));
      await tester.pump();
      expect(on(), isFalse, reason: 'cambia antes de que responda el banco');
      bank.hold!.complete();
      await tester.pumpAndSettle();
      expect(on(), isTrue, reason: 'falló: sigue como estaba');
      expect(find.textContaining('Sigue como estaba'), findsOneWidget);
    });

    testWidgets('quitarla dice qué se pierde y qué no, y sale', (tester) async {
      await openAccounts(tester);
      await tapText(tester, 'Nequi');
      // El mismo verbo del botón al aviso.
      await tapText(tester, 'Quitar Nequi');
      expect(find.text('¿Quitar Nequi?'), findsOneWidget);
      expect(find.textContaining('Tu plata sigue en Nequi'), findsOneWidget);
      await tester.tap(find.text('Quitar Nequi').last);
      await tester.pumpAndSettle();
      expect(find.text('Quitamos Nequi'), findsOneWidget);
      expect(find.text('Tus cuentas'), findsOneWidget);
      expect(find.text('Nequi'), findsNothing);
      expect(
        find.textContaining(RegExp('desconect', caseSensitive: false)),
        findsNothing,
      );
    });

    testWidgets('si no se pudo quitar, lo dice y sigue ahí', (tester) async {
      final bank = _Bank()..fail = true;
      await openRoute(
        tester,
        Routes.account('nequi'),
        overrides: [_bank(bank)],
      );
      await tapText(tester, 'Quitar Nequi');
      await tester.tap(find.text('Quitar Nequi').last);
      await tester.pumpAndSettle();
      expect(
        find.text('No pudimos quitar Nequi. Sigue conectada.'),
        findsOneWidget,
      );
      expect(find.text('Saldo de hace 12 min'), findsOneWidget);
    });

    testWidgets(
      'el permiso vencido se ve igual de grave aquí que en la lista',
      (tester) async {
        final visa = _account(
          'v',
          'Bancolombia',
          kind: AccountKind.creditCard,
          status: ConnectionStatus.needsReconnect,
        );
        await openRoute(
          tester,
          Routes.account('davivienda'),
          overrides: [
            _bank(
              _Fixed([
                _account(
                  'davivienda',
                  'Davivienda',
                  status: ConnectionStatus.needsReconnect,
                ),
                visa,
              ]),
            ),
          ],
        );
        MessageTone tone(String title) => tester
            .widget<InlineNotice>(find.widgetWithText(InlineNotice, title))
            .tone;
        expect(tone('Venció el permiso de Davivienda'), MessageTone.danger);
        final router = GoRouter.of(tester.element(find.byType(AccountView)));
        unawaited(router.push<void>(Routes.account('v')));
        await tester.pumpAndSettle();
        expect(tone('Venció el permiso de Bancolombia'), MessageTone.danger);
      },
    );

    testWidgets('una cuenta que ya no está ofrece volver', (tester) async {
      await openRoute(tester, Routes.account('no-existe'));
      expect(find.text('Esta cuenta ya no está en Inti'), findsOneWidget);
      await tapText(tester, 'Ver tus cuentas');
      expect(find.text('Tus cuentas'), findsOneWidget);
    });
  });

  group('Detalle de una tarjeta', () {
    testWidgets('el lector no tropieza con los puntos ni con el signo', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await openRoute(tester, Routes.account('visa'));
      expect(
        find.bySemanticsLabel(RegExp('^Quitar Tarjeta Visa terminada en 4521')),
        findsOne,
      );
      expect(find.bySemanticsLabel(RegExp(r'••|\$\d')), findsNothing);
      handle.dispose();
    });

    testWidgets('cupo, próximo pago, costo del mínimo y pagarla', (
      tester,
    ) async {
      await openRoute(tester, Routes.account('visa'));
      expect(
        find.text(r'Usas el 26 % de tu cupo. Te quedan $3.680.000.'),
        findsOneWidget,
      );
      expect(find.text('27 de octubre'), findsOneWidget);
      expect(find.text('Vence en 3 días'), findsOneWidget);
      expect(find.text('Pago total'), findsOneWidget);
      expect(find.text(r'$180.000'), findsOneWidget);
      expect(
        find.textContaining('Pagar solo el mínimo te cuesta'),
        findsOneWidget,
      );
      expect(find.text('27 % al año'), findsOneWidget);
      await tapText(tester, 'Pagar tarjeta');
      final page = tester.widget<MoveMoneyPage>(find.byType(MoveMoneyPage));
      expect(page.preset?.toId, 'visa');
    });

    testWidgets('sin saber la tasa no se inventa un costo', (tester) async {
      await openRoute(
        tester,
        Routes.account('v'),
        overrides: [
          _bank(
            _Fixed([
              _account('v', 'Bancolombia', kind: AccountKind.creditCard),
            ]),
          ),
        ],
      );
      expect(find.textContaining('solo el mínimo'), findsNothing);
      expect(find.text('Pagar tarjeta'), findsOneWidget);
    });

    testWidgets('sin deuda no se ofrece pagar', (tester) async {
      await openRoute(
        tester,
        Routes.account('v'),
        overrides: [
          _bank(
            _Fixed([
              _account(
                'v',
                'Bancolombia',
                balance: 0,
                kind: AccountKind.creditCard,
              ),
            ]),
          ),
        ],
      );
      expect(find.text('No debes nada en esta tarjeta.'), findsOneWidget);
      expect(find.text('Pagar tarjeta'), findsNothing);
    });
  });

  group('Conectar un banco', () {
    Future<void> accept(WidgetTester tester) async {
      await tester.ensureVisible(find.byType(CheckMark));
      await tester.tap(find.byType(CheckMark));
      await tester.pumpAndSettle();
    }

    testWidgets('con permiso para mover plata', (tester) async {
      await openAccounts(tester);
      await tapText(tester, 'Conectar un banco');
      await tester.enterText(find.byType(TextField), 'bbva');
      await tester.pumpAndSettle();
      await tapText(tester, 'BBVA');
      for (final fact in [
        'Qué ve Inti',
        'Qué no puede hacer',
        'Cómo se quita',
      ]) {
        expect(find.text(fact), findsOneWidget);
      }
      // Sin autorización no se sigue, y se dice por qué.
      await tester.tap(find.text('Conectar BBVA').last);
      await tester.pumpAndSettle();
      expect(
        find.text('Marca la autorización para continuar.'),
        findsOneWidget,
      );
      await tapText(tester, 'Permitir mover plata');
      await accept(tester);
      await tester.tap(find.text('Conectar BBVA').last);
      await tester.pumpAndSettle();
      expect(find.text('Conectamos BBVA'), findsWidgets);
      await tapText(tester, 'Ver la cuenta');
      expect(find.text('Mover plata'), findsOneWidget);
    });

    testWidgets('desde Negocio, la cuenta queda en Negocio y una sola vez', (
      tester,
    ) async {
      final bank = _Bank()..hold = Completer<void>();
      await openRoute(
        tester,
        Routes.connectAccount,
        prefs: {'scope': 'business'},
        overrides: [_bank(bank)],
      );
      await tapText(tester, 'BBVA');
      await accept(tester);
      // Doble toque: el segundo llega antes de que cambie la pantalla.
      final button = tester.getCenter(find.text('Conectar BBVA').last);
      await tester.tapAt(button);
      await tester.tapAt(button);
      await tester.pump();
      expect(find.text('Conectando con BBVA'), findsOneWidget);
      expect(bank.calls, ['connect bbva business']);
      bank.hold!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Conectamos BBVA'), findsWidgets);
    });

    testWidgets('si el banco falla se dice cuál, y se agrega a mano sin '
        'escribir su nombre', (tester) async {
      await openRoute(tester, Routes.connectAccount);
      await tapText(tester, 'Lulo Bank');
      await accept(tester);
      await tester.tap(find.text('Conectar Lulo Bank').last);
      await tester.pumpAndSettle();
      expect(find.text('No pudimos conectar Lulo Bank'), findsWidgets);
      expect(find.text('Reintentar'), findsOneWidget);
      await tapText(tester, 'Agregarla a mano');
      expect(find.widgetWithText(TextField, 'Lulo Bank'), findsOneWidget);
    });

    testWidgets('una caída sin explicación del banco no culpa al banco', (
      tester,
    ) async {
      final bank = _Bank()..fail = true;
      await openRoute(tester, Routes.connectAccount, overrides: [_bank(bank)]);
      await tapText(tester, 'BBVA');
      await accept(tester);
      await tester.tap(find.text('Conectar BBVA').last);
      await tester.pumpAndSettle();
      // Tampoco dice que no se guardó nada: no se sabe.
      expect(
        find.text(
          'Puede ser tu internet o una falla nuestra. Si lo intentas otra vez, '
          'no queda repetida.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('lo que no aparece se agrega a mano con lo que se buscó', (
      tester,
    ) async {
      await openRoute(tester, Routes.connectAccount);
      await tester.enterText(find.byType(TextField), 'Confiar');
      await tester.pumpAndSettle();
      await tapText(tester, 'Agregar «Confiar» a mano');
      expect(find.widgetWithText(TextField, 'Confiar'), findsOneWidget);
    });

    testWidgets('un banco con el permiso vencido se reconecta, no se duplica', (
      tester,
    ) async {
      await openRoute(tester, Routes.connectAccount);
      expect(find.text('Permiso vencido'), findsOneWidget);
      await tapText(tester, 'Davivienda');
      expect(find.text('Es el mismo permiso de antes'), findsOneWidget);
    });

    testWidgets('atrás desde el permiso vuelve a la lista', (tester) async {
      await openRoute(tester, Routes.connectAccount);
      await tapText(tester, 'BBVA');
      await goBack(tester);
      expect(find.text('Busca tu banco o billetera'), findsOneWidget);
    });
  });

  group('Cuenta a mano', () {
    testWidgets('empieza con el efectivo y se agrega una sola vez', (
      tester,
    ) async {
      final bank = _Bank()..hold = Completer<void>();
      await openRoute(tester, Routes.manualAccount, overrides: [_bank(bank)]);
      await writeIn(tester, '¿Cuánto tienes hoy?', '120000');
      expect(find.text('120.000'), findsOneWidget);
      final button = tester.getCenter(find.text('Agregar cuenta'));
      await tester.tapAt(button);
      await tester.tapAt(button);
      await tester.pump();
      expect(find.text('Agregando…'), findsOneWidget);
      bank.hold!.complete();
      await tester.pumpAndSettle();
      expect(bank.calls, ['add Efectivo']);
      expect(find.text('Agregamos Efectivo'), findsOneWidget);
      expect(find.text(r'$120.000'), findsOneWidget);
    });

    testWidgets('sin nombre lleva al campo que falta', (tester) async {
      await openRoute(tester, Routes.manualAccount);
      await tapText(tester, 'Ahorros');
      await tapText(tester, 'Agregar cuenta');
      expect(find.textContaining('Escribe cómo la llamas'), findsOneWidget);
      final name = tester.widget<TextField>(find.byType(TextField).first);
      expect(name.controller?.text, isEmpty);
      expect(
        tester
            .state<EditableTextState>(find.byType(EditableText).first)
            .widget
            .focusNode
            .hasFocus,
        isTrue,
      );
    });

    testWidgets('cerrar pregunta aunque solo se haya cambiado la moneda', (
      tester,
    ) async {
      await openRoute(tester, Routes.manualAccount);
      await tapText(tester, 'Euros');
      await closeTask(tester);
      expect(find.text('¿Descartar esta cuenta?'), findsOneWidget);
    });

    testWidgets('sin tocar nada, se cierra sin preguntar', (tester) async {
      await openRoute(tester, Routes.manualAccount);
      await closeTask(tester);
      expect(find.text('¿Descartar esta cuenta?'), findsNothing);
      expect(find.text('Cuenta a mano'), findsNothing);
    });

    testWidgets('si falla, conserva lo escrito', (tester) async {
      final bank = _Bank()..fail = true;
      await openRoute(tester, Routes.manualAccount, overrides: [_bank(bank)]);
      await writeIn(tester, '¿Cuánto tienes hoy?', '120000');
      await tapText(tester, 'Agregar cuenta');
      expect(
        find.text(
          'No pudimos agregar la cuenta. Lo que escribiste sigue aquí.',
        ),
        findsOneWidget,
      );
      expect(find.text('120.000'), findsOneWidget);
    });
  });

  group('Capturas y accesibilidad', () {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('cuentas (${mode.name})', (tester) async {
        final handle = tester.ensureSemantics();
        await openAccounts(tester, mode: mode);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/accounts_${mode.name}.png'),
        );
        await expectAccessible(tester);
        handle.dispose();
      });
    }

    testWidgets('detalle de tarjeta y de cuenta', (tester) async {
      final handle = tester.ensureSemantics();
      await openAccounts(tester);
      await tapText(tester, 'Visa ••\u00A04521');
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/account_card_detail.png'),
      );
      await expectAccessible(tester);
      await goBack(tester);
      await tapText(tester, 'Davivienda');
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/account_detail_reconnect.png'),
      );
      await expectAccessible(tester);
      handle.dispose();
    });

    testWidgets('conectar: lista y permisos', (tester) async {
      final handle = tester.ensureSemantics();
      await openRoute(tester, Routes.connectAccount, size: phone);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/connect_pick.png'),
      );
      await expectAccessible(tester);
      await tapText(tester, 'Bancolombia');
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/connect_consent.png'),
      );
      await expectAccessible(tester);
      handle.dispose();
    });

    testWidgets('cuentas con texto al 200 %', (tester) async {
      await openAccounts(tester, textScale: 2, size: const Size(390, 3600));
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/accounts_text200.png'),
      );
    });

    testWidgets('agregar a mano', (tester) async {
      final handle = tester.ensureSemantics();
      await openRoute(tester, Routes.manualAccount, size: phone);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/manual_account.png'),
      );
      await expectAccessible(tester);
      handle.dispose();
    });
  });
}

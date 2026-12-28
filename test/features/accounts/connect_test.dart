import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderContainer;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/net/connection.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/accounts/domain/institution.dart';
import 'package:inti/features/accounts/presentation/widgets/connect_steps.dart';

import '../../helpers/actions.dart';
import '../../helpers/money_flows.dart';
import '../../helpers/pump.dart';

/// Un banco que contesta cuando diga la prueba.
class _SlowBank extends MockAccountsRepository {
  _SlowBank() : super(now: () => testNow, latency: Duration.zero);

  /// Se completa para que conteste, o se completa con un error.
  Completer<void> answer = Completer<void>();

  /// La conexión quedó hecha aunque la respuesta no llegue.
  bool worksAnyway = false;
  final List<String?> requests = [];

  @override
  Future<Account> connect(
    Institution institution, {
    required bool payments,
    Ownership ownership = Ownership.personal,
    String? requestId,
  }) async {
    requests.add(requestId);
    Future<Account> done() => super.connect(
      institution,
      payments: payments,
      ownership: ownership,
      requestId: requestId,
    );
    if (worksAnyway) unawaited(done());
    await answer.future;
    return await done();
  }

  @override
  Future<void> reconnect(String accountId) async {
    requests.add('reconnect $accountId');
    if (worksAnyway) unawaited(super.reconnect(accountId));
    await answer.future;
    return await super.reconnect(accountId);
  }
}

class _NoNetwork implements ConnectionMonitor {
  @override
  Stream<bool> watch() => Stream.value(false);
}

/// Un ciclo de la espera: el círculo no se detiene, así que no se puede esperar
/// a que todo quede quieto.
Future<void> _wait(WidgetTester tester, Duration d) async {
  await tester.pump(d);
  await tester.pump(const Duration(seconds: 1));
}

/// Elige BBVA, autoriza y toca Conectar.
Future<void> _connectBbva(WidgetTester tester) async {
  await tapText(tester, 'BBVA');
  await tester.ensureVisible(find.byType(CheckMark));
  await tester.tap(find.byType(CheckMark));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Conectar BBVA').last);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

List<Account> _bbva(ProviderContainer c) => c
    .read(accountsProvider)
    .requireValue
    .where((a) => a.institution == 'BBVA')
    .toList();

void main() {
  const unknown = 'No sabemos si quedó conectada';

  Override bankIs(AccountsRepository repo) =>
      accountsRepositoryProvider.overrideWith((_) => repo);

  group('Si el banco no contesta', () {
    testWidgets('a los segundos ofrece dejar de esperar', (tester) async {
      final handle = tester.ensureSemantics();
      final bank = _SlowBank();
      await openAt(tester, Routes.connectAccount, overrides: [bankIs(bank)]);
      await _connectBbva(tester);
      expect(find.text('Conectando con BBVA'), findsOneWidget);
      expect(find.text('Dejar de esperar'), findsNothing);
      await _wait(tester, slowAfter);
      expect(find.textContaining('más de lo normal'), findsOneWidget);
      await expectAccessible(tester);
      await tester.tap(find.text('Dejar de esperar'));
      await tester.pumpAndSettle();
      expect(find.text(unknown), findsWidgets);
      // No dice que falló ni que no se guardó nada: no se sabe.
      expect(find.textContaining('No pudimos'), findsNothing);
      expect(find.textContaining('No se guardó nada'), findsNothing);
      await expectAccessible(tester);
      handle.dispose();
    });

    testWidgets('se acaba el tiempo solo, y deja revisar en Cuentas', (
      tester,
    ) async {
      await openAt(
        tester,
        Routes.connectAccount,
        overrides: [bankIs(_SlowBank())],
      );
      await _connectBbva(tester);
      await tester.pump(connectTimeout);
      await tester.pumpAndSettle();
      expect(find.text(unknown), findsWidgets);
      await tapText(tester, 'Ver tus cuentas');
      expect(find.text('Tus cuentas'), findsOneWidget);
      expect(find.text(unknown), findsNothing);
    });

    for (final works in [true, false]) {
      testWidgets('si un enlace la llevó a otra parte, allá se le dice que '
          '${works ? 'quedó' : 'no se pudo'}', (tester) async {
        final bank = _SlowBank();
        final container = await openAt(
          tester,
          Routes.connectAccount,
          overrides: [bankIs(bank)],
        );
        await _connectBbva(tester);
        container.read(routerProvider).go(Routes.transactions);
        await tester.pumpAndSettle();
        works
            ? bank.answer.complete()
            : bank.answer.completeError(Exception('sin red'));
        await tester.pumpAndSettle();
        expect(
          find.text(
            works
                ? 'Conectamos BBVA'
                : 'No pudimos conectar con BBVA. Intenta de nuevo.',
          ),
          findsOneWidget,
        );
      });
    }

    testWidgets('el atrás del sistema siempre responde', (tester) async {
      await openAt(
        tester,
        Routes.connectAccount,
        overrides: [bankIs(_SlowBank())],
      );
      await _connectBbva(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text(unknown), findsWidgets);
      // Y otra vez atrás, sale.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text(unknown), findsNothing);
      expect(find.text('Disponible para gastar'), findsOneWidget);
    });

    testWidgets('si la respuesta llega tarde, se muestra', (tester) async {
      final bank = _SlowBank();
      final container = await openAt(
        tester,
        Routes.connectAccount,
        overrides: [bankIs(bank)],
      );
      await _connectBbva(tester);
      await tester.pump(connectTimeout);
      await tester.pumpAndSettle();
      expect(find.text(unknown), findsWidgets);
      bank.answer.complete();
      await tester.pumpAndSettle();
      expect(find.text(unknown), findsNothing);
      expect(find.text('Conectamos BBVA'), findsWidgets);
      expect(_bbva(container), hasLength(1));
    });

    testWidgets('si sí quedó aunque no contestó, se da cuenta', (tester) async {
      final bank = _SlowBank()..worksAnyway = true;
      final container = await openAt(
        tester,
        Routes.connectAccount,
        overrides: [bankIs(bank)],
      );
      await _connectBbva(tester);
      await tester.pump(connectTimeout);
      await tester.pumpAndSettle();
      // Vuelve a pedir las cuentas y ahí está.
      expect(find.text('Conectamos BBVA'), findsWidgets);
      expect(_bbva(container), hasLength(1));
    });

    testWidgets('reintentar no la deja dos veces', (tester) async {
      final bank = _SlowBank();
      final container = await openAt(
        tester,
        Routes.connectAccount,
        overrides: [bankIs(bank)],
      );
      await _connectBbva(tester);
      await tester.pump(connectTimeout);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reintentar'));
      await tester.pump();
      expect(find.text('Conectando con BBVA'), findsOneWidget);
      // Contesta las dos solicitudes a la vez.
      bank.answer.complete();
      await tester.pumpAndSettle();
      expect(find.text('Conectamos BBVA'), findsWidgets);
      expect(bank.requests, hasLength(2));
      expect(bank.requests.first, isNotNull);
      expect(bank.requests.toSet(), hasLength(1));
      expect(_bbva(container), hasLength(1));
    });

    testWidgets('salir y conectarla otra vez no la deja dos veces', (
      tester,
    ) async {
      final bank = _SlowBank();
      final container = await openAt(
        tester,
        Routes.connectAccount,
        overrides: [bankIs(bank)],
      );
      Future<void> leave() async {
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await tapText(tester, 'Ver tus cuentas');
        expect(find.text('Tus cuentas'), findsOneWidget);
      }

      // Deja de esperar, no la ve en Cuentas y la conecta otra vez.
      await _connectBbva(tester);
      await leave();
      expect(_bbva(container), isEmpty);
      await push(tester, container, Routes.connectAccount);
      await _connectBbva(tester);
      bank.answer.complete();
      await tester.pumpAndSettle();
      expect(find.text('Conectamos BBVA'), findsWidgets);
      expect(bank.requests, hasLength(2));
      expect(_bbva(container), hasLength(1));

      // Otra cuenta del mismo banco sí es otra, y tampoco queda dos veces.
      await tapText(tester, 'Conectar otro banco');
      bank.answer = Completer<void>();
      await _connectBbva(tester);
      await leave();
      await push(tester, container, Routes.connectAccount);
      await _connectBbva(tester);
      bank.answer.complete();
      await tester.pumpAndSettle();
      expect(bank.requests.toSet(), hasLength(2));
      expect(_bbva(container), hasLength(2));
    });

    testWidgets('si la de antes queda mientras la autoriza otra vez, es la '
        'misma', (tester) async {
      final bank = _SlowBank();
      final container = await openAt(
        tester,
        Routes.connectAccount,
        overrides: [bankIs(bank)],
      );
      await _connectBbva(tester);
      final first = bank.answer;
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tapText(tester, 'Ver tus cuentas');
      await push(tester, container, Routes.connectAccount);
      await tapText(tester, 'BBVA');
      first.complete();
      await tester.pumpAndSettle();
      expect(_bbva(container), hasLength(1));
      await tester.ensureVisible(find.byType(CheckMark));
      await tester.tap(find.byType(CheckMark));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Conectar BBVA').last);
      await tester.pumpAndSettle();
      expect(find.text('Conectamos BBVA'), findsWidgets);
      expect(_bbva(container), hasLength(1));
    });

    testWidgets('si ya la llevaba a mano, pregunta si es la misma', (
      tester,
    ) async {
      final bank = _SlowBank()..answer.complete();
      final container = await openAt(
        tester,
        Routes.connectAccount,
        overrides: [bankIs(bank)],
      );
      expect(find.text('La llevas a mano'), findsNothing);
      unawaited(
        bank.addManual(
          name: 'Mi BBVA',
          kind: AccountKind.savings,
          balance: 850000,
          ownership: Ownership.personal,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('La llevas a mano'), findsOneWidget);
      await _connectBbva(tester);
      await tester.pumpAndSettle();
      expect(find.text('Conectamos BBVA'), findsWidgets);
      const question = '¿Es la misma Mi BBVA que llevas a mano?';
      expect(find.text(question), findsOneWidget);
      await expectAccessible(tester);
      await tapText(tester, 'Ver la que llevas a mano');
      expect(
        container.read(routerProvider).state.uri.path,
        startsWith('/cuenta/manual-'),
      );
      // Al eliminarla ya no pregunta.
      await tapText(tester, 'Eliminar Mi BBVA');
      await tester.tap(find.text('Eliminar Mi BBVA').last);
      await tester.pumpAndSettle();
      expect(find.text('Conectamos BBVA'), findsWidgets);
      expect(find.text(question), findsNothing);
      expect(_bbva(container), hasLength(1));
    });

    testWidgets('quien la quita y la conecta de nuevo pide otra', (
      tester,
    ) async {
      final bank = _SlowBank();
      final container = await openAt(
        tester,
        Routes.connectAccount,
        overrides: [bankIs(bank)],
      );
      await _connectBbva(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tapText(tester, 'Ver tus cuentas');
      // Quedó cuando ya no estaba mirando.
      bank.answer.complete();
      await tester.pumpAndSettle();
      expect(find.text('Conectamos BBVA'), findsOneWidget);
      unawaited(bank.remove(_bbva(container).single.id));
      await tester.pumpAndSettle();
      expect(_bbva(container), isEmpty);
      await push(tester, container, Routes.connectAccount);
      await _connectBbva(tester);
      await tester.pumpAndSettle();
      expect(bank.requests.toSet(), hasLength(2));
      expect(_bbva(container), hasLength(1));
    });

    testWidgets('si la segunda vez no deja mover plata, no queda permitido', (
      tester,
    ) async {
      final bank = _SlowBank();
      final container = await openAt(
        tester,
        Routes.connectAccount,
        overrides: [bankIs(bank)],
      );
      await tapText(tester, 'BBVA');
      await tester.ensureVisible(find.byType(Switch));
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byType(CheckMark));
      await tester.tap(find.byType(CheckMark));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Conectar BBVA').last);
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tapText(tester, 'Ver tus cuentas');
      await push(tester, container, Routes.connectAccount);
      await _connectBbva(tester);
      bank.answer.complete();
      await tester.pumpAndSettle();
      expect(find.text('Conectamos BBVA'), findsWidgets);
      expect(_bbva(container).single.paymentsEnabled, isFalse);
    });

    testWidgets('si la segunda vez dice que es del negocio, vale eso', (
      tester,
    ) async {
      final bank = _SlowBank();
      final container = await openAt(
        tester,
        Routes.connectAccount,
        overrides: [bankIs(bank)],
      );
      await _connectBbva(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tapText(tester, 'Ver tus cuentas');
      await push(tester, container, Routes.connectAccount);
      await tapText(tester, 'BBVA');
      await tapText(tester, 'Negocio');
      await tester.ensureVisible(find.byType(CheckMark));
      await tester.tap(find.byType(CheckMark));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Conectar BBVA').last);
      await tester.pump();
      // También si se vuelve a ir antes de que conteste.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tapText(tester, 'Ver tus cuentas');
      bank.answer.complete();
      await tester.pumpAndSettle();
      expect(find.text('Conectamos BBVA'), findsWidgets);
      expect(_bbva(container).single.ownership, Ownership.business);
    });

    testWidgets('si la respuesta se perdió pero quedó, otra cuenta del mismo '
        'banco sí es otra', (tester) async {
      final bank = _SlowBank()..worksAnyway = true;
      final container = await openAt(
        tester,
        Routes.connectAccount,
        overrides: [bankIs(bank)],
      );
      await _connectBbva(tester);
      await tester.pump(connectTimeout);
      await tester.pumpAndSettle();
      await tapText(tester, 'Conectar otro banco');
      await _connectBbva(tester);
      bank.answer.complete();
      await tester.pumpAndSettle();
      expect(find.text('Conectamos BBVA'), findsWidgets);
      expect(_bbva(container), hasLength(2));
    });

    testWidgets('otra cuenta del mismo banco sí se puede conectar', (
      tester,
    ) async {
      final bank = _SlowBank()..answer.complete();
      final container = await openAt(
        tester,
        Routes.connectAccount,
        overrides: [bankIs(bank)],
      );
      await _connectBbva(tester);
      await tester.pumpAndSettle();
      await tapText(tester, 'Conectar otro banco');
      await _connectBbva(tester);
      await tester.pumpAndSettle();
      expect(find.text('Conectamos BBVA'), findsWidgets);
      expect(_bbva(container), hasLength(2));
    });

    testWidgets('al reconectar tampoco encierra ni dice que falló', (
      tester,
    ) async {
      final bank = _SlowBank();
      await openAt(
        tester,
        Routes.reconnect('davivienda'),
        overrides: [bankIs(bank)],
      );
      await tester.tap(find.text('Reconectar Davivienda').last);
      await tester.pump();
      await tester.pump(connectTimeout);
      await tester.pumpAndSettle();
      expect(find.text(unknown), findsWidgets);
      expect(
        find.textContaining('se ve si el permiso sigue vencido'),
        findsOneWidget,
      );
      bank.answer.complete();
      await tester.pumpAndSettle();
      expect(find.text('Reconectamos Davivienda'), findsWidgets);
    });

    testWidgets('sin internet lo dice de una vez', (tester) async {
      final bank = _SlowBank();
      await openAt(
        tester,
        Routes.connectAccount,
        overrides: [
          bankIs(bank),
          connectionMonitorProvider.overrideWithValue(_NoNetwork()),
        ],
      );
      await _connectBbva(tester);
      await tester.pumpAndSettle();
      expect(
        find.text('No tienes internet. No se guardó nada.'),
        findsOneWidget,
      );
      expect(bank.requests, isEmpty);
    });
  });

  group('Los pasos', () {
    testWidgets('pasan con un fundido, sin saltar', (tester) async {
      final container = await pumpApp(tester, animations: true);
      await push(tester, container, Routes.connectAccount);
      await tester.tap(find.text('BBVA'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      // A la mitad se ven los dos: el de antes todavía no se fue.
      expect(find.text('Conectar un banco'), findsWidgets);
      expect(find.text('Conectar BBVA'), findsWidgets);
      await tester.pumpAndSettle();
      expect(find.text('Busca tu banco o billetera'), findsNothing);
    });

    testWidgets('el lector dice el título del paso nuevo', (tester) async {
      final handle = tester.ensureSemantics();
      await openAt(tester, Routes.connectAccount);
      // El título grande: el de la barra no se ve, y el botón dice lo mismo.
      bool speaks(String title) => tester
          .getSemantics(
            find.descendant(
              of: find.byType(TitleText),
              matching: find.text(title),
            ),
          )
          .getSemanticsData()
          .flagsCollection
          .isLiveRegion;
      expect(speaks('Conectar un banco'), isFalse);
      await tapText(tester, 'BBVA');
      expect(speaks('Conectar BBVA'), isTrue);
      // Al volver, la lista también se dice.
      await goBack(tester);
      expect(speaks('Conectar un banco'), isTrue);
      handle.dispose();
    });

    testWidgets('arrepentirse de agregarla a mano vuelve a la lista con la '
        'búsqueda', (tester) async {
      await openAt(tester, Routes.connectAccount);
      await tester.enterText(find.byType(TextField), 'Confiar');
      await tester.pumpAndSettle();
      await tapText(tester, 'Agregar «Confiar» a mano');
      expect(find.text('Cuenta a mano'), findsWidgets);
      await closeTask(tester);
      expect(find.text('Cuenta a mano'), findsNothing);
      expect(find.widgetWithText(TextField, 'Confiar'), findsOneWidget);
      expect(find.text('Conectar un banco'), findsWidgets);
    });

    testWidgets('al guardarla a mano se cierran las dos y se ve la cuenta', (
      tester,
    ) async {
      final container = await openAt(tester, Routes.connectAccount);
      await tester.enterText(find.byType(TextField), 'Confiar');
      await tester.pumpAndSettle();
      await tapText(tester, 'Agregar «Confiar» a mano');
      await tapText(tester, 'Agregar cuenta');
      expect(find.text('Agregamos Confiar'), findsOneWidget);
      expect(find.text('La llevas tú: cambia con lo que registras.'), findsOne);
      expect(_paths(container), [Routes.home, Routes.account('manual-0')]);
    });

    testWidgets('un permiso vencido se renueva sin perder la lista', (
      tester,
    ) async {
      await openAt(tester, Routes.connectAccount);
      await tapText(tester, 'Davivienda');
      expect(find.text('Es el mismo permiso de antes'), findsOneWidget);
      await closeTask(tester);
      expect(find.text('Conectar un banco'), findsWidgets);
    });
  });
}

List<String> _paths(ProviderContainer c) => [
  for (final m
      in c.read(routerProvider).routerDelegate.currentConfiguration.matches)
    m.matchedLocation,
];

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/app/shell/scope_switcher.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/business/data/business_back_office.dart';
import 'package:inti/features/business/domain/bill.dart';
import 'package:inti/features/home/domain/home_data.dart';
import 'package:inti/features/home/presentation/widgets/horizon_chart.dart';
import 'package:inti/features/investments/data/investments_repository.dart';
import 'package:inti/features/investments/domain/investment.dart';
import 'package:inti/features/notifications/data/notices.dart';
import 'package:inti/features/notifications/domain/notice.dart';
import 'package:inti/features/planning/data/plans_repository.dart';
import 'package:inti/features/planning/domain/plans.dart';
import 'package:inti/features/transactions/data/ledger.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

import '../../helpers/actions.dart';
import '../../helpers/pump.dart';

Finder scopeOption(String label) =>
    find.descendant(of: find.byType(ScopeSwitcher), matching: find.text(label));

/// Cuentas con una respuesta fija.
class _Accounts implements AccountsRepository {
  _Accounts(this.stream, {this.onSync});

  final Stream<List<Account>> stream;
  final Future<void> Function()? onSync;

  @override
  Stream<List<Account>> watch() => stream;

  @override
  Future<void> sync() => onSync?.call() ?? Future<void>.value();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Presupuestos que aún no llegan, o que fallan. El Inicio no los necesita,
/// pero los avisos sí.
class _Budgets implements PlansRepository {
  _Budgets(this.stream);

  final Stream<List<Budget>> stream;

  @override
  Stream<List<Budget>> watchBudgets() => stream;

  @override
  Stream<List<Goal>> watchGoals() => Stream.value(const []);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _refresh(WidgetTester tester) async {
  await tester.fling(find.byType(Scrollable).first, const Offset(0, 400), 1200);
  await tester.pumpAndSettle();
}

void main() {
  const tall = Size(390, 2400);

  group('Disponible según la vista', () {
    testWidgets('Todo suma personal y negocio, y muestra el reparto', (
      tester,
    ) async {
      await pumpApp(tester);
      expect(find.text('Disponible para gastar'), findsOneWidget);
      expect(semanticsLabel('3.208.672 pesos'), findsOneWidget);
      expect(semanticsLabel('Personal: 991.000 pesos'), findsOneWidget);
      expect(semanticsLabel('Negocio: 2.217.672 pesos'), findsOneWidget);
      expect(
        find.text(r'Después de pagar $4.591.328 de aquí al 23 de noviembre.'),
        findsOneWidget,
      );
    });

    testWidgets('elegir una vista cambia la cifra', (tester) async {
      await pumpApp(tester);
      await tester.tap(scopeOption('Personal'));
      await tester.pumpAndSettle();
      expect(semanticsLabel('991.000 pesos'), findsOneWidget);
      await tester.tap(scopeOption('Negocio'));
      await tester.pumpAndSettle();
      expect(semanticsLabel('2.217.672 pesos'), findsOneWidget);
    });

    testWidgets('tocar una parte del reparto la abre', (tester) async {
      await pumpApp(tester);
      await tapNamed(tester, 'Personal: 991.000 pesos');
      expect(semanticsLabel('991.000 pesos'), findsOneWidget);
    });

    testWidgets('explica el cálculo y dice lo que no resta', (tester) async {
      await pumpApp(tester, prefs: {'scope': 'personal'});
      await tapNamed(tester, 'Cómo lo calculamos');
      expect(find.text('Cómo calculamos tu disponible'), findsOneWidget);
      expect(find.text(r'$4.050.000'), findsOneWidget);
      expect(find.text(r'−$3.059.000'), findsOneWidget);
      expect(
        find.textContaining(RegExp(r'^Separaste \$[\d.]+ para tus metas$')),
        findsOneWidget,
      );
      await closeSheet(tester);
      expect(find.text('Cómo calculamos tu disponible'), findsNothing);
    });
  });

  group('El paisaje', () {
    testWidgets('arrastrar el sol dice cuánto tendrías ese día', (
      tester,
    ) async {
      await pumpApp(tester);
      final chart = find.byType(HorizonChart);
      final gesture = await tester.startGesture(
        tester.getCenter(chart) + const Offset(120, 0),
      );
      await gesture.moveBy(const Offset(-60, 0));
      await gesture.moveBy(const Offset(-160, 0));
      await tester.pump();
      expect(find.textContaining(RegExp('^Tendrías el ')), findsOneWidget);
      expect(find.textContaining('Después de pagar '), findsOneWidget);
      await gesture.up();
      await tester.pumpAndSettle();
      // Al soltar vuelve a hoy.
      expect(find.text('Disponible para gastar'), findsOneWidget);
    });

    testWidgets('el lector de pantalla salta de pago en pago', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpApp(tester);
      final slider = find.semantics.byLabel('Cómo baja tu plata con cada pago');
      tester.semantics.decrease(slider);
      await tester.pump();
      expect(
        slider.evaluate().single.value,
        startsWith('El 20 de noviembre te quedan'),
      );
      handle.dispose();
    });
  });

  group('Por resolver', () {
    /// Nada que reconectar, revisar ni confirmar; quedan los pagos.
    final onlyPayments = <Override>[
      investmentsProvider.overrideWith((ref) => Stream.value(const [])),
      transactionsProvider.overrideWith((ref) => Stream.value(const [])),
      accountsProvider.overrideWith(
        (ref) =>
            MockAccountsRepository(
              now: () => testNow,
              latency: Duration.zero,
            ).watch().map(
              (all) => [
                for (final a in all)
                  a.copyWith(status: ConnectionStatus.connected),
              ],
            ),
      ),
    ];
    const allSorted = 'Todo en orden. No tienes nada por resolver.';

    testWidgets('se llama y cuenta igual que la campana, y dice cuántos son '
        'pagos', (tester) async {
      final container = await pumpApp(tester, size: tall);
      final bell = container.read(pendingNoticesCountProvider);
      expect(find.text('Por resolver  $bell'), findsOneWidget);
      expect(find.byTooltip('Avisos, $bell por resolver'), findsOneWidget);
      expect(find.text('2 pagos, 1 vencido'), findsOneWidget);
      await tapNamed(tester, '2 pagos, 1 vencido. Ver pagos');
      expect(
        container.read(routerProvider).state.uri.toString(),
        Routes.payments,
      );
    });

    testWidgets('si solo quedan pagos, no dice "todo en orden"', (
      tester,
    ) async {
      final container = await pumpApp(
        tester,
        size: tall,
        overrides: onlyPayments,
        prefs: {'scope': 'personal'},
      );
      expect(container.read(pendingNoticesCountProvider), greaterThan(0));
      expect(find.text('1 pago por vencer'), findsOneWidget);
      expect(find.text(allSorted), findsNothing);
    });

    testWidgets('con los avisos de pagos apagados tampoco lo dice si hay uno '
        'vencido', (tester) async {
      final container = await pumpApp(
        tester,
        size: tall,
        overrides: onlyPayments,
        prefs: {
          'notices_off': [
            for (final k in NoticeKind.values)
              if (k == NoticeKind.payments || k == NoticeKind.invoices) k.name,
          ],
        },
      );
      expect(container.read(pendingNoticesCountProvider), 0);
      expect(find.text('Venció hace 3 días'), findsOneWidget);
      expect(find.text(allSorted), findsNothing);
      // En la vista donde nada está vencido, sí.
      await tester.tap(scopeOption('Personal'));
      await tester.pumpAndSettle();
      expect(find.text(allSorted), findsOneWidget);
    });

    for (final (name, broken) in [
      (
        'los presupuestos',
        budgetsProvider.overrideWith(
          (ref) => Stream<List<Budget>>.error(Exception('falla')),
        ),
      ),
      (
        'las inversiones',
        investmentsProvider.overrideWith(
          (ref) => Stream<List<Investment>>.error(Exception('falla')),
        ),
      ),
    ]) {
      testWidgets('si fallan $name, lo dice y no afirma que todo está bien', (
        tester,
      ) async {
        await pumpApp(tester, size: tall, overrides: [broken]);
        expect(find.text('Venció hace 3 días'), findsOneWidget);
        expect(
          find.text('No pudimos revisar qué tienes pendiente'),
          findsOneWidget,
        );
        expect(find.text(allSorted), findsNothing);
      });
    }

    testWidgets('mientras se vuelve a pedir, el botón lo dice', (tester) async {
      var asked = 0;
      final later = Completer<List<Budget>>();
      await pumpApp(
        tester,
        size: tall,
        overrides: [
          budgetsProvider.overrideWith(
            (ref) => asked++ == 0
                ? Stream.error(Exception('falla'))
                : Stream.fromFuture(later.future),
          ),
        ],
      );
      await tapText(tester, 'Reintentar');
      expect(
        find.text('No pudimos revisar qué tienes pendiente'),
        findsOneWidget,
      );
      expect(find.text('Cargando…'), findsOneWidget);
      later.complete(const []);
      await tester.pumpAndSettle();
      expect(find.text('Reconecta Davivienda'), findsOneWidget);
    });
  });

  group('Secciones', () {
    testWidgets('lo que hay por resolver cambia con la vista', (tester) async {
      await pumpApp(tester, size: tall);
      expect(find.text('Reconecta Davivienda'), findsOneWidget);
      await tester.tap(scopeOption('Personal'));
      await tester.pumpAndSettle();
      expect(find.text('Reconecta Davivienda'), findsNothing);
      expect(find.text('Reconecta Protección'), findsOneWidget);
    });

    testWidgets('no dice "todo en orden" antes de haber mirado', (
      tester,
    ) async {
      final budgets = StreamController<List<Budget>>();
      addTearDown(budgets.close);
      await pumpApp(
        tester,
        size: tall,
        settle: false,
        overrides: [
          plansRepositoryProvider.overrideWithValue(_Budgets(budgets.stream)),
        ],
      );
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('Lo que viene'), findsOneWidget);
      expect(find.textContaining('Todo en orden'), findsNothing);
      expect(find.byType(SkeletonRows), findsOneWidget);
      budgets.add(const []);
      await tester.pumpAndSettle();
      expect(find.text('Reconecta Davivienda'), findsOneWidget);
    });

    testWidgets('desde Todo se llega al negocio y a sus herramientas', (
      tester,
    ) async {
      await pumpApp(tester, size: tall);
      expect(find.text('Te deben'), findsOneWidget);
      expect(find.text('2 facturas, 1 vencida'), findsOneWidget);
      await tapNamed(tester, 'Ver todo lo de tu negocio');
      expect(find.text('Herramientas'), findsOneWidget);
      expect(find.text('Cotizaciones'), findsOneWidget);
    });

    testWidgets('sin negocio, el Inicio no habla de él', (tester) async {
      await pumpApp(
        tester,
        size: tall,
        prefs: {
          'session_user': jsonEncode(
            testUser.copyWith(hasBusiness: false).toJson(),
          ),
        },
      );
      expect(find.text('Últimos movimientos'), findsOneWidget);
      expect(find.text('Tu negocio'), findsNothing);
    });

    testWidgets('muestra los 3 pagos más cercanos y lleva a todos', (
      tester,
    ) async {
      await pumpApp(tester, size: tall);
      expect(find.text('Venció hace 3 días'), findsOneWidget);
      expect(find.text('Vence en 3 días'), findsOneWidget);
      expect(find.text('Arriendo'), findsOneWidget, reason: 'solo el dibujo');
      await tapNamed(tester, 'Ver los 8 pagos que vienen');
      expect(find.text('Disponible para gastar'), findsNothing);
    });

    testWidgets('tocar un pago lleva a donde se resuelve', (tester) async {
      await pumpApp(tester, size: tall);
      await tapNamed(tester, RegExp('^Tarjeta Visa .* Vence en 3 días'));
      expect(find.text('Disponible para gastar'), findsNothing);
      await goBack(tester);
      // Un pago fijo no tiene pantalla: su detalle sale en una hoja.
      await tapNamed(tester, RegExp('^Internet y TV del hogar'));
      expect(
        find.textContaining('Cuando lo pagues, pasa al 29 de noviembre'),
        findsOneWidget,
      );
    });

    testWidgets('pagar un pago fijo no lo resta dos veces', (tester) async {
      final container = await pumpApp(tester, size: tall);
      int available() =>
          container.read(homeDataProvider).requireValue.summary.available;
      int inBank() => container
          .read(accountsProvider)
          .requireValue
          .firstWhere((a) => a.id == 'bancolombia')
          .balance;
      final before = available();
      final balance = inBank();
      container.read(routerProvider).go(Routes.payments);
      await tester.pumpAndSettle();
      await tapNamed(tester, RegExp('^Arriendo'));
      await tapText(tester, 'Ya lo pagué');
      await tapText(tester, 'Bancolombia');
      expect(find.text(r'Salieron $1.200.000 de Bancolombia'), findsOneWidget);
      expect(available(), before);
      expect(inBank(), balance - 1200000);
      // El siguiente cae después de los 30 días.
      expect(find.text('Vence en 8 días'), findsNothing);
      expect(find.text('Vence en 38 días'), findsOneWidget);

      await tapText(tester, 'Deshacer');
      expect(available(), before);
      expect(inBank(), balance);
      expect(find.text('Vence en 8 días'), findsOneWidget);
    });

    testWidgets('registrar el arriendo como gasto también lo cierra', (
      tester,
    ) async {
      final container = await pumpApp(tester, size: tall);
      final before = container
          .read(homeDataProvider)
          .requireValue
          .summary
          .available;
      unawaited(
        container
            .read(ledgerProvider)
            .record(
              kind: TransactionKind.expense,
              amount: 1200000,
              accountId: 'bancolombia',
              categoryId: Categories.home.id,
              ownership: Ownership.personal,
              title: 'Arriendo',
            ),
      );
      await tester.pumpAndSettle();
      expect(
        container.read(homeDataProvider).requireValue.summary.available,
        before,
      );
    });

    testWidgets('la cifra por día dice hasta cuándo y qué no descuenta', (
      tester,
    ) async {
      await pumpApp(tester, size: tall);
      expect(find.text('Por día hasta el 31 de octubre'), findsOneWidget);
      expect(
        find.textContaining(r'Después vienen $2.913.328 más.'),
        findsOneWidget,
      );
    });

    testWidgets('lista los últimos movimientos de la vista', (tester) async {
      await pumpApp(tester, prefs: {'scope': 'business'}, size: tall);
      expect(find.text('Anticipo proyecto UX'), findsOneWidget);
      expect(find.text('Éxito Chapinero'), findsNothing);
    });

    testWidgets('"Ver todo" de cuentas lleva a su pestaña', (tester) async {
      await pumpApp(tester, size: tall);
      await tapNamed(tester, 'Ver todas tus cuentas');
      expect(find.text('Disponible para gastar'), findsNothing);
    });
  });

  group('Actualizar', () {
    testWidgets('dice cuántas cuentas se actualizaron de verdad', (
      tester,
    ) async {
      await pumpApp(tester);
      await _refresh(tester);
      expect(
        find.textContaining(
          RegExp(r'^Actualizamos \d de \d cuentas\. Falta Davivienda\.$'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('si no se pudo, lo dice y deja lo que había', (tester) async {
      final accounts = await tester.runAsync(
        () => MockAccountsRepository(
          now: () => testNow,
          latency: Duration.zero,
        ).watch().first,
      );
      await pumpApp(
        tester,
        overrides: [
          accountsRepositoryProvider.overrideWithValue(
            _Accounts(
              Stream.value(accounts!),
              onSync: () => throw Exception('sin red'),
            ),
          ),
        ],
      );
      await _refresh(tester);
      expect(
        find.text('No pudimos actualizar tus cuentas. Ves los últimos saldos.'),
        findsOneWidget,
      );
      expect(semanticsLabel('3.208.672 pesos'), findsOneWidget);
    });
  });

  group('Estados', () {
    testWidgets('mientras carga muestra la forma del Inicio', (tester) async {
      await pumpApp(
        tester,
        settle: false,
        overrides: [
          accountsRepositoryProvider.overrideWithValue(
            _Accounts(const Stream.empty()),
          ),
        ],
      );
      await tester.pump();
      expect(find.byType(Skeleton), findsWidgets);
      expect(find.text('Disponible para gastar'), findsNothing);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/home_loading.png'),
      );
      // Deja correr los temporizadores de los demás repositorios.
      await tester.pumpAndSettle();
    });

    testWidgets('si falla, explica y deja reintentar', (tester) async {
      await pumpApp(
        tester,
        overrides: [
          accountsRepositoryProvider.overrideWithValue(
            _Accounts(Stream.error(Exception('sin conexión'))),
          ),
        ],
      );
      expect(find.text('No pudimos cargar tus cuentas'), findsOneWidget);
      expect(find.text('Reintentar'), findsOneWidget);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/home_error.png'),
      );
    });

    testWidgets('sin los pagos a proveedores no muestra una cifra falsa', (
      tester,
    ) async {
      // Antes el disponible subía a $3.838.672 y nadie lo notaba.
      await pumpApp(
        tester,
        overrides: [
          billsProvider.overrideWith(
            (ref) => Stream<List<Bill>>.error(Exception('falló')),
          ),
        ],
      );
      expect(find.text('Disponible para gastar'), findsNothing);
      expect(find.text('Reintentar'), findsOneWidget);
    });

    testWidgets('sin cuentas invita a conectar o a empezar con efectivo', (
      tester,
    ) async {
      await pumpApp(
        tester,
        overrides: [
          accountsRepositoryProvider.overrideWithValue(
            _Accounts(Stream.value(const [])),
          ),
        ],
      );
      expect(find.text('Empieza con una cuenta'), findsOneWidget);
      expect(find.text('Empezar con efectivo'), findsOneWidget);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/home_empty.png'),
      );
      await tapText(tester, 'Conectar un banco');
      expect(find.text('Empieza con una cuenta'), findsNothing);
    });
  });

  group('Capturas', () {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('inicio completo (${mode.name})', (tester) async {
        final handle = tester.ensureSemantics();
        await pumpApp(tester, mode: mode, size: const Size(390, 2100));
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/home_${mode.name}.png'),
        );
        await expectAccessible(tester);
        handle.dispose();
      });
    }

    testWidgets('inicio con texto al 200 %', (tester) async {
      await pumpApp(tester, textScale: 2, size: const Size(390, 3800));
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/home_text200.png'),
      );
    });

    testWidgets('inicio en una tableta', (tester) async {
      await pumpApp(tester, size: const Size(834, 1194));
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/home_tablet.png'),
      );
    });

    testWidgets('hoja de explicación', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpApp(tester);
      await tapNamed(tester, 'Cómo lo calculamos');
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/home_explain.png'),
      );
      await expectAccessible(tester);
      handle.dispose();
    });
  });
}

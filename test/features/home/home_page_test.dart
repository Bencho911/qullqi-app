import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/app/shell/scope_switcher.dart';
import 'package:inti/app/shell/tab_page.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/scope/scope_provider.dart';
import 'package:inti/core/storage/prefs.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/business/data/business_back_office.dart';
import 'package:inti/features/business/data/business_ledger.dart';
import 'package:inti/features/business/domain/bill.dart';
import 'package:inti/features/commitments/data/commitments_repository.dart';
import 'package:inti/features/commitments/data/open_commitments.dart';
import 'package:inti/features/commitments/domain/commitment.dart';
import 'package:inti/features/home/domain/home_data.dart';
import 'package:inti/features/home/presentation/widgets/horizon_chart.dart';
import 'package:inti/features/home/presentation/widgets/payment_row.dart';
import 'package:inti/features/home/presentation/widgets/pending_section.dart';
import 'package:inti/features/investments/data/investments_repository.dart';
import 'package:inti/features/investments/domain/investment.dart';
import 'package:inti/features/notifications/data/notices.dart';
import 'package:inti/features/notifications/domain/notice.dart';
import 'package:inti/features/notifications/presentation/notice_row.dart';
import 'package:inti/features/planning/data/plans_repository.dart';
import 'package:inti/features/planning/domain/plans.dart';
import 'package:inti/features/sharing/data/sharing_repositories.dart';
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
/// Anota el pago cuando se le da paso.
class _SlowPayments implements CommitmentPayments {
  final gate = Completer<void>();
  int paid = 0;

  @override
  Future<void> pay(Commitment c, {Account? from}) async {
    paid++;
    await gate.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// No logra anotar los pagos.
class _FailedPayments implements CommitmentPayments {
  @override
  Future<void> pay(Commitment c, {Account? from}) async =>
      throw Exception('sin red');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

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

/// Las cuentas de siempre, con [total] de plata en una sola y las demás en
/// cero.
Override _onlyWith(int total) => accountsProvider.overrideWith(
  (ref) => MockAccountsRepository(now: () => testNow, latency: Duration.zero)
      .watch()
      .map(
        (all) => [
          for (final a in all)
            if (a.isCard)
              a
            else
              a.copyWith(balance: a.id == 'bancolombia' ? total : 0),
        ],
      ),
);

/// Un solo pago fijo, sin pagar desde [due].
Override _owing(DateTime due) => commitmentsProvider.overrideWith(
  (ref) => Stream.value([
    Commitment(
      id: 'administracion',
      title: 'Administración',
      amount: 320000,
      due: due,
      ownership: Ownership.personal,
      kind: CommitmentKind.bill,
    ),
  ]),
);

/// Lo que se está dibujando.
LandscapeScene _scene(WidgetTester tester) => tester
    .widgetList<CustomPaint>(
      find.descendant(
        of: find.byType(HorizonChart),
        matching: find.byType(CustomPaint),
      ),
    )
    .map((p) => p.painter)
    .whereType<LandscapePainter>()
    .single
    .scene;

/// Dónde cae un día en la gráfica (0 es hoy).
Offset _dayOnChart(WidgetTester tester, int day) {
  final r = tester.getRect(find.byType(HorizonChart));
  return Offset(r.left + 40 + day / 30 * (r.width - 96), r.center.dy);
}

Future<void> _tapDay(WidgetTester tester, int day) async {
  await tester.tapAt(_dayOnChart(tester, day));
  await tester.pumpAndSettle();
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

    testWidgets('lo separado incluye las metas con otras personas', (
      tester,
    ) async {
      final container = await pumpApp(tester);
      await tapNamed(tester, 'Cómo lo calculamos');
      // 5.520.000 en las propias y 1.200.000 en el viaje con Laura.
      expect(find.text(r'Separaste $6.720.000 para tus metas'), findsOneWidget);
      expect(
        find.textContaining(r'$1.200.000 son de metas con otras personas.'),
        findsOneWidget,
      );
      await closeSheet(tester);
      // Son plata personal: en Negocio no cuentan.
      unawaited(container.read(scopeProvider.notifier).select(Scope.business));
      await tester.pumpAndSettle();
      await tapNamed(tester, 'Cómo lo calculamos');
      expect(find.text(r'Separaste $1.200.000 para tus metas'), findsOneWidget);
      expect(find.textContaining('otras personas'), findsNothing);
    });

    testWidgets('si las compartidas no cargan, dice que faltan', (
      tester,
    ) async {
      await pumpApp(
        tester,
        overrides: [
          sharedGoalsProvider.overrideWith(
            (ref) => Stream.error(Exception('falla')),
          ),
        ],
      );
      await tapNamed(tester, 'Cómo lo calculamos');
      expect(find.text(r'Separaste $5.520.000 para tus metas'), findsOneWidget);
      expect(
        find.textContaining('No cuenta tus metas compartidas'),
        findsOneWidget,
      );
    });

    testWidgets('si no se sabe cuánto se separó, tampoco lo calla', (
      tester,
    ) async {
      await pumpApp(
        tester,
        overrides: [
          goalsProvider.overrideWith((ref) => Stream.error(Exception('falla'))),
        ],
      );
      await tapNamed(tester, 'Cómo lo calculamos');
      expect(
        find.text('No pudimos cargar lo que separaste para tus metas'),
        findsOneWidget,
      );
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

    testWidgets('con el lector, cada día se oye una vez: en el deslizador', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(accessibleNavigation: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await pumpApp(tester);
      tester.semantics.decrease(
        find.semantics.byLabel('Cómo baja tu plata con cada pago'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Tendrías el 20 de noviembre'), findsOneWidget);
      final figure = tester.getSemantics(
        find.descendant(
          of: find.byType(Figure),
          matching: find.byType(MoneyText),
        ),
      );
      expect(figure, isNot(isSemantics(isLiveRegion: true)));
      handle.dispose();
    });

    testWidgets('la frase se oye en pesos', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpApp(tester);
      expect(
        find.bySemanticsLabel(
          'Después de pagar 4.591.328 pesos de aquí al 23 de noviembre.',
        ),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('un toque lleva el sol a ese día y vuelve solo', (
      tester,
    ) async {
      await pumpApp(tester);
      await _tapDay(tester, 8);
      expect(find.text('Tendrías el 1 de noviembre'), findsOneWidget);
      expect(
        find.text(r'Después de pagar Arriendo: $1.200.000.'),
        findsOneWidget,
      );
      // Da tiempo de leer.
      await tester.pump(HorizonChart.linger - const Duration(seconds: 1));
      expect(find.text('Tendrías el 1 de noviembre'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('Disponible para gastar'), findsOneWidget);
    });

    testWidgets('sostener muestra ese día hasta soltar', (tester) async {
      await pumpApp(tester);
      final gesture = await tester.startGesture(_dayOnChart(tester, 8));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Tendrías el 1 de noviembre'), findsOneWidget);
      await tester.pump(const Duration(seconds: 10));
      expect(find.text('Tendrías el 1 de noviembre'), findsOneWidget);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(find.text('Disponible para gastar'), findsOneWidget);
    });

    testWidgets('deslizar la página desde la gráfica no mueve el sol', (
      tester,
    ) async {
      await pumpApp(tester);
      final gesture = await tester.startGesture(_dayOnChart(tester, 8));
      await tester.pump(const Duration(milliseconds: 200));
      await gesture.moveBy(const Offset(0, -60));
      await tester.pump();
      expect(find.text('Disponible para gastar'), findsOneWidget);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(find.text('Disponible para gastar'), findsOneWidget);
    });

    testWidgets('con el teclado físico, las flechas van de pago en pago', (
      tester,
    ) async {
      await pumpApp(tester);
      Focus.of(
        tester.element(
          find
              .descendant(
                of: find.byType(HorizonChart),
                matching: find.byType(LayoutBuilder),
              )
              .first,
        ),
      ).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(find.text('Tendrías el 20 de noviembre'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(find.text('Disponible para gastar'), findsOneWidget);
      // Al salir de la gráfica, la pantalla vuelve a decir el disponible.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      expect(find.text('Disponible para gastar'), findsOneWidget);
    });

    testWidgets('la primera vez dice cómo se usa; al usarla, no vuelve a '
        'salir', (tester) async {
      const hint = 'Toca o arrastra la gráfica para ver cada día';
      final container = await pumpApp(tester);
      expect(find.text(hint), findsOneWidget);
      await _tapDay(tester, 8);
      expect(find.text(hint), findsNothing);
      await tester.pump(HorizonChart.linger);
      await tester.pumpAndSettle();
      expect(find.text(hint), findsNothing);
      expect(
        container.read(sharedPreferencesProvider).getBool('horizon_used'),
        isTrue,
      );
    });

    testWidgets('quien ya la usó no lo vuelve a ver', (tester) async {
      await pumpApp(tester, prefs: {'horizon_used': true});
      expect(find.textContaining('Toca o arrastra'), findsNothing);
    });

    testWidgets('lo vencido, que es lo urgente, tiene nombre', (tester) async {
      await pumpApp(tester);
      expect(find.text('Vencido: Papelería El Norte'), findsOneWidget);
    });

    for (final (size, scope) in [
      (phone, 'business'),
      (const Size(320, 640), 'business'),
      (const Size(320, 640), 'all'),
      (const Size(800, 360), 'business'),
    ]) {
      testWidgets('ningún nombre queda cortado (${size.width}, $scope)', (
        tester,
      ) async {
        await pumpApp(tester, size: size, prefs: {'scope': scope});
        final names = find.descendant(
          of: find.byType(HorizonChart),
          matching: find.byType(RichText),
        );
        expect(names, findsWidgets);
        for (final e in names.evaluate()) {
          final text = e.renderObject! as RenderParagraph;
          expect(
            text.didExceedMaxLines,
            isFalse,
            reason: text.text.toPlainText(),
          );
        }
      });
    }
  });

  group('Cuando no alcanza la plata', () {
    for (final (name, balance, missing) in [
      ('falta mucho', 120000, r'$4.471.328'),
      ('falta poco', 4450000, r'$141.328'),
      ('no queda nada', 4591328, r'$0'),
    ]) {
      testWidgets('$name: el sol no se pone sobre la tierra', (tester) async {
        await pumpApp(tester, overrides: [_onlyWith(balance)]);
        expect(find.text(missing), findsWidgets);
        final scene = _scene(tester);
        final plot =
            tester.getSize(find.byType(HorizonChart)).height - scene.headroom;
        final top = scene.sunLevel * plot + scene.sunRadius;
        expect(top, lessThanOrEqualTo(scene.zeroLevel * plot));
      });
    }

    testWidgets('la cifra va en rojo, con ícono y sin signo', (tester) async {
      await pumpApp(tester, overrides: [_onlyWith(4450000)]);
      final figure = tester.widget<Figure>(find.byType(Figure));
      expect(figure.label, 'Te faltan');
      expect(figure.value, 141328);
      expect(figure.short, isTrue);
    });

    testWidgets('si alcanza, no', (tester) async {
      await pumpApp(tester);
      expect(tester.widget<Figure>(find.byType(Figure)).short, isFalse);
    });

    testWidgets('al mover el sol a un día en que ya no alcanza, también se '
        'dice en rojo', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpApp(tester, overrides: [_onlyWith(1600000)]);
      await _tapDay(tester, 10);
      final figure = tester.widget<Figure>(find.byType(Figure));
      expect(figure.label, 'Te faltarían el 3 de noviembre');
      expect(figure.short, isTrue);
      expect(
        find.semantics
            .byLabel('Cómo baja tu plata con cada pago')
            .evaluate()
            .single
            .value,
        startsWith('El 3 de noviembre te faltan'),
      );
      // Y hoy, que todavía hay, el sol se ve.
      await _tapDay(tester, 0);
      final scene = _scene(tester);
      expect(scene.sunLevel, greaterThan(scene.zeroLevel));
      await tester.pump(HorizonChart.linger);
      await tester.pumpAndSettle();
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

    testWidgets('el nombre de un pago se lee completo en un teléfono angosto', (
      tester,
    ) async {
      await pumpApp(
        tester,
        size: const Size(320, 3000),
        prefs: {'scope': 'business'},
      );
      final row = find.descendant(
        of: find.byType(PaymentRow),
        matching: find.text('Diseño Gráfico Andino: Diseño de empaques'),
      );
      expect(row, findsOneWidget);
      expect(
        tester.renderObject<RenderParagraph>(row).didExceedMaxLines,
        isFalse,
      );
    });

    testWidgets('mientras se anota un pago fijo, no se puede repetir', (
      tester,
    ) async {
      final payments = _SlowPayments();
      final container = await pumpApp(
        tester,
        size: tall,
        overrides: [commitmentPaymentsProvider.overrideWithValue(payments)],
      );
      container.read(routerProvider).go(Routes.payments);
      await tester.pumpAndSettle();
      await tapNamed(tester, RegExp('^Arriendo'));
      await tapText(tester, 'Ya lo pagué');
      await tester.tap(find.text('Bancolombia'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Anotando…'), findsOneWidget);
      expect(find.text('Ya lo pagué'), findsNothing);
      payments.gate.complete();
      await tester.pumpAndSettle();
      expect(payments.paid, 1);
      // La hoja se cerró y la pestaña sigue ahí.
      expect(find.text('Anotando…'), findsNothing);
      expect(find.text('Vence de aquí al 23 de noviembre'), findsOneWidget);
    });

    testWidgets('con varios meses vencidos, se dicen pagados de una vez', (
      tester,
    ) async {
      var now = testNow;
      final container = await pumpApp(
        tester,
        size: const Size(390, 3600),
        clock: () => now,
        prefs: {'scope': 'personal'},
      );
      int available() =>
          container.read(homeDataProvider).requireValue.summary.available;
      container.read(routerProvider).go(Routes.payments);
      await tester.pumpAndSettle();
      now = DateTime(2027, 1, 5, 9);
      container.read(nowProvider.notifier).refresh();
      await tester.pumpAndSettle();
      const three = '3 meses vencidos, desde el 1 de noviembre de 2026';
      // Los tres en una fila, y el que sigue en la suya.
      expect(find.text(three), findsOneWidget);
      expect(find.text('Arriendo'), findsNWidgets(2));
      final before = available();
      await tapText(tester, 'Arriendo');
      expect(find.text(r'$3.600.000').hitTestable(), findsOneWidget);
      expect(find.textContaining('Cuando lo pagues, pasa al'), findsNothing);
      await tapText(tester, 'Ya pagué los 3 vencidos');
      expect(
        find.text('Arriendo: 3 pagos al día. No anotamos gastos.'),
        findsOneWidget,
      );
      expect(find.text('Arriendo'), findsOneWidget);
      expect(available(), before + 3 * 1200000);
      await tapText(tester, 'Deshacer');
      expect(find.text(three), findsOneWidget);
      expect(available(), before);
    });

    testWidgets('de varios meses vencidos se puede pagar uno, el que sea', (
      tester,
    ) async {
      var now = testNow;
      final container = await pumpApp(
        tester,
        size: const Size(390, 3600),
        clock: () => now,
        prefs: {'scope': 'personal'},
      );
      int available() =>
          container.read(homeDataProvider).requireValue.summary.available;
      container.read(routerProvider).go(Routes.payments);
      await tester.pumpAndSettle();
      now = DateTime(2027, 1, 5, 9);
      container.read(nowProvider.notifier).refresh();
      await tester.pumpAndSettle();
      final before = available();
      await tapText(tester, 'Arriendo');
      await tapText(tester, 'Ya pagué uno');
      expect(find.text('¿Cuál pagaste?'), findsOneWidget);
      expect(find.text('El de enero'), findsOneWidget);
      await tapText(tester, 'El de noviembre de 2026');
      await tapText(tester, 'Bancolombia');
      expect(find.text(r'Salieron $1.200.000 de Bancolombia'), findsOneWidget);
      expect(
        find.text('2 meses vencidos, desde el 1 de diciembre de 2026'),
        findsOneWidget,
      );
      // La plata salió y ya no se debe: lo disponible no cambia.
      expect(available(), before);
      await tapText(tester, 'Deshacer');
      expect(
        find.text('3 meses vencidos, desde el 1 de noviembre de 2026'),
        findsOneWidget,
      );
    });

    testWidgets('en un teléfono pequeño con letra grande, la hoja de un pago '
        'deja sus botones a la vista', (tester) async {
      final container = await pumpApp(
        tester,
        size: const Size(320, 640),
        textScale: 2,
        overrides: [_owing(DateTime(2026, 5, 5))],
      );
      container.read(routerProvider).go(Routes.payments);
      await tester.pumpAndSettle();
      await scrollIntoView(tester, find.text('Administración'));
      await tapText(tester, 'Administración');
      expect(find.text('Ya pagué los 6 vencidos').hitTestable(), findsOne);
      expect(find.text('Ya pagué uno').hitTestable(), findsOne);
    });

    testWidgets('al pagar uno de dos meses, la hoja no cambia mientras se va', (
      tester,
    ) async {
      final container = await pumpApp(
        tester,
        size: tall,
        animations: true,
        sheetArrival: Duration.zero,
        overrides: [_owing(DateTime(2026, 9, 5))],
      );
      container.read(routerProvider).go(Routes.payments);
      await tester.pumpAndSettle();
      await tapText(tester, 'Administración');
      expect(find.text('Meses vencidos'), findsOneWidget);
      await tapText(tester, 'Ya pagué uno');
      await tapText(tester, 'El de septiembre');
      await tester.tap(find.text('Bancolombia'));
      // De ahí a que se cierre, nunca parece un solo mes que vale por dos.
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        expect(find.text('Valor'), findsNothing);
      }
      await tester.pumpAndSettle();
      expect(find.text('Meses vencidos'), findsNothing);
      expect(find.text('Venció hace 19 días'), findsOneWidget);
    });

    testWidgets('seis meses del mismo pago ocupan un renglón, no seis', (
      tester,
    ) async {
      final container = await pumpApp(
        tester,
        size: tall,
        overrides: [_owing(DateTime(2026, 5, 5))],
      );
      const six = '6 meses vencidos, desde el 5 de mayo';
      expect(
        tester
            .widgetList<PaymentRow>(find.byType(PaymentRow))
            .map((r) => r.payment.title),
        [
          'Administración',
          'Papelería El Norte: Insumos de oficina',
          'Tarjeta Visa ••\u00A04521',
        ],
      );
      expect(find.text(six), findsOneWidget);
      expect(find.text('3 pagos, 2 vencidos'), findsOneWidget);
      final about = container
          .read(noticesProvider)
          .requireValue
          .where((n) => n.title == 'Administración');
      expect(about.single.body, '$six: \$1.920.000.');
    });

    testWidgets('si no se pudo anotar, lo dice en la hoja y no detrás', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final container = await pumpApp(
        tester,
        size: tall,
        overrides: [
          commitmentPaymentsProvider.overrideWithValue(_FailedPayments()),
        ],
      );
      container.read(routerProvider).go(Routes.payments);
      await tester.pumpAndSettle();
      await tapText(tester, 'Arriendo');
      await tapText(tester, 'Ya lo pagué');
      await tapText(tester, 'Bancolombia');
      const failed = 'No pudimos registrar el pago. Arriendo sigue por pagar.';
      expect(find.text(failed).hitTestable(), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      // La hoja sigue ahí para intentarlo otra vez, y un lector lo oye.
      expect(find.text('Ya lo pagué').hitTestable(), findsOneWidget);
      expect(
        tester.getSemantics(find.text(failed)),
        isSemantics(isLiveRegion: true, label: failed),
      );
      handle.dispose();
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

    testWidgets('la cifra por día reparte lo disponible y dice hasta cuándo', (
      tester,
    ) async {
      await pumpApp(tester, size: tall);
      expect(find.text('Por día hasta el 31 de octubre'), findsOneWidget);
      // $3.208.672 en 8 días.
      expect(find.text(r'$401.084'), findsOneWidget);
      // La otra cifra del mes no descuenta lo que vence después, y lo dice.
      expect(
        find.text(
          r'Lo que quedaría el 31 no descuenta $2.913.328 que vencen después.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('pagarle a un proveedor no cambia lo que se gasta en un día '
        'típico', (tester) async {
      final container = await pumpApp(tester, size: tall);
      expect(find.text(r'$15.766'), findsOneWidget);
      final bill = container
          .read(billsProvider)
          .requireValue
          .firstWhere((b) => b.supplier == 'Papelería El Norte');
      unawaited(
        container
            .read(businessLedgerProvider)
            .pay(bill.id, accountId: 'daviplata'),
      );
      await tester.pumpAndSettle();
      expect(
        container
            .read(billsProvider)
            .requireValue
            .any((b) => b.id == bill.id && b.paidOn != null),
        isTrue,
      );
      expect(find.text(r'$15.766'), findsOneWidget);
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
    for (final (name, scope, size) in [
      ('Todo', 'all', phone),
      ('Personal', 'personal', phone),
      ('una tableta', 'all', const Size(834, 1194)),
      ('un teléfono acostado', 'all', const Size(800, 360)),
    ]) {
      testWidgets('al llegar los datos nada salta ($name)', (tester) async {
        final later = Completer<List<Account>>();
        await pumpApp(
          tester,
          size: size,
          prefs: {'scope': scope},
          settle: false,
          overrides: [
            accountsRepositoryProvider.overrideWithValue(
              _Accounts(Stream.fromFuture(later.future)),
            ),
          ],
        );
        await tester.pump(const Duration(milliseconds: 50));
        final skeleton = find.byType(NoticesSkeleton, skipOffstage: false);
        final before = tester.getTopLeft(skeleton).dy;
        // La tierra llega a los dos bordes de la pantalla desde la carga.
        final earth = tester.widget<ColoredBox>(
          find
              .descendant(
                of: find.byType(SkySkeleton),
                matching: find.byWidgetPredicate(
                  (w) => w is Positioned && w.child is ColoredBox,
                ),
              )
              .evaluate()
              .map((e) => (e.widget as Positioned).child)
              .cast<ColoredBox>()
              .map(find.byWidget)
              .single,
        );
        final rect = tester.getRect(find.byWidget(earth));
        final page = tester.getRect(find.byType(TabPage));
        expect(rect.left, lessThanOrEqualTo(page.left));
        expect(rect.right, greaterThanOrEqualTo(page.right));

        await tester.runAsync(() async {
          later.complete(
            await MockAccountsRepository(
              now: () => testNow,
              latency: Duration.zero,
            ).watch().first,
          );
        });
        await tester.pumpAndSettle();
        final after = tester
            .getTopLeft(find.byType(PendingSection, skipOffstage: false))
            .dy;
        expect(after, closeTo(before, 4));
      });
    }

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

    testWidgets('sin cuentas también se llega a lo del negocio', (
      tester,
    ) async {
      // Una factura se registra desde el "+" sin tener cuentas.
      final none = [
        accountsRepositoryProvider.overrideWithValue(
          _Accounts(Stream.value(const [])),
        ),
      ];
      await pumpApp(tester, overrides: none);
      await tapText(tester, 'Te deben');
      expect(find.text('Estudio Alameda S.A.S.'), findsOneWidget);
      await goBack(tester);
      // En lo personal no va nada del negocio.
      await tester.tap(scopeOption('Personal'));
      await tester.pumpAndSettle();
      expect(find.text('Empieza con una cuenta'), findsOneWidget);
      expect(find.text('Te deben'), findsNothing);
    });

    testWidgets('quien apenas empieza no lee un gasto típico inventado', (
      tester,
    ) async {
      Future<void> since(int daysAgo) => pumpApp(
        tester,
        overrides: [
          transactionsProvider.overrideWith(
            (ref) => Stream.value([
              for (final ago in {0, daysAgo ~/ 2, daysAgo})
                Transaction(
                  id: 'hace-$ago',
                  title: 'Mercado',
                  amount: 70000,
                  kind: TransactionKind.expense,
                  accountId: 'nequi',
                  categoryId: Categories.groceries.id,
                  ownership: Ownership.personal,
                  date: testNow.subtract(Duration(days: ago)),
                ),
            ]),
          ),
        ],
      );
      await since(1);
      final typical = find.text('Gastas en un día típico');
      final soon = find.textContaining('Con una semana de movimientos');
      await scrollIntoView(tester, soon);
      expect(typical, findsNothing);
      expect(find.textContaining('Quedaría en tus cuentas'), findsNothing);
      expect(find.textContaining('Por día hasta el 31'), findsOneWidget);

      await since(9);
      await scrollIntoView(tester, typical);
      expect(
        find.descendant(
          of: find.widgetWithText(FactRow, 'Gastas en un día típico'),
          matching: find.text(r'$21.000'),
        ),
        findsOneWidget,
      );
      expect(soon, findsNothing);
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

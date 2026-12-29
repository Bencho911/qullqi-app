import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderContainer;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/scope/scope_provider.dart';
import 'package:inti/core/theme/app_colors.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/debts/domain/card_debts.dart';
import 'package:inti/features/debts/domain/debt_plan.dart';
import 'package:inti/features/debts/presentation/widgets/debt_chart.dart';
import 'package:inti/features/investments/data/investments_repository.dart';
import 'package:inti/features/investments/domain/investment.dart';
import 'package:inti/features/networth/domain/net_worth.dart';
import 'package:inti/features/networth/domain/net_worth_history.dart';
import 'package:inti/features/networth/presentation/widgets/step_chart.dart';

import '../../helpers/actions.dart';
import '../../helpers/pump.dart';

const _tall = Size(390, 1700);

Future<ProviderContainer> openRoute(
  WidgetTester tester,
  String route, {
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
  unawaited(container.read(routerProvider).push<void>(route));
  await tester.pumpAndSettle();
  return container;
}

class _Accounts implements AccountsRepository {
  const _Accounts(this.items);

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
  const _NoInvestments();

  @override
  Stream<List<Investment>> watch() => Stream.value(const []);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Account _card(
  String id, {
  int debt = 1000000,
  double? rate = 0.27,
  int? minimum = 100000,
  Ownership ownership = Ownership.personal,
}) => Account(
  id: id,
  institution: 'Banco $id',
  kind: AccountKind.creditCard,
  last4: '1234',
  ownership: ownership,
  balance: debt,
  status: ConnectionStatus.connected,
  lastSync: testNow,
  interestRate: rate,
  minimumPayment: minimum,
);

Override _cards(List<Account> cards) =>
    accountsRepositoryProvider.overrideWith((_) => _Accounts(cards));

/// Lo que el lector diría solo si cambiara ahora.
List<SemanticsNode> _live(WidgetTester tester) {
  final out = <SemanticsNode>[];
  void visit(SemanticsNode n) {
    if (n.getSemanticsData().flagsCollection.isLiveRegion &&
        !n.isMergedIntoParent) {
      out.add(n);
    }
    n.visitChildren((c) {
      visit(c);
      return true;
    });
  }

  visit(
    tester.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!,
  );
  return out;
}

void main() {
  final now = DateTime(2026, 10, 24, 14, 45);

  group('Patrimonio', () {
    test('es lo que tienes menos lo que debes, en la vista', () {
      final accounts = [
        Account(
          id: 'a',
          institution: 'Nequi',
          kind: AccountKind.wallet,
          last4: '1',
          ownership: Ownership.personal,
          balance: 500000,
          status: ConnectionStatus.connected,
          lastSync: now,
        ),
        _card('v', debt: 200000),
        _card('n', debt: 90000, ownership: Ownership.business),
      ];
      final w = NetWorth.of(
        accounts: accounts,
        investments: const [],
        scope: Scope.personal,
      );
      expect(w.have, 500000);
      expect(w.debt, 200000);
      expect(w.total, 300000);
      expect(w.incomplete, isFalse);
    });

    test('sin las inversiones queda marcado como incompleto', () {
      final w = NetWorth.of(
        accounts: [_card('v')],
        investments: null,
        scope: Scope.all,
      );
      expect(w.incomplete, isTrue);
    });
  });

  group('Historial de patrimonio', () {
    final history = buildDemoHistory(
      personalNow: 13753800,
      businessNow: 8870000,
      now: now,
    );

    test('termina exactamente en el valor de hoy', () {
      expect(history.personal.last.value, 13753800);
      expect(history.business.last.value, 8870000);
      expect(history.personal.last.date, DateTime(2026, 10, 24));
      expect(history.personal, hasLength(366));
    });

    test('las fechas van de la más antigua a hoy, sin saltos', () {
      for (var i = 1; i < history.personal.length; i++) {
        expect(
          history.personal[i].date.difference(history.personal[i - 1].date),
          const Duration(days: 1),
        );
      }
    });

    test('crece con el tiempo', () {
      expect(
        history.personal.first.value,
        lessThan(history.personal.last.value),
      );
      expect(changeOf(history.personal), greaterThan(0));
      expect(changeRatio(history.personal), closeTo(0.35, 0.05));
    });

    test('en Todo suma personal y negocio día a día', () {
      final all = history.forScope(Scope.all);
      expect(all.last.value, 13753800 + 8870000);
      expect(
        all[100].value,
        history.personal[100].value + history.business[100].value,
      );
      expect(history.forScope(Scope.business), same(history.business));
    });

    test('los últimos días incluyen el día de partida', () {
      expect(lastDays(history.personal, 30), hasLength(31));
      expect(lastDays(history.personal, 90).last, history.personal.last);
      expect(lastDays(history.personal, 9999), hasLength(366));
    });

    test('los escalones conservan el primer y el último día', () {
      final days = lastDays(history.personal, 90);
      final steps = stepsOf(days, 15);
      expect(steps, hasLength(16));
      expect(steps.first, days.first);
      expect(steps.last, days.last);
      expect(changeOf(steps), changeOf(days));
      // Con pocos días, un escalón por día.
      expect(stepsOf(lastDays(history.personal, 7), 15), hasLength(8));
    });

    test('dice que es un estimado mientras no haya historia guardada', () {
      expect(history.estimated, isTrue);
    });

    test('un patrimonio en cero no da porcentajes raros', () {
      final zero = buildDemoHistory(
        personalNow: 0,
        businessNow: 0,
        now: now,
        days: 10,
      );
      expect(changeRatio(zero.personal), 0);
      expect(changeOf(const []), 0);
      // Ni uno negativo: deber "un 35 % más" no dice cuánto cambió.
      final owing = buildDemoHistory(
        personalNow: -1000000,
        businessNow: 0,
        now: now,
      );
      expect(changeOf(owing.personal), isNegative);
      expect(changeRatio(owing.personal), 0);
      final crossed = [NetWorthPoint(now, 1000), NetWorthPoint(now, -500)];
      expect(changeRatio(crossed), 0);
      expect(changeRatio(crossed.reversed.toList()), 0);
    });
  });

  group('Plan de deudas', () {
    const visa = DebtInput(
      id: 'visa',
      name: 'Visa',
      balance: 1320000,
      annualRate: 0.27,
      minimum: 180000,
    );
    const nu = DebtInput(
      id: 'nu',
      name: 'Nu',
      balance: 450000,
      annualRate: 0.24,
      minimum: 45000,
    );

    test('sin interés: meses exactos y nada de intereses', () {
      const d = DebtInput(
        id: 'a',
        name: 'A',
        balance: 1000000,
        annualRate: 0,
        minimum: 100000,
      );
      final r = simulateDebtPlan(
        debts: const [d],
        monthlyPayment: 100000,
        strategy: DebtStrategy.avalanche,
      );
      expect(r.completed, isTrue);
      expect(r.months, 10);
      expect(r.totalInterest, 0);
      expect(r.totalPaid, 1000000);
    });

    test('el interés alarga el plazo', () {
      const d = DebtInput(
        id: 'a',
        name: 'A',
        balance: 1000000,
        annualRate: 0.27,
        minimum: 100000,
      );
      final r = simulateDebtPlan(
        debts: const [d],
        monthlyPayment: 100000,
        strategy: DebtStrategy.avalanche,
      );
      expect(r.months, greaterThan(10));
      expect(r.totalInterest, greaterThan(0));
      expect(r.totalPaid, 1000000 + r.totalInterest);
    });

    test(
      'avalancha paga primero la de mayor tasa; bola de nieve, la menor',
      () {
        final a = simulateDebtPlan(
          debts: const [visa, nu],
          monthlyPayment: 425000,
          strategy: DebtStrategy.avalanche,
        );
        final s = simulateDebtPlan(
          debts: const [visa, nu],
          monthlyPayment: 425000,
          strategy: DebtStrategy.snowball,
        );
        expect(a.payoffs.first.id, 'visa');
        expect(s.payoffs.first.id, 'nu');
        expect(a.completed && s.completed, isTrue);
        // La avalancha nunca paga más intereses que la bola de nieve.
        expect(a.totalInterest, lessThanOrEqualTo(s.totalInterest));
      },
    );

    test('el plan gana al mínimo en meses e intereses', () {
      final plan = simulateDebtPlan(
        debts: const [visa, nu],
        monthlyPayment: 425000,
        strategy: DebtStrategy.avalanche,
      );
      final minimum = simulateDebtPlan(
        debts: const [visa, nu],
        monthlyPayment: 225000,
        strategy: DebtStrategy.avalanche,
        redirectFreed: false,
      );
      expect(plan.months, lessThan(minimum.months));
      expect(plan.totalInterest, lessThan(minimum.totalInterest));
    });

    test('un pago menor a los mínimos se sube a los mínimos', () {
      final low = simulateDebtPlan(
        debts: const [visa, nu],
        monthlyPayment: 1,
        strategy: DebtStrategy.avalanche,
      );
      final min = simulateDebtPlan(
        debts: const [visa, nu],
        monthlyPayment: 225000,
        strategy: DebtStrategy.avalanche,
      );
      expect(low.months, min.months);
      expect(low.totalInterest, min.totalInterest);
    });

    test('si el mínimo no cubre los intereses, nunca termina', () {
      const d = DebtInput(
        id: 'a',
        name: 'A',
        balance: 10000000,
        annualRate: 0.5,
        minimum: 10000,
      );
      final r = simulateDebtPlan(
        debts: const [d],
        monthlyPayment: 10000,
        strategy: DebtStrategy.avalanche,
        redirectFreed: false,
      );
      expect(r.completed, isFalse);
      expect(r.months, debtMaxMonths);
    });

    test('la deuda baja hasta cero, mes a mes', () {
      final r = simulateDebtPlan(
        debts: const [visa, nu],
        monthlyPayment: 425000,
        strategy: DebtStrategy.avalanche,
      );
      expect(r.balances.first, 1770000);
      expect(r.balances.last, 0);
      expect(r.balances, hasLength(r.months + 1));
      for (var m = 1; m < r.balances.length; m++) {
        expect(r.balances[m], lessThan(r.balances[m - 1]));
      }
    });

    test('el costo del mínimo solo se dice si se sabe la tasa', () {
      expect(minimumOnly(_card('a'))!.totalInterest, greaterThan(0));
      expect(minimumOnly(_card('a', rate: null)), isNull);
      expect(minimumOnly(_card('a', minimum: null)), isNull);
      expect(minimumOnly(_card('a', debt: 0)), isNull);
      // En el plan sí se supone una, y queda anotado.
      final guessed = debtsOf([_card('a', rate: null)]).single;
      expect(guessed.annualRate, assumedCardRate);
      expect(guessed.rateAssumed, isTrue);
    });

    test('sin deudas no hay nada que simular', () {
      final r = simulateDebtPlan(
        debts: const [],
        monthlyPayment: 100000,
        strategy: DebtStrategy.snowball,
      );
      expect(r.months, 0);
      expect(r.completed, isTrue);
    });
  });

  group('Pantalla de patrimonio', () {
    testWidgets('valor, período y de qué está hecho', (tester) async {
      await openRoute(tester, Routes.netWorth);
      expect(find.text(r'$22.623.800'), findsOneWidget);
      // Cuánto cambió, también en proporción. Es un estimado: sin decimales.
      expect(
        find.text('Unos \$1.109.256 más que hace 3 meses, cerca del 5\u00A0%.'),
        findsOneWidget,
      );
      expect(find.textContaining('son un estimado'), findsOneWidget);
      expect(find.text(r'$24.393.800'), findsOneWidget);
      expect(find.text(r'$7.800.000'), findsOneWidget);
      expect(find.text(r'$16.593.800'), findsOneWidget);
      expect(find.text(r'$1.770.000'), findsOneWidget);
      await tapText(tester, '1 año');
      expect(find.textContaining('que hace 1 año'), findsOneWidget);
      // De otro año: la fecha lo dice.
      expect(
        find.textContaining(Dates.whole('24 de octubre de 2025')),
        findsOneWidget,
      );
    });

    testWidgets('la vista Personal usa solo lo personal', (tester) async {
      await openRoute(tester, Routes.netWorth, prefs: {'scope': 'personal'});
      // 3.200.000 + 850.000 − 1.320.000 − 450.000 + 11.473.800.
      expect(find.text(r'$13.753.800'), findsOneWidget);
    });

    testWidgets('con el dedo se lee otro día y al soltar vuelve a hoy', (
      tester,
    ) async {
      await openRoute(tester, Routes.netWorth);
      final chart = tester.getRect(find.byType(StepChart));
      final gesture = await tester.startGesture(
        Offset(chart.left + 5, chart.bottom - 20),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('El 26 de julio'), findsOneWidget);
      expect(find.text(r'$21.514.544'), findsOneWidget);
      await gesture.moveBy(const Offset(120, 0));
      await tester.pump();
      expect(find.text('El 26 de julio'), findsNothing);
      expect(find.textContaining('menos que hoy'), findsOneWidget);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(find.text(r'$22.623.800'), findsOneWidget);
      expect(find.textContaining('que hoy'), findsNothing);
    });

    testWidgets('si la pantalla se va con el dedo puesto, no falla', (
      tester,
    ) async {
      final container = await openRoute(tester, Routes.netWorth);
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(StepChart)),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.textContaining('que hoy'), findsOneWidget);
      // Como al bloquearse la app: se reemplaza todo, sin "atrás".
      container.read(routerProvider).go(Routes.accounts);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(StepChart), findsNothing);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('el lector de pantalla recorre la gráfica', (tester) async {
      final handle = tester.ensureSemantics();
      await openRoute(tester, Routes.netWorth);
      final chart = find.bySemanticsLabel('Cómo ha cambiado tu patrimonio');
      expect(tester.getSemantics(chart).value, 'Hoy: 22.623.800 pesos');
      expect(
        find.bySemanticsLabel(
          'Unos 1.109.256 pesos más que hace 3 meses, cerca del 5\u00A0%.',
        ),
        findsOne,
      );
      tester.semantics.performAction(
        find.semantics.byLabel('Cómo ha cambiado tu patrimonio'),
        SemanticsAction.decrease,
      );
      await tester.pumpAndSettle();
      expect(tester.getSemantics(chart).value, startsWith('18 de octubre: '));
      handle.dispose();
    });

    testWidgets('si debes más de lo que tienes, no hay porcentaje', (
      tester,
    ) async {
      await openRoute(
        tester,
        Routes.netWorth,
        overrides: [
          _cards([_card('uno')]),
          investmentsRepositoryProvider.overrideWith(
            (_) => const _NoInvestments(),
          ),
        ],
      );
      expect(find.text(r'−$1.000.000'), findsOneWidget);
      // "Cerca del 7 %" de una deuda no se entiende.
      expect(
        find.textContaining(
          RegExp(r'^Unos \$[\d.]+ menos que hace 3 meses\.$'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('al cambiar el período, el lector dice cuánto cambió', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await openRoute(tester, Routes.netWorth);
      List<String> spoken() => [
        for (final n in _live(tester)) n.getSemanticsData().label,
      ];
      // Al abrir no hace falta: el lector ya dice la pantalla.
      expect(spoken(), isEmpty);
      await tapText(tester, '1 año');
      expect(spoken(), [contains('que hace 1 año')]);
      // Al recorrer la gráfica habla el deslizador, y nada más.
      tester.semantics.performAction(
        find.semantics.byLabel('Cómo ha cambiado tu patrimonio'),
        SemanticsAction.decrease,
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('que hoy'), findsOneWidget);
      expect(spoken(), isEmpty);
      handle.dispose();
    });

    testWidgets('después de cambiar de vista tampoco se oye dos veces', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final container = await openRoute(tester, Routes.netWorth);
      unawaited(container.read(scopeProvider.notifier).select(Scope.personal));
      await tester.pumpAndSettle();
      // La cifra es otra: esa sí se dice.
      expect(_live(tester).map((n) => n.getSemanticsData().label), [
        'Patrimonio: 13.753.800 pesos',
      ]);
      tester.semantics.performAction(
        find.semantics.byLabel('Cómo ha cambiado tu patrimonio'),
        SemanticsAction.decrease,
      );
      await tester.pumpAndSettle();
      expect(_live(tester), isEmpty);
      handle.dispose();
    });

    testWidgets('con un teclado físico, las flechas recorren la gráfica', (
      tester,
    ) async {
      await openRoute(tester, Routes.netWorth);
      Future<void> press(LogicalKeyboardKey key) async {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
      }

      bool onChart() {
        final node = FocusManager.instance.primaryFocus?.context;
        return node?.findAncestorWidgetOfExactType<StepChart>() != null;
      }

      // Se llega con el tabulador, como a cualquier control.
      for (var i = 0; i < 20 && !onChart(); i++) {
        await press(LogicalKeyboardKey.tab);
      }
      expect(onChart(), isTrue);
      await press(LogicalKeyboardKey.arrowLeft);
      expect(find.text('El 18 de octubre'), findsOneWidget);
      await press(LogicalKeyboardKey.home);
      expect(find.text('El 26 de julio'), findsOneWidget);
      // En la punta no se va a otro control.
      await press(LogicalKeyboardKey.arrowLeft);
      expect(onChart(), isTrue);
      expect(find.text('El 26 de julio'), findsOneWidget);
      await press(LogicalKeyboardKey.arrowRight);
      expect(find.text('El 26 de julio'), findsNothing);
      // Al pasar al siguiente control, vuelve a hoy.
      await press(LogicalKeyboardKey.tab);
      expect(onChart(), isFalse);
      expect(find.text(r'$22.623.800'), findsOneWidget);
      expect(find.textContaining('que hoy'), findsNothing);
    });

    testWidgets('sin las inversiones no se hace pasar por el total', (
      tester,
    ) async {
      await openRoute(
        tester,
        Routes.netWorth,
        overrides: [
          investmentsRepositoryProvider.overrideWith(
            (_) => _BrokenInvestments(),
          ),
        ],
      );
      expect(find.text('Patrimonio incompleto'), findsOneWidget);
      expect(find.byType(StepChart), findsNothing);
      expect(find.text('Reintentar'), findsOneWidget);
    });

    testWidgets('lo que debes lleva al plan', (tester) async {
      await openRoute(tester, Routes.netWorth);
      await tapText(tester, 'En tarjetas');
      expect(find.text('Debes en tarjetas'), findsOneWidget);
    });
  });

  group('Pantalla del plan para tus tarjetas', () {
    testWidgets('la opción sin elegir se ve como una opción', (tester) async {
      await openRoute(tester, Routes.debtPlan);
      final other = find.widgetWithText(RowTile, 'La más pequeña primero');
      final ring = tester
          .widgetList<DecoratedBox>(
            find.descendant(of: other, matching: find.byType(DecoratedBox)),
          )
          .map((d) => d.decoration)
          .whereType<ShapeDecoration>()
          .map((d) => d.shape)
          .whereType<CircleBorder>()
          .where((s) => s.side.width == 2);
      final colors = Theme.of(tester.element(other)).extension<AppColors>()!;
      expect(ring, isNotEmpty);
      expect(ring.first.side.color, colors.lineStrong);
    });

    testWidgets('al cambiar de vista, el lector dice cuánto debes', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final container = await openRoute(
        tester,
        Routes.debtPlan,
        overrides: [
          _cards([
            _card('uno'),
            _card('dos', debt: 400000, ownership: Ownership.business),
          ]),
        ],
      );
      expect(_live(tester), isEmpty);
      unawaited(container.read(scopeProvider.notifier).select(Scope.business));
      await tester.pumpAndSettle();
      expect(_live(tester).map((n) => n.getSemanticsData().label), [
        'Debes en tarjetas: 400.000 pesos',
      ]);
      handle.dispose();
    });

    testWidgets('con el mínimo de este mes ya pagado, el plan no lo da por '
        'cero', (tester) async {
      await openRoute(
        tester,
        Routes.debtPlan,
        overrides: [
          _cards([_card('uno').applyDelta(100000)]),
        ],
      );
      expect(
        find.text(r'Además de los mínimos, que suman $100.000.'),
        findsOneWidget,
      );
      expect(find.textContaining('No sabemos el pago mínimo'), findsNothing);
    });

    testWidgets('el mínimo que no se sabe se supone, y se dice', (
      tester,
    ) async {
      await openRoute(
        tester,
        Routes.debtPlan,
        overrides: [
          _cards([_card('uno', minimum: null)]),
        ],
      );
      expect(
        find.textContaining(
          'No sabemos el pago mínimo de Banco uno ••\u00A01234: suponemos el '
          '5 % de lo que debes.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('dice cuándo terminas y cuánto te ahorras', (tester) async {
      final handle = tester.ensureSemantics();
      await openRoute(tester, Routes.debtPlan);
      expect(find.text(r'$1.770.000'), findsOneWidget);
      expect(
        find.text(r'Pagando $425.000 al mes terminas en 5 meses.'),
        findsOneWidget,
      );
      expect(
        find.text(
          r'Terminas en marzo de 2027 y te ahorras $78.982 en intereses.',
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(
          RegExp('Con tu plan terminas en marzo de 2027. .*octubre de 2027'),
        ),
        findsOne,
      );
      expect(
        find.bySemanticsLabel(
          'Visa terminada en 4521. Cobra 27 % al año. Terminas en febrero de '
          '2027.',
        ),
        findsOne,
      );
      // La más cara (27 %) va primero.
      expect(
        tester.getTopLeft(find.text('Visa ••\u00A04521')).dy,
        lessThan(tester.getTopLeft(find.text('Mastercard ••\u00A08812')).dy),
      );
      handle.dispose();
    });

    testWidgets('empezar por la más pequeña cambia el orden', (tester) async {
      await openRoute(tester, Routes.debtPlan);
      await tapText(tester, 'La más pequeña primero');
      expect(
        tester.getTopLeft(find.text('Mastercard ••\u00A08812')).dy,
        lessThan(tester.getTopLeft(find.text('Visa ••\u00A04521')).dy),
      );
    });

    testWidgets('pagar más acorta el plan, con botón o escribiendo', (
      tester,
    ) async {
      await openRoute(tester, Routes.debtPlan);
      await tapText(tester, r'$500.000');
      expect(find.textContaining(r'Pagando $725.000 al mes'), findsOneWidget);
      await tapText(tester, 'Otro valor');
      await writeIn(tester, '¿Cuánto más?', '1000000');
      expect(find.textContaining(r'Pagando $1.225.000 al mes'), findsOneWidget);
      // Vacío es pagar solo los mínimos: no hay de qué asustar.
      await writeIn(tester, '¿Cuánto más?', '');
      expect(find.textContaining(r'Pagando $225.000 al mes'), findsOneWidget);
    });

    testWidgets('con una sola tarjeta no pregunta por cuál empezar', (
      tester,
    ) async {
      await openRoute(
        tester,
        Routes.debtPlan,
        overrides: [
          _cards([_card('uno', rate: null)]),
        ],
      );
      expect(find.text('¿Por cuál empiezas?'), findsNothing);
      // La tasa que falta se dice.
      expect(find.textContaining('No sabemos la tasa de'), findsOneWidget);
    });

    testWidgets('si el pago no alcanza ni para los intereses, lo dice', (
      tester,
    ) async {
      await openRoute(
        tester,
        Routes.debtPlan,
        overrides: [
          _cards([_card('uno', debt: 90000000, rate: 0.5, minimum: 10000)]),
        ],
      );
      expect(find.textContaining('no terminas'), findsWidgets);
      expect(find.byType(DebtChart), findsNothing);
    });

    testWidgets('si con solo el mínimo nunca se termina, lo dice sin cifras', (
      tester,
    ) async {
      await openRoute(
        tester,
        Routes.debtPlan,
        overrides: [
          // Solo de intereses cobra más que su mínimo.
          _cards([_card('uno', debt: 5000000, rate: 0.5), _card('dos')]),
        ],
      );
      expect(find.textContaining(r'Pagando $400.000 al mes'), findsOneWidget);
      expect(
        find.textContaining('Con solo el mínimo no terminarías.'),
        findsNWidgets(DebtStrategy.values.length),
      );
      expect(find.textContaining('te ahorras'), findsNothing);
      expect(find.text('Lo que pagas en intereses'), findsNothing);
      expect(find.text('En qué orden terminas'), findsOneWidget);
    });

    testWidgets('sin deuda en Negocio ofrece ver Personal', (tester) async {
      await openRoute(tester, Routes.debtPlan, prefs: {'scope': 'business'});
      expect(find.text('No debes en tarjetas en Negocio'), findsOneWidget);
      await tapText(tester, 'Ver Personal');
      expect(find.text('Debes en tarjetas'), findsOneWidget);
    });

    testWidgets('sin deuda en ninguna parte, se dice', (tester) async {
      await openRoute(tester, Routes.debtPlan, overrides: [_cards(const [])]);
      expect(find.text('No debes nada en tarjetas'), findsOneWidget);
    });
  });

  group('Capturas y accesibilidad', () {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('patrimonio (${mode.name})', (tester) async {
        final handle = tester.ensureSemantics();
        await openRoute(tester, Routes.netWorth, mode: mode);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/net_worth_${mode.name}.png'),
        );
        await expectAccessible(tester);
        handle.dispose();
      });

      testWidgets('plan de deudas (${mode.name})', (tester) async {
        final handle = tester.ensureSemantics();
        await openRoute(tester, Routes.debtPlan, mode: mode);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/debt_plan_${mode.name}.png'),
        );
        await expectAccessible(tester);
        handle.dispose();
      });
    }

    for (final route in [Routes.netWorth, Routes.debtPlan]) {
      testWidgets('texto al 200 % no se rompe: $route', (tester) async {
        await openRoute(tester, route, textScale: 2);
        expect(tester.takeException(), isNull);
      });
    }
  });
}

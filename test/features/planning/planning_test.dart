import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart'
    show ProviderContainer, ProviderScope, Ref;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/freshness.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/business/data/business_back_office.dart';
import 'package:inti/features/business/domain/bill.dart';
import 'package:inti/features/home/domain/money_summary.dart';
import 'package:inti/features/planning/data/plans_repository.dart';
import 'package:inti/features/planning/domain/payment_plan.dart';
import 'package:inti/features/planning/domain/plans.dart';
import 'package:inti/features/planning/presentation/budget_editor_page.dart';
import 'package:inti/features/planning/presentation/widgets/budget_row.dart';
import 'package:inti/features/planning/presentation/widgets/goal_celebration.dart';
import 'package:inti/features/planning/presentation/widgets/goal_landscape.dart';
import 'package:inti/features/planning/presentation/widgets/goal_row.dart';
import 'package:inti/features/planning/presentation/widgets/payment_step_row.dart';
import 'package:inti/features/sharing/data/sharing_repositories.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

import '../../helpers/actions.dart';
import '../../helpers/pump.dart';

Finder tab(String label) => find.bySemanticsLabel(RegExp('^$label, pestaña'));

/// Abre una pantalla de Planes por su dirección, como un enlace o un aviso.
Future<ProviderContainer> open(
  WidgetTester tester,
  String route, {
  ThemeMode mode = ThemeMode.light,
  double textScale = 1,
  Size size = const Size(390, 1700),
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
  final router = container.read(routerProvider);
  if (Routes.isTab(route)) {
    router.go(route);
  } else {
    unawaited(router.push<void>(route));
  }
  await tester.pumpAndSettle();
  return container;
}

Future<void> typeAmount(WidgetTester tester, String digits) async {
  for (final d in digits.split('')) {
    await tester.tap(find.bySemanticsLabel(d).last);
    await tester.pump();
  }
}

/// Lo que se ve de la meta o del presupuesto con ese nombre.
Finder rowOf(String title) => find.ancestor(
  of: find.text(title),
  matching: find.byWidgetPredicate((w) => w is BudgetRow || w is GoalRow),
);

/// Si la cifra de la pantalla se ve como plata que falta.
bool shortFigure(WidgetTester tester) =>
    tester.widget<Figure>(find.byType(Figure)).short;

/// Repositorio de planes con datos fijos, para ver cada estado.
class FakePlans implements PlansRepository {
  FakePlans({this.budgets = const [], this.goals = const [], this.onSave});

  final List<Budget> budgets;
  final List<Goal> goals;

  /// Qué pasa al guardar (esperar, fallar).
  final Future<void> Function()? onSave;
  int saves = 0;

  @override
  Stream<List<Budget>> watchBudgets() => Stream.value(budgets);

  @override
  Stream<List<Goal>> watchGoals() => Stream.value(goals);

  @override
  Future<Goal> createGoal({
    required String name,
    required int target,
    required Ownership ownership,
    DateTime? deadline,
    String? requestId,
  }) async {
    saves++;
    await onSave?.call();
    return Goal(
      id: 'nueva',
      name: name,
      target: target,
      ownership: ownership,
      contributions: const [],
      deadline: deadline,
    );
  }

  @override
  Future<void> contribute(
    String goalId,
    int amount, {
    String? requestId,
  }) async {
    saves++;
    await onSave?.call();
  }

  @override
  Future<void> undoContribution(
    String goalId, {
    required String requestId,
  }) async => await onSave?.call();

  @override
  Future<Budget> saveBudget({
    required String categoryId,
    required int limit,
    required Ownership ownership,
    String? id,
    String? requestId,
  }) async {
    saves++;
    await onSave?.call();
    return Budget(
      id: id ?? 'nuevo',
      categoryId: categoryId,
      limit: limit,
      ownership: ownership,
    );
  }

  @override
  Future<void> deleteBudget(String id) async => await onSave?.call();

  @override
  Future<void> deleteGoal(String id) async => await onSave?.call();
}

/// Guarda siempre, pero la primera respuesta se pierde en el camino: la persona
/// no sabe si quedó y vuelve a tocar el botón.
class _LostAnswer extends MockPlansRepository {
  _LostAnswer() : super(now: () => testNow, latency: Duration.zero);

  bool _lost = false;

  Future<T> _answer<T>(Future<T> saved) async {
    final result = await saved;
    if (_lost) return result;
    _lost = true;
    throw TimeoutException('sin respuesta');
  }

  @override
  Future<Budget> saveBudget({
    required String categoryId,
    required int limit,
    required Ownership ownership,
    String? id,
    String? requestId,
  }) => _answer(
    super.saveBudget(
      categoryId: categoryId,
      limit: limit,
      ownership: ownership,
      id: id,
      requestId: requestId,
    ),
  );

  @override
  Future<Goal> createGoal({
    required String name,
    required int target,
    required Ownership ownership,
    DateTime? deadline,
    String? requestId,
  }) => _answer(
    super.createGoal(
      name: name,
      target: target,
      ownership: ownership,
      deadline: deadline,
      requestId: requestId,
    ),
  );

  @override
  Future<void> contribute(String goalId, int amount, {String? requestId}) =>
      _answer(super.contribute(goalId, amount, requestId: requestId));
}

Override _lostAnswer() => plansRepositoryProvider.overrideWith((ref) {
  final repo = _LostAnswer();
  ref.onDispose(repo.dispose);
  return repo;
});

/// Fuente que falla la primera vez y responde al reintentar.
class _FlakyBills implements BillsRepository {
  bool working = false;

  @override
  Stream<List<Bill>> watch() =>
      working ? Stream.value(const []) : Stream.error(Exception('falla'));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Falla y, cuando se le vuelve a pedir, todavía no responde.
Stream<T> Function(Ref) failsThenWaits<T>() {
  var asked = false;
  return (ref) {
    if (asked) return const Stream.empty();
    asked = true;
    return Stream.error(Exception('falla'));
  };
}

/// Trae los datos una vez y, desde la siguiente, falla.
Stream<T> Function(Ref) worksOnce<T>(Stream<T> Function() data) {
  var asked = false;
  return (ref) {
    if (asked) return Stream.error(Exception('falla'));
    asked = true;
    return data();
  };
}

/// Los datos de siempre, pero llegan cuando se abre [gate].
Stream<T> _after<T>(Completer<void> gate, Stream<T> Function() data) async* {
  await gate.future;
  yield* data();
}

class _FailingTransactions implements TransactionsRepository {
  @override
  Stream<List<Transaction>> watch() => Stream.error(Exception('falla'));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FixedAccounts implements AccountsRepository {
  _FixedAccounts(this.items);

  final List<Account> items;

  @override
  Stream<List<Account>> watch() => Stream.value(items);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Account _wallet(int balance) => Account(
  id: 'nequi',
  institution: 'Nequi',
  kind: AccountKind.wallet,
  last4: '1234',
  ownership: Ownership.personal,
  balance: balance,
  status: ConnectionStatus.manual,
  lastSync: testNow,
);

Goal _goal({
  int target = 1000000,
  List<Contribution> contributions = const [],
  DateTime? deadline,
}) => Goal(
  id: 'g',
  name: 'Moto',
  target: target,
  ownership: Ownership.personal,
  contributions: contributions,
  deadline: deadline,
);

void main() {
  final now = DateTime(2026, 10, 24, 14, 45);

  group('Cálculos', () {
    late List<Transaction> txs;
    late List<Budget> budgets;
    late List<Goal> goals;
    setUpAll(() async {
      txs = await MockTransactionsRepository(
        now: () => now,
        latency: Duration.zero,
      ).watch().first;
      final plans = MockPlansRepository(now: () => now, latency: Duration.zero);
      budgets = await plans.watchBudgets().first;
      goals = await plans.watchGoals().first;
    });

    BudgetProgress p(String id) =>
        progressOf(budgets.firstWhere((b) => b.id == id), txs, now);

    test('estado de cada presupuesto según lo gastado', () {
      expect(p('b-transporte').status, BudgetStatus.ok); // 75.000 / 150.000
      expect(p('b-mercado').status, BudgetStatus.warning); // 85.400 / 100.000
      expect(p('b-suscripciones').status, BudgetStatus.over); // 38.900 / 30.000
      expect(p('b-suscripciones').left, -8900);
    });

    test('cuánto queda por día hasta fin de mes', () {
      expect(daysLeftInMonth(now), 8); // 24 al 31 de octubre
      expect(p('b-transporte').perDay, 75000 ~/ 8);
      expect(p('b-suscripciones').perDay, 0);
      expect(daysLeftInMonth(DateTime(2027, 2, 28)), 1);
    });

    test('solo cuentan gastos del mes y del mismo ámbito', () {
      final soft = budgets.firstWhere((b) => b.id == 'b-software');
      expect(spentThisMonth(soft, txs, now), 142000);
      final nextMonth = DateTime(2026, 11, 3);
      expect(spentThisMonth(soft, txs, nextMonth), 0);
    });

    test('pide atención solo si va más rápido que el mes', () {
      const budget = Budget(
        id: 'b',
        categoryId: 'mercado',
        limit: 100,
        ownership: Ownership.personal,
      );
      BudgetProgress at(int spent, double elapsed) => BudgetProgress(
        budget: budget,
        spent: spent,
        daysLeft: 5,
        elapsed: elapsed,
      );
      expect(monthElapsed(now), closeTo(24 / 31, 0.001));
      expect(at(85, 0.5).offTrack, isTrue);
      // El 85 % con casi todo el mes corrido es ir bien.
      expect(at(85, 0.95).offTrack, isFalse);
      // Lejos del tope tampoco alarma, aunque el mes apenas empiece.
      expect(at(40, 0.1).offTrack, isFalse);
      expect(at(120, 0.99).offTrack, isTrue);
      final sorted = [at(40, 0.5), at(90, 0.5), at(130, 0.5)]..sort(byUrgency);
      expect(sorted.map((b) => b.spent), [130, 90, 40]);
    });

    test('cuánto se suele gastar, para sugerir un tope', () {
      SpendingHabit habit(String id) =>
          SpendingHabit.of(id, Ownership.personal, txs, now);
      // Tres meses seguidos de $35.000.
      expect(habit('mercado').typical, 35000);
      expect(habit('mercado').thisMonth, 85400);
      expect(habit('mercado').suggestedLimit, 40000);
      // Un solo arriendo no es costumbre: se dice lo del mes pasado.
      expect(habit('hogar').typical, isNull);
      expect(habit('hogar').lastMonth, 1200000);
      expect(habit('hogar').reference, 1200000);
      // Solo este mes.
      expect(habit('salud').reference, 63200);
      // Nada.
      expect(habit('entre-personas').reference, isNull);
      expect(habit('entre-personas').suggestedLimit, isNull);
    });

    test('no divide entre meses de los que no hay registro', () {
      final two = [
        for (final m in [8, 9])
          for (final (day, category) in [(2, 'mercado'), (5, 'salud')])
            Transaction(
              id: '$m-$day',
              title: 'Gimnasio',
              amount: 90000,
              kind: TransactionKind.expense,
              accountId: 'a',
              categoryId: category,
              ownership: Ownership.personal,
              date: DateTime(2026, m, day),
            ),
      ];
      final habit = SpendingHabit.of('salud', Ownership.personal, two, now);
      expect(habit.typical, 90000);
    });

    test('ideas: lo que más se gasta y aún no tiene tope', () {
      final ideas = budgetIdeas(
        txs: txs,
        budgets: budgets,
        scope: Scope.personal,
        now: now,
      );
      expect(ideas.map((i) => i.category.id), ['hogar', 'otros', 'salud']);
    });

    test('metas: ritmo, meses que faltan y lo que hay que separar', () {
      final e = goals.firstWhere((g) => g.id == 'g-emergencia');
      expect(e.saved, 3720000);
      expect(monthlyPace(e, now), 400000);
      expect(monthsToGoal(e, now), 6); // faltan 2.280.000
      expect(monthlyNeeded(e, now), 380000); // en 6 meses
      final c = goals.firstWhere((g) => g.id == 'g-cartagena');
      expect(monthsToGoal(c, now), 10);
      expect(monthlyNeeded(c, now), isNull); // sin fecha
    });

    test(
      'deshacer lo separado quita eso y nada más, aunque se repita',
      () async {
        final plans = MockPlansRepository(
          now: () => now,
          latency: Duration.zero,
        );
        Future<List<int>> amounts() async => (await plans.watchGoals().first)
            .firstWhere((g) => g.id == 'g-cartagena')
            .contributions
            .map((c) => c.amount)
            .toList();
        await plans.contribute('g-cartagena', 1000000, requestId: 'a');
        // Otro igual, a propósito: no se confunden.
        await plans.contribute('g-cartagena', 1000000, requestId: 'b');
        await plans.undoContribution('g-cartagena', requestId: 'a');
        await plans.undoContribution('g-cartagena', requestId: 'a');
        expect(await amounts(), [1000000, 300000, 300000]);
        // El primer intento que llega tarde no lo vuelve a poner.
        await plans.contribute('g-cartagena', 1000000, requestId: 'a');
        // Ni uno que se deshizo antes de llegar.
        await plans.undoContribution('g-cartagena', requestId: 'c');
        await plans.contribute('g-cartagena', 1000000, requestId: 'c');
        expect(await amounts(), [1000000, 300000, 300000]);
      },
    );

    test('una meta sin ritmo no promete fecha', () {
      expect(monthsToGoal(_goal(), now), isNull);
      final o = GoalOutlook.of(_goal(), now);
      expect(o.pace, GoalPace.stalled);
      expect(o.arrival, isNull);
    });

    test('hacia dónde va cada meta', () {
      final steady = [
        for (final m in [8, 9, 10])
          Contribution(amount: 100000, date: DateTime(2026, m, 5)),
      ];
      GoalPace pace({DateTime? deadline, List<Contribution>? contributions}) =>
          GoalOutlook.of(
            _goal(deadline: deadline, contributions: contributions ?? steady),
            now,
          ).pace;
      // Faltan $700.000 a $100.000 al mes: mayo de 2027.
      expect(pace(), GoalPace.open);
      expect(pace(deadline: DateTime(2027, 5)), GoalPace.onTime);
      expect(pace(deadline: DateTime(2027, 3)), GoalPace.late);
      expect(
        pace(contributions: [Contribution(amount: 1000000, date: now)]),
        GoalPace.done,
      );
      final o = GoalOutlook.of(_goal(contributions: steady), now);
      expect(o.arrival, DateTime(2027, 5));
      expect(o.monthly, 100000);
    });

    test('una fecha que ya pasó no pide un monto imposible', () {
      final g = _goal(
        deadline: DateTime(2026, 8),
        contributions: [
          for (final m in [8, 9, 10])
            Contribution(amount: 100000, date: DateTime(2026, m, 5)),
        ],
      );
      final o = GoalOutlook.of(g, now);
      expect(o.expired, isTrue);
      expect(o.needed, isNull);
      expect(
        goalNote(g, now),
        'La fecha ya pasó: a este ritmo llegas en mayo de 2027',
      );
      expect(
        goalNote(_goal(deadline: DateTime(2026, 8)), now),
        'La fecha ya pasó: separa algo y te decimos cuándo llegas',
      );
      // Si es este mes, todavía se puede.
      expect(
        goalNote(_goal(deadline: DateTime(2026, 10)), now),
        r'Separa $1.000.000 este mes para llegar',
      );
    });

    test('a más de 10 años no se inventa un mes', () {
      final slow = [Contribution(amount: 3000, date: now)];
      expect(
        goalNote(_goal(contributions: slow), now),
        'A este ritmo tardas más de 10 años',
      );
    });

    test('los pagos se agrupan por urgencia y llevan lo que queda', () {
      UpcomingPayment pay(String id, int inDays, int amount) => UpcomingPayment(
        id: id,
        title: id,
        amount: amount,
        due: DateTime(2026, 10, 24 + inDays),
        ownership: Ownership.personal,
        kind: PaymentKind.bill,
      );
      final plan = PaymentPlan.of(
        MoneySummary(
          liquid: 1000,
          committed: 600,
          netWorth: 1000,
          payments: [
            pay('vencido', -2, 100),
            pay('pronto', 7, 200),
            pay('después', 8, 300),
            pay('lejos', 45, 900),
          ],
        ),
        now,
      );
      expect(plan.overdue.map((s) => s.payment.id), ['vencido']);
      expect(plan.soon.map((s) => s.payment.id), ['pronto']);
      expect(plan.later.map((s) => s.payment.id), ['después']);
      expect(plan.beyond.map((p) => p.id), ['lejos']);
      expect(plan.soon.single.after, 700);
      // Lo que vence más allá de 30 días todavía no se resta.
      expect(plan.due, 600);
      expect(plan.left, 400);
    });

    test('lo que queda baja en el orden en que se ven los pagos', () {
      // El IVA que pasó su fecha no está vencido: va después de lo que sí.
      UpcomingPayment pay(String id, int day, int amount, PaymentKind kind) =>
          UpcomingPayment(
            id: id,
            title: id,
            amount: amount,
            due: DateTime(2026, 10, day),
            ownership: Ownership.business,
            kind: kind,
          );
      final plan = PaymentPlan.of(
        MoneySummary(
          liquid: 1000,
          committed: 600,
          netWorth: 1000,
          payments: [
            pay('iva', 12, 400, PaymentKind.tax),
            pay('hilos', 15, 200, PaymentKind.bill),
          ],
        ),
        now,
      );
      expect(
        [
          for (final s in [...plan.overdue, ...plan.soon])
            (s.payment.id, s.before, s.after),
        ],
        [('hilos', 1000, 800), ('iva', 800, 400)],
      );
      expect(plan.left, 400);
    });
  });

  group('Secciones', () {
    testWidgets('cada dirección abre la suya', (tester) async {
      final container = await open(tester, Routes.planning);
      expect(find.text('Vence de aquí al 23 de noviembre'), findsOneWidget);
      final router = container.read(routerProvider)..go(Routes.goals);
      await tester.pumpAndSettle();
      expect(find.text('Separado para tus metas'), findsOneWidget);
      router.go(Routes.budgets);
      await tester.pumpAndSettle();
      expect(find.text('Te queda hasta el 31 de octubre'), findsOneWidget);
    });

    testWidgets('elegir una cambia la dirección', (tester) async {
      final container = await open(tester, Routes.payments);
      await tapText(tester, 'Metas');
      expect(container.read(routerProvider).state.uri.toString(), Routes.goals);
    });

    testWidgets('tocar otra vez la pestaña no cambia de sección', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await open(tester, Routes.goals);
      await tester.tap(tab('Planes'));
      await tester.pumpAndSettle();
      expect(find.text('Separado para tus metas'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('otra sección empieza desde arriba', (tester) async {
      final container = await open(tester, Routes.payments, size: phone);
      final list = find.byType(CustomScrollView).hitTestable().first;
      await tester.drag(list, const Offset(0, -500));
      await tester.pumpAndSettle();
      container.read(routerProvider).go(Routes.budgets);
      await tester.pumpAndSettle();
      expect(
        find.text('Te queda hasta el 31 de octubre').hitTestable(),
        findsOneWidget,
      );
    });
  });

  group('Pagos', () {
    testWidgets('lo que vence y lo que va quedando', (tester) async {
      final handle = tester.ensureSemantics();
      await open(tester, Routes.payments);
      expect(semanticsLabel('4.591.328 pesos'), findsOneWidget);
      expect(
        find.text(r'Después te quedan $3.208.672 para gastar.'),
        findsOneWidget,
      );
      expect(find.text('Vencidos'), findsOneWidget);
      expect(find.text('Próximos 7 días'), findsOneWidget);
      expect(find.text('Después'), findsOneWidget);
      expect(
        find.bySemanticsLabel(
          'Tarjeta Visa terminada en 4521. Vence en 3 días. 1.320.000 pesos. '
          'Mínimo 180.000 pesos. Te quedan 6.300.000 pesos después de '
          'pagarlo',
        ),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('un pago lleva a donde se resuelve', (tester) async {
      final container = await open(tester, Routes.payments);
      await tapText(tester, 'Tarjeta Visa ••\u00A04521');
      expect(
        container.read(routerProvider).state.uri.toString(),
        Routes.account('visa'),
      );
    });

    testWidgets('si la plata no alcanza, dice cuánto falta y desde cuándo', (
      tester,
    ) async {
      await open(
        tester,
        Routes.payments,
        prefs: {'scope': 'personal'},
        overrides: [
          accountsRepositoryProvider.overrideWithValue(
            _FixedAccounts([_wallet(500000)]),
          ),
        ],
      );
      // Internet 89.000 y arriendo 1.200.000.
      expect(
        find.text(r'Te faltan $789.000 para pagarlo todo.'),
        findsOneWidget,
      );
      expect(find.text(r'Te quedan $411.000'), findsOneWidget);
      expect(find.text(r'Te faltan $789.000'), findsOneWidget);
      expect(find.text('Lo que falta'), findsOneWidget);
    });

    testWidgets('antes de la primera barra dice qué es cada color', (
      tester,
    ) async {
      await open(tester, Routes.payments);
      double top(Finder f) => tester.getTopLeft(f).dy;
      expect(
        top(find.text('Lo que pagas')),
        lessThan(top(find.byType(MoneyStrip).first)),
      );
      expect(find.text('Lo que te queda'), findsOneWidget);
      // Alcanza para todo: no hay nada en ese color.
      expect(find.text('Lo que falta'), findsNothing);
    });

    testWidgets('con el mínimo cubierto lo dice y deja de apremiar', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final seed = MockAccountsRepository(
        now: () => testNow,
        latency: Duration.zero,
      );
      await open(
        tester,
        Routes.payments,
        overrides: [
          accountsProvider.overrideWith(
            (ref) => seed.watch().map(
              (all) => [
                for (final a in all)
                  if (a.id == 'visa') a.copyWith(minimumPayment: 0) else a,
              ],
            ),
          ),
        ],
      );
      final visa = find.ancestor(
        of: find.text('Tarjeta Visa ••\u00A04521'),
        matching: find.byType(PaymentStepRow),
      );
      Finder inVisa(Finder f) => find.descendant(of: visa, matching: f);
      expect(
        inVisa(find.widgetWithText(Tag, 'Mínimo cubierto')),
        findsOneWidget,
      );
      expect(inVisa(find.textContaining(r'$0')), findsNothing);
      expect(
        find.bySemanticsLabel(
          RegExp(r'^Tarjeta Visa terminada en 4521\. .*Mínimo cubierto\.'),
        ),
        findsOneWidget,
      );
      final due = tester.widget<Text>(inVisa(find.text('Vence en 3 días')));
      expect(due.style!.color, tester.element(visa).colors.inkMuted);
      // La otra tarjeta sigue pidiendo su mínimo.
      expect(find.widgetWithText(Tag, r'Mínimo $45.000'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('sin cuentas invita a conectar una', (tester) async {
      await open(
        tester,
        Routes.payments,
        overrides: [
          accountsRepositoryProvider.overrideWithValue(
            _FixedAccounts(const []),
          ),
        ],
      );
      expect(find.text('Conecta una cuenta'), findsOneWidget);
      expect(find.byType(Figure), findsNothing);
      // Las fechas de impuestos salen de la cédula o el NIT, no de las cuentas.
      await tapText(tester, 'Tus fechas, el 4x1000 y lo de la renta');
      expect(find.text('Conecta una cuenta'), findsNothing);
    });

    testWidgets('si falla una fuente no muestra una cifra incompleta', (
      tester,
    ) async {
      final bills = _FlakyBills();
      await open(
        tester,
        Routes.payments,
        overrides: [billsRepositoryProvider.overrideWithValue(bills)],
      );
      expect(find.text('No pudimos cargar tus pagos'), findsOneWidget);
      expect(find.byType(Figure), findsNothing);
      bills.working = true;
      await tapText(tester, 'Reintentar');
      expect(find.byType(Figure), findsOneWidget);
    });

    testWidgets('lo que se cobra solo va aparte y se dice', (tester) async {
      final container = await open(tester, Routes.payments);
      expect(find.text('Sigue Spotify, el 28 de octubre'), findsOneWidget);
      expect(find.textContaining('todavía no los restamos'), findsOneWidget);
      await tapText(tester, 'Cobros que se repiten');
      expect(
        container.read(routerProvider).state.uri.toString(),
        Routes.recurring,
      );
    });

    testWidgets('con documento salen las próximas fechas de impuestos', (
      tester,
    ) async {
      await open(
        tester,
        Routes.payments,
        prefs: {'tax_document': '{"type":"cedula","number":"1032454242"}'},
      );
      expect(find.text('Seguridad social (PILA)'), findsOneWidget);
      expect(find.text('9 de noviembre, en 16 días'), findsOneWidget);
      expect(find.text('Impuestos'), findsOneWidget);
      expect(
        find.text('Tus fechas, el 4x1000 y lo de la renta'),
        findsOneWidget,
      );
    });

    testWidgets('sin negocio, a los impuestos se llega por su nombre', (
      tester,
    ) async {
      final container = await open(
        tester,
        Routes.payments,
        prefs: {
          'session_user': jsonEncode(
            testUser.copyWith(hasBusiness: false).toJson(),
          ),
        },
      );
      expect(find.text('Impuestos'), findsOneWidget);
      expect(
        find.text('Con tu cédula o NIT te decimos qué fechas te tocan'),
        findsOneWidget,
      );
      await tapText(tester, 'Tus fechas, el 4x1000 y lo de la renta');
      expect(container.read(routerProvider).state.uri.toString(), Routes.taxes);
      expect(find.text('4x1000 de octubre'), findsOneWidget);
    });
  });

  group('Presupuestos', () {
    testWidgets('cuánto queda, y primero los que van mal', (tester) async {
      await open(tester, Routes.budgets);
      expect(semanticsLabel('90.200 pesos'), findsOneWidget);
      expect(find.text(r'Te pasaste $8.900'), findsOneWidget);
      expect(find.text(r'Te quedan $14.600, $1.825 por día'), findsOneWidget);
      expect(
        find.text(
          'La raya corta es hoy: va el 77 % de octubre. Si la barra la pasa, '
          'vas más rápido que el mes.',
        ),
        findsOneWidget,
      );
      expect(shortFigure(tester), isFalse);
      double top(String name) => tester.getTopLeft(find.text(name)).dy;
      expect(top('Suscripciones'), lessThan(top('Mercado')));
      expect(top('Mercado'), lessThan(top('Transporte')));
    });

    testWidgets('si se pasó en total, la cifra lo muestra', (tester) async {
      await open(
        tester,
        Routes.budgets,
        overrides: [
          plansRepositoryProvider.overrideWithValue(
            FakePlans(
              budgets: const [
                Budget(
                  id: 'b',
                  categoryId: 'suscripciones',
                  limit: 30000,
                  ownership: Ownership.personal,
                ),
              ],
            ),
          ),
        ],
      );
      expect(find.text('Te pasaste en octubre'), findsOneWidget);
      expect(headline('8.900 pesos'), findsOneWidget);
      expect(shortFigure(tester), isTrue);
    });

    testWidgets('en el detalle, la cifra cambia si se pasó y el sol es hoy', (
      tester,
    ) async {
      await open(tester, Routes.budget('b-suscripciones'));
      expect(find.text('Te pasaste en Suscripciones'), findsOneWidget);
      expect(shortFigure(tester), isTrue);
      expect(
        find.text('El sol marca hoy: va el 77 % de octubre.'),
        findsOneWidget,
      );
      await goBack(tester);

      await open(tester, Routes.budget('b-mercado'));
      expect(shortFigure(tester), isFalse);
      expect(
        find.text(
          'El sol marca hoy: va el 77 % de octubre. Tú vas en el 85 % del '
          'tope, más rápido que el mes.',
        ),
        findsOneWidget,
      );
      // La raya que se ve en la barra es la del tope, no la de hoy.
      expect(find.byType(TodayLegend), findsNothing);
    });

    testWidgets('crear un presupuesto nuevo', (tester) async {
      await open(tester, Routes.budgets);
      await tapText(tester, 'Crear');
      await tapText(tester, 'Crear presupuesto');
      expect(find.text('Elige una categoría.'), findsOneWidget);
      expect(find.text('Escribe el tope del mes.'), findsOneWidget);
      await tapText(tester, 'Salud');
      await writeIn(tester, '¿Cuánto quieres gastar al mes, máximo?', '200000');
      expect(find.text('200.000'), findsOneWidget);
      // Ayuda con lo que se ha gastado ahí.
      expect(find.text(r'En octubre llevas $63.200.'), findsOneWidget);
      expect(
        find.text(
          r'Con ese tope te quedan $136.800 para lo que falta de octubre.',
        ),
        findsOneWidget,
      );
      // Lo que pasa con ese tope, dicho y escrito.
      final handle = tester.ensureSemantics();
      expect(
        find.bySemanticsLabel(
          'Con ese tope te quedan 136.800 pesos para lo que falta de octubre.',
        ),
        findsOneWidget,
      );
      handle.dispose();
      await tapText(tester, 'Crear presupuesto');
      expect(
        find.text(r'Creamos el presupuesto de Salud: $200.000 al mes'),
        findsOneWidget,
      );
      expect(rowOf('Salud'), findsOneWidget);
    });

    testWidgets('una idea abre el editor con su tope sugerido', (tester) async {
      await open(tester, Routes.budgets);
      await tapText(tester, 'Hogar');
      expect(find.text('Presupuesto nuevo'), findsWidgets);
      expect(find.text('1.200.000'), findsOneWidget);
      await tapText(tester, 'Crear presupuesto');
      expect(
        find.text(r'Creamos el presupuesto de Hogar: $1.200.000 al mes'),
        findsOneWidget,
      );
    });

    testWidgets('un enlace a una categoría que ya tiene tope no la repite', (
      tester,
    ) async {
      await open(tester, newBudgetFor('mercado', Ownership.personal));
      expect(find.text('Mercado'), findsNothing);
      await writeIn(tester, '¿Cuánto quieres gastar al mes, máximo?', '1000');
      await tapText(tester, 'Crear presupuesto');
      expect(find.text('Elige una categoría.'), findsOneWidget);
    });

    testWidgets('detalle, cambiar el tope, eliminar y deshacer', (
      tester,
    ) async {
      await open(tester, Routes.budgets);
      await tapText(tester, 'Suscripciones');
      expect(find.text('Te pasaste en Suscripciones'), findsOneWidget);
      expect(find.text('Netflix'), findsOneWidget);
      await tapText(tester, 'Cambiar el tope');
      await writeIn(tester, '¿Cuánto quieres gastar al mes, máximo?', '50000');
      await tapText(tester, 'Guardar tope');
      expect(
        find.text(r'El tope de Suscripciones ahora es $50.000 al mes'),
        findsOneWidget,
      );
      expect(find.text('Te queda en Suscripciones'), findsOneWidget);
      expect(semanticsLabel('11.100 pesos'), findsOneWidget);
      await tapNamed(tester, 'Eliminar presupuesto');
      expect(rowOf('Suscripciones'), findsNothing);
      await tapText(tester, 'Deshacer');
      expect(rowOf('Suscripciones'), findsOneWidget);
      expect(
        find.text('Devolvimos el presupuesto de Suscripciones'),
        findsOneWidget,
      );
    });

    testWidgets('si se va mientras se elimina, igual puede deshacer', (
      tester,
    ) async {
      final gate = Completer<void>();
      await open(
        tester,
        Routes.budgets,
        overrides: [
          plansRepositoryProvider.overrideWithValue(
            FakePlans(
              budgets: const [
                Budget(
                  id: 'b',
                  categoryId: 'mercado',
                  limit: 100000,
                  ownership: Ownership.personal,
                ),
              ],
              onSave: () => gate.future,
            ),
          ),
        ],
      );
      await tapText(tester, 'Mercado');
      await tapNamed(tester, 'Eliminar presupuesto');
      await goBack(tester);
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('Eliminamos el presupuesto de Mercado'), findsOneWidget);
      expect(find.text('Deshacer'), findsOneWidget);
      // Y no se llevó por delante la pestaña a la que volvió.
      expect(rowOf('Mercado'), findsOneWidget);
    });

    testWidgets('cerrar con cambios pregunta; sin cambios, no', (tester) async {
      await open(tester, Routes.editBudget('b-mercado'));
      await closeTask(tester);
      expect(find.text('Tope de Mercado'), findsNothing);

      await open(tester, Routes.budgetEditor);
      // Elegir la categoría ya es algo que se pierde.
      await tapText(tester, 'Salud');
      await closeTask(tester);
      expect(find.text('¿Descartar este presupuesto?'), findsOneWidget);
    });

    testWidgets('dos toques seguidos guardan una sola vez', (tester) async {
      final gate = Completer<void>();
      final plans = FakePlans(onSave: () => gate.future);
      await open(
        tester,
        Routes.budgetEditor,
        overrides: [plansRepositoryProvider.overrideWithValue(plans)],
      );
      await tapText(tester, 'Mercado');
      await writeIn(tester, '¿Cuánto quieres gastar al mes, máximo?', '90000');
      final button = find.text('Crear presupuesto');
      await tester.tap(button);
      await tester.tap(button, warnIfMissed: false);
      await tester.pump();
      expect(find.text('Creando…'), findsOneWidget);
      gate.complete();
      await tester.pumpAndSettle();
      expect(plans.saves, 1);
    });

    testWidgets('si no se pudo guardar, lo dice y no se pierde lo escrito', (
      tester,
    ) async {
      await open(
        tester,
        Routes.budgetEditor,
        overrides: [
          plansRepositoryProvider.overrideWithValue(
            FakePlans(onSave: () async => throw Exception('falla')),
          ),
        ],
      );
      await tapText(tester, 'Mercado');
      await writeIn(tester, '¿Cuánto quieres gastar al mes, máximo?', '90000');
      await tapText(tester, 'Crear presupuesto');
      expect(
        find.textContaining('No pudimos crear el presupuesto de Mercado'),
        findsOneWidget,
      );
      expect(find.text('90.000'), findsOneWidget);
    });

    testWidgets('lo que se suele gastar se oye en pesos', (tester) async {
      final handle = tester.ensureSemantics();
      await open(tester, Routes.budget('b-mercado'));
      expect(
        find.bySemanticsLabel('Sueles gastar unos 35.000 pesos al mes.'),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('sin presupuestos sugiere por dónde empezar', (tester) async {
      await open(
        tester,
        Routes.budgets,
        overrides: [plansRepositoryProvider.overrideWithValue(FakePlans())],
      );
      expect(find.text('Ponle un tope a lo que más gastas'), findsOneWidget);
      expect(find.text('Puedes empezar por aquí'), findsOneWidget);
      expect(find.text(r'El mes pasado gastaste $1.200.000'), findsOneWidget);
    });

    testWidgets('si fallan los movimientos, error y no "gastaste cero"', (
      tester,
    ) async {
      await open(
        tester,
        Routes.budgets,
        overrides: [
          transactionsRepositoryProvider.overrideWithValue(
            _FailingTransactions(),
          ),
        ],
      );
      expect(find.text('No pudimos cargar tus presupuestos'), findsOneWidget);
      expect(find.byType(BudgetRow), findsNothing);
    });

    testWidgets('desde aquí se llega al resumen del mes', (tester) async {
      final container = await open(tester, Routes.budgets);
      await tapText(tester, 'Resumen de octubre');
      expect(
        container.read(routerProvider).state.uri.toString(),
        Routes.summaries,
      );
    });

    testWidgets('uno que ya no existe tiene salida', (tester) async {
      await open(tester, Routes.budget('nada'));
      expect(find.text('Este presupuesto ya no existe'), findsOneWidget);
      await tapText(tester, 'Ver tus presupuestos');
      expect(find.byType(BudgetRow), findsWidgets);
    });
  });

  group('Metas', () {
    testWidgets('lista con avance y ritmo', (tester) async {
      await open(tester, Routes.goals);
      expect(find.text('Fondo de emergencia'), findsOneWidget);
      expect(
        find.text('Vas a tiempo: llegas en abril de 2027'),
        findsOneWidget,
      );
      // Lo suyo más su parte en las compartidas: lo mismo que dice el Inicio.
      expect(headline('6.720.000 pesos'), findsOneWidget);
      expect(
        find.text(
          'Sigue en tus cuentas y dentro de tu disponible para gastar. '
          r'$1.200.000 son de metas con otras personas.',
        ),
        findsOneWidget,
      );
      expect(find.text('tu parte'), findsOneWidget);
    });

    testWidgets('en Negocio no cuentan las que tiene con otras personas', (
      tester,
    ) async {
      await open(tester, Routes.goals, prefs: {'scope': 'business'});
      expect(headline('1.200.000 pesos'), findsOneWidget);
      expect(find.textContaining('son de metas con otras'), findsNothing);
      expect(find.text('tu parte'), findsNothing);
    });

    testWidgets('si las compartidas no cargan, no dice que no hay', (
      tester,
    ) async {
      await open(
        tester,
        Routes.goals,
        overrides: [
          sharedGoalsProvider.overrideWith(
            (ref) => Stream.error(Exception('falla')),
          ),
        ],
      );
      expect(headline('5.520.000 pesos'), findsOneWidget);
      expect(
        find.textContaining(
          'No cuenta tus metas compartidas: no pudimos cargarlas.',
        ),
        findsOneWidget,
      );
      expect(find.text('No pudimos cargarlas. Toca para ver'), findsOneWidget);
      expect(find.text('Ahorra con tu pareja o tus amigos'), findsNothing);
    });

    testWidgets('con solo metas compartidas también dice cuánto separó', (
      tester,
    ) async {
      await open(
        tester,
        Routes.goals,
        overrides: [plansRepositoryProvider.overrideWithValue(FakePlans())],
      );
      expect(headline('1.200.000 pesos'), findsOneWidget);
      expect(
        find.textContaining('Las que tienes son con otras personas'),
        findsOneWidget,
      );
      await tapText(tester, 'Crear');
      expect(find.text('Meta nueva'), findsWidgets);
    });

    testWidgets('avisa si se separó más de lo que hay', (tester) async {
      await open(tester, Routes.goals, prefs: {'scope': 'personal'});
      expect(find.text('Parte de lo separado ya no está'), findsOneWidget);
      // Y no afirma que toda siga en las cuentas.
      expect(find.textContaining('Sigue en tus cuentas'), findsNothing);
    });

    testWidgets('separar plata suma a la meta', (tester) async {
      final handle = tester.ensureSemantics();
      await open(tester, Routes.goals);
      await tapText(tester, 'Viaje a Cartagena');
      expect(find.text('Llevas para Viaje a Cartagena'), findsOneWidget);
      await tapText(tester, 'Separar plata');
      expect(find.textContaining('La plata no se mueve'), findsOneWidget);
      await typeAmount(tester, '100000');
      await tapText(tester, r'Separar $100.000');
      expect(
        find.text(r'Separaste $100.000 para Viaje a Cartagena'),
        findsOneWidget,
      );
      expect(semanticsLabel('700.000 pesos'), findsOneWidget);
      expect(semanticsLabel('Te faltan: 1.800.000 pesos'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('dos toques seguidos separan una sola vez', (tester) async {
      final handle = tester.ensureSemantics();
      final gate = Completer<void>();
      final plans = FakePlans(goals: [_goal()], onSave: () => gate.future);
      await open(
        tester,
        Routes.contribute('g'),
        overrides: [plansRepositoryProvider.overrideWithValue(plans)],
      );
      await typeAmount(tester, '5000');
      final button = find.text(r'Separar $5.000');
      await tester.tap(button);
      await tester.tap(button, warnIfMissed: false);
      await tester.pump();
      gate.complete();
      await tester.pumpAndSettle();
      expect(plans.saves, 1);
      handle.dispose();
    });

    testWidgets('si no se pudo separar, lo dice y conserva el monto', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final plans = FakePlans(
        goals: [_goal()],
        onSave: () => Future.error(Exception('falla')),
      );
      await open(
        tester,
        Routes.contribute('g'),
        overrides: [plansRepositoryProvider.overrideWithValue(plans)],
      );
      await typeAmount(tester, '5000');
      await tapText(tester, r'Separar $5.000');
      expect(
        find.text('No pudimos anotarlo. Lo que escribiste sigue aquí.'),
        findsOneWidget,
      );
      expect(find.text(r'Separar $5.000'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('lo que hay que separar para llegar se oye en pesos', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await open(
        tester,
        Routes.goal('g'),
        overrides: [
          plansRepositoryProvider.overrideWithValue(
            FakePlans(goals: [_goal(deadline: DateTime(2027, 2))]),
          ),
        ],
      );
      expect(
        find.text(
          r'Aún no has separado nada. Con $250.000 al mes llegas en febrero '
          'de 2027.',
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(
          'Aún no has separado nada. Con 250.000 pesos al mes llegas en '
          'febrero de 2027.',
        ),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('a una que ya se completó no le falta nada', (tester) async {
      await open(
        tester,
        Routes.contribute('g'),
        overrides: [
          plansRepositoryProvider.overrideWithValue(
            FakePlans(
              goals: [
                _goal(
                  contributions: [
                    Contribution(amount: 1000000, date: DateTime(2026, 9, 5)),
                  ],
                ),
              ],
            ),
          ),
        ],
      );
      expect(find.text('Ya la completaste.'), findsOneWidget);
      expect(find.textContaining('Te faltan'), findsNothing);
    });

    testWidgets('completarla se celebra una sola vez', (tester) async {
      final handle = tester.ensureSemantics();
      await open(tester, Routes.goal('g-cartagena'), size: phone);
      await tapText(tester, 'Separar plata');
      await tapText(tester, 'Todo lo que falta');
      await tapText(tester, r'Separar $1.900.000');
      expect(find.byType(GoalCelebration), findsOneWidget);
      expect(find.text('Completaste Viaje a Cartagena'), findsOneWidget);
      await tapText(tester, 'Ver mi meta');
      expect(find.byType(GoalCelebration), findsNothing);
      // La meta quedó completa y ya no pide separar más.
      expect(find.text('Completaste Viaje a Cartagena'), findsOneWidget);
      expect(find.text('Separar plata'), findsNothing);
      handle.dispose();
    });

    testWidgets('si un enlace la cierra, se dice allá', (tester) async {
      final container = await open(
        tester,
        Routes.goal('g-cartagena'),
        size: phone,
      );
      await tapText(tester, 'Separar plata');
      await tapText(tester, 'Todo lo que falta');
      await tapText(tester, r'Separar $1.900.000');
      expect(find.byType(GoalCelebration), findsOneWidget);
      container.read(routerProvider).go(Routes.accounts);
      await tester.pumpAndSettle();
      expect(find.byType(GoalCelebration), findsNothing);
      expect(
        find.text(r'Separaste $1.900.000 para Viaje a Cartagena'),
        findsOneWidget,
      );
      expect(find.text('Deshacer'), findsOneWidget);
    });

    testWidgets('un cero de más se puede deshacer', (tester) async {
      final handle = tester.ensureSemantics();
      final container = await open(tester, Routes.goal('g-cartagena'));
      Goal goal() => container
          .read(goalsProvider)
          .requireValue
          .firstWhere((g) => g.id == 'g-cartagena');
      final before = goal();
      await tapText(tester, 'Separar plata');
      await typeAmount(tester, '1000000');
      await tapText(tester, r'Separar $1.000.000');
      expect(headline('1.600.000 pesos'), findsOneWidget);

      await tapText(tester, 'Deshacer');
      expect(find.text('Viaje a Cartagena quedó como estaba'), findsOneWidget);
      expect(goal().contributions, before.contributions);
      expect(headline('600.000 pesos'), findsOneWidget);
      expect(semanticsLabel('Te faltan: 1.900.000 pesos'), findsOneWidget);
      expect(find.text('Lo que has separado  2'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('completarla sin querer también se deshace, y al completarla '
        'de verdad se celebra', (tester) async {
      await open(tester, Routes.goal('g-cartagena'), size: phone);
      Future<void> complete() async {
        await tapText(tester, 'Separar plata');
        await tapText(tester, 'Todo lo que falta');
        await tapText(tester, r'Separar $1.900.000');
        expect(find.byType(GoalCelebration), findsOneWidget);
      }

      await complete();
      await tapText(tester, 'Ver mi meta');
      expect(find.text('Completaste Viaje a Cartagena'), findsOneWidget);
      expect(
        find.text(r'Separaste $1.900.000 para Viaje a Cartagena'),
        findsOneWidget,
      );
      await tapText(tester, 'Deshacer');
      expect(find.text('Llevas para Viaje a Cartagena'), findsOneWidget);
      expect(headline('600.000 pesos'), findsOneWidget);
      expect(
        tester.widget<GoalScene>(find.byType(GoalScene)).level,
        600000 / 2500000,
      );
      await complete();
    });

    testWidgets('la celebración se puede saltar y vibra una sola vez', (
      tester,
    ) async {
      final haptics = <Object?>[];
      final messenger = tester.binding.defaultBinaryMessenger
        ..setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            haptics.add(call.arguments);
          }
          return null;
        });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      final before = _goal(
        contributions: [
          Contribution(amount: 900000, date: DateTime(2026, 9, 5)),
        ],
      );
      // Sin pumpApp: ese arnés siempre reduce el movimiento.
      await tester.pumpWidget(
        ProviderScope(
          overrides: [clockProvider.overrideWithValue(() => testNow)],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: GoalCelebration(
              before: before,
              after: before.withContribution(
                Contribution(amount: 100000, date: testNow),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 60));
      expect(tester.hasRunningAnimations, isTrue);
      await tester.tapAt(const Offset(200, 100));
      await tester.pump();
      await tester.pump();
      expect(tester.hasRunningAnimations, isFalse);
      expect(haptics, hasLength(1));
    });

    testWidgets('crear una meta con plazo', (tester) async {
      await open(tester, Routes.goals);
      await tapText(tester, 'Crear');
      await writeIn(tester, '¿Para qué ahorras?', 'Moto');
      await writeIn(tester, '¿Cuánto necesitas?', '1200000');
      await tapText(tester, '1 año');
      expect(
        find.text(r'Separa $100.000 al mes para llegar en octubre de 2027.'),
        findsOneWidget,
      );
      final handle = tester.ensureSemantics();
      expect(
        find.bySemanticsLabel(
          'Separa 100.000 pesos al mes para llegar en octubre de 2027.',
        ),
        findsOneWidget,
      );
      handle.dispose();
      await tapText(tester, 'Crear meta');
      expect(find.text('Creamos tu meta Moto'), findsOneWidget);
      expect(find.text('Llevas para Moto'), findsOneWidget);
    });

    testWidgets('lo que falta se dice bajo cada campo', (tester) async {
      await open(tester, Routes.newGoal);
      await tapText(tester, 'Crear meta');
      expect(
        find.text('Ponle un nombre de al menos 2 letras.'),
        findsOneWidget,
      );
      expect(find.text('Escribe cuánto necesitas.'), findsOneWidget);
    });

    testWidgets('dos toques seguidos crean una sola meta', (tester) async {
      final gate = Completer<void>();
      final plans = FakePlans(onSave: () => gate.future);
      await open(
        tester,
        Routes.newGoal,
        overrides: [plansRepositoryProvider.overrideWithValue(plans)],
      );
      await writeIn(tester, '¿Para qué ahorras?', 'Moto');
      await writeIn(tester, '¿Cuánto necesitas?', '1200000');
      final button = find.text('Crear meta');
      await tester.tap(button);
      await tester.tap(button, warnIfMissed: false);
      await tester.pump();
      gate.complete();
      await tester.pumpAndSettle();
      expect(plans.saves, 1);
    });

    testWidgets('cambiar solo el plazo también se protege', (tester) async {
      await open(tester, Routes.newGoal);
      await tapText(tester, '2 años');
      await closeTask(tester);
      expect(find.text('¿Descartar esta meta?'), findsOneWidget);
    });

    testWidgets('eliminar dice qué pasa con lo separado', (tester) async {
      await open(tester, Routes.goal('g-emergencia'));
      await tapNamed(tester, 'Eliminar meta');
      expect(
        find.textContaining(
          r'Los $3.720.000 que separaste siguen en tus cuentas.',
        ),
        findsOneWidget,
      );
      await tapText(tester, 'Eliminar Fondo de emergencia');
      expect(find.text('Eliminamos Fondo de emergencia'), findsOneWidget);
    });

    testWidgets('una que ya no existe tiene salida', (tester) async {
      await open(tester, Routes.contribute('nada'));
      expect(find.text('Esta meta ya no existe'), findsOneWidget);
      await tapText(tester, 'Ver tus metas');
      expect(find.byType(GoalRow), findsWidgets);
    });
  });

  group('Reintentar no guarda dos veces', () {
    testWidgets('separar plata para una meta', (tester) async {
      final handle = tester.ensureSemantics();
      final container = await open(
        tester,
        Routes.goal('g-cartagena'),
        overrides: [_lostAnswer()],
      );
      Goal goal() => container
          .read(goalsProvider)
          .requireValue
          .firstWhere((g) => g.id == 'g-cartagena');
      await tapText(tester, 'Separar plata');
      await typeAmount(tester, '1000000');
      await tapText(tester, r'Separar $1.000.000');
      expect(find.textContaining('No sabemos si quedó'), findsOneWidget);
      expect(goal().saved, 1600000, reason: 'sí quedó anotado');

      await tapText(tester, r'Separar $1.000.000');
      expect(
        find.text(r'Separaste $1.000.000 para Viaje a Cartagena'),
        findsOneWidget,
      );
      expect(goal().saved, 1600000, reason: 'y una sola vez');
      expect(goal().contributions, hasLength(3));
      // Con el aporte contado dos veces, la meta parecería completa.
      expect(find.byType(GoalCelebration), findsNothing);
      expect(headline('1.600.000 pesos'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('si ya había quedado completa, la celebra', (tester) async {
      final handle = tester.ensureSemantics();
      await open(
        tester,
        Routes.contribute('g-cartagena'),
        overrides: [_lostAnswer()],
      );
      await tapText(tester, 'Todo lo que falta');
      await tapText(tester, r'Separar $1.900.000');
      expect(find.byType(GoalCelebration), findsNothing);
      await tapText(tester, r'Separar $1.900.000');
      expect(find.byType(GoalCelebration), findsOneWidget);
      expect(find.textContaining(r'Separaste $2.500.000'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('otro monto es otro aporte', (tester) async {
      final handle = tester.ensureSemantics();
      final container = await open(
        tester,
        Routes.contribute('g-cartagena'),
        overrides: [_lostAnswer()],
      );
      await typeAmount(tester, '5000');
      await tapText(tester, r'Separar $5.000');
      await typeAmount(tester, '1');
      await tapText(tester, r'Separar $50.001');
      expect(
        container
            .read(goalsProvider)
            .requireValue
            .firstWhere((g) => g.id == 'g-cartagena')
            .saved,
        600000 + 5000 + 50001,
      );
      handle.dispose();
    });

    testWidgets('salir después de un intento sin respuesta no afirma que no '
        'quedó', (tester) async {
      final handle = tester.ensureSemantics();
      await open(
        tester,
        Routes.contribute('g-cartagena'),
        overrides: [_lostAnswer()],
      );
      await typeAmount(tester, '5000');
      await closeTask(tester);
      expect(
        find.text('No anotamos nada para Viaje a Cartagena.'),
        findsOneWidget,
      );
      await closeSheet(tester);
      await tapText(tester, r'Separar $5.000');
      await closeTask(tester);
      expect(
        find.text('Si alcanzó a quedar anotado, lo ves en Viaje a Cartagena.'),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('crear una meta', (tester) async {
      final container = await open(
        tester,
        Routes.newGoal,
        overrides: [_lostAnswer()],
      );
      await writeIn(tester, '¿Para qué ahorras?', 'Moto');
      await writeIn(tester, '¿Cuánto necesitas?', '1200000');
      await tapText(tester, 'Crear meta');
      expect(find.textContaining('No sabemos si quedó'), findsOneWidget);
      await tapText(tester, 'Crear meta');
      expect(find.text('Creamos tu meta Moto'), findsOneWidget);
      expect(find.text('Llevas para Moto'), findsOneWidget);
      expect(
        container
            .read(goalsProvider)
            .requireValue
            .where((g) => g.name == 'Moto'),
        hasLength(1),
      );
    });

    testWidgets('crear un presupuesto', (tester) async {
      final container = await open(
        tester,
        Routes.budgetEditor,
        overrides: [_lostAnswer()],
      );
      await tapText(tester, 'Salud');
      await writeIn(tester, '¿Cuánto quieres gastar al mes, máximo?', '60000');
      await tapText(tester, 'Crear presupuesto');
      expect(find.textContaining('No sabemos si quedó'), findsOneWidget);
      // Ya tiene tope, pero sigue siendo la que se eligió aquí.
      expect(find.text('Salud'), findsOneWidget);
      await tapText(tester, 'Crear presupuesto');
      expect(
        find.text(r'Creamos el presupuesto de Salud: $60.000 al mes'),
        findsOneWidget,
      );
      expect(
        container
            .read(budgetsProvider)
            .requireValue
            .where((b) => b.categoryId == 'salud'),
        hasLength(1),
      );
    });
  });

  group('Lo que no carga o ya no existe', () {
    final pages = <String, (String, Override Function())>{
      'Pagos': (
        Routes.payments,
        () => billsProvider.overrideWith(failsThenWaits()),
      ),
      'Presupuestos': (
        Routes.budgets,
        () => transactionsProvider.overrideWith(failsThenWaits()),
      ),
      'Metas': (
        Routes.goals,
        () => goalsProvider.overrideWith(failsThenWaits()),
      ),
      'un presupuesto': (
        Routes.budget('b-mercado'),
        () => transactionsProvider.overrideWith(failsThenWaits()),
      ),
      'cambiar un tope': (
        Routes.editBudget('b-mercado'),
        () => budgetsProvider.overrideWith(failsThenWaits()),
      ),
      'una meta': (
        Routes.goal('g-emergencia'),
        () => goalsProvider.overrideWith(failsThenWaits()),
      ),
      'separar plata': (
        Routes.contribute('g-emergencia'),
        () => goalsProvider.overrideWith(failsThenWaits()),
      ),
    };
    for (final MapEntry(key: name, value: (route, broken)) in pages.entries) {
      testWidgets('$name: el cielo llega arriba y Reintentar responde', (
        tester,
      ) async {
        await open(tester, route, overrides: [broken()]);
        expect(find.textContaining('No pudimos cargar'), findsOneWidget);
        expect(tester.widget<AppPage>(find.byType(AppPage)).sky, isTrue);
        await tester.ensureVisible(find.text('Reintentar'));
        await tester.tap(find.text('Reintentar'));
        await tester.pump();
        // Las demás fuentes sí responden; esta sigue en camino.
        await tester.pump(const Duration(milliseconds: 1));
        expect(find.text('Cargando…'), findsOneWidget);
        expect(find.textContaining('No pudimos cargar'), findsOneWidget);
      });
    }

    for (final (route, title) in [
      (Routes.budget('nada'), 'Este presupuesto ya no existe'),
      (Routes.editBudget('nada'), 'Este presupuesto ya no existe'),
      (Routes.goal('nada'), 'Esta meta ya no existe'),
      (Routes.contribute('nada'), 'Esta meta ya no existe'),
    ]) {
      testWidgets('$route: «$title», con el cielo hasta arriba', (
        tester,
      ) async {
        await open(tester, route);
        expect(find.text(title), findsOneWidget);
        expect(tester.widget<AppPage>(find.byType(AppPage)).sky, isTrue);
      });
    }

    final transactions = MockTransactionsRepository(
      now: () => testNow,
      latency: Duration.zero,
    );
    final plans = MockPlansRepository(
      now: () => testNow,
      latency: Duration.zero,
    );
    for (final (name, route, late) in [
      (
        'Pagos',
        Routes.payments,
        (Completer<void> gate) => transactionsProvider.overrideWith(
          (ref) => _after(gate, transactions.watch),
        ),
      ),
      (
        'Presupuestos',
        Routes.budgets,
        (Completer<void> gate) => transactionsProvider.overrideWith(
          (ref) => _after(gate, transactions.watch),
        ),
      ),
      (
        'un presupuesto',
        Routes.budget('b-mercado'),
        (Completer<void> gate) => transactionsProvider.overrideWith(
          (ref) => _after(gate, transactions.watch),
        ),
      ),
      (
        'una meta',
        Routes.goal('g-emergencia'),
        (Completer<void> gate) =>
            goalsProvider.overrideWith((ref) => _after(gate, plans.watchGoals)),
      ),
    ]) {
      testWidgets('$name: al llegar los datos nada salta', (tester) async {
        final gate = Completer<void>();
        await open(tester, route, size: phone, overrides: [late(gate)]);
        // Solo lo que se ve: debajo sigue montado el Inicio.
        double top(Type first) => tester.getTopLeft(find.byType(first)).dy;
        final before = top(LoadingRows);
        gate.complete();
        await tester.pumpAndSettle();
        expect(find.byType(LoadingRows), findsNothing);
        // Lo primero que va debajo del cielo.
        expect(top(FreshnessNotice), closeTo(before, 4));
      });
    }

    testWidgets('un presupuesto que no se actualizó lo dice', (tester) async {
      final seed = MockTransactionsRepository(
        now: () => testNow,
        latency: Duration.zero,
      );
      for (final (route, text) in [
        (Routes.budget('b-mercado'), 'Te queda en Mercado'),
        (Routes.editBudget('b-mercado'), 'Tope de Mercado'),
      ]) {
        final container = await open(
          tester,
          route,
          overrides: [transactionsProvider.overrideWith(worksOnce(seed.watch))],
        );
        expect(find.textContaining('No pudimos actualizar'), findsNothing);
        container.invalidate(transactionsProvider);
        await tester.pumpAndSettle();
        expect(find.text(text), findsWidgets);
        expect(
          find.text('No pudimos actualizar tus movimientos'),
          findsOneWidget,
        );
      }
    });

    testWidgets('una meta que no se actualizó lo dice', (tester) async {
      final seed = MockPlansRepository(
        now: () => testNow,
        latency: Duration.zero,
      );
      for (final (route, text) in [
        (Routes.goals, 'Fondo de emergencia'),
        (Routes.goal('g-emergencia'), 'Llevas para Fondo de emergencia'),
        (
          Routes.contribute('g-emergencia'),
          '¿Cuánto separas para Fondo de emergencia?',
        ),
      ]) {
        final container = await open(
          tester,
          route,
          overrides: [goalsProvider.overrideWith(worksOnce(seed.watchGoals))],
        );
        expect(find.textContaining('No pudimos actualizar'), findsNothing);
        container.invalidate(goalsProvider);
        await tester.pumpAndSettle();
        expect(find.text(text), findsOneWidget);
        expect(find.text('No pudimos actualizar tus metas'), findsOneWidget);
      }
    });
  });

  group('Vacío en una sola parte de la plata', () {
    final noBusiness = {
      'session_user': jsonEncode(
        testUser.copyWith(hasBusiness: false).toJson(),
      ),
    };
    FakePlans onlyBusiness() => FakePlans(
      budgets: const [
        Budget(
          id: 'b',
          categoryId: 'software',
          limit: 150000,
          ownership: Ownership.business,
        ),
      ],
      goals: const [
        Goal(
          id: 'g',
          name: 'Computador',
          target: 5000000,
          ownership: Ownership.business,
          contributions: [],
        ),
      ],
    );
    for (final (route, link) in [
      (Routes.budgets, 'Ver los de Negocio'),
      (Routes.goals, 'Ver las de Negocio'),
    ]) {
      testWidgets('$link lleva a la otra, y sin negocio no sale', (
        tester,
      ) async {
        final overrides = [
          plansRepositoryProvider.overrideWithValue(onlyBusiness()),
          sharedGoalsProvider.overrideWith((ref) => Stream.value(const [])),
        ];
        await open(
          tester,
          route,
          prefs: {'scope': 'personal'},
          overrides: overrides,
        );
        await tapText(tester, link);
        expect(find.byType(Figure), findsOneWidget);

        await open(tester, route, prefs: noBusiness, overrides: overrides);
        expect(find.byType(StateView), findsOneWidget);
        expect(find.text(link), findsNothing);
      });
    }
  });

  group('Capturas y accesibilidad', () {
    const sections = {
      'pagos': Routes.payments,
      'presupuestos': Routes.budgets,
      'metas': Routes.goals,
    };
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      for (final MapEntry(key: name, value: route) in sections.entries) {
        testWidgets('$name (${mode.name})', (tester) async {
          final handle = tester.ensureSemantics();
          await open(tester, route, mode: mode, size: const Size(390, 1500));
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile('goldens/planning_${name}_${mode.name}.png'),
          );
          await expectAccessible(tester);
          handle.dispose();
        });
      }
    }

    final pages = {
      'budget_detail': Routes.budget('b-suscripciones'),
      'budget_editor': Routes.budgetEditor,
      'goal_detail': Routes.goal('g-emergencia'),
      'goal_contribute': Routes.contribute('g-emergencia'),
    };
    for (final MapEntry(key: name, value: route) in pages.entries) {
      testWidgets(name, (tester) async {
        final handle = tester.ensureSemantics();
        await open(tester, route, size: phone);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/$name.png'),
        );
        await expectAccessible(tester);
        handle.dispose();
      });
    }

    testWidgets('meta completada', (tester) async {
      final handle = tester.ensureSemantics();
      await open(tester, Routes.contribute('g-emergencia'), size: phone);
      await tapText(tester, 'Todo lo que falta');
      await tapText(tester, r'Separar $2.280.000');
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/goal_celebration.png'),
      );
      await expectAccessible(tester);
      handle.dispose();
    });

    testWidgets('planes con texto al 200 %', (tester) async {
      await open(
        tester,
        Routes.budgets,
        textScale: 2,
        size: const Size(390, 3000),
      );
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/planning_text200.png'),
      );
    });
  });
}

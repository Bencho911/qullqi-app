import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/widgets/widgets.dart' show slowAfter;
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/commitments/data/commitments_repository.dart';
import 'package:inti/features/commitments/domain/commitment.dart';
import 'package:inti/features/home/presentation/widgets/horizon_chart.dart';
import 'package:inti/features/planning/data/plans_repository.dart';
import 'package:inti/features/planning/domain/plans.dart';
import 'package:inti/features/planning/presentation/budget_editor_page.dart';
import 'package:inti/features/sharing/data/sharing_repositories.dart';
import 'package:inti/features/taxes/data/tax_document_provider.dart';
import 'package:inti/features/taxes/domain/tax_calendar.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';

import '../pump.dart' show testNow;
import 'app_screen.dart';

/// Deja pasar lo que dura una carga normal: la pantalla dice que está tardando.
Future<void> waitTooLong(WidgetTester t) async {
  await t.pump(slowAfter);
  await t.pumpAndSettle();
}

/// Las cuentas de siempre con [total] de plata en una sola: los pagos no
/// cambian, así se ve el Inicio cuando no alcanza.
Override _withOnly(int total) => accountsAre(
  () => MockAccountsRepository(now: () => testNow, latency: Duration.zero)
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

/// Los movimientos de siempre, pero solo desde hace [days] días.
Override _since(int days) => transactionsProvider.overrideWith(
  (ref) => ref
      .watch(transactionsRepositoryProvider)
      .watch()
      .map(
        (all) => [
          for (final t in all)
            if (daysBetween(t.date, testNow) <= days) t,
        ],
      ),
);

/// Inicio y Planes.
final List<AppScreen> homeScreens = [
  const AppScreen('10-inicio-todo', Routes.home),
  AppScreen(
    '10b-inicio-falta-mucho',
    Routes.home,
    overrides: [_withOnly(120000)],
  ),
  AppScreen(
    '10c-inicio-falta-poco',
    Routes.home,
    overrides: [_withOnly(4450000)],
  ),
  AppScreen('10e-inicio-meses-vencidos', Routes.home, overrides: [_owing(6)]),
  AppScreen(
    '10d-inicio-otro-dia',
    Routes.home,
    // Un toque a mitad de la gráfica: el sol se queda ahí un momento.
    act: (t) async {
      await t.tap(find.byType(HorizonChart));
      await t.pumpAndSettle();
    },
  ),
  const AppScreen('11-inicio-personal', Routes.home, scope: 'personal'),
  const AppScreen('12-inicio-negocio', Routes.home, scope: 'business'),
  AppScreen(
    '13-inicio-vacio',
    Routes.home,
    overrides: [accountsAre(() => Stream.value(const []))],
  ),
  // Dos días de uso: todavía no hay un gasto típico que contar.
  AppScreen('13b-inicio-primeros-dias', Routes.home, overrides: [_since(1)]),
  AppScreen(
    '14-inicio-error',
    Routes.home,
    overrides: [accountsAre(() => Stream.error(Exception('sin conexión')))],
  ),
  AppScreen(
    '15-inicio-carga',
    Routes.home,
    settle: false,
    overrides: [accountsAre(() => const Stream.empty())],
  ),
  AppScreen(
    '15b-inicio-carga-lenta',
    Routes.home,
    overrides: [accountsAre(() => const Stream.empty())],
    act: waitTooLong,
  ),
  ..._planScreens,
  const AppScreen('17-planes', Routes.planning),
  const AppScreen('17b-planes-pagos', Routes.payments),
  const AppScreen('17c-planes-presupuestos', Routes.budgets),
  const AppScreen('17d-planes-metas', Routes.goals),
  AppScreen(
    '26-hoja-explicacion',
    Routes.home,
    act: (t) => tapOn(t, find.byTooltip('Cómo lo calculamos')),
  ),
  AppScreen('40-presupuesto', Routes.budget('b-mercado')),
  const AppScreen('41-presupuesto-editor', Routes.budgetEditor),
  AppScreen('42-meta', Routes.goal('g-emergencia')),
  const AppScreen('43-meta-nueva', Routes.newGoal),
  AppScreen('44-meta-aportar', Routes.contribute('g-emergencia')),
  const AppScreen('45-recurrentes', Routes.recurring),
  AppScreen(
    '97b-avisos-meses-vencidos',
    Routes.notifications,
    overrides: [_owing(6)],
  ),
];

/// Hojas, pasos y estados de Planes.
final List<AppScreen> _planScreens = [
  AppScreen(
    '17e-pagos-no-alcanza',
    Routes.payments,
    overrides: [_withOnly(2000000)],
  ),
  AppScreen(
    '17f-pagos-minimo-cubierto',
    Routes.payments,
    overrides: [_minimumPaid()],
  ),
  AppScreen(
    '17g-pago-fijo',
    Routes.payments,
    act: (t) => _tapBelow(t, find.text('Arriendo')),
  ),
  AppScreen(
    '17h-pago-fijo-con-que',
    Routes.payments,
    act: (t) async {
      await _tapBelow(t, find.text('Arriendo'));
      await tapOn(t, find.text('Ya lo pagué'));
    },
  ),
  AppScreen(
    '17v-pagos-sin-cuentas',
    Routes.payments,
    overrides: [accountsAre(() => Stream.value(const []))],
  ),
  AppScreen(
    '17p-pagos-2-meses-vencidos',
    Routes.payments,
    overrides: [_owing(2)],
  ),
  AppScreen(
    '17q-pagos-6-meses-vencidos',
    Routes.payments,
    overrides: [_owing(6)],
  ),
  AppScreen(
    '17r-pago-6-meses-vencidos',
    Routes.payments,
    overrides: [_owing(6)],
    act: _openOwed,
  ),
  AppScreen(
    '17s-pago-cual-mes',
    Routes.payments,
    overrides: [_owing(6)],
    act: (t) async {
      await _openOwed(t);
      await tapOn(t, find.text('Ya pagué uno'));
    },
  ),
  AppScreen(
    '17i-presupuestos-pasados',
    Routes.budgets,
    overrides: [
      _budgetsAre(const [
        Budget(
          id: 'b-mercado',
          categoryId: 'mercado',
          limit: 50000,
          ownership: Ownership.personal,
        ),
        Budget(
          id: 'b-suscripciones',
          categoryId: 'suscripciones',
          limit: 30000,
          ownership: Ownership.personal,
        ),
      ]),
    ],
  ),
  AppScreen(
    '17j-presupuestos-vacio',
    Routes.budgets,
    overrides: [_budgetsAre(const [])],
  ),
  AppScreen(
    '17k-metas-vacio',
    Routes.goals,
    overrides: [
      _goalsAre(const []),
      sharedGoalsProvider.overrideWith((ref) => Stream.value(const [])),
    ],
  ),
  AppScreen(
    '17l-metas-solo-compartidas',
    Routes.goals,
    overrides: [_goalsAre(const [])],
  ),
  // Lo personal no alcanza para lo separado.
  const AppScreen('17m-metas-ya-no-esta', Routes.goals, scope: 'personal'),
  AppScreen(
    '17n-pagos-impuestos',
    Routes.payments,
    overrides: [taxDocumentProvider.overrideWith(_KnownDocument.new)],
    act: (t) => _scrollTo(t, find.text('Todo lo de impuestos')),
  ),
  AppScreen(
    '17o-metas-carga-lenta',
    Routes.goals,
    overrides: [goalsProvider.overrideWith((ref) => const Stream.empty())],
    act: waitTooLong,
  ),
  AppScreen('40b-presupuesto-pasado', Routes.budget('b-suscripciones')),
  AppScreen('40c-presupuesto-ya-no-existe', Routes.budget('nada')),
  AppScreen(
    '40d-presupuesto-error',
    Routes.budget('b-mercado'),
    overrides: [
      transactionsProvider.overrideWith(
        (ref) => Stream.error(Exception('sin conexión')),
      ),
    ],
  ),
  AppScreen(
    '40e-presupuesto-carga',
    Routes.budget('b-mercado'),
    settle: false,
    overrides: [
      transactionsProvider.overrideWith((ref) => const Stream.empty()),
    ],
    act: _arrive,
  ),
  AppScreen('41b-presupuesto-tope', Routes.editBudget('b-mercado')),
  AppScreen(
    '41c-presupuesto-sugerido',
    newBudgetFor('salud', Ownership.personal),
  ),
  AppScreen(
    '42b-meta-eliminar',
    Routes.goal('g-emergencia'),
    act: (t) => tapOn(t, find.byTooltip('Eliminar meta')),
  ),
  AppScreen(
    '42c-meta-cumplida',
    Routes.goal('g-viaje'),
    overrides: [
      _goalsAre([
        _trip([
          Contribution(amount: 1500000, date: DateTime(2026, 10, 12)),
          Contribution(amount: 1000000, date: DateTime(2025, 12, 28)),
        ]),
      ]),
    ],
  ),
  AppScreen(
    '42d-meta-sin-nada',
    Routes.goal('g-viaje'),
    overrides: [
      _goalsAre([_trip(const [])]),
    ],
  ),
  AppScreen('42e-meta-ya-no-existe', Routes.goal('nada')),
  AppScreen(
    '42f-meta-carga',
    Routes.goal('g-emergencia'),
    settle: false,
    overrides: [goalsProvider.overrideWith((ref) => const Stream.empty())],
    act: _arrive,
  ),
  AppScreen(
    '43b-meta-nueva-lista',
    Routes.newGoal,
    act: (t) async {
      await t.enterText(find.byType(EditableText).first, 'Viaje a San Andrés');
      await t.enterText(find.byType(EditableText).last, '2500000');
      await t.pumpAndSettle();
    },
  ),
  AppScreen(
    '44b-meta-aportar-de-mas',
    Routes.contribute('g-emergencia'),
    act: (t) => _tapBelow(t, find.text('Todo lo que falta')),
  ),
  AppScreen(
    '44c-meta-completada',
    Routes.contribute('g-emergencia'),
    act: (t) async {
      await _tapBelow(t, find.text('Todo lo que falta'));
      await tapOn(t, find.text(r'Separar $2.280.000'));
    },
  ),
  AppScreen('44d-meta-aportar-ya-no-existe', Routes.contribute('nada')),
  // El aviso con que se puede deshacer, ya de vuelta en la meta.
  AppScreen(
    '44e-meta-separada',
    Routes.goal('g-emergencia'),
    act: (t) async {
      await tapOn(t, find.text('Separar plata'));
      await _tapBelow(t, find.text('Todo lo que falta'));
      await tapOn(t, find.text(r'Separar $2.280.000'));
      await tapOn(t, find.text('Ver mi meta'));
    },
  ),
  AppScreen(
    '45b-recurrente-historial',
    Routes.recurring,
    act: (t) => _tapBelow(t, find.text('Netflix')),
  ),
];

/// Los pagos fijos de siempre y uno que lleva [months] meses sin pagar.
Override _owing(int months) => commitmentsProvider.overrideWith(
  (ref) => MockCommitmentsRepository(now: () => testNow, latency: Duration.zero)
      .watch()
      .map(
        (all) => [
          ...all,
          Commitment(
            id: 'administracion',
            title: 'Administración del edificio',
            amount: 320000,
            due: DateTime(testNow.year, testNow.month - months + 1, 5),
            ownership: Ownership.personal,
            kind: CommitmentKind.bill,
          ),
        ],
      ),
);

/// Las cuentas de siempre, con el pago mínimo de las tarjetas ya hecho.
Override _minimumPaid() => accountsAre(
  () => MockAccountsRepository(now: () => testNow, latency: Duration.zero)
      .watch()
      .map(
        (all) => [
          for (final a in all)
            if (a.isCard) a.copyWith(minimumPayment: 0) else a,
        ],
      ),
);

Override _budgetsAre(List<Budget> budgets) =>
    budgetsProvider.overrideWith((ref) => Stream.value(budgets));

Override _goalsAre(List<Goal> goals) =>
    goalsProvider.overrideWith((ref) => Stream.value(goals));

Goal _trip(List<Contribution> contributions) => Goal(
  id: 'g-viaje',
  name: 'Viaje a San Andrés con mis papás',
  target: 2500000,
  ownership: Ownership.personal,
  contributions: contributions,
  deadline: DateTime(testNow.year + 1, 6),
);

/// Deja que termine de abrirse una pantalla que se queda cargando: su
/// animación no termina y no se puede esperar a que todo se quede quieto.
Future<void> _arrive(WidgetTester t) async {
  await t.pump();
  await t.pump(const Duration(milliseconds: 600));
}

/// Baja hasta ver [f]: en una lista larga la fila se arma al llegar.
Future<void> _scrollTo(WidgetTester t, Finder f) async {
  await t.scrollUntilVisible(
    f,
    200,
    scrollable: find
        .byWidgetPredicate(
          (w) =>
              w is Scrollable &&
              axisDirectionToAxis(w.axisDirection) == Axis.vertical,
        )
        .first,
  );
  await Scrollable.ensureVisible(t.element(f.first), alignment: 0.5);
  await t.pumpAndSettle();
}

/// Abre el pago que lleva varios meses sin pagar (ver [_owing]).
Future<void> _openOwed(WidgetTester t) =>
    _tapBelow(t, find.textContaining('meses vencidos'));

Future<void> _tapBelow(WidgetTester t, Finder f) async {
  await _scrollTo(t, f);
  await tapOn(t, f);
}

/// Alguien que ya escribió su cédula para ver sus fechas de impuestos.
class _KnownDocument extends TaxDocumentNotifier {
  @override
  TaxDocument? build() =>
      const TaxDocument(type: TaxDocumentType.cedula, number: '1032454242');
}

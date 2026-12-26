import 'package:flutter/material.dart' show BackButton;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/sharing/data/sharing_repositories.dart';

import '../../helpers/actions.dart';
import 'helpers.dart';

/// Una fuente que se puede dañar, y cómo se llama en el aviso.
typedef _Source = ({String name, Override Function(Failing feed) override});

final _Source _groups = (
  name: 'tus grupos',
  override: (feed) => groupsProvider.overrideWith(
    (ref) => feed.watch(ref.watch(groupsRepositoryProvider).watchGroups()),
  ),
);
final _Source _expenses = (
  name: 'los gastos de tus grupos',
  override: (feed) => sharedExpensesProvider.overrideWith(
    (ref) => feed.watch(ref.watch(groupsRepositoryProvider).watchExpenses()),
  ),
);
final _Source _payments = (
  name: 'los pagos de tus grupos',
  override: (feed) => settlementsProvider.overrideWith(
    (ref) => feed.watch(ref.watch(groupsRepositoryProvider).watchSettlements()),
  ),
);
final _Source _debts = (
  name: 'tus deudas con otras personas',
  override: (feed) => personDebtsProvider.overrideWith(
    (ref) => feed.watch(ref.watch(debtsRepositoryProvider).watch()),
  ),
);
final _Source _goals = (
  name: 'tus metas compartidas',
  override: (feed) => sharedGoalsProvider.overrideWith(
    (ref) => feed.watch(ref.watch(sharedGoalsRepositoryProvider).watch()),
  ),
);

/// Cada pantalla con cifras, la cifra que se ve y de dónde sale.
final _pages = <String, ({String route, String figure, List<_Source> from})>{
  'Compartir': (
    route: Routes.sharingHub,
    figure: 'En total debes',
    from: [_groups, _expenses, _payments, _debts, _goals],
  ),
  'Grupos': (
    route: Routes.groups,
    figure: 'En tus grupos debes',
    from: [_groups, _expenses, _payments],
  ),
  'Un grupo': (
    route: Routes.group('g-casa'),
    figure: 'En Casa te deben',
    from: [_groups, _expenses, _payments],
  ),
  'Deudas': (
    route: Routes.personDebts,
    figure: 'En total te deben',
    from: [_debts],
  ),
  'Metas compartidas': (
    route: Routes.sharedGoals,
    figure: 'Llevan entre todos',
    from: [_goals],
  ),
  'Una meta compartida': (
    route: Routes.sharedGoal('sg-sai'),
    figure: 'Llevan para Viaje a San Andrés',
    from: [_goals],
  ),
};

void main() {
  group('Si una actualización falla, lo que se ve sigue ahí y se avisa', () {
    for (final MapEntry(key: page, value: p) in _pages.entries) {
      for (final source in p.from) {
        testWidgets('$page: ${source.name}', (tester) async {
          final feed = Failing();
          await openRoute(tester, p.route, overrides: [source.override(feed)]);
          expect(find.text(p.figure), findsOneWidget);
          expect(find.textContaining('No pudimos'), findsNothing);

          feed.fail();
          await tester.pumpAndSettle();
          // Lo de ayer no se borra, pero tampoco se hace pasar por lo de hoy.
          expect(find.text(p.figure), findsOneWidget);
          expect(
            find.text('No pudimos actualizar ${source.name}'),
            findsOneWidget,
          );

          feed.repair();
          await tapText(tester, 'Reintentar');
          expect(find.textContaining('No pudimos'), findsNothing);
          expect(find.text(p.figure), findsOneWidget);
        });
      }
    }
  });

  group('Sin nada que mostrar, el cielo llega hasta arriba', () {
    /// Que no haya una franja blanca con título entre la barra y el paisaje.
    void expectSky(WidgetTester tester) {
      expect(tester.widget<AppPage>(find.byType(AppPage).last).sky, isTrue);
      final art = tester.getRect(find.byType(Landscape).first);
      final bar = tester.getRect(find.byType(BackButton).last);
      expect(art.top - bar.bottom, lessThan(16));
    }

    final empty = {
      'Compartir': (Routes.sharingHub, 'Cuentas claras con tu gente'),
      'Grupos': (Routes.groups, 'Comparte gastos con alguien'),
      'Deudas': (Routes.personDebts, 'Que no se te olvide nadie'),
      'Metas compartidas': (Routes.sharedGoals, 'Ahorren para algo juntos'),
    };
    for (final MapEntry(key: page, value: (route, title)) in empty.entries) {
      testWidgets('$page vacía', (tester) async {
        await openRoute(
          tester,
          route,
          overrides: [
            FixedGroups().asOverride,
            TestDebts(initial: const []).asOverride,
            FixedGoals(const []).asOverride,
          ],
        );
        expect(find.text(title), findsOneWidget);
        expectSky(tester);
      });
    }

    final gone = {
      'Un grupo': (Routes.group('otro'), 'Este grupo ya no existe'),
      'Una meta compartida': (
        Routes.sharedGoal('otra'),
        'Esta meta ya no existe',
      ),
    };
    for (final MapEntry(key: page, value: (route, title)) in gone.entries) {
      testWidgets('$page que ya no existe', (tester) async {
        await openRoute(tester, route);
        expect(find.text(title), findsOneWidget);
        // No es una falla: el sol sigue ahí.
        expect(
          tester.widget<Landscape>(find.byType(Landscape)).showSun,
          isTrue,
        );
        expectSky(tester);
      });
    }

    for (final MapEntry(key: page, value: p) in _pages.entries) {
      testWidgets('$page que no carga', (tester) async {
        final feed = Failing()..fail();
        await openRoute(
          tester,
          p.route,
          overrides: [p.from.first.override(feed)],
        );
        expect(find.textContaining('No pudimos cargar'), findsOneWidget);
        // Es el único estado sin sol.
        expect(
          tester.widget<Landscape>(find.byType(Landscape)).showSun,
          isFalse,
        );
        expectSky(tester);
        feed.repair();
        await tapText(tester, 'Reintentar');
        expect(find.text(p.figure), findsOneWidget);
      });
    }
  });
}

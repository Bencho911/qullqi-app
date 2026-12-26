import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/home/presentation/widgets/horizon_chart.dart';

import '../pump.dart' show testNow;
import 'app_screen.dart';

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

/// Inicio, Planes y Avisos.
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
  const AppScreen('17-planes', Routes.planning),
  const AppScreen('17b-planes-pagos', Routes.payments),
  const AppScreen('17c-planes-presupuestos', Routes.budgets),
  const AppScreen('17d-planes-metas', Routes.goals),
  AppScreen(
    '20-hoja-agregar',
    Routes.home,
    act: (t) => tapOn(t, find.byTooltip('Registrar o mover plata')),
  ),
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
  const AppScreen('96-avisos-ajustes', Routes.notificationSettings),
  const AppScreen('97-notificaciones', Routes.notifications),
];

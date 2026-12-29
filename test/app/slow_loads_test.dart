import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/business/data/business_back_office.dart';
import 'package:inti/features/commitments/data/commitments_repository.dart';
import 'package:inti/features/planning/data/plans_repository.dart';
import 'package:inti/features/profile/data/devices_repository.dart';
import 'package:inti/features/sales/data/sales_repositories.dart';
import 'package:inti/features/sharing/data/sharing_repositories.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';

import '../helpers/actions.dart';
import '../helpers/pump.dart';

/// No responde la primera vez; al volver a pedir, sí.
Stream<T> Function(Ref) _secondTime<T>(Stream<T> Function(Ref) data) {
  var asked = false;
  return (ref) {
    if (asked) return data(ref);
    asked = true;
    return const Stream.empty();
  };
}

/// Un repositorio que se cuelga la primera vez.
class _Devices extends MockDevicesRepository {
  _Devices() : super(latency: Duration.zero);

  bool _asked = false;

  @override
  Future<List<SignedDevice>> others() {
    if (_asked) return super.others();
    _asked = true;
    return Completer<List<SignedDevice>>().future;
  }
}

/// Cuando una fuente no responde, ninguna pantalla se queda cargando para
/// siempre: a los pocos segundos lo dice y deja volver a pedirla.
void main() {
  Override accounts() => accountsProvider.overrideWith(
    _secondTime((ref) => ref.watch(accountsRepositoryProvider).watch()),
  );
  Override transactions() => transactionsProvider.overrideWith(
    _secondTime((ref) => ref.watch(transactionsRepositoryProvider).watch()),
  );
  Override goals() => goalsProvider.overrideWith(
    _secondTime((ref) => ref.watch(plansRepositoryProvider).watchGoals()),
  );
  Override budgets() => budgetsProvider.overrideWith(
    _secondTime((ref) => ref.watch(plansRepositoryProvider).watchBudgets()),
  );

  // Dónde se ve, qué no responde y qué aparece cuando por fin llega.
  final pages = <(String, String, Override Function(), String)>[
    ('el Inicio', Routes.home, accounts, 'Disponible para gastar'),
    ('lo que hay por resolver', Routes.home, budgets, 'Reconecta Davivienda'),
    ('Avisos', Routes.notifications, budgets, 'Reconecta Davivienda'),
    (
      'Pagos',
      Routes.payments,
      () => billsProvider.overrideWith(
        _secondTime((ref) => ref.watch(billsRepositoryProvider).watch()),
      ),
      'Hoy en tus cuentas',
    ),
    ('Presupuestos', Routes.budgets, transactions, 'Por categoría'),
    ('Metas', Routes.goals, goals, 'Tus metas'),
    (
      'Metas, por las compartidas',
      Routes.goals,
      () => sharedGoalsProvider.overrideWith(
        _secondTime((ref) => ref.watch(sharedGoalsRepositoryProvider).watch()),
      ),
      'Tus metas',
    ),
    (
      'un presupuesto',
      Routes.budget('b-mercado'),
      transactions,
      'Te queda en Mercado',
    ),
    (
      'el editor de un presupuesto',
      Routes.editBudget('b-mercado'),
      budgets,
      'Tope de Mercado',
    ),
    (
      'una meta',
      Routes.goal('g-emergencia'),
      goals,
      'Llevas para Fondo de emergencia',
    ),
    (
      'separar plata',
      Routes.contribute('g-emergencia'),
      goals,
      '¿Cuánto separas para Fondo de emergencia?',
    ),
    (
      'los cobros que se repiten',
      Routes.recurring,
      () => commitmentsProvider.overrideWith(
        _secondTime((ref) => ref.watch(commitmentsRepositoryProvider).watch()),
      ),
      'Te cobran cada mes',
    ),
    (
      'los dispositivos',
      Routes.devices,
      () => devicesRepositoryProvider.overrideWithValue(_Devices()),
      'iPad',
    ),
    (
      'tu información',
      Routes.myData,
      () => quotesProvider.overrideWith(
        _secondTime((ref) => ref.watch(quotesRepositoryProvider).watch()),
      ),
      r'\d cuentas, ',
    ),
  ];
  for (final (name, route, broken, arrived) in pages) {
    testWidgets(name, (tester) async {
      final container = await pumpApp(
        tester,
        size: const Size(390, 2400),
        overrides: [broken()],
      );
      final router = container.read(routerProvider);
      if (Routes.isTab(route)) {
        router.go(route);
      } else {
        unawaited(router.push<void>(route));
      }
      await tester.pumpAndSettle();
      final retry = find.text('Reintentar').hitTestable();
      expect(retry, findsNothing);
      await tester.pump(slowAfter);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Está tardando más de lo normal').hitTestable(),
        findsOneWidget,
      );
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(retry, findsNothing);
      expect(find.textContaining(RegExp(arrived)).hitTestable(), findsWidgets);
    });
  }

  testWidgets('las metas compartidas, donde no hacen falta para la cifra', (
    tester,
  ) async {
    final container = await pumpApp(
      tester,
      size: const Size(390, 2400),
      prefs: {'scope': 'business'},
      overrides: [
        sharedGoalsProvider.overrideWith((ref) => const Stream.empty()),
      ],
    );
    container.read(routerProvider).go(Routes.goals);
    await tester.pumpAndSettle();
    expect(find.text('Cargando…'), findsOneWidget);
    await tester.pump(slowAfter);
    await tester.pumpAndSettle();
    expect(find.text('Cargando…'), findsNothing);
    await tapText(tester, 'Está tardando más de lo normal. Toca para ver');
    expect(
      container.read(routerProvider).state.uri.toString(),
      Routes.sharedGoals,
    );
  });
}

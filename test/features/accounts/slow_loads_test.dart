import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/investments/data/investments_repository.dart';
import 'package:inti/features/planning/data/plans_repository.dart';
import 'package:inti/features/sharing/data/sharing_repositories.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';

import '../../helpers/actions.dart';
import '../../helpers/pump.dart';

/// Una fuente que no responde, y cuántas veces se le ha preguntado.
class _Silent {
  int asked = 0;

  Stream<T> watch<T>() {
    asked++;
    return StreamController<T>().stream;
  }
}

/// Cuando algo no responde, la pantalla dice que tarda y deja reintentar: nadie
/// se queda mirando bloques grises sin saber qué pasa.
void main() {
  late _Silent silent;
  setUp(() => silent = _Silent());

  Override accounts() => accountsProvider.overrideWith((_) => silent.watch());
  Override investments() =>
      investmentsProvider.overrideWith((_) => silent.watch());
  Override movements() =>
      transactionsProvider.overrideWith((_) => silent.watch());
  Override goals() => goalsProvider.overrideWith((_) => silent.watch());
  Override groups() => groupsProvider.overrideWith((_) => silent.watch());
  Override debts() => personDebtsProvider.overrideWith((_) => silent.watch());
  Override together() =>
      sharedGoalsProvider.overrideWith((_) => silent.watch());

  /// Abre [route] encima de Cuentas y espera lo que tarda en decirlo.
  Future<void> open(WidgetTester tester, String route, Override source) async {
    final container = await pumpApp(
      tester,
      size: const Size(390, 1900),
      overrides: [source],
      settle: false,
    );
    final router = container.read(routerProvider);
    Routes.isTab(route) ? router.go(route) : unawaited(router.push(route));
    // El esqueleto no se detiene: no hay nada que esperar a que se asiente.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('Está tardando'), findsNothing, reason: route);
    await tester.pump(slowAfter);
  }

  final cases = <(String, String, Override Function())>[
    ('Cuentas', Routes.accounts, accounts),
    ('Cuentas, por las inversiones', Routes.accounts, investments),
    ('una cuenta', Routes.account('nequi'), accounts),
    ('los movimientos de una cuenta', Routes.account('nequi'), movements),
    ('reconectar', Routes.reconnect('davivienda'), accounts),
    ('el patrimonio', Routes.netWorth, investments),
    ('el plan de tarjetas', Routes.debtPlan, accounts),
    ('Inversiones', Routes.investments, investments),
    ('una inversión', Routes.investment('cripto-bitcoin'), investments),
    (
      'actualizar el valor',
      Routes.updateInvestment('cripto-bitcoin'),
      investments,
    ),
    ('el simulador', Routes.simulatorForGoal('g-emergencia'), goals),
    ('Con otras personas', Routes.sharingHub, groups),
    ('Grupos', Routes.groups, groups),
    ('un grupo', Routes.group('g-casa'), groups),
    ('un gasto de grupo', Routes.addSharedExpense('g-casa'), groups),
    ('Deudas', Routes.personDebts, debts),
    ('Metas compartidas', Routes.sharedGoals, together),
    ('una meta compartida', Routes.sharedGoal('sg-sai'), together),
  ];
  for (final (name, route, source) in cases) {
    testWidgets('$name: si tarda, deja reintentar', (tester) async {
      await open(tester, route, source());
      expect(find.textContaining('Está tardando'), findsOneWidget);
      final before = silent.asked;
      await tester.ensureVisible(find.text('Reintentar'));
      await tester.tap(find.text('Reintentar'));
      await tester.pump(const Duration(seconds: 1));
      expect(silent.asked, greaterThan(before));
    });
  }

  const slow = 'Está tardando más de lo normal. Toca para reintentar';

  testWidgets('las metas del centro no se quedan en «Cargando…»', (
    tester,
  ) async {
    await open(tester, Routes.sharingHub, together());
    expect(find.text('Cargando…'), findsNothing);
    expect(find.text(slow), findsOneWidget);
    final before = silent.asked;
    await tester.tap(find.text('Metas compartidas'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(silent.asked, greaterThan(before));
    // Y lleva a donde se ven.
    expect(find.byType(LoadingRows), findsOneWidget);
  });

  testWidgets('en Cuentas, lo de otras personas tampoco', (tester) async {
    await open(tester, Routes.accounts, debts());
    expect(find.text('Cargando cómo van las cuentas…'), findsNothing);
    expect(find.text(slow), findsOneWidget);
    final before = silent.asked;
    await tapText(tester, 'Grupos, deudas y metas');
    await tester.pump(const Duration(seconds: 1));
    expect(silent.asked, greaterThan(before));
    expect(find.byType(LoadingRows), findsOneWidget);
  });

  testWidgets('lo que tarda y al fin llega deja de decirlo', (tester) async {
    final late = StreamController<List<Never>>();
    addTearDown(late.close);
    await open(
      tester,
      Routes.sharingHub,
      sharedGoalsProvider.overrideWith((_) => late.stream),
    );
    expect(find.text(slow), findsOneWidget);
    late.add(const []);
    await tester.pumpAndSettle();
    expect(find.text(slow), findsNothing);
    expect(find.text('Ahorrar entre varias personas'), findsOneWidget);
  });
}

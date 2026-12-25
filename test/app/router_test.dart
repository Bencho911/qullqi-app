import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:inti/app/not_found_page.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/app/shortcuts.dart';
import 'package:inti/features/home/domain/home_data.dart';

import '../helpers/actions.dart';
import '../helpers/pump.dart';

final Finder _onHome = find.text('Disponible para gastar');

Iterable<GoRoute> _all(List<RouteBase> routes) sync* {
  for (final r in routes) {
    if (r is GoRoute) yield r;
    yield* _all(r.routes);
  }
}

void main() {
  testWidgets('cada ruta dice qué página usa', (tester) async {
    // Con `builder:` go_router la abriría sin transición ni gesto de volver.
    final container = await pumpApp(tester);
    final routes = _all(container.read(routerProvider).configuration.routes);
    expect(routes.length, greaterThan(60));
    for (final r in routes) {
      expect(r.pageBuilder, isNotNull, reason: r.path);
      expect(r.builder, isNull, reason: r.path);
    }
  });

  testWidgets('en iPhone se vuelve deslizando desde el borde', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      final container = await pumpApp(tester);
      unawaited(container.read(routerProvider).push<void>(Routes.profile));
      await tester.pumpAndSettle();
      expect(_onHome, findsNothing);
      await tester.dragFrom(const Offset(4, 400), const Offset(340, 0));
      await tester.pumpAndSettle();
      expect(_onHome, findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('un atajo queda encima del Inicio', (tester) async {
    final container = await pumpApp(tester);
    container.read(routerProvider).go('/atajo/${AppShortcuts.addExpense}');
    await tester.pumpAndSettle();
    expect(_onHome, findsNothing);
    await closeTask(tester);
    expect(_onHome, findsOneWidget);
  });

  testWidgets('un enlace roto explica y ofrece volver', (tester) async {
    final container = await pumpApp(tester);
    container.read(routerProvider).go('/esto-no-existe');
    await tester.pumpAndSettle();
    expect(find.byType(NotFoundPage), findsOneWidget);
    await tapText(tester, 'Ir al inicio');
    expect(_onHome, findsOneWidget);
  });

  testWidgets('abrir lo que ya se está viendo no lo repite', (tester) async {
    final container = await pumpApp(tester);
    final router = container.read(routerProvider);
    openFromOutside(router, Routes.notifications);
    await tester.pumpAndSettle();
    openFromOutside(router, Routes.notifications);
    await tester.pumpAndSettle();
    await goBack(tester);
    expect(_onHome, findsOneWidget);
  });

  testWidgets('al volver otro día las cuentas usan la fecha nueva', (
    tester,
  ) async {
    var today = testNow;
    final container = await pumpApp(tester, clock: () => today);
    expect(container.read(homeDataProvider).requireValue.now, testNow);
    today = testNow.add(const Duration(days: 2));
    for (final s in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await tester.pumpAndSettle();
    expect(container.read(homeDataProvider).requireValue.now, today);
  });
}

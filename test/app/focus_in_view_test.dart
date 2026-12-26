import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/app/shell/bottom_bar.dart';
import 'package:inti/core/widgets/widgets.dart';

import '../helpers/pump.dart';

/// Con un teclado físico el foco siempre se ve, aunque antes se haya bajado con
/// el dedo.
void main() {
  group('Tocar un texto no deja sin efecto el teclado', () {
    Future<FocusNode?> tab(WidgetTester tester) async {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      return FocusManager.instance.primaryFocus;
    }

    testWidgets('el tabulador sigue moviéndose', (tester) async {
      final container = await pumpApp(tester);
      unawaited(
        container.read(routerProvider).push<void>(Routes.invoice('f-42')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Concepto'));
      await tester.pumpAndSettle();
      final first = await tab(tester);
      final second = await tab(tester);
      expect(first, isNot(isA<FocusScopeNode>()));
      expect(second, isNot(isA<FocusScopeNode>()));
      expect(second, isNot(first));
    });

    testWidgets('las cifras siguen entrando al monto', (tester) async {
      final container = await pumpApp(tester);
      unawaited(container.read(routerProvider).push<void>(Routes.addExpense));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.digit5);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Categoría'));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.digit7);
      await tester.pumpAndSettle();
      expect(find.text(r'$57'), findsOneWidget);
    });

    testWidgets('el teclado del teléfono sí se guarda', (tester) async {
      final container = await pumpApp(tester);
      unawaited(
        container.read(routerProvider).push<void>(Routes.manualAccount),
      );
      await tester.pumpAndSettle();
      await tester.showKeyboard(find.byType(TextField).first);
      expect(tester.testTextInput.isVisible, isTrue);
      await tester.tap(find.text('¿Qué tipo de cuenta es?'));
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isFalse);
    });
  });

  testWidgets('un interruptor es una sola parada', (tester) async {
    final container = await pumpApp(tester);
    unawaited(
      container.read(routerProvider).push<void>(Routes.notificationSettings),
    );
    await tester.pumpAndSettle();
    final stops = <SwitchTile, int>{};
    for (var i = 0; i < 20; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      final tile = FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<SwitchTile>();
      if (tile == null) continue;
      if (stops.containsKey(tile) && stops.keys.last != tile) break;
      stops[tile] = (stops[tile] ?? 0) + 1;
    }
    expect(stops, isNotEmpty);
    expect(stops.values.toSet(), {1});
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    for (final (name, route) in [
      ('Inicio', Routes.home),
      ('Pagos', Routes.payments),
      ('Cuentas', Routes.accounts),
      ('Perfil', Routes.profile),
      ('Avisos', Routes.notificationSettings),
    ]) {
      testWidgets('$name en ${platform.name}: el tabulador no lleva el foco '
          'fuera de la vista', (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        try {
          final container = await pumpApp(tester);
          final router = container.read(routerProvider);
          if (Routes.isTab(route)) {
            router.go(route);
          } else {
            unawaited(router.push<void>(route));
          }
          await tester.pumpAndSettle();
          final list = find.byType(CustomScrollView).hitTestable().last;
          for (var i = 0; i < 2; i++) {
            await tester.drag(list, const Offset(0, -420));
            await tester.pumpAndSettle();
          }
          final bar = find.byType(AppBottomBar).hitTestable();
          final floor = bar.evaluate().isEmpty
              ? phone.height
              : tester.getRect(bar.first).top;
          for (var i = 1; i <= 14; i++) {
            await tester.sendKeyEvent(LogicalKeyboardKey.tab);
            await tester.pumpAndSettle();
            final focus = FocusManager.instance.primaryFocus!;
            final inBar =
                focus.context!.findAncestorWidgetOfExactType<AppBottomBar>() !=
                null;
            final rect = focus.rect;
            final seen =
                rect.bottom.clamp(0, inBar ? phone.height : floor) -
                rect.top.clamp(0, inBar ? phone.height : floor);
            expect(
              seen / rect.height,
              greaterThan(0.9),
              reason: 'Tab $i quedó en $rect, y la barra empieza en $floor',
            );
          }
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });
    }
  }
}

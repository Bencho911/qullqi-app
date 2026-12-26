import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/app/shell/bottom_bar.dart';

import '../helpers/pump.dart';

/// Con un teclado físico el foco siempre se ve, aunque antes se haya bajado con
/// el dedo.
void main() {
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

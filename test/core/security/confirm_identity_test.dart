import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/security/confirm_identity.dart';
import 'package:inti/core/security/identity.dart';

import '../../helpers/pump.dart';

void main() {
  testWidgets('cerrar justo cuando termina de revisar no cierra la de abajo', (
    tester,
  ) async {
    Future<void> frames(int ms) async {
      for (var t = 0; t < ms; t += 20) {
        await tester.pump(const Duration(milliseconds: 20));
      }
    }

    for (final wait in [120, 160, 180, 200, 240]) {
      final container = await pumpApp(
        tester,
        animations: true,
        identity: MockIdentityVerifier(
          latency: const Duration(milliseconds: 400),
        ),
      );
      final router = container.read(routerProvider);
      unawaited(router.push<void>(Routes.investments));
      await tester.pumpAndSettle();
      bool? answer;
      unawaited(
        confirmIdentity(
          tester.element(find.byType(Scaffold).last),
          reason: 'Para probar',
        ).then((v) => answer = v),
      );
      await frames(900);
      for (final d in MockIdentityVerifier.demoPin.split('')) {
        await tester.tap(find.bySemanticsLabel(d).last);
        await tester.pump();
      }
      await frames(wait);
      final close = find.byTooltip('Cerrar').hitTestable();
      if (close.evaluate().isNotEmpty) {
        await tester.tap(close.last, warnIfMissed: false);
      }
      await frames(1200);
      expect(answer, isNotNull);
      expect(
        router.state.uri.path,
        Routes.investments,
        reason: 'al cerrar a los $wait ms',
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 30));
    }
  });
}

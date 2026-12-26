import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderContainer;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/security/confirm_identity.dart';
import 'package:inti/core/security/identity.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/auth/presentation/lock_page.dart';

import '../../helpers/actions.dart';
import '../../helpers/pump.dart';

/// Lo que la app le dice al teléfono, mientras dure la prueba.
class Heard {
  Heard(WidgetTester tester) {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        switch (call.method) {
          case 'SystemNavigator.setFrameworkHandlesBack':
            handlesBack = call.arguments as bool;
          case 'SystemNavigator.pop':
            exits++;
          case 'HapticFeedback.vibrate':
            vibrations++;
        }
        return null;
      },
    );
  }

  /// Si el gesto de volver de Android le llega a la app o saca de ella.
  bool? handlesBack;
  int exits = 0;
  int vibrations = 0;
}

/// Un lector que no reconoce a quien lo toca.
class Unrecognized extends MockIdentityVerifier {
  Unrecognized() : super(latency: Duration.zero);

  @override
  Future<BiometricResult> verifyBiometrics(String reason) async =>
      BiometricResult.notRecognized;
}

Future<void> typePin(WidgetTester tester, String pin) async {
  for (final d in pin.split('')) {
    await tester.tap(
      find.descendant(of: find.byType(NumberPad), matching: find.text(d)).last,
    );
    await tester.pump();
  }
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pumpAndSettle();
}

void main() {
  group('Volver con la app bloqueada', () {
    // Con las animaciones de verdad: es como el teléfono decide a quién le toca
    // el gesto.
    for (final (sheet, open) in [
      ('¿Cerrar sesión?', 'Cerrar sesión'),
      ('¿Olvidaste tu PIN?', 'Olvidé mi PIN'),
    ]) {
      testWidgets('con "$sheet" abierta no recorre lo que está tapado', (
        tester,
      ) async {
        final phone = Heard(tester);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        final container = await pumpApp(tester, animations: true);
        final router = container.read(routerProvider);
        for (final route in [Routes.profile, Routes.devices]) {
          unawaited(router.push<void>(route));
          await tester.pumpAndSettle();
        }
        expect(phone.handlesBack, isTrue);

        container.read(sessionProvider.notifier).lock();
        await tester.pumpAndSettle();
        expect(phone.handlesBack, isFalse);
        if (open == 'Olvidé mi PIN') await typePin(tester, '000000');
        await tester.tap(find.text(open));
        await tester.pumpAndSettle();
        expect(find.text(sheet), findsOneWidget);
        // El sistema no le entrega el gesto a la app: sale, igual que sin hoja.
        expect(phone.handlesBack, isFalse);

        // Y el botón de atrás cierra la hoja, no las pantallas de abajo.
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text(sheet), findsNothing);
        expect(find.byType(LockPage), findsOneWidget);
        expect(router.state.uri.toString(), Routes.devices);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(phone.exits, 1);
        expect(router.state.uri.toString(), Routes.devices);

        // Al desbloquear, volver sigue donde iba.
        await typePin(tester, '123456');
        expect(phone.handlesBack, isTrue);
        expect(router.state.uri.toString(), Routes.devices);
      });
    }
  });

  group('Acostado', () {
    /// Las once teclas, enteras dentro de la pantalla.
    void expectWholePad(WidgetTester tester, Size size) {
      final pad = find.byType(NumberPad);
      for (final key in [for (var d = 0; d < 10; d++) '$d', 'borrar']) {
        final f = key == 'borrar'
            ? find.descendant(of: pad, matching: find.byType(Icon))
            : find.descendant(of: pad, matching: find.text(key));
        final box = tester.getRect(f);
        // Lo que se toca mide 48 de alto, con la cifra en el centro.
        final touch = Rect.fromCenter(
          center: box.center,
          width: box.width,
          height: 48,
        );
        expect(touch.top, greaterThanOrEqualTo(0), reason: '$size $key');
        expect(
          touch.bottom,
          lessThanOrEqualTo(size.height),
          reason: '$size: la tecla $key no se ve entera',
        );
        expect(f.hitTestable(), findsOneWidget, reason: '$size $key');
      }
    }

    /// Con sus áreas seguras: la cámara a un lado y los gestos abajo.
    Future<ProviderContainer> lying(
      WidgetTester tester,
      Size size, {
      bool lock = false,
    }) async {
      final ios = size.width == 667;
      debugDefaultTargetPlatformOverride = ios
          ? TargetPlatform.iOS
          : TargetPlatform.android;
      // El de 667 trae botón de inicio: no reserva nada.
      final insets = ios
          ? FakeViewPadding.zero
          : const FakeViewPadding(left: 72, bottom: 48);
      tester.view
        ..viewPadding = insets
        ..padding = insets;
      return await pumpApp(
        tester,
        size: size,
        lockOnStart: lock,
        // Con todo lo que puede llevar encima del teclado.
        identity: lock ? Unrecognized() : null,
        prefs: {'biometrics_enabled': true, 'pin_failed': 1},
      );
    }

    for (final size in const [Size(800, 360), Size(667, 375), Size(844, 390)]) {
      testWidgets('la hoja de confirmar muestra las once teclas ($size)', (
        tester,
      ) async {
        try {
          await lying(tester, size);
          unawaited(
            confirmIdentity(
              rootNavigatorKey.currentContext!,
              reason:
                  r'Para mover $300.000 de Bancolombia a la Cooperativa '
                  'Financiera de Antioquia.',
            ),
          );
          await tester.pumpAndSettle();
          expectWholePad(tester, size);
          // Lo que se lee va a la izquierda del teclado.
          final words = tester.getRect(find.textContaining('Para mover'));
          expect(words.right, lessThan(tester.getRect(find.text('1')).left));
          expect(find.textContaining('Usar'), findsOneWidget);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });

      testWidgets('el bloqueo también, después de un error ($size)', (
        tester,
      ) async {
        try {
          await lying(tester, size, lock: true);
          await typePin(tester, '000000');
          expect(find.text('Olvidé mi PIN'), findsOneWidget);
          expectWholePad(tester, size);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });
    }

    for (final size in const [Size(800, 360), Size(667, 375)]) {
      testWidgets('crear y cambiar el PIN también, con su error ($size)', (
        tester,
      ) async {
        try {
          final container = await lying(tester, size);
          unawaited(
            container.read(routerProvider).push<void>(Routes.changePin),
          );
          await tester.pumpAndSettle();
          await typePin(tester, '123456');
          await typePin(tester, '199010');
          final why = find.textContaining('Parece una fecha');
          expect(tester.getRect(why).top, greaterThan(0));
          expectWholePad(tester, size);
          // Y la X, para salir.
          await closeTask(tester);
          expect(find.byType(NumberPad), findsNothing);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });
    }

    testWidgets('girar con la hoja abierta no borra lo escrito', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpApp(tester);
      unawaited(
        confirmIdentity(rootNavigatorKey.currentContext!, reason: 'Prueba.'),
      );
      await tester.pumpAndSettle();
      for (final d in ['1', '2', '3']) {
        await tester.tap(
          find.descendant(of: find.byType(NumberPad), matching: find.text(d)),
        );
        await tester.pumpAndSettle();
      }
      tester.view.physicalSize = const Size(844, 390) * 2;
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('PIN: 3 de 6 dígitos'), findsOneWidget);
      handle.dispose();
    });
  });

  group('Una vibración por acción', () {
    testWidgets('cerrar sesión, desde el bloqueo y desde el perfil', (
      tester,
    ) async {
      final phone = Heard(tester);
      await pumpApp(tester, lockOnStart: true);
      await tapText(tester, 'Cerrar sesión');
      phone.vibrations = 0;
      await tester.tap(find.widgetWithText(FilledButton, 'Cerrar sesión'));
      await tester.pumpAndSettle();
      expect(phone.vibrations, 1);
      await tester.pumpWidget(const SizedBox());

      final container = await pumpApp(tester, size: const Size(390, 2000));
      unawaited(container.read(routerProvider).push<void>(Routes.profile));
      await tester.pumpAndSettle();
      await tapText(tester, 'Cerrar sesión');
      phone.vibrations = 0;
      await tester.tap(find.widgetWithText(FilledButton, 'Cerrar sesión'));
      await tester.pumpAndSettle();
      expect(phone.vibrations, 1);
    });

    testWidgets('olvidé mi PIN', (tester) async {
      final phone = Heard(tester);
      await pumpApp(tester, lockOnStart: true);
      await typePin(tester, '000000');
      await tapText(tester, 'Olvidé mi PIN');
      phone.vibrations = 0;
      await tester.tap(find.text('Entrar con mi correo'));
      await tester.pumpAndSettle();
      expect(phone.vibrations, 1);
    });

    testWidgets('agotar los intentos se siente', (tester) async {
      final phone = Heard(tester);
      await pumpApp(tester, lockOnStart: true, prefs: {'pin_failed': 2});
      phone.vibrations = 0;
      await typePin(tester, '000000');
      // Seis teclas y la falla.
      expect(phone.vibrations, 7);
    });
  });
}

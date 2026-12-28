import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';

import 'pump.dart';
import 'screens/acceso.dart';
import 'screens/app_screen.dart';
import 'screens/avisos.dart';
import 'screens/cuentas.dart';
import 'screens/inicio_planes.dart';
import 'screens/movimientos.dart';
import 'screens/negocio.dart';
import 'screens/personas.dart';
import 'screens/primeros_dias.dart';

export 'screens/app_screen.dart' show AppScreen;

/// Todas las pantallas de Inti, con sus hojas y sus pasos. Las usan las
/// capturas (`tool/`) y la revisión de accesibilidad (`test/pantallas/`): una
/// pantalla nueva va en la lista de su área y queda revisada.
final List<AppScreen> screens = [
  ...accessScreens,
  ...homeScreens,
  ...noticeScreens,
  ...transactionScreens,
  ...accountScreens,
  ...peopleScreens,
  ...businessScreens,
  ...firstDaysScreens,
]..sort((a, b) => a.name.compareTo(b.name));

/// Monta la app en [screen] como se vería en ese teléfono, con sus áreas
/// seguras. Quien la llama debe restaurar la plataforma con [resetPlatform].
Future<void> openScreen(
  WidgetTester tester,
  AppScreen screen, {
  ThemeMode mode = ThemeMode.light,
  TargetPlatform platform = TargetPlatform.android,
  Size size = phone,
  double textScale = 1,
  bool boldText = false,
}) async {
  debugDefaultTargetPlatformOverride = platform;
  final ios = platform == TargetPlatform.iOS;
  final landscape = size.width > size.height;
  // Isla o cámara y gestos. En horizontal la cámara queda a un lado.
  final insets = FakeViewPadding(
    top: landscape ? 0 : (ios ? 59 : 36) * 2,
    bottom: (ios ? (landscape ? 21 : 34) : 24) * 2,
    left: landscape && size.height < 500 ? (ios ? 59 : 36) * 2 : 0,
    right: landscape && size.height < 500 && ios ? 59 * 2 : 0,
  );
  tester.view
    ..viewPadding = insets
    ..padding = insets;
  final container = await pumpApp(
    tester,
    mode: mode,
    size: size,
    textScale: textScale,
    boldText: boldText,
    signedIn: screen.signedIn,
    lockOnStart: screen.lock,
    overrides: screen.overrides,
    prefs: {'scope': ?screen.scope},
    settle: screen.settle,
  );
  final router = container.read(routerProvider);
  if (Routes.isTab(screen.route) || !screen.signedIn) {
    router.go(screen.route, extra: screen.extra);
  } else {
    unawaited(router.push<void>(screen.route, extra: screen.extra));
  }
  if (screen.settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump(const Duration(milliseconds: 400));
  }
  await screen.act?.call(tester);
}

void resetPlatform() => debugDefaultTargetPlatformOverride = null;

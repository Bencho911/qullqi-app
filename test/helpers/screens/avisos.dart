import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/routes.dart';

import 'app_screen.dart';

/// La hoja «+», los ajustes de avisos y los Avisos.
final List<AppScreen> noticeScreens = [
  AppScreen(
    '20-hoja-agregar',
    Routes.home,
    act: (t) => tapOn(t, find.byTooltip('Registrar o mover plata')),
  ),
  const AppScreen('96-avisos-ajustes', Routes.notificationSettings),
  const AppScreen('97-notificaciones', Routes.notifications),
];

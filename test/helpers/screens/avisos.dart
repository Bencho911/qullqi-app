import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/phone/phone_settings.dart';
import 'package:inti/features/reminders/data/local_notifier.dart';

import 'app_screen.dart';

Future<void> _openAdd(WidgetTester t) =>
    tapOn(t, find.byTooltip('Registrar o mover plata'));

/// Enciende los avisos en el teléfono, con la pregunta del teléfono, y toca
/// además [then]. Termina arriba: tocar algo lo lleva al borde de la pantalla.
Future<void> _allow(WidgetTester t, [String? then]) async {
  await tapOn(t, find.byType(Switch).first);
  await tapOn(t, find.text('Permitir avisos'));
  if (then != null) await tapOn(t, find.text(then));
  Scrollable.of(t.element(find.byType(Switch).first)).position.jumpTo(0);
  await t.pumpAndSettle();
}

/// La hoja «+», los ajustes de avisos y los Avisos.
final List<AppScreen> noticeScreens = [
  const AppScreen('20-hoja-agregar', Routes.home, act: _openAdd),
  const AppScreen(
    '20b-hoja-agregar-movimientos',
    Routes.transactions,
    act: _openAdd,
  ),
  const AppScreen('20c-hoja-agregar-planes', Routes.budgets, act: _openAdd),
  const AppScreen('20d-hoja-agregar-metas', Routes.goals, act: _openAdd),
  const AppScreen('20e-hoja-agregar-cuentas', Routes.accounts, act: _openAdd),
  const AppScreen('96-avisos-ajustes', Routes.notificationSettings),
  AppScreen(
    '96b-avisos-permiso',
    Routes.notificationSettings,
    act: (t) => tapOn(t, find.byType(Switch).first),
  ),
  AppScreen(
    '96c-avisos-silencio',
    Routes.notificationSettings,
    act: (t) => _allow(t, '10 p. m. a 7 a. m.'),
  ),
  AppScreen(
    '96d-avisos-negados',
    Routes.notificationSettings,
    overrides: _denied,
    act: _allow,
  ),
  AppScreen(
    '96e-avisos-negados-a-mano',
    Routes.notificationSettings,
    overrides: _denied,
    act: (t) => _allow(t, 'Abrir ajustes'),
  ),
  const AppScreen('97-notificaciones', Routes.notifications),
];

/// Un teléfono que no deja avisar ni abrir sus ajustes desde la app.
final List<Override> _denied = [
  localNotifierProvider.overrideWithValue(const _Denied()),
  phoneSettingsProvider.overrideWithValue(const _Denied()),
];

class _Denied extends NoopLocalNotifier implements PhoneSettings {
  const _Denied();

  @override
  Future<bool> requestPermission() async => false;

  @override
  Future<bool> allowed() async => false;

  @override
  Future<bool> open({bool notifications = false}) async => false;
}

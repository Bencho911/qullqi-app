import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderScope;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/security/biometrics_pref.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/auth/data/auth_repository.dart';
import 'package:inti/features/profile/data/devices_repository.dart';
import 'package:inti/features/sales/data/sales_repositories.dart';

import '../actions.dart';
import 'app_screen.dart';
import 'inicio_planes.dart' show waitTooLong;

/// Escribe un PIN y espera a que se revise.
Future<void> _pin(WidgetTester t, String pin) async {
  for (final d in pin.split('')) {
    await tapOn(
      t,
      find.descendant(of: find.byType(NumberPad), matching: find.text(d)),
    );
  }
  await t.pump(const Duration(milliseconds: 200));
  await t.pumpAndSettle();
}

/// Entra con un correo que este teléfono no conoce: pide crear un PIN.
Future<void> _signIn(WidgetTester t, {String password = 'Clave2026!'}) async {
  await writeIn(t, 'Correo', 'camilo.restrepo@inti.app');
  await writeIn(t, 'Contraseña', password);
  await tapOn(t, find.text('Entrar'));
}

/// La huella encendida, para ver la hoja de confirmar con todo lo que puede
/// llevar.
Future<void> _withBiometrics(WidgetTester t) async {
  final app = ProviderScope.containerOf(t.element(find.byType(AppPage).last));
  unawaited(app.read(biometricsEnabledProvider.notifier).set(enabled: true));
  await t.pumpAndSettle();
}

/// Los demás dispositivos: cargando, fallando o ninguno.
class _Devices implements DevicesRepository {
  const _Devices(this.answer);

  final Future<List<SignedDevice>> Function() answer;

  @override
  Future<List<SignedDevice>> others() => answer();

  @override
  Future<void> closeOthers() async {}
}

/// Un servidor que manda el código al correo.
class _MailsCode extends MockAuthRepository {
  _MailsCode() : super(latency: Duration.zero);

  @override
  CodeSent get codeSent =>
      const CodeSent(CodeChannel.email, to: 'camilo.andres.re••@correo.co');
}

/// A quien le cerraron la sesión desde otro teléfono.
class _ClosedElsewhere extends SessionNotifier {
  @override
  SessionState build() => const SessionState.closed('camilo.restrepo@inti.app');
}

/// Entrar, la seguridad y los ajustes.
final List<AppScreen> accessScreens = [
  const AppScreen('01-bienvenida', Routes.welcome, signedIn: false),
  AppScreen(
    '01b-bienvenida-segunda',
    Routes.welcome,
    signedIn: false,
    act: (t) => tapOn(t, find.byTooltip('Siguiente idea')),
  ),
  AppScreen(
    '01c-bienvenida-tercera',
    Routes.welcome,
    signedIn: false,
    act: (t) async {
      await tapOn(t, find.byTooltip('Siguiente idea'));
      await tapOn(t, find.byTooltip('Siguiente idea'));
    },
  ),
  const AppScreen('02-registro', Routes.signUp, signedIn: false),
  AppScreen(
    '02b-registro-errores',
    Routes.signUp,
    signedIn: false,
    act: (t) => tapOn(t, find.text('Continuar')),
  ),
  AppScreen(
    '02c-registro-ya-existe',
    Routes.signUp,
    signedIn: false,
    act: (t) async {
      await writeIn(t, 'Nombre y apellido', 'Ana María Gómez');
      await writeIn(t, 'Correo', 'ya@existe.co');
      await writeIn(t, 'Crea una contraseña', 'Clave2026!');
      for (final i in [0, 1]) {
        await tapOn(t, find.byType(CheckMark).at(i));
      }
      await tapOn(t, find.text('Continuar'));
    },
  ),
  const AppScreen('03-registro-celular', Routes.signUpPhone, signedIn: false),
  const AppScreen(
    '04-registro-codigo',
    Routes.signUpCode,
    extra: '3105550142',
    signedIn: false,
  ),
  AppScreen(
    '04b-registro-codigo-error',
    Routes.signUpCode,
    extra: '3105550142',
    signedIn: false,
    act: (t) async {
      await t.enterText(find.byType(TextField), '111111');
      await t.pumpAndSettle();
    },
  ),
  AppScreen(
    '04c-registro-codigo-correo',
    Routes.signUpCode,
    extra: '3105550142',
    signedIn: false,
    overrides: [authRepositoryProvider.overrideWithValue(_MailsCode())],
  ),
  const AppScreen('05-crear-pin', Routes.createPin, signedIn: false),
  AppScreen(
    '05b-crear-pin-facil',
    Routes.createPin,
    signedIn: false,
    act: (t) => _pin(t, '199010'),
  ),
  AppScreen(
    '05c-crear-pin-repetir',
    Routes.createPin,
    signedIn: false,
    act: (t) => _pin(t, '482915'),
  ),
  AppScreen(
    '05d-crear-pin-huella',
    Routes.signIn,
    signedIn: false,
    act: (t) async {
      await _signIn(t);
      await _pin(t, '482915');
      await _pin(t, '482915');
    },
  ),
  const AppScreen('06-ingresar', Routes.signIn, signedIn: false),
  AppScreen(
    '06b-ingresar-rechazado',
    Routes.signIn,
    signedIn: false,
    act: (t) => _signIn(t, password: 'error1234'),
  ),
  AppScreen(
    '06c-ingresar-sesion-cerrada',
    Routes.signIn,
    signedIn: false,
    overrides: [sessionProvider.overrideWith(_ClosedElsewhere.new)],
  ),
  const AppScreen('07-recuperar', Routes.resetPassword, signedIn: false),
  AppScreen(
    '07b-recuperar-enviado',
    Routes.resetPassword,
    signedIn: false,
    act: (t) async {
      await writeIn(t, 'Correo', 'camilo.restrepo@inti.app');
      await tapOn(t, find.text('Enviar enlace'));
    },
  ),
  const AppScreen('08-desbloquear', Routes.home, lock: true),
  AppScreen(
    '08b-desbloquear-error',
    Routes.home,
    lock: true,
    act: (t) async {
      await _pin(t, '000000');
      await _pin(t, '000000');
    },
  ),
  AppScreen(
    '08c-desbloquear-agotado',
    Routes.home,
    lock: true,
    act: (t) async {
      for (var i = 0; i < 3; i++) {
        await _pin(t, '000000');
      }
    },
  ),
  AppScreen(
    '08d-desbloquear-salir',
    Routes.home,
    lock: true,
    act: (t) => tapOn(t, find.text('Cerrar sesión')),
  ),
  AppScreen(
    '08e-desbloquear-olvide',
    Routes.home,
    lock: true,
    act: (t) async {
      await _pin(t, '000000');
      await tapOn(t, find.text('Olvidé mi PIN'));
    },
  ),
  const AppScreen('92-perfil', Routes.profile),
  AppScreen(
    '92b-perfil-ocultar-negocio',
    Routes.profile,
    act: (t) => tapOn(t, find.text('Tengo negocio o soy independiente')),
  ),
  AppScreen(
    '92c-perfil-salir',
    Routes.profile,
    act: (t) => tapOn(t, find.text('Cerrar sesión')),
  ),
  AppScreen(
    '92d-perfil-huella-pin',
    Routes.profile,
    act: (t) => tapOn(t, find.textContaining('Entrar con')),
  ),
  const AppScreen('93-perfil-datos', Routes.editProfile),
  AppScreen(
    '93b-perfil-datos-errores',
    Routes.editProfile,
    act: (t) async {
      await writeIn(t, 'Nombre y apellido', 'Camilo');
      await writeIn(t, 'Celular', '601555');
      await tapOn(t, find.text('Guardar datos'));
    },
  ),
  AppScreen(
    '93c-perfil-datos-descartar',
    Routes.editProfile,
    act: (t) async {
      await writeIn(t, 'Celular', '3001112233');
      await closeTask(t);
    },
  ),
  const AppScreen('94-perfil-pin', Routes.changePin),
  AppScreen(
    '94b-perfil-pin-nuevo',
    Routes.changePin,
    act: (t) => _pin(t, '123456'),
  ),
  AppScreen(
    '94c-perfil-pin-repetir',
    Routes.changePin,
    act: (t) async {
      await _pin(t, '123456');
      await _pin(t, '482915');
      await _pin(t, '482916');
    },
  ),
  const AppScreen('95-dispositivos', Routes.devices),
  AppScreen(
    '95b-dispositivos-cargando',
    Routes.devices,
    settle: false,
    // Espera a que la pantalla termine de quedar al frente.
    act: (t) async {
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 300));
      }
    },
    overrides: [
      devicesRepositoryProvider.overrideWithValue(
        _Devices(() => Completer<List<SignedDevice>>().future),
      ),
    ],
  ),
  AppScreen(
    '95c-dispositivos-falla',
    Routes.devices,
    overrides: [
      devicesRepositoryProvider.overrideWithValue(
        _Devices(() async => throw Exception('sin respuesta')),
      ),
    ],
  ),
  AppScreen(
    '95d-dispositivos-solo-este',
    Routes.devices,
    overrides: [
      devicesRepositoryProvider.overrideWithValue(
        _Devices(() async => const []),
      ),
    ],
  ),
  AppScreen(
    '95e-dispositivos-cerrar',
    Routes.devices,
    act: (t) => tapOn(t, find.text('Cerrar sesión en los demás')),
  ),
  const AppScreen('98-mis-datos', Routes.myData),
  AppScreen(
    '98b-mis-datos-registrado',
    Routes.myData,
    act: (t) => tapOn(t, find.text('Lo que has registrado')),
  ),
  AppScreen(
    '98c-mis-datos-confirmar',
    Routes.myData,
    act: (t) async {
      await _withBiometrics(t);
      await tapOn(t, find.text('Todo, para otra app'));
      await _pin(t, '000000');
    },
  ),
  AppScreen(
    '98d-mis-datos-eliminar',
    Routes.myData,
    act: (t) => tapOn(t, find.text('Eliminar mi cuenta de Inti')),
  ),
  AppScreen(
    '98e-mis-datos-eliminar-pin',
    Routes.myData,
    act: (t) async {
      await tapOn(t, find.text('Eliminar mi cuenta de Inti'));
      await tapOn(
        t,
        find.widgetWithText(FilledButton, 'Eliminar mi cuenta de Inti'),
      );
    },
  ),
  AppScreen(
    '98f-mis-datos-falla',
    Routes.myData,
    overrides: [
      quotesProvider.overrideWith(
        (_) => Stream.error(Exception('sin respuesta')),
      ),
    ],
  ),
  AppScreen(
    '98g-mis-datos-carga-lenta',
    Routes.myData,
    overrides: [quotesProvider.overrideWith((_) => const Stream.empty())],
    act: waitTooLong,
  ),
  const AppScreen('99-enlace-roto', '/no-existe'),
  const AppScreen('99b-galeria', Routes.gallery),
];

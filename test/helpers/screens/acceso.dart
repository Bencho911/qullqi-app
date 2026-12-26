import 'package:inti/app/routes.dart';

import 'app_screen.dart';

/// Entrar, la seguridad y los ajustes.
final List<AppScreen> accessScreens = [
  const AppScreen('01-bienvenida', Routes.welcome, signedIn: false),
  const AppScreen('02-registro', Routes.signUp, signedIn: false),
  const AppScreen('03-registro-celular', Routes.signUpPhone, signedIn: false),
  const AppScreen(
    '04-registro-codigo',
    Routes.signUpCode,
    extra: '3105550142',
    signedIn: false,
  ),
  const AppScreen('05-crear-pin', Routes.createPin, signedIn: false),
  const AppScreen('06-ingresar', Routes.signIn, signedIn: false),
  const AppScreen('07-recuperar', Routes.resetPassword, signedIn: false),
  const AppScreen('08-desbloquear', Routes.home, lock: true),
  const AppScreen('92-perfil', Routes.profile),
  const AppScreen('93-perfil-datos', Routes.editProfile),
  const AppScreen('94-perfil-pin', Routes.changePin),
  const AppScreen('95-dispositivos', Routes.devices),
  const AppScreen('98-mis-datos', Routes.myData),
  const AppScreen('99-enlace-roto', '/no-existe'),
  const AppScreen('99b-galeria', Routes.gallery),
];

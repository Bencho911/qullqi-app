import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/api/api_client.dart';
import 'package:inti/core/api/server_copy.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/widgets/widgets.dart';

import '../../helpers/actions.dart';
import '../../helpers/fake_phone.dart';
import '../../helpers/fake_server.dart';

/// Deja que termine lo que se le pidió al servidor, también si repite.
Future<void> wait(WidgetTester t, [int seconds = 5]) async {
  for (var i = 0; i < seconds; i++) {
    await t.pump(const Duration(seconds: 1));
  }
  await t.pumpAndSettle();
}

Future<void> typePin(WidgetTester t, String pin) async {
  for (final d in pin.split('')) {
    await t.tap(
      find.descendant(of: find.byType(NumberPad), matching: find.text(d)).last,
    );
    await t.pump();
  }
  await t.pump(const Duration(milliseconds: 200));
  await t.pumpAndSettle();
}

/// Crea el PIN y entra sin huella.
Future<void> createPin(WidgetTester t) async {
  await typePin(t, '482915');
  await typePin(t, '482915');
  await tapText(t, 'Ahora no');
}

Future<void> fillSignUp(
  WidgetTester t, {
  String email = 'nueva@correo.co',
  String password = 'Clave2026!',
}) async {
  await writeIn(t, 'Nombre y apellido', 'Ana Gómez');
  await writeIn(t, 'Correo', email);
  await writeIn(t, 'Crea una contraseña', password);
  for (final i in [0, 1]) {
    await t.ensureVisible(find.byType(CheckMark).at(i));
    await t.tap(find.byType(CheckMark).at(i));
    await t.pumpAndSettle();
  }
}

Future<void> signIn(
  WidgetTester t, {
  String email = 'ana@correo.co',
  String password = 'Clave2026!',
}) async {
  await tapText(t, 'Ya tengo cuenta');
  await writeIn(t, 'Correo', email);
  await writeIn(t, 'Contraseña', password);
  await tapText(t, 'Entrar');
}

SessionStatus status(ProviderContainer app) => app.read(sessionProvider).status;

Finder says(String text) => find.textContaining(text);

/// Deja pasar el tiempo hasta que lo diga: un aviso breve se va solo.
Future<void> waitFor(WidgetTester t, String text) async {
  for (var i = 0; i < 60 && says(text).evaluate().isEmpty; i++) {
    await t.pump(const Duration(seconds: 1));
  }
  expect(says(text), findsWidgets);
}

void main() {
  late FakeServer server;
  late FakePhone phone;

  void check(String what, Future<void> Function(WidgetTester t) body) =>
      testWidgets(what, (t) async {
        server = FakeServer();
        phone = FakePhone(server);
        await body(t);
        await phone.close(t);
      });

  group('Registro', () {
    /// Llega hasta escribir el código.
    Future<ProviderContainer> untilCode(WidgetTester t) async {
      final app = await phone.open(t);
      await tapText(t, 'Crear cuenta');
      await fillSignUp(t);
      await tapText(t, 'Continuar');
      await writeIn(t, 'Celular', '3105550142');
      await tapText(t, 'Enviar código');
      return app;
    }

    check('el código llega al correo, y entra con su cuenta vacía', (t) async {
      final app = await phone.open(t);
      await tapText(t, 'Crear cuenta');
      await fillSignUp(t);
      await tapText(t, 'Continuar');
      // Todavía no se sabe por dónde llega: no promete un SMS.
      expect(says('SMS'), findsNothing);
      await writeIn(t, 'Celular', '3105550142');
      await tapText(t, 'Enviar código');
      expect(says('tu correo, n••@\u200Bcorreo.co'), findsOneWidget);
      expect(says('SMS'), findsNothing);

      final signUp = server.callsTo('POST /auth/sign-up').first.body;
      expect(signUp['consents'], [
        {'doc': 'terms', 'version': '2026-12'},
        {'doc': 'data', 'version': '2026-12'},
      ]);
      expect(server.calls.last.body, {'phone': '3105550142'});

      await t.enterText(find.byType(TextField), '000000');
      await t.pumpAndSettle();
      expect(
        find.text('El código no coincide. Revísalo en tu correo.'),
        findsOneWidget,
      );
      await t.enterText(find.byType(TextField), server.mail.last.secret);
      await t.pumpAndSettle();
      await createPin(t);
      expect(status(app), SessionStatus.unlocked);
      expect(says('Conecta tu banco'), findsOneWidget);
      final user = app.read(currentUserProvider);
      expect(user.id, server.people.single.id);
      expect(user.phone, '+57 310 555 0142');
      expect(server.people.single.sessions, hasLength(1));
    });

    check('si se pierde la respuesta al confirmar, hay una sola cuenta', (
      t,
    ) async {
      final app = await untilCode(t);
      server.next(Fault.lost, times: 2, on: 'POST /auth/sign-up');
      await t.enterText(find.byType(TextField), server.mail.last.secret);
      await wait(t);
      expect(find.text('Crea tu PIN'), findsOneWidget);
      await createPin(t);
      expect(status(app), SessionStatus.unlocked);
      expect(server.people, hasLength(1));
      // Las sesiones que nadie recibió ya no sirven: es el mismo teléfono.
      expect(server.people.single.sessions.where((s) => !s.closed).length, 1);
    });

    check('pedir otro código antes de tiempo dice cuánto falta', (t) async {
      await untilCode(t);
      await tapText(t, 'Corregir el correo');
      expect(find.text('Cuéntanos de ti'), findsOneWidget);
      // Sin cambiar nada: el registro es otro y el código llega.
      await tapText(t, 'Continuar');
      await tapText(t, 'Enviar código');
      expect(server.mail, hasLength(2));
      await goBack(t);
      await tapText(t, 'Enviar código');
      expect(says('Espera 30 segundos'), findsOneWidget);
      expect(find.text('Tu celular'), findsOneWidget);
    });

    check('si el registro venció, lo dice y vuelve a empezar', (t) async {
      await untilCode(t);
      server.now = server.now.add(const Duration(hours: 25));
      await t.enterText(find.byType(TextField), server.mail.last.secret);
      await t.pumpAndSettle();
      expect(says('Tu registro venció'), findsOneWidget);
      expect(find.text('Cuéntanos de ti'), findsOneWidget);
      // Lo escrito sigue ahí.
      expect(find.text('Ana Gómez'), findsOneWidget);
    });

    check('si la cuenta ya había quedado creada, lleva a entrar', (t) async {
      await untilCode(t);
      server.next(Fault.lost, times: 3, on: 'POST /auth/sign-up');
      await t.enterText(find.byType(TextField), server.mail.last.secret);
      await wait(t);
      expect(server.people, hasLength(1));
      // Lo vuelve a intentar media hora después.
      server.now = server.now.add(const Duration(minutes: 30));
      await t.enterText(find.byType(TextField), server.mail.last.secret);
      await t.pumpAndSettle();
      expect(says('Tu cuenta ya quedó creada'), findsOneWidget);
      expect(find.text('Hola de nuevo'), findsOneWidget);
      expect(find.text('nueva@correo.co'), findsOneWidget);
    });

    check('un correo que el servidor no entiende se dice en su campo', (
      t,
    ) async {
      await phone.open(t);
      await tapText(t, 'Crear cuenta');
      await fillSignUp(t, email: 'peña@correo.co');
      await tapText(t, 'Continuar');
      expect(says('no lleva tildes ni espacios'), findsOneWidget);
      expect(find.text('Entrar con este correo'), findsNothing);
      await writeIn(t, 'Correo', 'pena@correo.co');
      expect(says('no lleva tildes ni espacios'), findsNothing);
    });

    check('si no se pudo enviar el correo, lo dice', (t) async {
      final app = await phone.open(t);
      await tapText(t, 'Crear cuenta');
      await fillSignUp(t);
      await tapText(t, 'Continuar');
      await writeIn(t, 'Celular', '3105550142');
      server.fail(
        'POST /auth/sign-up',
        const FakeError(
          503,
          'mail_unavailable',
          'No pudimos enviarte el correo. Intenta en unos minutos.',
        ),
        times: 3,
      );
      await tapText(t, 'Enviar código');
      await wait(t);
      expect(says('No pudimos enviarte el correo'), findsOneWidget);
      expect(status(app), SessionStatus.signedOut);
    });

    check('una contraseña que no se acepta se explica en su campo', (t) async {
      await phone.open(t);
      await tapText(t, 'Crear cuenta');
      await fillSignUp(t);
      server.fail(
        'POST /auth/sign-up',
        const FakeError(400, 'weak_password', 'Esa contraseña es muy común.'),
      );
      await tapText(t, 'Continuar');
      expect(find.text('Esa contraseña es muy común.'), findsOneWidget);
      expect(find.text('Entrar con este correo'), findsNothing);
      // Al cambiarla se va.
      await writeIn(t, 'Crea una contraseña', 'Otra-Clave-2026');
      expect(find.text('Esa contraseña es muy común.'), findsNothing);
    });

    check('un correo con cuenta lleva a entrar con él', (t) async {
      server.person();
      await phone.open(t);
      await tapText(t, 'Crear cuenta');
      await fillSignUp(t, email: 'Ana@correo.co');
      await tapText(t, 'Continuar');
      expect(find.text('Ya hay una cuenta con este correo.'), findsOneWidget);
      await tapText(t, 'Entrar con este correo');
      expect(find.text('Hola de nuevo'), findsOneWidget);
    });

    check('si el teléfono cierra la app mientras busca el código, sigue donde '
        'iba', (t) async {
      await untilCode(t);
      final code = server.mail.last.secret;
      await phone.close(t);
      final app = await phone.open(t);
      expect(find.text('Escribe el código'), findsOneWidget);
      expect(says('tu correo, n••@\u200Bcorreo.co'), findsOneWidget);
      // Se puede devolver a corregir lo que había escrito.
      await goBack(t);
      expect(find.text('310 555 0142'), findsWidgets);
      await tapText(t, 'Enviar código');
      expect(says('Espera 30 segundos'), findsOneWidget);
      unawaited(
        app
            .read(routerProvider)
            .push<void>(Routes.signUpCode, extra: '3105550142'),
      );
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), code);
      await t.pumpAndSettle();
      await createPin(t);
      expect(status(app), SessionStatus.unlocked);
      // Ya no queda nada de ese registro.
      expect(phone.vault.values, isNot(contains('sign_up')));
    });

    check('un registro abandonado hace rato no se atraviesa', (t) async {
      await untilCode(t);
      await phone.close(t);
      phone.vault.values['sign_up'] = phone.vault.values['sign_up']!
          .replaceFirst(RegExp('"sentAt":"[^"]+"'), '"sentAt":"2020-01-01"');
      await phone.open(t);
      expect(find.text('Escribe el código'), findsNothing);
      expect(phone.vault.values, isNot(contains('sign_up')));
    });
  });

  group('Entrar', () {
    check('espera a tener todos sus datos antes de abrir', (t) async {
      final ana = server.person();
      final nequi = ana.account(balance: 9000000);
      for (var i = 0; i < 1500; i++) {
        ana.movement(nequi, 1000, id: 'aviso-$i');
      }
      final app = await phone.open(t);
      await signIn(t);
      server.delay = const Duration(seconds: 2);
      await typePin(t, '482915');
      await typePin(t, '482915');
      await t.tap(find.text('Ahora no'));
      await t.pumpAndSettle();
      await t.pump(const Duration(seconds: 3));
      // Llegó la primera página: todavía no se ve nada.
      expect(status(app), SessionStatus.signedOut);
      expect(says('Estamos trayendo tus datos'), findsOneWidget);
      expect(says(r'$7.500.000'), findsNothing);
      await wait(t);
      expect(status(app), SessionStatus.unlocked);
      expect(says(r'$7.500.000'), findsWidgets);
    });

    check('si no se pudieron traer, no entra; y al reintentar sigue donde '
        'iba', (t) async {
      server.person().account();
      final app = await phone.open(t);
      await signIn(t);
      server.next(Fault.offline, times: 3, on: 'GET /changes');
      await createPin(t);
      await wait(t);
      expect(status(app), SessionStatus.signedOut);
      expect(says('No pudimos traer tus datos'), findsOneWidget);
      await typePin(t, '482915');
      await wait(t);
      expect(status(app), SessionStatus.unlocked);
      expect(server.callsTo('POST /auth/sign-in'), hasLength(1));
    });

    check('una contraseña equivocada no gasta la sesión de nadie', (t) async {
      final ana = server.person();
      await phone.open(t);
      await signIn(t, password: 'otra-clave');
      expect(
        find.text('El correo o la contraseña no coinciden.'),
        findsOneWidget,
      );
      expect(server.callsTo('POST /auth/refresh'), isEmpty);
      expect(ana.sessions, isEmpty);
      expect(phone.vault.values, isNot(contains('api_session')));
    });

    check('sin internet dice que no pudo, y no que no se sabe', (t) async {
      server.person();
      await phone.open(t);
      server.next(Fault.silent, times: 9);
      await signIn(t);
      await waitFor(t, 'Tu contraseña no se revisó');
      expect(says('No sabemos si quedó'), findsNothing);
    });

    check('si cierra la app antes de crear el PIN, esa sesión se cierra', (
      t,
    ) async {
      final ana = server.person();
      await phone.open(t);
      await signIn(t);
      expect(find.text('Crea tu PIN'), findsOneWidget);
      await phone.close(t);
      final app = await phone.open(t);
      await t.pumpAndSettle();
      expect(status(app), SessionStatus.signedOut);
      expect(ana.sessions.single.closed, isTrue);
      expect(phone.vault.values, isNot(contains('api_session')));
    });

    check('el enlace para la contraseña no dice si hay cuenta', (t) async {
      await phone.open(t);
      await tapText(t, 'Ya tengo cuenta');
      await tapText(t, '¿Olvidaste tu contraseña?');
      await writeIn(t, 'Correo', 'nadie@correo.co');
      await tapText(t, 'Enviar enlace');
      expect(find.text('Revisa tu correo'), findsOneWidget);
      expect(server.mail, isEmpty);
    });
  });

  group('Quien vuelve', () {
    late FakePerson ana;
    late String nequi;

    /// Ana ya usaba Inti en este teléfono.
    Future<void> arrange() async {
      ana = server.person();
      nequi = ana.account();
      await phone.signIn(ana);
    }

    check('sin internet entra con su copia, y se le dice que no es de hoy', (
      t,
    ) async {
      await arrange();
      server.offline = true;
      final app = await phone.open(t, locked: true);
      await typePin(t, '123456');
      expect(status(app), SessionStatus.unlocked);
      expect(says(r'$850.000'), findsWidgets);
      await wait(t);
      expect(says('No pudimos actualizar'), findsWidgets);
      expect(says(r'$850.000'), findsWidgets);
      // Vuelve la red y ella vuelve a la app: se pone al día sola.
      ana.movement(nequi, 50000);
      server.offline = false;
      app.read(sessionProvider.notifier).catchUp();
      await wait(t);
      expect(says('No pudimos actualizar'), findsNothing);
      expect(says(r'$800.000'), findsWidgets);
    });

    check('ve enseguida lo que cambió mientras no estaba', (t) async {
      await arrange();
      ana.movement(nequi, 50000);
      await phone.open(t);
      await t.pumpAndSettle();
      expect(says(r'$800.000'), findsWidgets);
      // Solo pidió lo nuevo.
      expect(server.callsTo('GET /changes').last.query, contains('after'));
    });

    check('al volver de segundo plano pide lo que cambió', (t) async {
      await arrange();
      await phone.open(t);
      await t.pumpAndSettle();
      ana.movement(nequi, 50000);
      [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ].forEach(t.binding.handleAppLifecycleStateChanged);
      await t.pumpAndSettle();
      expect(says(r'$800.000'), findsWidgets);
    });

    check('con la copia dañada, la baja otra vez', (t) async {
      await arrange();
      phone.copy.saved = null;
      await phone.open(t);
      await t.pumpAndSettle();
      expect(says(r'$850.000'), findsWidgets);
      expect(phone.copy.saved, isNotNull);
    });

    check('con otra cuenta del mismo correo no ve la de antes', (t) async {
      await arrange();
      // La eliminó desde otro teléfono y volvió a registrarse.
      server.people.remove(ana);
      server.person();
      final app = await phone.open(t);
      await t.pumpAndSettle();
      expect(status(app), SessionStatus.signedOut);
      expect(find.text('Hola de nuevo'), findsOneWidget);
      await writeIn(t, 'Contraseña', 'Clave2026!');
      await tapText(t, 'Entrar');
      await createPin(t);
      expect(status(app), SessionStatus.unlocked);
      expect(says(r'$850.000'), findsNothing);
      expect(says('Conecta tu banco'), findsOneWidget);
    });
  });

  group('Salir', () {
    late FakePerson ana;

    Future<ProviderContainer> inside(WidgetTester t) async {
      ana = server.person()..account();
      await phone.signIn(ana);
      final app = await phone.open(t);
      await t.pumpAndSettle();
      return app;
    }

    Future<void> leave(WidgetTester t, ProviderContainer app) async {
      unawaited(app.read(routerProvider).push<void>(Routes.profile));
      await t.pumpAndSettle();
      await tapText(t, 'Cerrar sesión');
      await t.tap(find.widgetWithText(FilledButton, 'Cerrar sesión'));
      await t.pumpAndSettle();
    }

    check('el servidor se entera, y al volver encuentra lo suyo', (t) async {
      final app = await inside(t);
      await leave(t, app);
      expect(status(app), SessionStatus.signedOut);
      expect(ana.sessions.single.closed, isTrue);
      expect(phone.vault.values, isNot(contains('api_session')));
      expect(phone.vault.values, isNot(contains('api_unclosed_sessions')));
      expect(phone.copy.saved, isNotNull);
      server.calls.clear();
      await signIn(t);
      await createPin(t);
      expect(says(r'$850.000'), findsWidgets);
      // No bajó todo otra vez.
      expect(server.callsTo('GET /changes').first.query, contains('after'));
    });

    check('sin internet sale igual, y el servidor se entera después', (
      t,
    ) async {
      final app = await inside(t);
      server.offline = true;
      await leave(t, app);
      expect(status(app), SessionStatus.signedOut);
      await wait(t);
      expect(ana.sessions.single.closed, isFalse);
      await phone.close(t);
      server.offline = false;
      await phone.open(t);
      await t.pumpAndSettle();
      expect(ana.sessions.single.closed, isTrue);
    });

    check('al entrar otra persona no queda nada de la primera', (t) async {
      final app = await inside(t);
      await leave(t, app);
      final luis = server.person(fullName: 'Luis Peña', email: 'luis@correo.co')
        ..account(balance: 120000);
      final client = app.read(apiClientProvider);
      await signIn(t, email: 'luis@correo.co');
      await createPin(t);
      expect(app.read(currentUserProvider).fullName, 'Luis Peña');
      expect(says(r'$120.000'), findsWidgets);
      expect(says(r'$850.000'), findsNothing);
      expect(phone.copy.saved!['owner'], luis.id);
      expect('${phone.copy.saved}', isNot(contains('850000')));
      // El que habla con el servidor es el mismo: no se cortó a la mitad.
      expect(app.read(apiClientProvider), same(client));
    });

    check('cerrada desde otro teléfono: se nota, se dice y se puede entrar', (
      t,
    ) async {
      final app = await inside(t);
      ana.closeSessions();
      app.read(sessionProvider.notifier).catchUp();
      await t.pumpAndSettle();
      expect(status(app), SessionStatus.signedOut);
      expect(find.text('Tu sesión se cerró'), findsOneWidget);
      expect(find.text('ana@correo.co'), findsOneWidget);
      // En un teléfono que quizá perdió, no queda su copia.
      expect(phone.copy.saved, isNull);
      expect(phone.vault.values, isNot(contains('api_session')));
      await writeIn(t, 'Contraseña', 'Clave2026!');
      await tapText(t, 'Entrar');
      // Es su teléfono y su PIN sigue sirviendo.
      expect(status(app), SessionStatus.unlocked);
      expect(says(r'$850.000'), findsWidgets);
      expect(find.text('Tu sesión se cerró'), findsNothing);
    });

    check('con la app bloqueada también se nota', (t) async {
      ana = server.person();
      await phone.signIn(ana);
      ana.closeSessions();
      final app = await phone.open(t, locked: true);
      await t.pumpAndSettle();
      expect(status(app), SessionStatus.signedOut);
      expect(find.byType(NumberPad), findsNothing);
      expect(find.text('Tu sesión se cerró'), findsOneWidget);
    });

    check('si el teléfono perdió la sesión guardada, pide entrar', (t) async {
      ana = server.person();
      await phone.signIn(ana);
      phone.vault.values.remove('api_session');
      final app = await phone.open(t);
      await t.pumpAndSettle();
      expect(status(app), SessionStatus.signedOut);
      expect(find.text('Tu sesión se cerró'), findsOneWidget);
    });

    check('con el servidor caído nadie sale de su sesión', (t) async {
      final app = await inside(t);
      server
        ..expireAccess()
        ..next(Fault.busy, times: 99);
      app.read(sessionProvider.notifier).catchUp();
      await wait(t, 10);
      expect(status(app), SessionStatus.unlocked);
      expect(phone.vault.values, contains('api_session'));
    });

    Future<void> deleteAccount(WidgetTester t, ProviderContainer app) async {
      unawaited(app.read(routerProvider).push<void>(Routes.myData));
      await t.pumpAndSettle();
      await tapText(t, 'Eliminar mi cuenta de Inti');
      await t.tap(
        find.widgetWithText(FilledButton, 'Eliminar mi cuenta de Inti'),
      );
      await t.pumpAndSettle();
      await typePin(t, '123456');
    }

    check('eliminar la cuenta la borra allá y aquí', (t) async {
      final app = await inside(t);
      await deleteAccount(t, app);
      expect(server.people, isEmpty);
      expect(status(app), SessionStatus.signedOut);
      expect(find.text('Eliminamos tu cuenta de Inti'), findsOneWidget);
      expect(phone.copy.saved, isNull);
      expect(phone.vault.values, isNot(contains('api_session')));
      // No hay sesión que cerrar.
      expect(server.callsTo('POST /auth/sign-out'), isEmpty);
    });

    check('si se pierde la respuesta al eliminarla, igual termina', (t) async {
      final app = await inside(t);
      server.next(Fault.lost, on: 'DELETE /me');
      await deleteAccount(t, app);
      await wait(t);
      expect(server.people, isEmpty);
      expect(status(app), SessionStatus.signedOut);
      expect(server.callsTo('DELETE /me'), hasLength(2));
    });
  });

  group('Lo que quedó de la demostración', () {
    check('se borra una vez: nada parece de la persona', (t) async {
      server.person(hasBusiness: true).account();
      // Probó la demostración con su propio correo.
      phone.prefs.addAll({
        'theme_mode': 'dark',
        'haptics': false,
        'session_user':
            '{"fullName":"Camilo","email":"ana@correo.co",'
            '"phone":"+57 310 555 0142","hasBusiness":true}',
        'category_rules': ['{"keyword":"uber","categoryId":"transporte"}'],
        'settled_payments': ['arriendo@2026-11-1|2026-10-24T09:30:00.000'],
        'notices_dismissed': ['big:t2'],
        'tax_document': '{"type":"cedula","number":"1020304821"}',
      });
      final app = await phone.open(t);
      expect(status(app), SessionStatus.signedOut);
      await phone.stop();
      expect(phone.prefs.keys, {'theme_mode', 'haptics', 'data_origin'});
      final again = await phone.open(t);
      await signIn(t);
      await createPin(t);
      expect(status(again), SessionStatus.unlocked);
      expect(says(r'$850.000'), findsWidgets);
      expect(says('Arriendo'), findsNothing);
      // Lo suyo ya no se vuelve a borrar.
      await phone.close(t);
      expect(status(await phone.open(t)), SessionStatus.unlocked);
    });

    check('con el servidor no hay nada inventado en ninguna parte', (t) async {
      await phone.signIn(server.person(hasBusiness: true));
      final app = await phone.open(t);
      await t.pumpAndSettle();
      expect(app.read(serverCopyProvider)!.whole, isTrue);
      for (final route in [
        Routes.home,
        Routes.transactions,
        Routes.payments,
        Routes.goals,
        Routes.accounts,
      ]) {
        app.read(routerProvider).go(route);
        await t.pumpAndSettle();
        for (final fake in ['Bancolombia', 'Netflix', 'Arriendo', 'Viaje']) {
          expect(says(fake), findsNothing, reason: '$fake en $route');
        }
      }
    });
  });
}

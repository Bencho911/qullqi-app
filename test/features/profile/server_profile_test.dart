import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/session/session.dart';

import '../../helpers/actions.dart';
import '../../helpers/fake_phone.dart';
import '../../helpers/fake_server.dart';

void main() {
  late FakeServer server;
  late FakePerson ana;
  late FakePhone phone;

  void check(
    String what,
    String route,
    Future<void> Function(WidgetTester t, ProviderContainer app) body,
  ) => testWidgets(what, (t) async {
    server = FakeServer();
    ana = server.person();
    phone = FakePhone(server);
    await phone.signIn(ana);
    final app = await phone.open(t, size: const Size(390, 1800));
    unawaited(app.read(routerProvider).push<void>(route));
    await t.pumpAndSettle();
    server.calls.clear();
    await body(t, app);
    await phone.close(t);
  });

  Future<void> wait(WidgetTester t) async {
    for (var i = 0; i < 3; i++) {
      await t.pump(const Duration(seconds: 1));
    }
    await t.pumpAndSettle();
  }

  group('Nombre y celular', () {
    check('se guardan en su cuenta, y solo lo que cambió', Routes.editProfile, (
      t,
      app,
    ) async {
      await writeIn(t, 'Celular', '3001112233');
      await tapText(t, 'Guardar datos');
      final [call] = server.callsTo('PATCH /me');
      expect(call.body, {'phone': '3001112233'});
      expect(ana.only('user')['phone'], '3001112233');
      expect(app.read(currentUserProvider).phone, '+57 300 111 2233');
      expect(app.read(currentUserProvider).id, ana.id);
      expect(find.text('Guardamos tus datos'), findsOneWidget);
    });

    check('si falla, todo sigue como estaba', Routes.editProfile, (
      t,
      app,
    ) async {
      server.offline = true;
      await writeIn(t, 'Nombre y apellido', 'Ana María Rojas');
      await tapText(t, 'Guardar datos');
      await wait(t);
      expect(
        find.text(
          'No pudimos guardar tus datos. Lo que escribiste sigue aquí.',
        ),
        findsOneWidget,
      );
      expect(app.read(currentUserProvider).fullName, 'Ana Rojas');
    });

    check(
      'si no se sabe si quedó, lo dice y muestra la verdad',
      Routes.editProfile,
      (t, app) async {
        server.next(Fault.silent, times: 2, on: 'PATCH');
        await writeIn(t, 'Nombre y apellido', 'Ana María Rojas');
        await t.tap(find.text('Guardar datos'));
        for (var i = 0; i < 42; i++) {
          await t.pump(const Duration(seconds: 1));
        }
        expect(find.textContaining('No sabemos si quedó'), findsOneWidget);
        // Sí había quedado.
        expect(app.read(currentUserProvider).fullName, 'Ana María Rojas');
        await t.pumpAndSettle();
      },
    );

    check('lo que cambia en otro teléfono llega aquí', Routes.profile, (
      t,
      app,
    ) async {
      expect(find.text('Ana Rojas'), findsOneWidget);
      ana.put('user', {
        ...ana.only('user'),
        'fullName': 'Ana Ruiz',
        'hasBusiness': true,
      });
      app.read(sessionProvider.notifier).catchUp();
      await t.pumpAndSettle();
      expect(find.text('Ana Ruiz'), findsOneWidget);
      expect(app.read(currentUserProvider).hasBusiness, isTrue);
      // Y queda para la próxima vez, aunque no haya internet.
      await phone.close(t);
      server.offline = true;
      final again = await phone.open(t);
      expect(again.read(currentUserProvider).fullName, 'Ana Ruiz');
      await wait(t);
    });
  });

  group('Su negocio', () {
    const tile = 'Tengo negocio o soy independiente';

    check('primero queda en el servidor', Routes.profile, (t, app) async {
      await tapText(t, tile);
      expect(ana.only('user')['hasBusiness'], isTrue);
      expect(app.read(currentUserProvider).hasBusiness, isTrue);
    });

    check('si falla, el interruptor no se mueve', Routes.profile, (
      t,
      app,
    ) async {
      server.offline = true;
      await t.tap(find.text(tile));
      await wait(t);
      expect(
        find.text('No pudimos cambiarlo. Tu negocio sigue oculto.'),
        findsOneWidget,
      );
      expect(app.read(currentUserProvider).hasBusiness, isFalse);
    });
  });

  group('Dispositivos', () {
    check(
      'dice cuáles son y cuándo se usaron, sin inventar dónde',
      Routes.profile,
      (t, app) async {
        server.now = server.now.subtract(const Duration(days: 3));
        ana.openSession();
        server.now = server.now.add(const Duration(days: 2));
        ana.openSession(name: 'Teléfono Android');
        server.now = server.now.add(const Duration(days: 1));
        await tapText(t, 'Dispositivos con tu cuenta');
        expect(find.text('iPad'), findsOneWidget);
        expect(find.text('Se usó hace 3 días'), findsOneWidget);
        expect(find.text('Teléfono Android'), findsOneWidget);
        expect(find.text('Se usó ayer'), findsOneWidget);
        expect(find.textContaining('Medellín'), findsNothing);

        await tapText(t, 'Cerrar sesión en los demás');
        await t.tap(
          find.widgetWithText(FilledButton, 'Cerrar sesión en los demás'),
        );
        await t.pumpAndSettle();
        expect(ana.sessions.where((s) => !s.closed), hasLength(1));
        expect(find.text('iPad'), findsNothing);
        expect(
          find.text('Tu sesión no está abierta en ningún otro.'),
          findsOneWidget,
        );
        expect(app.read(sessionProvider).status, SessionStatus.unlocked);
      },
    );
  });
}

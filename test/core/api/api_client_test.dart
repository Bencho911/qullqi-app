import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/api/api_client.dart';
import 'package:inti/core/api/api_exception.dart';
import 'package:inti/core/api/json.dart';

import '../../helpers/fake_phone.dart';
import '../../helpers/fake_server.dart';

/// Adelanta el reloj hasta que [ask] termine. Devuelve lo que respondió, o lo
/// que lanzó, y cuánto se demoró.
Future<(Object?, Duration)> finish(
  WidgetTester tester,
  Future<Object?> ask,
) async {
  Object? result;
  var done = false;
  unawaited(
    ask.then(
      (v) {
        result = v;
        done = true;
      },
      onError: (Object e) {
        result = e;
        done = true;
      },
    ),
  );
  var took = Duration.zero;
  const step = Duration(milliseconds: 100);
  await tester.pump();
  while (!done && took < const Duration(minutes: 3)) {
    await tester.pump(step);
    took += step;
  }
  return (result, took);
}

TypeMatcher<ApiException> fails(String code) =>
    isA<ApiException>().having((e) => e.code, 'code', code);

void main() {
  late FakeServer server;
  late FakePerson ana;
  late String nequi;
  late MemoryVault vault;
  late ApiClient api;
  var closed = 0;

  ApiClient client() => ApiClient(
    base: Uri.parse('https://api.inti.app'),
    http: server.client,
    storage: vault,
  )..onClosed = () => closed++;

  /// Con todo adentro de la prueba: lo que se crea en `setUp` corre con el
  /// reloj de verdad, y aquí el reloj lo mueve la prueba.
  void check(String what, Future<void> Function(WidgetTester t) body) =>
      testWidgets(what, (t) async {
        server = FakeServer();
        ana = server.person();
        nequi = ana.account();
        vault = MemoryVault();
        closed = 0;
        api = client();
        await api.openSession(ana.openSession());
        await body(t);
      });

  Json expense(int amount) => {
    'id': 'm-1',
    'kind': 'expense',
    'amount': amount,
    'accountId': nequi,
    'categoryId': 'mercado',
    'ownership': 'personal',
    'title': 'Éxito',
    'date': '2026-10-24T19:00:00.000Z',
  };

  Future<Object?> spend({String? key}) =>
      api.send('POST', '/transactions', body: expense(50000), key: key);

  /// Los intentos de anotar el gasto que llegaron.
  List<FakeCall> tries() => server.callsTo('POST /transactions');

  group('Cuando se pierde algo en el camino', () {
    check('si se pierde la respuesta, repite el mismo envío', (t) async {
      server.next(Fault.lost, on: 'POST');
      final (answer, _) = await finish(t, spend());
      expect(((answer! as Json)['result']! as Json)['repeated'], isTrue);
      expect(ana.balanceOf(nequi), 800000);
      final [first, second] = tries();
      expect(second.key, first.key);
      expect(second.body, first.body);
    });

    check('si no contesta, espera 20 segundos y repite', (t) async {
      server.next(Fault.silent, on: 'POST');
      final (answer, took) = await finish(t, spend());
      expect(answer, isA<Json>());
      expect(took.inSeconds, 21);
      expect(ana.balanceOf(nequi), 800000);
      expect(tries().map((c) => c.key).toSet(), hasLength(1));
    });

    check('a los 40 segundos dice que no se sabe', (t) async {
      server.next(Fault.silent, times: 9);
      final (error, took) = await finish(t, spend());
      expect(error, isA<TimeoutException>());
      expect(took.inSeconds, 40);
    });

    check('sin red desde el principio, se sabe que no quedó', (t) async {
      server.offline = true;
      final (error, took) = await finish(t, spend());
      expect(error, fails('offline'));
      expect(took.inSeconds, lessThan(5));
      expect(server.calls, isEmpty);
    });

    check('si pudo llegar y después no hay red, no se sabe', (t) async {
      server
        ..next(Fault.lost)
        ..next(Fault.offline, times: 99);
      final (error, _) = await finish(t, spend());
      expect(error, isA<TimeoutException>());
      expect(ana.balanceOf(nequi), 800000);
    });

    check('si la red vuelve a tiempo, termina bien', (t) async {
      server
        ..next(Fault.lost)
        ..next(Fault.offline, times: 4);
      final (answer, took) = await finish(t, spend());
      expect(answer, isA<Json>());
      expect(took.inSeconds, inInclusiveRange(5, 30));
      expect(ana.balanceOf(nequi), 800000);
    });

    check('leer no deja dudas: falla y ya', (t) async {
      server.next(Fault.lost, times: 9);
      final (error, took) = await finish(t, api.get('/me/devices'));
      expect(error, fails('offline'));
      expect(took.inSeconds, lessThan(5));
    });

    check('el portal de un wifi no es una respuesta', (t) async {
      server.next(Fault.portal, times: 3);
      expect((await finish(t, api.get('/me/devices'))).$1, fails('offline'));
      server.next(Fault.portal, times: 99);
      expect((await finish(t, spend())).$1, isA<TimeoutException>());
    });

    check('una respuesta que llega tarde no se cruza', (t) async {
      server.delay = const Duration(seconds: 25);
      final (error, _) = await finish(t, spend());
      expect(error, isA<TimeoutException>());
      server.delay = Duration.zero;
      await t.pump(const Duration(minutes: 1));
      expect(ana.balanceOf(nequi), 800000);
    });
  });

  group('Lo que responde el servidor', () {
    check('si está ocupado, espera lo que pide y repite', (t) async {
      server.next(Fault.busy, times: 2);
      final (answer, took) = await finish(t, spend());
      expect(answer, isA<Json>());
      expect(took.inSeconds, 2);
      expect(tries().map((c) => c.key).toSet(), hasLength(1));
    });

    check('si sigue ocupado, se sabe que no quedó', (t) async {
      server.next(Fault.busy, times: 9);
      expect((await finish(t, spend())).$1, fails('try_again'));
      expect(tries(), hasLength(3));
      expect(ana.balanceOf(nequi), 850000);
    });

    check('ocupado después de una duda sigue siendo una duda', (t) async {
      server
        ..next(Fault.lost)
        ..next(Fault.busy, times: 99);
      expect((await finish(t, spend())).$1, isA<TimeoutException>());
    });

    check('si son muchos seguidos, lo dice sin insistir', (t) async {
      server.next(Fault.tooMany);
      final (error, _) = await finish(t, spend());
      expect(
        error,
        fails('too_many').having((e) => e.wait?.inSeconds, 'wait', 60),
      );
      expect(tries(), hasLength(1));
    });

    check('lo que explica el servidor se puede mostrar', (t) async {
      await finish(t, spend());
      await finish(t, api.send('DELETE', '/transactions/m-1'));
      final (error, _) = await finish(t, spend());
      final gone = error! as ApiException;
      expect(gone.code, 'movement_deleted');
      expect(gone.explanation, 'Ese movimiento ya se había eliminado.');
      // De la red no sabe más que la pantalla.
      expect(const ApiException.offline().explanation, isNull);
    });

    check('cada cambio lleva su llave; leer, no', (t) async {
      await finish(t, spend());
      await finish(t, spend());
      await finish(t, spend(key: 'el-mismo-envío'.replaceAll('í', 'i')));
      final keys = tries().map((c) => c.key).toList();
      expect(keys.toSet(), hasLength(3));
      expect(keys.last, 'el-mismo-envio');
      await finish(t, api.get('/me/devices'));
      expect(server.calls.last.key, isNull);
    });
  });

  group('La sesión', () {
    check('vence a los 15 minutos: la renueva y repite con la misma '
        'llave', (t) async {
      server.expireAccess();
      final (answer, _) = await finish(t, spend());
      expect(answer, isA<Json>());
      expect(server.callsTo('POST /auth/refresh'), hasLength(1));
      expect(tries().map((c) => c.key).toSet(), hasLength(1));
      expect(tries().map((c) => c.token).toSet(), hasLength(2));
    });

    check('diez a la vez la renuevan una sola vez', (t) async {
      server.expireAccess();
      final all = await finish(
        t,
        Future.wait([for (var i = 0; i < 10; i++) api.get('/me/devices')]),
      );
      expect(all.$1, hasLength(10));
      expect(server.callsTo('POST /auth/refresh'), hasLength(1));
    });

    check('si se pierde la renovación, no saca a nadie', (t) async {
      server
        ..expireAccess()
        ..next(Fault.lost, times: 2, on: 'POST /auth/refresh');
      final (answer, _) = await finish(t, spend());
      expect(answer, isA<Json>());
      final renewals = server.callsTo('POST /auth/refresh');
      expect(renewals.map((c) => c.body['refreshToken']).toSet(), hasLength(1));
      // Y la siguiente también sirve.
      server.expireAccess();
      expect(
        (await finish(t, api.get('/me/devices'))).$1,
        isA<List<Object?>>(),
      );
      expect(closed, 0);
    });

    for (final (name, fault) in [
      ('ocupado', Fault.busy),
      ('con muchos pedidos', Fault.tooMany),
      ('sin red', Fault.offline),
      ('sin responder', Fault.silent),
      ('detrás de un portal', Fault.portal),
    ]) {
      check('con el servidor $name no se olvida', (t) async {
        server
          ..expireAccess()
          ..next(fault, times: 99, on: 'POST /auth/refresh');
        final (error, _) = await finish(t, spend());
        expect(error, isA<Exception>());
        expect(closed, 0);
        expect(vault.values, contains('api_session'));
        // Cuando todo vuelve, sigue adentro.
        server = FakeServer();
      });
    }

    check('sigue adentro cuando el servidor vuelve', (t) async {
      server
        ..expireAccess()
        ..next(Fault.busy, times: 3, on: 'POST /auth/refresh');
      expect((await finish(t, spend())).$1, fails('try_again'));
      expect((await finish(t, spend())).$1, isA<Json>());
      expect(ana.balanceOf(nequi), 800000);
    });

    check('si no se pudo renovar después de una duda, no se sabe', (t) async {
      server
        ..next(Fault.lost, on: 'POST /transactions')
        ..next(Fault.offline, times: 99, on: 'POST /auth/refresh');
      // Entre el primer intento y el segundo.
      Timer(const Duration(milliseconds: 200), server.expireAccess);
      expect((await finish(t, spend())).$1, isA<TimeoutException>());
      expect(tries(), hasLength(2));
    });

    check('cerrada desde otro teléfono: la olvida y avisa una vez', (t) async {
      ana.closeSessions();
      final (errors, _) = await finish(
        t,
        Future.wait([
          for (var i = 0; i < 3; i++)
            api
                .get('/me/devices')
                .then<Object?>((v) => v, onError: (Object e) => e),
        ]),
      );
      expect(errors, everyElement(fails('session_closed')));
      expect(closed, 1);
      expect(vault.values, isNot(contains('api_session')));
      // Lo que sigue ni siquiera sale.
      server.calls.clear();
      expect((await finish(t, spend())).$1, fails('session_closed'));
      expect(server.calls, isEmpty);
    });

    check('lo que venía de la sesión anterior no cierra la nueva', (t) async {
      ana.closeSessions();
      server.delay = const Duration(seconds: 2);
      final old = api.get('/me/devices');
      final done = finish(t, old);
      await api.openSession(ana.openSession());
      expect((await done).$1, fails('session_closed'));
      expect(closed, 0);
      server.delay = Duration.zero;
      expect((await finish(t, spend())).$1, isA<Json>());
    });

    check('los dos permisos van en un solo valor', (t) async {
      final saved = jsonDecode(vault.values['api_session']!) as Json;
      expect(saved.keys, {'accessToken', 'refreshToken'});
      expect(vault.values, hasLength(1));
      // Otra vez que se abra la app, sirven.
      api = client();
      expect((await finish(t, spend())).$1, isA<Json>());
    });

    check('si el teléfono no deja guardar, no gasta el permiso nuevo', (
      t,
    ) async {
      vault.full = true;
      for (var i = 0; i < 3; i++) {
        server.expireAccess();
        expect(
          (await finish(t, api.get('/me/devices'))).$1,
          isA<List<Object?>>(),
        );
      }
      // Se cierra la app: vuelve con el que alcanzó a quedar, y sirve.
      vault.full = false;
      server.expireAccess();
      api = client();
      expect((await finish(t, spend())).$1, isA<Json>());
      expect(closed, 0);
    });

    check('una sesión dañada es como no tenerla', (t) async {
      vault.values['api_session'] = '{"accessToken": ';
      api = client();
      expect((await finish(t, spend())).$1, fails('session_closed'));
    });

    check('si el almacén no responde, no la da por perdida', (t) async {
      vault.broken = true;
      api = client();
      expect((await finish(t, spend())).$1, fails('storage'));
      expect(closed, 0);
      vault.broken = false;
      expect((await finish(t, spend())).$1, isA<Json>());
    });
  });

  group('Cerrar sesión', () {
    check('no espera a nadie, y el servidor se entera', (t) async {
      server.delay = const Duration(seconds: 3);
      final (_, took) = await finish(t, api.signOut());
      expect(took, Duration.zero);
      expect(vault.values.keys, ['api_unclosed_sessions']);
      await t.pump(const Duration(seconds: 4));
      expect(ana.sessions.single.closed, isTrue);
      expect(vault.values, isEmpty);
    });

    check('sin internet, se lo dice después', (t) async {
      server.offline = true;
      await finish(t, api.signOut());
      await t.pump(const Duration(seconds: 6));
      expect(ana.sessions.single.closed, isFalse);
      // Al abrir la app otra vez.
      server.offline = false;
      api = client();
      await finish(t, api.tellSignOuts());
      expect(ana.sessions.single.closed, isTrue);
      expect(vault.values, isEmpty);
    });

    check('si el servidor no contesta, se rinde a los 5 segundos', (t) async {
      server.next(Fault.silent, times: 9);
      await finish(t, api.signOut());
      final (_, took) = await finish(t, api.tellSignOuts());
      expect(took.inSeconds, 5);
      expect(vault.values, contains('api_unclosed_sessions'));
      await t.pump(const Duration(seconds: 10));
    });
  });
}

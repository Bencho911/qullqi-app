import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/io_client.dart';
import 'package:inti/core/api/api_client.dart';
import 'package:inti/core/api/api_exception.dart';

import '../../helpers/fake_phone.dart';

/// Lo mismo que `api_client_test`, contra una conexión de verdad: cómo falla la
/// red del sistema no lo puede inventar un servidor falso.
void main() {
  late HttpServer server;
  late ApiClient api;

  /// Lo que hace con cada pedido, en orden. Después del último, responde bien.
  late List<FutureOr<void> Function(HttpRequest request)> steps;
  final keys = <String?>[];

  void answer(HttpRequest r, [Object json = const {'ok': true}]) {
    r.response
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(json));
    unawaited(r.response.close());
  }

  ApiClient client(int port, {int attempt = 500}) => ApiClient(
    base: Uri.parse('http://127.0.0.1:$port/api/'),
    http: IOClient(
      HttpClient()..connectionTimeout = const Duration(milliseconds: 400),
    ),
    storage: MemoryVault(),
    limit: const Duration(seconds: 4),
    attempt: Duration(milliseconds: attempt),
  );

  setUp(() async {
    keys.clear();
    steps = [];
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0)
      ..listen((r) async {
        keys.add(r.headers.value('idempotency-key'));
        await r.drain<void>();
        if (steps.isEmpty) return answer(r);
        await steps.removeAt(0)(r);
      });
    api = client(server.port);
    await api.openSession({'accessToken': 'a', 'refreshToken': 'r'});
  });

  tearDown(() => server.close(force: true));

  test('va a la ruta, con su permiso y sus datos en UTF-8', () async {
    late HttpRequest got;
    steps = [
      (r) {
        got = r;
        answer(r, {'dice': 'Ñoño'});
      },
    ];
    final json = await api.send('POST', '/accounts', body: {'name': 'Ñ'});
    expect(json, {'dice': 'Ñoño'});
    expect(got.uri.path, '/api/v1/accounts');
    expect(got.headers.value('authorization'), 'Bearer a');
    expect(got.headers.contentType?.mimeType, 'application/json');
  });

  test('si la conexión se corta después de llegar, repite con la misma '
      'llave', () async {
    steps = [
      (r) async =>
          (await r.response.detachSocket(writeHeaders: false)).destroy(),
    ];
    await api.send('POST', '/accounts', body: const {});
    expect(keys, hasLength(2));
    expect(keys.toSet(), hasLength(1));
  });

  test('si la respuesta se tranca a la mitad, la cancela y repite', () async {
    steps = [
      (r) async {
        r.response
          ..contentLength = 1000
          ..write('{"ok":');
        await r.response.flush();
      },
    ];
    expect(await api.send('POST', '/accounts', body: const {}), {'ok': true});
    expect(keys.toSet(), hasLength(1));
  });

  test('si nunca responde, no se sabe si quedó', () async {
    steps = [for (var i = 0; i < 20; i++) (_) {}];
    await expectLater(
      api.send('POST', '/accounts', body: const {}),
      throwsA(isA<TimeoutException>()),
    );
  });

  test('si no hay con quién conectarse, se sabe que no quedó', () async {
    final port = server.port;
    await server.close(force: true);
    api = client(port, attempt: 2000);
    await api.openSession({'accessToken': 'a', 'refreshToken': 'r'});
    await expectLater(
      api.send('POST', '/accounts', body: const {}),
      throwsA(isA<ApiException>().having((e) => e.code, 'code', 'offline')),
    );
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  });

  test('a quien manda a otro lado no le cree', () async {
    steps = [
      for (var i = 0; i < 3; i++)
        (r) => unawaited(
          r.response.redirect(Uri.parse('http://127.0.0.1:1/entrar')),
        ),
    ];
    await expectLater(
      api.get('/changes'),
      throwsA(isA<ApiException>().having((e) => e.code, 'code', 'offline')),
    );
  });
}

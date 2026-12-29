import 'dart:async';
import 'dart:convert';
import 'dart:io'
    show HandshakeException, HttpClient, IOException, SocketException;
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart' show IOClient;

import 'package:inti/core/api/api_config.dart';
import 'package:inti/core/api/api_exception.dart';
import 'package:inti/core/api/json.dart';
import 'package:inti/core/data/one_step.dart';
import 'package:inti/core/data/uuid.dart';

/// El almacén seguro del teléfono: la sesión y la llave de la copia.
final secureStorageProvider = Provider<FlutterSecureStorage>(
  (ref) => const FlutterSecureStorage(),
);

/// Por dónde salen los pedidos. Las pruebas ponen aquí un servidor falso.
final httpClientProvider = Provider<http.Client>((ref) {
  final client = IOClient(
    // Si ni siquiera se pudo conectar, se sabe que el pedido no salió.
    HttpClient()..connectionTimeout = const Duration(seconds: 10),
  );
  ref.onDispose(client.close);
  return client;
});

/// El servidor de Inti, o `null` si la app corre con la demostración.
final apiClientProvider = Provider<ApiClient?>((ref) {
  final base = ref.watch(apiBaseUrlProvider);
  return base == null
      ? null
      : ApiClient(
          base: base,
          http: ref.watch(httpClientProvider),
          storage: ref.watch(secureStorageProvider),
        );
});

/// Los dos permisos de una sesión: el corto firma cada pedido y el largo lo
/// cambia por otro par cuando vence.
class _Session {
  _Session(this.access, this.refresh);

  _Session.fromJson(Json json)
    : this(json['accessToken']! as String, json['refreshToken']! as String);

  String access;
  String refresh;

  /// La renovación en camino, si hay.
  Future<void>? renewing;

  /// El servidor ya no la recibe.
  bool closed = false;

  Json toJson() => {'accessToken': access, 'refreshToken': refresh};
}

/// Lo que respondió nuestro servidor.
class _Reply {
  const _Reply(this.json, [this.error]);

  final Object? json;
  final ApiException? error;
}

/// Habla con el servidor. Las rutas están en su `docs/CONTRATO.md`.
///
/// Con mala señal lo que más se pierde es la respuesta: el cambio quedó y el
/// teléfono no se enteró. Por eso repite el mismo envío con la misma llave, que
/// el servidor no hace dos veces. Todo termina en [limit]:
///
/// - Con la respuesta.
/// - Con [ApiException], si se sabe que no quedó.
/// - Con [TimeoutException], si no se sabe. La app lo dice así.
///
/// Los cambios casi siempre se piden con `ServerCopy.change`, que además deja a
/// la vista lo que respondió el servidor.
class ApiClient {
  ApiClient({
    required this.base,
    required this._http,
    required this._storage,
    this.limit = const Duration(seconds: 40),
    this.attempt = const Duration(seconds: 20),
  });

  final Uri base;
  final http.Client _http;
  final FlutterSecureStorage _storage;

  /// Lo que puede durar una operación completa, con sus repeticiones. Es menos
  /// que lo que espera una pantalla (`busyLimit`).
  final Duration limit;

  /// Lo que se espera cada intento.
  final Duration attempt;

  /// Cuando el servidor dice que la sesión ya no sirve.
  void Function()? onClosed;

  /// Los dos permisos van en un solo valor: si el teléfono cierra la app en la
  /// mitad, no puede quedar uno nuevo con el otro ya gastado.
  static const _sessionKey = 'api_session';

  /// Sesiones que se cerraron sin internet: falta decírselo al servidor.
  static const _unclosedKey = 'api_unclosed_sessions';

  /// Cuánto se espera antes de repetir.
  static const _pauses = [
    Duration(seconds: 1),
    Duration(seconds: 1),
    Duration(seconds: 3),
    Duration(seconds: 5),
  ];

  /// Intentos cuando repetir no aclara nada: se sabe que no quedó.
  static const _tries = 3;

  Future<_Session?>? _saved;

  // ---------------------------------------------------------------- Pedidos

  /// Lee algo de la persona.
  Future<Object?> get(String path, {Map<String, String>? query}) =>
      _ask('GET', path, query: query, signed: true);

  /// Pide un cambio. [key] es el número del envío (ver `RequestKey`): repetirlo
  /// con el mismo no lo hace otra vez. Sin él, cada llamada es otro cambio.
  Future<Object?> send(
    String method,
    String path, {
    Object? body,
    String? key,
  }) => _ask(method, path, body: body, key: key ?? newUuid(), signed: true);

  /// Las rutas de `/auth`, que no llevan sesión. Repetirlas no hace daño.
  Future<Object?> unsigned(String path, Json body) =>
      _ask('POST', path, body: body, signed: false);

  Future<Object?> _ask(
    String method,
    String path, {
    required bool signed,
    Map<String, String>? query,
    Object? body,
    String? key,
    Duration? within,
  }) async {
    // Uno solo para todo: los intentos, las esperas y la renovación.
    final over = Completer<void>();
    final clock = Timer(within ?? limit, over.complete);
    try {
      return await _insist(
        method,
        base.replace(
          path: '${base.path.replaceFirst(RegExp(r'/$'), '')}/v1$path',
          queryParameters: query,
        ),
        body: body == null ? null : utf8.encode(jsonEncode(body)),
        key: key,
        signed: signed,
        over: over,
      );
    } finally {
      clock.cancel();
    }
  }

  Future<Object?> _insist(
    String method,
    Uri url, {
    required bool signed,
    required Completer<void> over,
    List<int>? body,
    String? key,
  }) async {
    final session = signed ? await _session() : null;
    if (signed && session == null) throw const ApiException.sessionClosed();
    // Un cambio pudo llegar y perderse solo la respuesta. Desde ahí, que un
    // intento falle ya no quiere decir que no quedó.
    var doubt = false;
    var renewals = 0;
    for (var tried = 1; ; tried++) {
      if (over.isCompleted) throw TimeoutException('Sin respuesta', limit);
      final access = session?.access;
      final reply = await _try(method, url, body, key, access, over.future);
      if (reply is _Reply) {
        final error = reply.error;
        if (error == null) return reply.json;
        if (session != null && error.status == 401) {
          if (error.sessionIsClosed) {
            await _close(session);
            throw error;
          }
          // Dos veces: la primera pudo cruzarse con otra renovación.
          if (renewals++ < 2) {
            await _renew(session, access, over.future, doubt: doubt);
            continue;
          }
        }
        // Lo que se arregla solo: está ocupado, o falló de su lado.
        final passing = error.status >= 500 || (doubt && error.status == 429);
        final wait = error.wait ?? Duration.zero;
        if (!passing || !doubt && (tried >= _tries || wait > _pauses.last)) {
          throw error;
        }
        await _pause(tried, over.future, atLeast: wait);
        continue;
      }
      doubt |= key != null && reply != _Lost.neverLeft;
      if (!doubt && tried >= _tries) throw const ApiException.offline();
      await _pause(tried, over.future);
    }
  }

  static Future<void> _pause(
    int tried,
    Future<void> over, {
    Duration atLeast = Duration.zero,
  }) async {
    final usual = _pauses[math.min(tried, _pauses.length) - 1];
    final wait = Completer<void>();
    final timer = Timer(usual > atLeast ? usual : atLeast, wait.complete);
    await Future.any([wait.future, over]);
    timer.cancel();
  }

  /// Un intento: un [_Reply], o cómo se perdió ([_Lost]).
  Future<Object> _try(
    String method,
    Uri url,
    List<int>? body,
    String? key,
    String? access,
    Future<void> over,
  ) async {
    final tired = Completer<void>();
    final timer = Timer(attempt, tired.complete);
    // Al vencerse se cancela el envío: una respuesta que llegue después no
    // puede cruzarse con la del siguiente.
    final stop = Future.any([tired.future, over]);
    try {
      final request = http.AbortableRequest(method, url, abortTrigger: stop)
        // Quien manda a otro lado no es nuestro servidor.
        ..followRedirects = false
        ..headers.addAll({
          'accept': 'application/json',
          if (body != null) 'content-type': 'application/json',
          if (access != null) 'authorization': 'Bearer $access',
          'idempotency-key': ?key,
        });
      if (body != null) request.bodyBytes = body;
      final answer = await Future.any<http.Response?>([
        _http.send(request).then(http.Response.fromStream),
        // Mientras se conecta, el envío no se deja cancelar.
        stop.then((_) => null),
      ]);
      return (answer == null ? null : _read(answer)) ?? _Lost.onTheWay;
    } on HandshakeException {
      // No es el servidor de Inti (el portal de un wifi, casi siempre).
      return _Lost.neverLeft;
    } on SocketException catch (e) {
      return _neverLeft(e) ? _Lost.neverLeft : _Lost.onTheWay;
    } on IOException {
      return _Lost.onTheWay;
    } on http.ClientException {
      return _Lost.onTheWay;
    } finally {
      timer.cancel();
    }
  }

  /// `null` si no respondió nuestro servidor, sino algo en el camino: no dice
  /// si lo que se pidió alcanzó a llegar.
  static _Reply? _read(http.Response answer) {
    final Object? json;
    try {
      final body = answer.bodyBytes;
      json = body.isEmpty ? null : jsonDecode(utf8.decode(body));
    } on FormatException {
      return null;
    }
    if (answer.statusCode ~/ 100 == 2) return _Reply(json);
    if (json is! Json || json['code'] is! String) return null;
    final seconds = int.tryParse(answer.headers['retry-after'] ?? '');
    final error = ApiException(
      answer.statusCode,
      json['code']! as String,
      json['message'] as String? ?? 'Algo falló. Vuelve a intentarlo.',
      details: json['details'] as Json? ?? const {},
      wait: seconds == null ? null : Duration(seconds: seconds),
    );
    if (error.code == 'invalid_input') {
      // Es un error nuestro. Sin la dirección, que lleva ids de la persona.
      debugPrint(
        'El servidor no entendió un envío: ${error.details['fields']} '
        '(${json['requestId']})',
      );
    }
    return _Reply(null, error);
  }

  /// Si se sabe que no alcanzó a salir: no encontró la dirección o no hubo con
  /// quién conectarse. Una conexión que se corta sí pudo entregarlo.
  static bool _neverLeft(SocketException e) =>
      e.message.startsWith('Failed host lookup') ||
      e.message.startsWith('HTTP connection timed out') ||
      _unreachable.contains(e.osError?.errorCode);

  /// Conexión rechazada, sin red o sin ruta, en Android, iPhone y Windows.
  static const _unreachable = {
    111, 101, 100, 113, //
    61, 51, 50, 65, //
    10061, 10051, 10050, 10065, 1225, 1231, 1232,
  };

  // ----------------------------------------------------------------- Sesión

  /// La sesión guardada. Se lee una sola vez: el almacén seguro es lento.
  Future<_Session?> _session() async {
    final reading = _saved ??= _readSession();
    try {
      return await reading;
    } on Object {
      // Puede ser de un momento (el teléfono recién encendido).
      if (identical(_saved, reading)) _saved = null;
      throw const ApiException(
        0,
        'storage',
        'Este teléfono no nos dejó leer tu sesión. Reinícialo e intenta de '
            'nuevo.',
      );
    }
  }

  Future<_Session?> _readSession() async {
    final saved = await _storage.read(key: _sessionKey);
    if (saved == null) return null;
    try {
      return _Session.fromJson(jsonDecode(saved) as Json);
    } on Object {
      return null; // Quedó dañada: es como no tenerla.
    }
  }

  /// Si este teléfono tiene una sesión guardada.
  Future<bool> get signedIn async => await _session() != null;

  /// Guarda la sesión que acaba de abrir el servidor. Termina cuando ya se
  /// puede usar: lo que sigue es pedir los datos de la persona.
  Future<void> openSession(Json answer) async {
    final session = _Session.fromJson(answer);
    _saved = Future.value(session);
    await _keep(session);
  }

  /// La guarda. Si el teléfono no deja, sirve mientras la app esté abierta.
  Future<bool> _keep(_Session session) async {
    try {
      await _storage.write(
        key: _sessionKey,
        value: jsonEncode(session.toJson()),
      );
      return true;
    } on Object catch (e) {
      debugPrint('No se pudo guardar la sesión: ${e.runtimeType}');
      return false;
    }
  }

  /// Cambia los permisos por unos nuevos, si nadie lo hizo ya desde que se usó
  /// [access].
  ///
  /// De a una: cada permiso largo sirve una vez. Si varios lo gastaran juntos,
  /// el servidor creería que alguien lo copió y cerraría la sesión.
  Future<void> _renew(
    _Session session,
    String? access,
    Future<void> over, {
    required bool doubt,
  }) async {
    if (session.access != access) return;
    final renewal = session.renewing ??= _exchange(session).whenComplete(() {
      session.renewing = null;
    });
    try {
      await Future.any([renewal, over]);
    } on ApiException catch (e) {
      // El primer intento pudo quedar: que no se pueda renovar no lo desmiente.
      if (doubt && !e.sessionIsClosed) {
        throw TimeoutException('Sin respuesta', limit);
      }
      rethrow;
    }
  }

  Future<void> _exchange(_Session session) async {
    final _Session renewed;
    try {
      final answer = await unsigned('/auth/refresh', {
        'refreshToken': session.refresh,
      });
      renewed = _Session.fromJson(answer! as Json);
    } on ApiException catch (e) {
      // Es el único motivo para olvidarla: con el servidor caído o sin red,
      // sacar a la persona sería peor.
      if (e.sessionIsClosed) await _close(session);
      rethrow;
    }
    session.access = renewed.access;
    // El largo no se usa hasta que quede guardado: si la app se cerrara, la
    // próxima vez volvería al anterior, y el servidor creería que alguien lo
    // copió. Mientras tanto, el anterior todavía sirve para renovar.
    if (identical(await _saved, session) && await _keep(renewed)) {
      session.refresh = renewed.refresh;
    }
  }

  /// Renueva ya los permisos. Va antes de lo que no se puede repetir con otra
  /// sesión, como eliminar la cuenta.
  Future<void> renew() async {
    final session = await _session();
    if (session == null) throw const ApiException.sessionClosed();
    await _renew(
      session,
      session.access,
      Completer<void>().future,
      doubt: false,
    );
  }

  /// La sesión ya no sirve. Si entre tanto se abrió otra, esa no se toca.
  Future<void> _close(_Session session) async {
    // Varios pedidos se pueden enterar a la vez.
    if (session.closed) return;
    session.closed = true;
    if (!identical(await _saved, session)) return;
    await forgetSession();
    onClosed?.call();
  }

  /// Olvida la sesión de este teléfono, sin decírselo al servidor.
  Future<void> forgetSession() async {
    _saved = Future.value();
    try {
      await _storage.delete(key: _sessionKey);
    } on Object catch (e) {
      debugPrint('No se pudo borrar la sesión: ${e.runtimeType}');
    }
  }

  /// Cierra la sesión aquí de una vez, y se lo dice al servidor aparte: nadie
  /// se queda esperando para salir. Sin internet, se lo dice después.
  Future<void> signOut() async {
    try {
      final session = await _session();
      if (session != null) {
        await _unclosed((all) => all.add(session.refresh));
      }
    } on Object catch (e) {
      debugPrint('No se pudo anotar la sesión por cerrar: ${e.runtimeType}');
    }
    await forgetSession();
    unawaited(tellSignOuts());
  }

  final InLine _unclosedLine = InLine();

  /// Lee las sesiones por cerrar y guarda lo que les cambie [change].
  Future<List<String>> _unclosed([void Function(List<String> all)? change]) =>
      _unclosedLine.run(() async {
        final saved = await _storage.read(key: _unclosedKey);
        final all = [
          if (saved != null) ...(jsonDecode(saved) as List).cast<String>(),
        ];
        if (change == null) return all;
        change(all);
        await (all.isEmpty
            ? _storage.delete(key: _unclosedKey)
            : _storage.write(key: _unclosedKey, value: jsonEncode(all)));
        return all;
      });

  /// Le dice al servidor qué sesiones se cerraron en este teléfono. Lo que no
  /// se pueda queda para la próxima.
  Future<void> tellSignOuts() async {
    try {
      for (final refresh in await _unclosed()) {
        if (await _told(refresh)) {
          await _unclosed((all) => all.remove(refresh));
        }
      }
    } on Object catch (e) {
      debugPrint('No se pudo leer qué sesión cerrar: ${e.runtimeType}');
    }
  }

  Future<bool> _told(String refresh) async {
    try {
      await _ask(
        'POST',
        '/auth/sign-out',
        body: {'refreshToken': refresh},
        signed: false,
        within: const Duration(seconds: 5),
      );
      return true;
    } on ApiException catch (e) {
      // Si ni siquiera la entiende, no hay nada que cerrar.
      return e.status >= 400 && e.status < 429;
    } on TimeoutException {
      return false;
    }
  }
}

/// Cómo se perdió un intento.
enum _Lost {
  /// No hubo conexión: el pedido no salió del teléfono.
  neverLeft,

  /// Salió y no volvió nada: pudo llegar.
  onTheWay,
}

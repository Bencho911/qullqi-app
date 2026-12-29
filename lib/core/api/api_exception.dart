import 'package:flutter/foundation.dart' show immutable;

import 'package:inti/core/api/json.dart';

/// Una falla que ya trae, en palabras de la persona, qué pasó y qué hacer.
abstract interface class Explained implements Exception {
  /// `null` si lo dice mejor la pantalla donde pasó.
  String? get explanation;
}

/// Lo que se pidió no quedó hecho: el servidor dijo que no, o no hubo cómo
/// llegar a él. Si no se sabe, no es esto sino un `TimeoutException`.
@immutable
class ApiException implements Explained {
  const ApiException(
    this.status,
    this.code,
    this.message, {
    this.details = const {},
    this.wait,
  });

  /// El teléfono no pudo hablar con el servidor.
  const ApiException.offline()
    : this(
        0,
        'offline',
        'No hay conexión con Inti. Revisa tu internet y vuelve a intentarlo.',
      );

  /// La sesión ya no sirve: hay que entrar otra vez.
  const ApiException.sessionClosed()
    : this(401, 'session_closed', 'Tu sesión se cerró. Entra otra vez.');

  /// El estado HTTP; 0 si no hubo respuesta.
  final int status;

  /// Con esto decide la app.
  final String code;

  /// En español, para mostrarlo.
  final String message;
  final Json details;

  /// Cuánto pidió esperar el servidor antes de insistir.
  final Duration? wait;

  bool get sessionIsClosed => status == 401 && code == 'session_closed';

  /// Lo que el servidor sabe decir mejor que la pantalla: que ya hay una
  /// cuenta con ese correo, que esa factura ya se pagó. De una falla de la red
  /// o nuestra, la pantalla ya dice qué no se guardó.
  @override
  String? get explanation => status > 401 && status < 500 ? message : null;

  @override
  String toString() => 'ApiException($status, $code)';
}

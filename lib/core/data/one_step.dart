import 'dart:async';

/// Una fila: lo que se pide corre completo, de a uno y en ese orden.
///
/// El botón ocupado (`BusyAction`) evita el doble toque en una pantalla. Esto
/// evita que se crucen dos decisiones tomadas en sitios distintos.
///
/// Cuenta con que toda solicitud termina, bien o mal: el límite de espera lo
/// pone quien habla con el servidor, que además la cancela. Puesto aquí, la
/// respuesta que llega tarde se sumaría a la del reintento, y el saldo se
/// movería dos veces.
class InLine {
  /// El turno del último que llegó.
  Completer<void>? _last;

  /// Lo último que se pidió, si se puede reconocer.
  ({Object request, Future<Object?> result})? _latest;

  /// Si hay algo en camino.
  bool get busy => _last != null;

  /// Corre [body] cuando termine lo que ya se pidió. Si lo de antes falla, lo
  /// sabe quien lo pidió.
  ///
  /// [request] dice qué es ("cobrar esa factura en esa cuenta"). Si es lo mismo
  /// que lo último que se pidió, y sigue en camino, es un doble toque: no se
  /// repite, y los dos reciben el mismo resultado.
  ///
  /// Dentro de [body] no se pide otro turno: esperaría al suyo.
  Future<T> run<T>(Future<T> Function() body, {Object? request}) {
    final latest = _latest;
    if (request != null && latest != null && latest.request == request) {
      return latest.result as Future<T>;
    }
    final result = _inTurn(body);
    _latest = request == null ? null : (request: request, result: result);
    return result;
  }

  Future<T> _inTurn<T>(Future<T> Function() body) async {
    final ahead = _last?.future;
    final turn = _last = Completer<void>();
    try {
      if (ahead != null) await ahead;
      return await body();
    } finally {
      if (identical(_last, turn)) {
        _last = null;
        _latest = null;
      }
      turn.complete();
    }
  }
}

/// Deshace lo que se acaba de guardar. Lo devuelve quien lo guardó, que sabe
/// con qué se deshace.
typedef Undo = Future<void> Function();

/// Lo que la app tiene a la vista de un repositorio, o `null` si no ha llegado
/// o no se pudo actualizar. Evita volver a pedir lo que ya se sabe.
typedef Seen<T> = List<T>? Function();

/// Pide [ask]. Si falla, mira con [done] si de todos modos quedó: pudo perderse
/// solo la respuesta, y repetirlo o deshacerlo sería peor.
Future<void> askOnce(
  Future<void> Function() ask, {
  required Future<bool> Function() done,
}) async {
  try {
    await ask();
  } on Object {
    // Si tampoco se puede mirar, es que no quedó.
    if (!await done().onError((_, _) => false)) rethrow;
  }
}

/// Lo que hay ahora en un repositorio: el primer valor de su flujo.
///
/// Como `stream.first`, pero responde en cuanto llega el valor, sin esperar a
/// que el flujo termine de cerrarse.
Future<T> currentOf<T>(Stream<T> stream) {
  final value = Completer<T>();
  late final StreamSubscription<T> subscription;
  subscription = stream.listen(
    (v) {
      if (value.isCompleted) return;
      value.complete(v);
      unawaited(subscription.cancel());
    },
    onError: (Object e, StackTrace s) {
      if (value.isCompleted) return;
      value.completeError(e, s);
      unawaited(subscription.cancel());
    },
    onDone: () {
      if (value.isCompleted) return;
      value.completeError(StateError('El repositorio se cerró sin datos'));
    },
  );
  return value.future;
}

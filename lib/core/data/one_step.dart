import 'dart:async';

/// Una acción a la vez por documento (una factura, una cotización).
///
/// Si la misma acción ya está en camino, el segundo llamado espera su
/// resultado en vez de repetirla. Si es otra (deshacer lo que apenas se está
/// guardando), espera su turno: responder con el resultado ajeno sería decir
/// que quedó hecho algo que no se hizo.
///
/// El botón ocupado (`BusyAction`) evita el doble toque en una pantalla; esto
/// lo evita aunque la acción se pida desde dos sitios.
class OneAtATime {
  final _running = <String, ({String action, Future<Object?> result})>{};

  Future<T> run<T>(
    String document,
    String action,
    Future<T> Function() body,
  ) async {
    while (true) {
      final running = _running[document];
      if (running == null) break;
      if (running.action == action) return await running.result as T;
      // Si la otra falla, lo sabe quien la pidió.
      await running.result.then<void>((_) {}, onError: (_) {});
    }
    final result = body();
    _running[document] = (action: action, result: result);
    try {
      return await result;
    } finally {
      _running.remove(document);
    }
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

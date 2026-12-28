/// El número de un envío, para que reintentar no lo repita.
///
/// Si la respuesta se pierde después de guardar, la persona vuelve a tocar el
/// botón: con el mismo número, el servidor devuelve lo que ya guardó. Mientras
/// lo escrito sea igual, el número es el mismo; si cambia algo, es otro envío.
///
/// ```dart
/// final _request = RequestKey();
/// repo.create(..., requestId: _request.of((client, concept, base)));
/// ```
class RequestKey {
  static int _made = 0;

  Object? _data;
  String? _id;

  /// Cuántas veces se ha pedido: solo la última dice con qué respuestas queda.
  int asked = 0;

  /// [data] junta todo lo que se envía; un registro `(a, b, c)` sirve.
  String of(Object data) {
    if (_id == null || data != _data) {
      _data = data;
      _id = '${DateTime.now().microsecondsSinceEpoch}-${_made++}';
    }
    return _id!;
  }

  /// Ya quedó: lo que siga es otro envío, aunque diga lo mismo.
  void renew() {
    _data = null;
    _id = null;
  }
}

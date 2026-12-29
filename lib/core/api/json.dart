import 'package:inti/core/clock/colombia.dart';

/// Un objeto JSON.
typedef Json = Map<String, Object?>;

/// Leer lo que manda el servidor sin que un dato nuevo tumbe la lista.
extension ReadJson on Json {
  /// Uno de [values], por el nombre que tiene en el servidor. El que esta
  /// versión de la app no conozca es [orElse].
  T pick<T>(String key, Map<String, T> values, {required T orElse}) =>
      values[this[key]] ?? orElse;

  /// Pesos enteros, o `null` si no viene.
  int? pesos(String key) => (this[key] as num?)?.toInt();

  double? decimal(String key) => (this[key] as num?)?.toDouble();

  /// Cuándo pasó algo, con la hora de Colombia.
  DateTime? instant(String key) => switch (this[key]) {
    final String iso => readInstant(iso),
    _ => null,
  };

  /// Un día, sin hora.
  DateTime? day(String key) => switch (this[key]) {
    final String day => readDay(day),
    _ => null,
  };
}

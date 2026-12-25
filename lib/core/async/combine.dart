import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderBase;

/// Une varias fuentes en un solo resultado.
///
/// - Si a alguna le falta su primer dato, carga; si además falló, es error.
/// - Si todas tienen datos, arma el resultado, aunque la última actualización
///   de una haya fallado: lo que ya se veía no se borra (ver [anyStale]).
///
/// Es la forma de no mostrar una cifra calculada con lo que alcanzó a llegar:
/// un "disponible" sin las cuentas por pagar miente.
AsyncValue<T> combineAsync<T>(
  List<AsyncValue<Object?>> sources,
  T Function() build,
) {
  for (final v in sources) {
    if (v.hasError && !v.hasValue) {
      return AsyncError<T>(v.error!, v.stackTrace ?? StackTrace.empty);
    }
  }
  if (sources.any((v) => !v.hasValue)) return AsyncLoading<T>();
  return AsyncData<T>(build());
}

/// Si alguna fuente no se pudo actualizar y se está viendo lo anterior.
bool anyStale(List<AsyncValue<Object?>> sources) =>
    sources.any((v) => v.hasError && v.hasValue);

/// Vuelve a pedir todas las fuentes de una pantalla.
void retryAll(WidgetRef ref, Iterable<ProviderBase<Object?>> sources) {
  for (final s in sources) {
    ref.invalidate(s);
  }
}

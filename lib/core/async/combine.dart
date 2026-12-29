import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart'
    show ProviderBase, ProviderException;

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
  final failed = sources.where((v) => v.failed);
  if (failed.isNotEmpty) {
    return _failure(failed.first, retrying: failed.any((v) => v.isLoading));
  }
  if (sources.any((v) => !v.hasValue)) return AsyncLoading<T>();
  return AsyncData<T>(build());
}

AsyncValue<T> _failure<T>(AsyncValue<Object?> v, {required bool retrying}) {
  final failure = AsyncError<T>(v.error!, v.stackTrace ?? StackTrace.empty);
  if (!retrying) return failure;
  // Es la única forma de decir "falló y se está volviendo a pedir": Riverpod
  // la usa por dentro, pero no la expone.
  // ignore: invalid_use_of_internal_member
  return AsyncLoading<T>().copyWithPrevious(failure);
}

extension AsyncState<T> on AsyncValue<T> {
  /// Falló y no hay nada anterior que mostrar.
  bool get failed => hasError && !hasValue;

  /// El dato, si es el de ahora: ni se está pidiendo otra vez ni falló la
  /// última actualización.
  T? get upToDate => hasValue && !hasError && !isLoading ? value : null;

  /// El estado que se pinta. Mientras Riverpod reintenta, una falla se ve como
  /// carga: la persona miraría bloques grises sin saber que algo falló. Aquí
  /// una falla es un `AsyncError` desde el primer momento, con `isLoading` si
  /// se está volviendo a pedir.
  AsyncValue<T> get settled =>
      failed ? _failure<T>(this, retrying: isLoading) : this;
}

/// Cuántas veces y cada cuánto se vuelve a pedir solo lo que falló. Pocas: la
/// persona ya lo sabe y tiene cómo reintentar. Un error de programación no se
/// arregla repitiendo.
Duration? retryPolicy(int count, Object error) =>
    count >= 2 || error is Error || error is ProviderException
    ? null
    : Duration(seconds: 1 + count);

/// Si alguna fuente no se pudo actualizar y se está viendo lo anterior.
bool anyStale(List<AsyncValue<Object?>> sources) =>
    sources.any((v) => v.hasError && v.hasValue);

/// Vuelve a pedir todas las fuentes de una pantalla.
void retryAll(WidgetRef ref, Iterable<ProviderBase<Object?>> sources) {
  sources.forEach(ref.invalidate);
}

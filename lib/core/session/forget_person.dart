import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderBase;
import 'package:go_router/go_router.dart';

import 'package:inti/core/session/session.dart';
import 'package:inti/core/storage/prefs.dart';

/// Ajustes que son del teléfono y no de la persona.
const Set<String> _ofThePhone = {'theme_mode', 'haptics'};

/// Cuánto se esperan los datos de quien entra.
const Duration _patience = Duration(seconds: 20);

/// Lo que sostiene la app y no guarda nada de nadie: la sesión, las pantallas
/// y si hay internet.
bool _isTheApp(ProviderBase<Object?> p) =>
    p == sharedPreferencesProvider ||
    p == sessionProvider ||
    p is ProviderBase<GoRouter> ||
    p is ProviderBase<AsyncValue<bool>>;

bool _loads(ProviderBase<Object?> p) =>
    p is StreamProvider ||
    p is FutureProvider ||
    p is AsyncNotifierProvider ||
    p is StreamNotifierProvider;

/// Apaga la lectura de avisos del banco, que sigue con la app cerrada. Con
/// `erase`, además borra lo que guardó. La pone `main`, que conoce al lector.
final stopReadingProvider = Provider<Future<void> Function({bool erase})>(
  (_) => ({erase = false}) async {},
);

/// Borra de este teléfono lo que era de la persona: su documento, sus reglas,
/// sus ajustes, lo que ya respondió, los avisos de sus bancos, lo que se le
/// muestra al widget y todo lo que la app tiene en memoria.
///
/// No lleva una lista de qué borrar sino de qué se queda: lo que se agregue
/// mañana también se olvida, sin que nadie tenga que acordarse.
Future<void> forgetPerson(ProviderContainer container) async {
  // Primero el lector: si no se pudo apagar no entra nadie, porque los avisos
  // de quien llega le quedarían a quien se fue.
  await container.read(stopReadingProvider)(erase: true);
  final prefs = container.read(sharedPreferencesProvider);
  // De una vez, sin esperar entre uno y otro: nada se alcanza a leer a medio
  // borrar.
  final erased = [
    for (final key in prefs.getKeys())
      if (!_ofThePhone.contains(key)) prefs.remove(key),
  ];
  _release(container);
  await Future.wait(erased);
}

List<ProviderBase<Object?>> _release(ProviderContainer container) {
  final personal = [
    for (final active in container.allProviders())
      if (!_isTheApp(active.provider)) active.provider,
  ]..forEach(container.invalidate);
  return personal;
}

/// Espera a que cada dato en memoria sea de quien entra.
///
/// Al soltar un proveedor, Riverpod conserva su valor anterior mientras llega
/// el nuevo, y también si el nuevo falla: por un momento (o sin internet, todo
/// el tiempo) se vería la plata de otra persona. Por eso nadie entra hasta que
/// todos traigan lo suyo; si alguno no puede, falla.
Future<void> replaceMemory(ProviderContainer container) async {
  final waiting = <Future<void>>[];
  final open = <ProviderSubscription<Object?>>[];
  for (final p in _release(container).where(_loads)) {
    final answer = Completer<void>();
    waiting.add(answer.future);
    open.add(
      container.listen<Object?>(p, (_, v) {
        if (answer.isCompleted || v is! AsyncValue || v.isLoading) return;
        if (v.hasError && v.hasValue) {
          answer.completeError(v.error!, v.stackTrace);
        } else {
          answer.complete();
        }
      }, fireImmediately: true),
    );
  }
  try {
    await Future.wait(waiting).timeout(_patience);
  } finally {
    for (final s in open) {
      s.close();
    }
  }
}

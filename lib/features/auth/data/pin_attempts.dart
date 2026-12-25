import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/storage/prefs.dart';

/// Cuántas veces seguidas no coincidió el PIN al desbloquear. Se recuerda en el
/// teléfono: cerrar la app y volver a abrirla no regala más intentos.
final pinAttemptsProvider = NotifierProvider<PinAttemptsNotifier, int>(
  PinAttemptsNotifier.new,
);

class PinAttemptsNotifier extends Notifier<int> {
  static const _key = 'pin_failed';

  @override
  int build() => ref.read(sharedPreferencesProvider).getInt(_key) ?? 0;

  Future<void> fail() async {
    state = state + 1;
    await ref.read(sharedPreferencesProvider).setInt(_key, state);
  }

  Future<void> reset() async {
    if (state == 0) return;
    state = 0;
    await ref.read(sharedPreferencesProvider).remove(_key);
  }
}

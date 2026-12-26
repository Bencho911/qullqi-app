import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/storage/prefs.dart';

/// Si todavía hay que enseñar que la gráfica del Inicio se toca y se arrastra.
/// Deja de salir la primera vez que se usa, y se recuerda en el teléfono.
final horizonHintProvider = NotifierProvider<HorizonHintNotifier, bool>(
  HorizonHintNotifier.new,
);

class HorizonHintNotifier extends Notifier<bool> {
  static const _key = 'horizon_used';

  @override
  bool build() => !(ref.read(sharedPreferencesProvider).getBool(_key) ?? false);

  /// La persona ya la movió: no hace falta decirlo más.
  Future<void> learned() async {
    if (!state) return;
    state = false;
    await ref.read(sharedPreferencesProvider).setBool(_key, true);
  }
}

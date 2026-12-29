import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/phone/phone_theme.dart';
import 'package:inti/core/storage/prefs.dart';

/// Tema elegido por la persona (día, noche o el del teléfono). Se recuerda.
/// Sin elegir, sigue al teléfono.
final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(
  ThemeModeNotifier.new,
);

class ThemeModeNotifier extends Notifier<ThemeMode> {
  static const _key = 'theme_mode';

  @override
  ThemeMode build() {
    final saved = ref.read(sharedPreferencesProvider).getString(_key);
    return ThemeMode.values.firstWhere(
      (m) => m.name == saved,
      // La pantalla de arranque ya sale de día o de noche según el teléfono:
      // abrir siempre de día haría un destello blanco a las once de la noche.
      orElse: () => ThemeMode.system,
    );
  }

  Future<void> select(ThemeMode mode) async {
    state = mode;
    await ref.read(sharedPreferencesProvider).setString(_key, mode.name);
    await ref.read(phoneThemeProvider).remember(mode);
  }
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Le cuenta al teléfono la apariencia elegida en Inti, para que la pantalla de
/// arranque, que dibuja el sistema antes que la app, salga de día o de noche
/// como todo lo demás. Solo Android 12 o posterior deja; en iPhone el arranque
/// sigue siempre al teléfono.
abstract interface class PhoneTheme {
  Future<void> remember(ThemeMode mode);
}

class NativePhoneTheme implements PhoneTheme {
  const NativePhoneTheme();

  /// Lo atiende `MainActivity.kt`.
  static const _channel = MethodChannel('co.inti.app/telefono');

  @override
  Future<void> remember(ThemeMode mode) async {
    try {
      await _channel.invokeMethod<void>('tema', mode.name);
    } on PlatformException {
      // El arranque sigue al teléfono: no hay nada que decirle a la persona.
    } on MissingPluginException {
      // Lo mismo.
    }
  }
}

final phoneThemeProvider = Provider<PhoneTheme>(
  (_) => const NativePhoneTheme(),
);

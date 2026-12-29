import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/storage/prefs.dart';

/// Mapa de vibraciones de Inti: cada hecho tiene una intensidad fija.
///
/// Las pantallas nombran lo que pasó ("se eligió", "se guardó"), nunca una
/// intensidad. Un hecho, una vibración, en el momento en que cambia el estado:
/// los avisos breves ya vibran, no hay que sumar otra. Hay un solo
/// interruptor (Perfil → Preferencias).
abstract final class Haptics {
  /// Encendido por defecto; lo cambia [hapticsEnabledProvider].
  static bool enabled = true;

  static void _fire(Future<void> Function() effect) {
    if (enabled) unawaited(effect());
  }

  /// Elegir una opción, escribir una cifra, cruzar un pago al arrastrar.
  static void select() => _fire(HapticFeedback.selectionClick);

  /// Algo quedó hecho: guardar, mover, confirmar una fila.
  static void commit() => _fire(HapticFeedback.lightImpact);

  /// Falta algo o la tecla no cabe. Leve: acompaña, no castiga.
  static void reject() => _fire(HapticFeedback.lightImpact);

  /// Salió bien algo que importaba: plata movida, meta cumplida, todo en
  /// orden.
  static void success() => _fire(HapticFeedback.successNotification);

  /// Falló algo que la persona tiene que saber: PIN errado, el banco rechazó.
  static void failure() => _fire(HapticFeedback.errorNotification);
}

/// Si la app vibra al tocar. Se recuerda en el teléfono.
final hapticsEnabledProvider = NotifierProvider<HapticsEnabledNotifier, bool>(
  HapticsEnabledNotifier.new,
);

class HapticsEnabledNotifier extends Notifier<bool> {
  static const _key = 'haptics';

  @override
  bool build() {
    final on = ref.read(sharedPreferencesProvider).getBool(_key) ?? true;
    Haptics.enabled = on;
    return on;
  }

  Future<void> set({required bool on}) async {
    Haptics.enabled = on;
    state = on;
    await ref.read(sharedPreferencesProvider).setBool(_key, on);
  }
}

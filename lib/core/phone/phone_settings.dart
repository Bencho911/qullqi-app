import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Los ajustes de Inti en el teléfono. Ahí se permite lo que la app ya no puede
/// volver a preguntar: los avisos, el rostro, la cámara.
abstract interface class PhoneSettings {
  /// Los abre; con [notifications], directo en los avisos. Devuelve `false` si
  /// este teléfono no deja: entonces hay que decir por dónde se llega.
  Future<bool> open({bool notifications = false});
}

class NativePhoneSettings implements PhoneSettings {
  const NativePhoneSettings();

  /// Lo atienden `MainActivity.kt` y `AppDelegate.swift`.
  static const _channel = MethodChannel('co.inti.app/telefono');

  @override
  Future<bool> open({bool notifications = false}) async {
    try {
      final opened = await _channel.invokeMethod<bool>(
        'ajustes',
        notifications ? 'avisos' : null,
      );
      return opened ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}

final phoneSettingsProvider = Provider<PhoneSettings>(
  (_) => const NativePhoneSettings(),
);

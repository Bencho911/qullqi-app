import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'package:inti/core/api/api_client.dart';
import 'package:inti/core/api/json.dart';
import 'package:inti/core/data/uuid.dart';
import 'package:inti/features/profile/domain/app_info.dart';

final thisPhoneProvider = Provider<ThisPhone>(
  (ref) => ThisPhone(ref.watch(secureStorageProvider)),
);

/// Este teléfono, como lo conoce el servidor.
class ThisPhone {
  const ThisPhone(this._storage);

  final FlutterSecureStorage _storage;

  static const _key = 'installation_id';

  /// Lo que va en `device` al entrar.
  Future<Json> describe() async {
    final ios = switch (defaultTargetPlatform) {
      TargetPlatform.iOS || TargetPlatform.macOS => true,
      _ => false,
    };
    final tablet = _isTablet;
    return {
      'installationId': await _installation(),
      'platform': ios ? 'ios' : 'android',
      'name': switch ((ios, tablet)) {
        (true, true) => 'iPad',
        (true, false) => 'iPhone',
        (false, true) => 'Tableta Android',
        (false, false) => 'Teléfono Android',
      },
      'isTablet': tablet,
      'appVersion': appVersion,
    };
  }

  /// Es siempre el mismo: entrar otra vez aquí reemplaza la sesión que había,
  /// en vez de sumar "3 iPhone" a la lista de dispositivos.
  Future<String> _installation() async {
    final id = newUuid();
    try {
      final saved = await _storage.read(key: _key);
      if (saved != null) return saved;
      await _storage.write(key: _key, value: id);
    } on Object catch (e) {
      // Con el almacén dañado igual se puede entrar.
      debugPrint('No se pudo leer cuál teléfono es: ${e.runtimeType}');
    }
    return id;
  }

  static bool get _isTablet {
    final view = PlatformDispatcher.instance.implicitView;
    if (view == null) return false;
    return view.physicalSize.shortestSide / view.devicePixelRatio >= 600;
  }
}

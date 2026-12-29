import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/api/api_client.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/data/latency.dart';
import 'package:inti/features/profile/data/api_devices_repository.dart';

/// Un dispositivo con la sesión de Inti abierta.
@immutable
class SignedDevice {
  const SignedDevice({
    required this.id,
    required this.name,
    required this.lastSeen,
    this.isTablet = false,
  });

  final String id;

  /// "iPad".
  final String name;

  /// Cuándo se usó por última vez, y dónde si se sabe ("Medellín, hace 3
  /// días").
  final String lastSeen;
  final bool isTablet;
}

/// Sesiones abiertas de la persona.
abstract interface class DevicesRepository {
  /// Los demás dispositivos; este teléfono no viene.
  Future<List<SignedDevice>> others();

  /// Cierra la sesión en todos menos en este.
  Future<void> closeOthers();
}

final devicesRepositoryProvider = Provider<DevicesRepository>((ref) {
  final api = ref.watch(apiClientProvider);
  return api == null
      ? MockDevicesRepository(latency: ref.watch(mockLatencyProvider))
      : ApiDevicesRepository(api, now: ref.watch(clockProvider));
});

final otherDevicesProvider = FutureProvider<List<SignedDevice>>(
  (ref) => ref.watch(devicesRepositoryProvider).others(),
);

/// Datos de prueba: un iPad más con la sesión abierta.
class MockDevicesRepository implements DevicesRepository {
  MockDevicesRepository({required this.latency});

  final Duration latency;
  List<SignedDevice> _others = const [
    SignedDevice(
      id: 'ipad',
      name: 'iPad',
      lastSeen: 'Medellín, hace 3 días',
      isTablet: true,
    ),
  ];

  @override
  Future<List<SignedDevice>> others() async {
    await Future<void>.delayed(latency);
    return _others;
  }

  @override
  Future<void> closeOthers() async {
    await Future<void>.delayed(latency);
    _others = const [];
  }
}

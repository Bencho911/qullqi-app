import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Dice si el teléfono tiene red. Es una interfaz para poder probar la app
/// sin red de verdad.
abstract interface class ConnectionMonitor {
  /// Emite el estado actual y cada cambio.
  Stream<bool> watch();
}

/// Lee el estado de red del teléfono. Tener red no garantiza que el servidor
/// responda: eso lo dice cada carga con su propio error.
class DeviceConnectionMonitor implements ConnectionMonitor {
  const DeviceConnectionMonitor();

  static bool _online(List<ConnectivityResult> r) =>
      r.any((c) => c != ConnectivityResult.none);

  @override
  Stream<bool> watch() async* {
    final connectivity = Connectivity();
    yield _online(await connectivity.checkConnectivity());
    yield* connectivity.onConnectivityChanged.map(_online);
  }
}

/// Plataformas sin lectura de red (pruebas, escritorio): siempre en línea.
class AlwaysOnline implements ConnectionMonitor {
  const AlwaysOnline();

  @override
  Stream<bool> watch() => Stream.value(true);
}

final connectionMonitorProvider = Provider<ConnectionMonitor>(
  (ref) => const AlwaysOnline(),
);

final _connectionProvider = StreamProvider<bool>(
  (ref) => ref.watch(connectionMonitorProvider).watch().distinct(),
);

/// `false` cuando el teléfono se quedó sin internet. Mientras no se sepa, se
/// asume que hay.
final onlineProvider = Provider<bool>(
  (ref) => ref.watch(_connectionProvider).value ?? true,
);

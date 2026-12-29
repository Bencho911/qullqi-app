import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/api/api_config.dart';

/// Demora simulada de los repositorios de prueba, para que los estados de
/// carga existan y se vean como con un backend real. Las pruebas la ponen
/// en cero.
final mockLatencyProvider = Provider<Duration>(
  (ref) => const Duration(milliseconds: 700),
);

/// Si los repositorios de prueba empiezan con la demostración o vacíos, como
/// para quien acaba de crear su cuenta:
/// `flutter run --dart-define=INTI_DEMO=false`. Con el servidor conectado
/// nunca hay demostración.
final demoDataProvider = Provider<bool>(
  (ref) =>
      ref.watch(apiBaseUrlProvider) == null &&
      const bool.fromEnvironment('INTI_DEMO', defaultValue: true),
);

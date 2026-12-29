import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';

const String _url = String.fromEnvironment('INTI_API_URL');

/// La dirección del servidor: `--dart-define=INTI_API_URL=https://…`.
///
/// Sin ella la app es la de siempre, con la demostración en memoria. Con ella,
/// la demostración queda apagada: nunca se mezclan datos inventados con los de
/// la persona.
final apiBaseUrlProvider = Provider<Uri?>((ref) {
  if (_url.isEmpty) return null;
  final url = Uri.parse(_url);
  // Sin cifrar viajarían a la vista su contraseña y su sesión: solo para
  // desarrollar.
  if (kReleaseMode && !url.isScheme('https')) {
    throw StateError('INTI_API_URL tiene que empezar por https://');
  }
  return url;
});

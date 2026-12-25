import 'package:flutter/foundation.dart' show immutable;

/// Cuentas ya elegidas al abrir (p. ej. "Pagar tarjeta" desde su detalle).
@immutable
class MovePreset {
  const MovePreset({this.fromId, this.toId});

  final String? fromId;
  final String? toId;
}

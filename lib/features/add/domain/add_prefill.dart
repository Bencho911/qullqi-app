import 'package:flutter/foundation.dart' show immutable;

/// Datos que llegan ya leídos (p. ej. de una factura escaneada).
@immutable
class AddPrefill {
  const AddPrefill({
    this.amount,
    this.title,
    this.categoryId,
    this.note,
    this.nit,
  });

  final int? amount;
  final String? title;
  final String? categoryId;
  final String? note;

  /// NIT del comercio. Queda en la nota: sirve para la renta.
  final String? nit;
}

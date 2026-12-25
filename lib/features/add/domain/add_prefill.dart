import 'package:flutter/foundation.dart' show immutable;

/// Datos que ya se saben al abrir (p. ej. los de una factura escaneada).
@immutable
class AddPrefill {
  const AddPrefill({
    this.amount,
    this.title,
    this.categoryId,
    this.note,
    this.nit,
    this.accountId,
  });

  final int? amount;
  final String? title;
  final String? categoryId;
  final String? note;

  /// NIT del comercio. Queda en la nota: sirve para la renta.
  final String? nit;

  /// La cuenta desde la que se abrió. Se puede cambiar.
  final String? accountId;
}

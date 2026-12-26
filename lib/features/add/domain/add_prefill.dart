import 'package:flutter/foundation.dart' show immutable;

/// Datos que ya se saben al abrir: la cuenta desde la que se abrió, o lo que se
/// leyó de una factura.
@immutable
class AddPrefill {
  const AddPrefill({
    this.amount,
    this.title,
    this.categoryId,
    this.note,
    this.accountId,
  }) : nit = null,
       scanned = false;

  /// Lo que se leyó de una factura: la pantalla pide comprobarlo.
  const AddPrefill.receipt({
    this.amount,
    this.title,
    this.categoryId,
    this.note,
    this.nit,
  }) : accountId = null,
       scanned = true;

  /// En pesos.
  final int? amount;
  final String? title;
  final String? categoryId;
  final String? note;

  /// NIT del comercio. Queda en la nota: sirve para la renta.
  final String? nit;

  /// La cuenta desde la que se abrió. Se puede cambiar.
  final String? accountId;

  /// Vino de una factura. Venir con la cuenta puesta no es haber leído nada.
  final bool scanned;
}

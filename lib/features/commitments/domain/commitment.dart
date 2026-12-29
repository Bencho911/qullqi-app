import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'package:inti/core/scope/scope.dart';

enum CommitmentKind {
  /// Pago fijo (arriendo, internet, plan de celular).
  bill,

  /// Impuesto estimado (IVA del bimestre).
  tax,
}

/// Pago próximo que no es una tarjeta (las tarjetas se derivan de la cuenta).
@immutable
class Commitment {
  const Commitment({
    required this.id,
    required this.title,
    required this.amount,
    required this.due,
    required this.ownership,
    required this.kind,
    this.payDay,
  });

  final String id;
  final String title;
  final int amount;
  final DateTime due;
  final Ownership ownership;
  final CommitmentKind kind;

  /// El día en que vence, si [due] cae antes porque el mes es más corto.
  final int? payDay;

  /// El mismo pago, [months] meses después. Lo que vence el 31 cae en el
  /// último día de los meses más cortos.
  Commitment inMonths(int months) {
    final day = payDay ?? due.day;
    final last = DateTime(due.year, due.month + months + 1, 0);
    return Commitment(
      id: id,
      title: title,
      amount: amount,
      due: DateTime(last.year, last.month, math.min(day, last.day)),
      ownership: ownership,
      kind: kind,
      payDay: day > last.day ? day : null,
    );
  }
}

/// Un pago de un mes en particular: "arriendo@2026-11-1". Con esto se recuerda
/// que ya se hizo, sin confundirlo con el del mes siguiente.
String paymentCycle(String id, DateTime due) =>
    '$id@${due.year}-${due.month}-${due.day}';

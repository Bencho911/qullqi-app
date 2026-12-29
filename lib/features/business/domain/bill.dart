import 'package:flutter/foundation.dart' show immutable;

import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/commitments/domain/commitment.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

/// Id del gasto que se anota al decir "ya le pagué". Sale de la compra:
/// repetirlo no lo duplica, y con él se llega de uno a la otra.
String billPaymentId(String billId) => '$_paidBill$billId';

const _paidBill = 'pago-proveedor-';

/// La compra que se pagó con [t]: la que dice su [Transaction.billId] o, sin
/// él, la de "ya le pagué". `null` si no pagó ninguna.
String? paidBillId(Transaction t) =>
    t.billId ??
    (t.id.startsWith(_paidBill) ? t.id.substring(_paidBill.length) : null);

enum BillStatus { pending, overdue, paid }

/// Pago pendiente: lo que el negocio le debe a un proveedor.
@immutable
class Bill {
  const Bill({
    required this.id,
    required this.supplier,
    required this.concept,
    required this.amount,
    required this.due,
    required this.categoryId,
    this.boughtOn,
    this.paidOn,
  });

  final String id;
  final String supplier;

  /// Qué se compró o se debe ("Diseño de empaques").
  final String concept;
  final int amount;
  final DateTime due;
  final String categoryId;

  /// Cuándo se compró, si se sabe.
  final DateTime? boughtOn;
  final DateTime? paidOn;

  /// La fecha de la compra, para las cuentas del contador.
  DateTime get date => boughtOn ?? due;

  BillStatus statusAt(DateTime now) => paidOn != null
      ? BillStatus.paid
      : daysBetween(now, due) < 0
      ? BillStatus.overdue
      : BillStatus.pending;

  Bill paid(DateTime when) => _with(paidOn: when);

  /// El mismo, otra vez sin pagar.
  Bill reopened() => _with();

  Bill _with({DateTime? paidOn}) => Bill(
    id: id,
    supplier: supplier,
    concept: concept,
    amount: amount,
    due: due,
    categoryId: categoryId,
    boughtOn: boughtOn,
    paidOn: paidOn,
  );
}

/// Los pagos pendientes cuentan como pagos próximos del negocio, y por eso
/// bajan lo que puedes gastar y llegan a los avisos.
List<Commitment> withBillCommitments(
  List<Commitment> commitments,
  List<Bill> bills,
) => [
  ...commitments,
  for (final b in bills)
    if (b.paidOn == null)
      Commitment(
        id: 'bill:${b.id}',
        title: '${b.supplier}: ${b.concept}',
        amount: b.amount,
        due: b.due,
        ownership: Ownership.business,
        kind: CommitmentKind.bill,
      ),
];

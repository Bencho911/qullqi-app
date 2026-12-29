import 'package:flutter/material.dart';

import 'package:inti/core/money/currency.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/theme/app_icons.dart';

enum TransactionKind {
  expense('Gasto'),
  income('Ingreso'),
  transfer('Traslado');

  TransactionKind(this.label);

  final String label;
}

/// De dónde viene el movimiento.
enum TransactionSource {
  /// Lo trajo el banco: no se puede borrar, solo clasificar.
  synced,

  /// Lo trajo un aviso del banco, leído en el teléfono. Nadie más trae el
  /// saldo, así que lo mueve. Puede estar mal leído: se corrige y se borra como
  /// lo que registró la persona.
  notice,

  /// Lo registró la persona: se puede editar y borrar.
  manual,

  /// Vino de un extracto que importó la persona: se puede borrar, y borrarlo
  /// no cambia el saldo.
  imported,

  /// Lo hizo la persona desde Inti (mover plata, pagar una tarjeta): pasó de
  /// verdad en el banco, así que no se borra.
  inti,
}

/// Categoría de un movimiento.
@immutable
class Category {
  const Category(this.id, this.name, this.icon);

  final String id;
  final String name;
  final IconData icon;
}

/// Categorías disponibles. El backend podrá agregar las propias de la persona.
abstract final class Categories {
  static const groceries = Category('mercado', 'Mercado', AppIcons.groceries);
  static const transport = Category(
    'transporte',
    'Transporte',
    AppIcons.transport,
  );
  static const coffee = Category(
    'salidas',
    'Cafés y salidas',
    AppIcons.outings,
  );
  static const health = Category('salud', 'Salud', AppIcons.health);
  static const home = Category('hogar', 'Hogar', AppIcons.household);
  static const software = Category('software', 'Software', AppIcons.software);
  static const fees = Category('honorarios', 'Honorarios', AppIcons.fees);
  static const transferIn = Category(
    'entre-personas',
    'Entre personas',
    AppIcons.betweenPeople,
  );
  static const subscriptions = Category(
    'suscripciones',
    'Suscripciones',
    AppIcons.subscriptions,
  );
  static const internal = Category('traslado', 'Traslado', AppIcons.transfer);

  static const other = Category('otros', 'Otros', AppIcons.other);

  static const List<Category> all = [
    groceries,
    transport,
    coffee,
    health,
    home,
    software,
    fees,
    transferIn,
    subscriptions,
    other,
    internal,
  ];

  /// Las que la persona puede elegir (los traslados se marcan aparte).
  static List<Category> get pickable =>
      all.where((c) => c != internal).toList();

  /// Si es una de las que la persona puede elegir. Un enlace puede traer
  /// cualquier cosa.
  static bool canPick(String? id) => pickable.any((c) => c.id == id);

  /// Una que no conocemos es "Otros": llamarla "Mercado" sumaría en una
  /// categoría algo que nadie puso ahí.
  static Category byId(String id) =>
      all.firstWhere((c) => c.id == id, orElse: () => other);
}

/// Movimiento de dinero en una cuenta.
@immutable
class Transaction {
  const Transaction({
    required this.id,
    required this.title,
    required this.amount,
    required this.kind,
    required this.accountId,
    required this.categoryId,
    required this.ownership,
    required this.date,
    this.needsReview = false,
    this.note,
    this.source = TransactionSource.synced,
    this.incoming = false,
    this.counterpartId,
    this.pending = false,
    this.original,
    this.invoiceId,
    this.billId,
  });

  final String id;

  /// Comercio o persona.
  final String title;

  /// Siempre positivo; el sentido lo da [kind].
  final int amount;
  final TransactionKind kind;
  final String accountId;
  final String categoryId;
  final Ownership ownership;
  final DateTime date;

  /// Traslado detectado que la persona debe confirmar.
  final bool needsReview;
  final String? note;
  final TransactionSource source;

  /// En un traslado, la plata llegó a [accountId] en vez de salir de ahí.
  final bool incoming;

  /// En un traslado, la otra cuenta: a dónde llegó o de dónde salió. `null` si
  /// no se sabe.
  final String? counterpartId;

  /// El banco recibió la orden y todavía no confirma que llegó.
  final bool pending;

  /// Lo que se cobró, si fue en otra moneda: [amount] es el cálculo en pesos.
  final ForeignAmount? original;

  /// La factura que pagó, o la compra a un proveedor. Los pone el servidor; sin
  /// él lo dicen su nota y su id (ver `invoicesPaidBy` y `paidBillId`).
  final String? invoiceId;
  final String? billId;

  Category get category => Categories.byId(categoryId);

  bool get isTransfer => kind == TransactionKind.transfer;

  /// Cuenta como gasto. Lo que espera revisión no: puede ser plata pasando
  /// entre tus cuentas.
  ///
  /// Es la única regla: la usan los movimientos, los resúmenes, los
  /// presupuestos, el negocio y el IVA. Con otra, dos pantallas darían dos
  /// cifras del mismo mes.
  bool get isExpense => kind == TransactionKind.expense && !needsReview;

  /// Cuenta como ingreso (ver [isExpense]).
  bool get isIncome => kind == TransactionKind.income && !needsReview;

  /// Entró plata a [accountId].
  bool get comesIn => switch (kind) {
    TransactionKind.income => true,
    TransactionKind.expense => false,
    TransactionKind.transfer => incoming,
  };

  /// Efecto en el saldo de la cuenta (negativo si sale).
  int get signedAmount => comesIn ? amount : -amount;

  /// Pasó por la cuenta [id], de un lado o del otro.
  bool touches(String id) => accountId == id || counterpartId == id;

  /// Lo que le hizo al saldo de la cuenta [id]: en un traslado, lo que baja en
  /// una sube en la otra.
  int effectOn(String id) => id == accountId
      ? signedAmount
      : id == counterpartId
      ? -signedAmount
      : 0;

  bool get canDelete => switch (source) {
    TransactionSource.manual ||
    TransactionSource.imported ||
    TransactionSource.notice => true,
    TransactionSource.synced || TransactionSource.inti => false,
  };

  /// Cómo se llama lo que se anota sin decir dónde fue ni en qué categoría:
  /// "Gasto", "Ingreso en efectivo".
  static String untitled(TransactionKind kind, {bool cash = false}) =>
      cash ? '${kind.label} en efectivo' : kind.label;

  /// Cómo nombra el servidor lo que trajo un aviso que no dice dónde fue.
  static const Set<String> _unnamed = {
    'Compra',
    'Pago',
    'Pago con QR',
    'Recarga',
    'Retiro',
    'Retiro en cajero',
    'Consignación',
    'Cheque consignado',
    'Transferencia enviada',
    'Transferencia recibida',
  };

  /// Dice dónde fue. Lo anotado a mano sin comercio lleva el nombre de una
  /// categoría, o solo "Gasto"; lo de un aviso que no lo dice, solo qué fue.
  bool get hasMerchant => switch (source) {
    TransactionSource.manual =>
      !(title.startsWith(kind.label) ||
          Categories.all.any((c) => c.name == title)),
    TransactionSource.notice => !_unnamed.contains(title),
    TransactionSource.synced ||
    TransactionSource.imported ||
    TransactionSource.inti => true,
  };

  /// `note: ''` borra la nota.
  Transaction copyWith({
    String? title,
    int? amount,
    TransactionKind? kind,
    String? accountId,
    DateTime? date,
    String? categoryId,
    Ownership? ownership,
    bool? needsReview,
    String? note,
    bool? incoming,
    String? Function()? counterpartId,
  }) => Transaction(
    id: id,
    title: title ?? this.title,
    amount: amount ?? this.amount,
    kind: kind ?? this.kind,
    accountId: accountId ?? this.accountId,
    categoryId: categoryId ?? this.categoryId,
    ownership: ownership ?? this.ownership,
    date: date ?? this.date,
    needsReview: needsReview ?? this.needsReview,
    note: note == null ? this.note : (note.trim().isEmpty ? null : note.trim()),
    source: source,
    incoming: incoming ?? this.incoming,
    counterpartId: counterpartId == null ? this.counterpartId : counterpartId(),
    pending: pending,
    original: original,
    invoiceId: invoiceId,
    billId: billId,
  );
}

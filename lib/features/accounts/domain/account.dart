import 'package:flutter/foundation.dart';

import 'package:inti/core/money/currency.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/accounts/domain/initials.dart';
import 'package:inti/features/transactions/domain/foreign_money.dart';

enum AccountKind {
  savings('Ahorros'),
  checking('Corriente'),
  wallet('Billetera'),
  cash('Efectivo'),
  creditCard('Tarjeta de crédito');

  AccountKind(this.label);

  final String label;

  /// Plata disponible de inmediato (las tarjetas son deuda, no plata).
  bool get isLiquid => this != creditCard;
}

enum ConnectionStatus {
  /// Sincronizada por Open Finance.
  connected,

  /// El permiso venció: los saldos pueden estar desactualizados.
  needsReconnect,

  /// Registrada a mano o por extracto.
  manual,
}

/// Cuenta bancaria, billetera o tarjeta de crédito.
@immutable
class Account {
  const Account({
    required this.id,
    required this.institution,
    required this.kind,
    required this.last4,
    required this.ownership,
    required this.balance,
    required this.status,
    required this.lastSync,
    this.nickname,
    this.badge,
    this.creditLimit,
    this.statementBalance,
    this.minimumPayment,
    this.askedMinimum,
    this.paymentDue,
    this.paymentsEnabled = false,
    this.interestRate,
    this.currency = Currency.cop,
    this.rate = 1,
  });

  final String id;

  /// Banco o billetera ("Bancolombia", "Nequi").
  final String institution;
  final AccountKind kind;

  /// Últimos cuatro dígitos; vacío si no se saben (el efectivo no tiene).
  final String last4;
  final Ownership ownership;

  /// Saldo en pesos. En tarjetas es la deuda total (positiva).
  final int balance;
  final ConnectionStatus status;
  final DateTime lastSync;
  final String? nickname;

  /// Abreviatura reconocible de la entidad ("BC", "NQ"). Si falta, se
  /// toman las iniciales del nombre.
  final String? badge;

  // Solo tarjetas de crédito.
  final int? creditLimit;

  /// Lo que hay que pagar en la fecha límite de este corte.
  final int? statementBalance;

  /// Lo que falta del mínimo de este mes; 0 si ya se cubrió.
  final int? minimumPayment;

  /// El mínimo que pidió la tarjeta este mes, sin restarle lo pagado. `null`
  /// si no se ha pagado nada: es [minimumPayment].
  final int? askedMinimum;
  final DateTime? paymentDue;

  /// Tasa efectiva anual de la tarjeta como fracción (0.27 = 27 % al año).
  final double? interestRate;

  /// La persona autorizó mover plata desde esta cuenta (Open Finance).
  /// Las cuentas registradas a mano nunca lo tienen.
  final bool paymentsEnabled;

  /// Moneda en que se lleva la cuenta. [balance] siempre está en pesos.
  final Currency currency;

  /// Pesos por una unidad de [currency] con que se convirtió el saldo.
  final double rate;

  bool get isForeign => !currency.isHome;

  /// El saldo en la moneda de la cuenta, con centavos (`null` si es en pesos).
  double? get foreignBalance => isForeign ? balance / rate : null;

  bool get isManual => status == ConnectionStatus.manual;

  bool get isCard => kind == AccountKind.creditCard;

  /// Deuda de la tarjeta (0 en cuentas).
  int get debt => isCard && balance > 0 ? balance : 0;

  /// Lo que la tarjeta te quedó debiendo: pagaste de más, o te devolvieron una
  /// compra que ya habías pagado. 0 si no hay nada a favor, y en cuentas.
  int get credit => isCard && balance < 0 ? -balance : 0;

  /// Cupo libre de la tarjeta.
  int get availableCredit => isCard ? (creditLimit ?? 0) - debt : 0;

  int? get _asked => askedMinimum ?? minimumPayment;

  /// Lo que la tarjeta pide cada mes como mínimo. No baja al pagar el de este
  /// mes: el siguiente vuelve a pedirlo, y con esto se hacen las cuentas a
  /// varios meses. `null` si no se sabe (llegó ya en cero).
  int? get monthlyMinimum => _asked == 0 ? null : _asked;

  /// Lo que la cuenta suma al patrimonio (las tarjetas restan).
  int get netValue => isCard ? -debt : balance;

  /// Con un espacio que no se parte: "••" en un renglón y "4521" en el otro no
  /// dice nada.
  String get _digits => last4.isEmpty ? '' : ' ••\u00A0$last4';
  String get _spokenDigits => last4.isEmpty ? '' : ' terminada en $last4';

  /// Nombre corto y único en toda la app: "Nequi" o "Tarjeta Visa •• 4521".
  String get shortName => isCard ? 'Tarjeta $listName' : institution;

  /// [shortName] donde el título del grupo ya dice que son tarjetas:
  /// "Visa •• 4521".
  String get listName =>
      isCard ? '${nickname ?? institution}$_digits' : institution;

  /// [shortName] como lo dice el lector de pantalla, que no sabe leer "••".
  String get spokenName =>
      isCard ? 'Tarjeta ${nickname ?? institution}$_spokenDigits' : institution;

  /// Segunda línea bajo [shortName] sin repetir datos: el banco en una
  /// tarjeta ("Bancolombia"), el producto en una cuenta ("Ahorros •• 4521").
  String get secondaryLine => _secondary(detail);

  /// [secondaryLine] para el lector de pantalla.
  String get spokenLine => _secondary(spokenDetail);

  String _secondary(String detail) {
    final base = isCard
        ? institution
        : kind == AccountKind.cash
        ? kind.label
        : detail;
    return isForeign
        ? '$base, ${foreignText(foreignBalance!, currency)}'
        : base;
  }

  /// "Ahorros •• 4521".
  String get detail => '${nickname ?? kind.label}$_digits';

  /// "Ahorros terminada en 4521".
  String get spokenDetail => '${nickname ?? kind.label}$_spokenDigits';

  String get initials => badge ?? initialsOf(institution, orElse: kind.label);

  /// Aplica un movimiento de plata: `delta` negativo es lo que sale.
  /// En una tarjeta, gastar sube la deuda y pagar la baja, junto con lo que
  /// falta del corte y del mínimo.
  Account applyDelta(int delta) {
    if (!isCard) return copyWith(balance: balance + delta);
    int less(int value) => (value - delta).clamp(0, 1 << 40);
    if (delta <= 0) return copyWith(balance: balance - delta);
    return copyWith(
      balance: balance - delta,
      statementBalance: statementBalance == null
          ? null
          : less(statementBalance!),
      minimumPayment: minimumPayment == null ? null : less(minimumPayment!),
      askedMinimum: _asked,
    );
  }

  /// Deshace [applyDelta] con el mismo `delta`.
  ///
  /// No es aplicar el contrario: quitar una compra hecha con la tarjeta baja
  /// la deuda, pero no es un pago, y lo que pide el corte queda igual.
  Account revertDelta(int delta) {
    if (!isCard) return copyWith(balance: balance - delta);
    final debt = balance + delta;
    if (delta <= 0 || statementBalance == null) return copyWith(balance: debt);
    return copyWith(
      balance: debt,
      statementBalance: (statementBalance! + delta).clamp(
        0,
        debt < 0 ? 0 : debt,
      ),
      minimumPayment: minimumPayment == null
          ? null
          : (minimumPayment! + delta).clamp(0, _asked!),
    );
  }

  /// La tarjeta pedía un mínimo y ya se cubrió: pagar el resto antes de la
  /// fecha evita los intereses, pero ya no es una deuda por vencer.
  bool get minimumCovered =>
      isCard && minimumPayment == 0 && (statementBalance ?? 0) > 0;

  Account copyWith({
    int? balance,
    ConnectionStatus? status,
    DateTime? lastSync,
    int? statementBalance,
    int? minimumPayment,
    int? askedMinimum,
    bool? paymentsEnabled,
    Ownership? ownership,
  }) => Account(
    id: id,
    institution: institution,
    kind: kind,
    last4: last4,
    ownership: ownership ?? this.ownership,
    balance: balance ?? this.balance,
    status: status ?? this.status,
    lastSync: lastSync ?? this.lastSync,
    nickname: nickname,
    badge: badge,
    creditLimit: creditLimit,
    statementBalance: statementBalance ?? this.statementBalance,
    minimumPayment: minimumPayment ?? this.minimumPayment,
    askedMinimum: askedMinimum ?? this.askedMinimum,
    paymentDue: paymentDue,
    paymentsEnabled: paymentsEnabled ?? this.paymentsEnabled,
    interestRate: interestRate,
    currency: currency,
    rate: rate,
  );
}

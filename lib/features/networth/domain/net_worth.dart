import 'package:flutter/foundation.dart' show immutable;

import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/investments/domain/investment.dart';

/// Lo que tienes menos lo que debes, en una vista.
@immutable
class NetWorth {
  const NetWorth({
    required this.inAccounts,
    required this.invested,
    required this.debt,
  });

  /// [investments] es `null` si no se pudieron cargar.
  factory NetWorth.of({
    required Iterable<Account> accounts,
    required Iterable<Investment>? investments,
    required Scope scope,
  }) {
    final mine = accounts.where((a) => a.ownership.visibleIn(scope));
    return NetWorth(
      inAccounts: mine
          .where((a) => !a.isCard)
          .fold<int>(0, (s, a) => s + a.balance),
      invested: investments
          ?.where((i) => i.ownership.visibleIn(scope))
          .fold<int>(0, (s, i) => s + i.value),
      debt: mine.fold<int>(0, (s, a) => s + a.debt),
    );
  }

  /// Plata en bancos, billeteras y efectivo.
  final int inAccounts;

  /// Lo que valen tus inversiones; `null` si no se pudieron cargar.
  final int? invested;

  /// Lo que debes en tarjetas.
  final int debt;

  /// Falta sumar las inversiones: [total] no es el patrimonio completo y hay
  /// que decirlo.
  bool get incomplete => invested == null;

  int get have => inAccounts + (invested ?? 0);
  int get total => have - debt;
}

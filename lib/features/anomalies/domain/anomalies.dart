import 'package:flutter/foundation.dart' show immutable;

import 'package:inti/core/clock/clock.dart';
import 'package:inti/features/recurring/domain/recurring.dart';
import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:inti/features/transactions/domain/transaction_filter.dart'
    show normalizeForSearch;

enum AnomalyKind { duplicate, unusual, bankFee }

/// Días hacia atrás en que un cobro raro todavía vale la pena revisar.
const int anomalyRecentDays = 7;

/// Una comisión del banco se muestra por más tiempo (es informativa).
const int bankFeeRecentDays = 30;

/// Horas entre dos cobros iguales para sospechar un duplicado.
const int duplicateWindowHours = 48;

/// Cobros previos del mismo comercio que hacen falta para saber qué es
/// "lo normal".
const int unusualMinHistory = 3;

/// Cuántas veces lo normal, y cuánto de diferencia mínima, hacen "raro" un
/// cobro.
const double unusualFactor = 2;
const int unusualMinDifference = 50000;

const _feeWords = [
  'cuota de manejo',
  'cuota manejo',
  'comision',
  'gmf',
  '4x1000',
  'cobro bancario',
  'cargo por servicio',
];

/// Un cobro que conviene mirar dos veces.
@immutable
class Anomaly {
  const Anomaly({
    required this.kind,
    required this.transaction,
    this.reference,
    this.twin,
  });

  final AnomalyKind kind;
  final Transaction transaction;

  /// Lo normal en ese comercio (solo [AnomalyKind.unusual]).
  final int? reference;

  /// El otro cobro igual (solo [AnomalyKind.duplicate]).
  final Transaction? twin;

  String get id => '${kind.name}:${transaction.id}';
}

int _median(List<int> values) {
  final s = [...values]..sort();
  final mid = s.length ~/ 2;
  return s.length.isOdd ? s[mid] : (s[mid - 1] + s[mid]) ~/ 2;
}

/// Revisa los gastos recientes en busca de duplicados, montos fuera de lo
/// normal y comisiones del banco. Del más reciente al más antiguo.
List<Anomaly> detectAnomalies(List<Transaction> all, DateTime now) {
  final expenses = all.where((t) => t.isExpense).toList();
  final found = <Anomaly>[];
  // El nombre de cada comercio se saca una sola vez: por cada par de
  // movimientos, con un año de datos la pantalla se queda quieta.
  final keys = <String, String>{};
  String keyOf(Transaction t) => keys[t.title] ??= recurringKey(t.title);
  late final byKey = () {
    final groups = <String, List<Transaction>>{};
    for (final t in expenses) {
      (groups[keyOf(t)] ??= []).add(t);
    }
    return groups;
  }();
  final tomorrow = dayAfter(now);
  final feesSince = dayAfter(now, -bankFeeRecentDays);
  final since = dayAfter(now, -anomalyRecentDays);
  for (final t in expenses) {
    // Lo que anotó la persona no es un cobro: nadie se lo cobró dos veces.
    if (t.source == TransactionSource.manual) continue;
    if (t.date.isBefore(feesSince) || !t.date.isBefore(tomorrow)) continue;
    final key = keyOf(t);

    if (_feeWords.any(normalizeForSearch(t.title).contains)) {
      found.add(Anomaly(kind: AnomalyKind.bankFee, transaction: t));
      continue;
    }
    if (t.date.isBefore(since) || key.isEmpty) continue;

    final others = (byKey[key] ?? const []).where((u) => u.id != t.id);
    final twin = others
        .where(
          (u) =>
              u.source != TransactionSource.manual &&
              u.accountId == t.accountId &&
              u.amount == t.amount &&
              u.date.isBefore(t.date) &&
              t.date.difference(u.date).inHours <= duplicateWindowHours,
        )
        .firstOrNull;
    if (twin != null) {
      found.add(
        Anomaly(kind: AnomalyKind.duplicate, transaction: t, twin: twin),
      );
      continue;
    }

    // "Compra" no dice dónde fue: no hay un valor normal de ese sitio.
    if (!t.hasMerchant) continue;
    final before = others
        .where((u) => u.date.isBefore(t.date))
        .map((u) => u.amount)
        .toList();
    if (before.length >= unusualMinHistory) {
      final usual = _median(before);
      if (t.amount >= usual * unusualFactor &&
          t.amount - usual >= unusualMinDifference) {
        found.add(
          Anomaly(kind: AnomalyKind.unusual, transaction: t, reference: usual),
        );
      }
    }
  }
  return found
    ..sort((a, b) => b.transaction.date.compareTo(a.transaction.date));
}

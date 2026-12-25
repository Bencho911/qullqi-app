import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable;

import 'package:inti/core/money/money.dart';
import 'package:inti/features/recurring/domain/recurring.dart';
import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:inti/features/transactions/domain/transaction_filter.dart';

/// Las veces que pasó lo mismo (el mismo comercio, el mismo pagador), para
/// ver de un vistazo si esta es normal.
@immutable
class MerchantHistory {
  const MerchantHistory({
    required this.visits,
    required this.current,
    required this.total,
  });

  /// De la más antigua a la más reciente, solo las cercanas a esta.
  final List<Transaction> visits;

  /// Cuál de [visits] es la que se está viendo.
  final int current;

  /// Cuántas han sido en total.
  final int total;

  /// Más barras que estas ya no se distinguen.
  static const int _shown = 12;

  /// `null` si es la primera vez: no hay con qué comparar.
  static MerchantHistory? of(Transaction t, List<Transaction> all) {
    if (t.kind == TransactionKind.transfer || t.needsReview) return null;
    // Sin comercio, el nombre es la categoría y no dice dónde fue.
    if (normalizeForSearch(t.title) == normalizeForSearch(t.category.name)) {
      return null;
    }
    final key = recurringKey(t.title);
    if (key.isEmpty) return null;
    final visits =
        all
            .where((u) => u.kind == t.kind && recurringKey(u.title) == key)
            .toList()
          ..sort((a, b) => a.date.compareTo(b.date));
    final at = visits.indexWhere((u) => u.id == t.id);
    if (visits.length < 2 || at < 0) return null;
    final from = math.max(0, math.min(at - _shown + 2, visits.length - _shown));
    return MerchantHistory(
      visits: visits.skip(from).take(_shown).toList(),
      current: at - from,
      total: visits.length,
    );
  }

  Transaction get _here => visits[current];

  bool get _income => _here.kind == TransactionKind.income;

  /// "Tus 4 pagos aquí".
  String get label =>
      _income ? 'Las $total veces que te llegó' : 'Tus $total pagos aquí';

  /// El dibujo dicho en una frase.
  String get spoken {
    final before = visits.take(current).lastOrNull;
    final amounts = visits.map((v) => v.amount);
    final top = amounts.reduce(math.max);
    final low = amounts.reduce(math.min);
    final here = _here.amount;
    final compared = top == low
        ? 'Siempre por el mismo valor.'
        : here == top
        ? 'Este es el más alto.'
        : here == low
        ? 'Este es el más bajo.'
        : '';
    return [
      '$label.',
      if (compared.isNotEmpty) compared,
      if (before != null)
        'La vez anterior fueron ${Cop.spoken(before.amount)}.',
    ].join(' ');
  }
}

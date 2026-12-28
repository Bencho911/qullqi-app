import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable;

import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:inti/features/transactions/domain/transaction_filter.dart'
    show normalizeForSearch;

/// Días mínimos y máximos entre dos cobros para llamarlo "cada mes".
const int _minGapDays = 25;
const int _maxGapDays = 36;

/// Si el último cobro fue hace más de esto, dejó de cobrarse.
const int _activeWithinDays = 45;

/// Cuántos cobros hacen falta para decir que se repite. Con lo que por
/// naturaleza es fijo bastan dos: el segundo mes de una suscripción ya lo dice.
const int _minCharges = 3;
const int _minChargesIfFixed = 2;

/// Cuánto puede cambiar de un mes a otro. Una suscripción sube de precio; una
/// compra cambia de valor cada vez.
const double _maxChange = 0.35;

final Set<String> _fixedByNature = {
  Categories.subscriptions.id,
  Categories.software.id,
};

/// Lo que se compra porque hizo falta, aunque sea cada mes en el mismo sitio:
/// nadie lo cobra solo.
final Set<String> _neverFixed = {
  Categories.groceries.id,
  Categories.coffee.id,
  Categories.transport.id,
};

final _monthWord = RegExp(
  r'\b(enero|febrero|marzo|abril|mayo|junio|julio|agosto|septiembre|'
  r'octubre|noviembre|diciembre)\b',
);

/// Nombre sin meses, números ni tildes: "Arriendo septiembre" y "Arriendo
/// agosto" son el mismo cobro.
String recurringKey(String title) =>
    normalizeForSearch(title)
        .replaceAll(_monthWord, ' ')
        .replaceAll(RegExp('[^a-z ]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

/// Si dos [recurringKey] nombran a quien se le paga igual: "arriendo" y
/// "arriendo apartamento".
bool samePayee(String a, String b) =>
    a.length >= 3 && b.length >= 3 && (a.contains(b) || b.contains(a));

/// Un cobro que se repite cada mes (suscripción, plan, cuota).
@immutable
class RecurringCharge {
  const RecurringCharge({
    required this.key,
    required this.title,
    required this.categoryId,
    required this.ownership,
    required this.accountId,
    required this.amount,
    required this.lastDate,
    required this.nextDate,
    required this.history,
    this.previousAmount,
  });

  final String key;

  /// Lo personal y lo del negocio son cobros distintos aunque se llamen igual.
  String get id => '$key|${ownership.name}';
  final String title;
  final String categoryId;
  final Ownership ownership;
  final String accountId;

  /// Lo del último cobro.
  final int amount;

  /// Lo del cobro anterior (para ver si subió).
  final int? previousAmount;
  final DateTime lastDate;

  /// Cuándo debería llegar el próximo.
  final DateTime nextDate;

  /// Todos los cobros, del más reciente al más antiguo.
  final List<Transaction> history;

  Category get category => Categories.byId(categoryId);

  /// Cuánto subió (o bajó, si es negativo) frente al cobro anterior.
  int? get change => previousAmount == null ? null : amount - previousAmount!;

  bool get priceUp => (change ?? 0) > 0;
}

/// Busca gastos que se repiten cada mes con el mismo nombre y casi el mismo
/// valor. Los traslados y los movimientos por revisar no cuentan.
List<RecurringCharge> detectRecurring(List<Transaction> all, DateTime now) {
  final groups = <String, List<Transaction>>{};
  for (final t in all) {
    if (!t.isExpense) continue;
    final key = recurringKey(t.title);
    if (key.isEmpty) continue;
    groups.putIfAbsent('$key|${t.ownership.name}', () => []).add(t);
  }
  final found = <RecurringCharge>[];
  for (final group in groups.values) {
    if (group.length < _minChargesIfFixed) continue;
    final list = [...group]..sort((a, b) => a.date.compareTo(b.date));
    final category = list.last.categoryId;
    if (_neverFixed.contains(category)) continue;
    // Un mes sin pagarlo, o una suscripción que se canceló y volvió, no lo
    // descarta: se cuenta desde que volvió.
    var from = 0;
    var monthly = true;
    for (var i = 1; i < list.length; i++) {
      final gap = daysBetween(list[i - 1].date, list[i].date);
      final change = (list[i].amount - list[i - 1].amount).abs();
      if (gap > _maxGapDays) {
        from = i;
        monthly = true;
      } else if (gap < _minGapDays ||
          change > list[i - 1].amount * _maxChange) {
        monthly = false;
      }
    }
    final enough = _fixedByNature.contains(category)
        ? _minChargesIfFixed
        : _minCharges;
    if (!monthly || list.length - from < enough) continue;
    final last = list.last;
    if (daysBetween(last.date, now) > _activeWithinDays) continue;
    final d = last.date;
    final day = math.min(d.day, DateTime(d.year, d.month + 2, 0).day);
    found.add(
      RecurringCharge(
        key: recurringKey(last.title),
        title: last.title,
        categoryId: last.categoryId,
        ownership: last.ownership,
        accountId: last.accountId,
        amount: last.amount,
        previousAmount: list[list.length - 2].amount,
        lastDate: dateOnly(d),
        nextDate: DateTime(d.year, d.month + 1, day),
        history: list.reversed.toList(),
      ),
    );
  }
  return found..sort((a, b) => a.nextDate.compareTo(b.nextDate));
}

/// Lo que suman al mes.
int monthlyTotal(Iterable<RecurringCharge> list) =>
    list.fold(0, (s, c) => s + c.amount);

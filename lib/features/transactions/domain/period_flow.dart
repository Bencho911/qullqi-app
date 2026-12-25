import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable;

import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:inti/features/transactions/domain/transaction_filter.dart';

/// Lo que salió en un día o, al ver todo el historial, en un mes.
@immutable
class FlowBar {
  const FlowBar(this.date, this.spent);

  final DateTime date;
  final int spent;
}

/// Cómo se fue la plata en el período que se está viendo: cuánto salió,
/// cuánto entró y cómo se repartió en los días.
@immutable
class PeriodFlow {
  const PeriodFlow({
    required this.range,
    required this.now,
    required this.totals,
    required this.expenses,
    required this.bars,
    required this.today,
  });

  /// [list] son los movimientos de la vista, de cualquier fecha: del filtro
  /// solo se usa el período, para que la cifra no cambie al buscar.
  factory PeriodFlow.of(
    Iterable<Transaction> list,
    TransactionFilter filter,
    DateTime now,
  ) {
    final inside = list.where((t) => filter.covers(t.date, now)).toList();
    final byMonth = filter.range == DateRange.all;
    final month = filter.monthOn(now);
    final current = byMonth ? monthStart(now) : dateOnly(now);
    final oldest = inside.fold(now, (o, t) => t.date.isBefore(o) ? t.date : o);
    final dates = switch (filter.range) {
      DateRange.month => [
        for (var d = 1; d <= DateTime(month.year, month.month + 1, 0).day; d++)
          DateTime(month.year, month.month, d),
      ],
      DateRange.last30 => [
        for (var d = 30; d >= 0; d--)
          DateTime(now.year, now.month, now.day - d),
      ],
      DateRange.all => [
        for (
          var m = monthStart(oldest);
          !m.isAfter(current);
          m = monthStart(m, 1)
        )
          m,
      ],
    };
    final spent = <DateTime, int>{};
    for (final t in inside) {
      if (t.kind != TransactionKind.expense) continue;
      final key = byMonth ? monthStart(t.date) : dateOnly(t.date);
      spent[key] = (spent[key] ?? 0) + t.amount;
    }
    final today = dates.indexOf(current);
    return PeriodFlow(
      range: filter.range,
      now: now,
      totals: FlowTotals.of(inside),
      expenses: inside.where((t) => t.kind == TransactionKind.expense).length,
      bars: [for (final d in dates) FlowBar(d, spent[d] ?? 0)],
      today: today < 0 ? null : today,
    );
  }

  final DateRange range;
  final DateTime now;
  final FlowTotals totals;

  /// Cuántos gastos hubo.
  final int expenses;

  /// Una por día (o por mes), en orden.
  final List<FlowBar> bars;

  /// La barra de hoy; `null` si el período ya terminó.
  final int? today;

  int get highest => bars.fold(0, (m, b) => math.max(m, b.spent));

  /// "octubre", "los últimos 30 días", "todo el historial".
  String get name => switch (range) {
    DateRange.month => monthLabel(bars.first.date, now),
    DateRange.last30 => 'los últimos 30 días',
    DateRange.all => 'todo el historial',
  };

  /// De qué es la cifra.
  String get title => switch (range) {
    DateRange.month || DateRange.last30 => 'Gastaste en $name',
    DateRange.all => 'Gastaste desde ${monthLabel(bars.first.date, now)}',
  };

  /// Lo que entró, con su plazo.
  String get caption {
    final income = Cop.format(totals.income);
    if (today == null) {
      return totals.income == 0
          ? 'En todo el mes no entró plata.'
          : 'En todo el mes entraron $income.';
    }
    return totals.income == 0
        ? 'Hasta hoy no ha entrado plata.'
        : 'Hasta hoy entraron $income.';
  }

  /// Lo mismo para una tarjeta: ahí no entra plata, solo se gasta.
  String get cardCaption {
    if (expenses == 0) {
      return today == null
          ? 'En todo el mes no gastaste con ella.'
          : 'Hasta hoy no has gastado con ella.';
    }
    final until = today == null ? 'En todo el mes' : 'Hasta hoy';
    return '$until, en ${expenses == 1 ? 'un gasto' : '$expenses gastos'}.';
  }

  /// El dibujo dicho en una frase, para el lector de pantalla.
  String get spoken {
    final spentOn = bars.where((b) => b.spent > 0).toList();
    if (spentOn.isEmpty) return 'Sin gastos en $name.';
    final top = spentOn.reduce((a, b) => b.spent > a.spent ? b : a);
    final amount = Cop.spoken(top.spent);
    if (range == DateRange.all) {
      return 'El mes con más gasto fue ${monthLabel(top.date, now)}, con '
          '$amount.';
    }
    final days = spentOn.length == 1
        ? 'Gastaste un solo día'
        : 'Gastaste en ${spentOn.length} días';
    return '$days. El más alto fue el ${Dates.dayMonth(top.date)}, con '
        '$amount.';
  }
}

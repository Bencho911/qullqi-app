import 'package:flutter/foundation.dart' show immutable;

import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

/// Desde cuánto vale la pena contar que una categoría cambió.
const int _worthTelling = 10000;

/// Lo que cambió una categoría frente al periodo anterior.
@immutable
class CategoryChange {
  const CategoryChange({
    required this.category,
    required this.amount,
    required this.previous,
  });

  final Category category;
  final int amount;
  final int previous;

  /// Positivo: se gastó más.
  int get difference => amount - previous;

  /// El periodo anterior no tuvo gastos aquí.
  bool get isNew => previous == 0;
}

/// Resumen de un periodo: qué entró, qué salió y en qué se fue.
@immutable
class PeriodSummary {
  const PeriodSummary({
    required this.title,
    required this.previousTitle,
    required this.start,
    required this.end,
    required this.income,
    required this.expense,
    required this.previousExpense,
    required this.byCategory,
    required this.changes,
    required this.biggest,
    required this.count,
    required this.ongoing,
  });

  /// Del [start] al [end], ambos incluidos, contra el periodo anterior
  /// ([prevStart] a [prevEnd]). Los traslados y los movimientos por revisar
  /// no cuentan: no son gastos ni ingresos.
  factory PeriodSummary.of(
    List<Transaction> all, {
    required String title,
    required String previousTitle,
    required DateTime start,
    required DateTime end,
    required DateTime prevStart,
    required DateTime prevEnd,
    required Scope scope,
    bool ongoing = false,
  }) {
    final counted = all.where((t) => countsInSummary(t, scope));
    final mine = counted
        .where((t) => _within(t, start, end))
        .toList(growable: false);
    final expenses = mine
        .where((t) => t.kind == TransactionKind.expense)
        .toList(growable: false);
    final previous = counted.where(
      (t) =>
          t.kind == TransactionKind.expense && _within(t, prevStart, prevEnd),
    );
    Map<String, int> perCategory(Iterable<Transaction> list) {
      final out = <String, int>{};
      for (final t in list) {
        out[t.categoryId] = (out[t.categoryId] ?? 0) + t.amount;
      }
      return out;
    }

    final now = perCategory(expenses);
    final before = perCategory(previous);
    final ranked = now.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final changes =
        [
            for (final id in {...now.keys, ...before.keys})
              CategoryChange(
                category: Categories.byId(id),
                amount: now[id] ?? 0,
                previous: before[id] ?? 0,
              ),
          ].where((c) {
            // A mitad de mes, gastar menos que en todo el mes pasado no dice
            // nada: todavía falta. Haber gastado ya más, sí.
            final telling = ongoing ? c.difference : c.difference.abs();
            return telling >= _worthTelling;
          }).toList()
          ..sort((a, b) => b.difference.abs().compareTo(a.difference.abs()));
    return PeriodSummary(
      title: title,
      previousTitle: previousTitle,
      start: start,
      end: end,
      income: mine
          .where((t) => t.kind == TransactionKind.income)
          .fold(0, (s, t) => s + t.amount),
      expense: expenses.fold(0, (s, t) => s + t.amount),
      previousExpense: previous.fold(0, (s, t) => s + t.amount),
      byCategory: [for (final e in ranked) (Categories.byId(e.key), e.value)],
      changes: changes,
      biggest: ([
        ...expenses,
      ]..sort((a, b) => b.amount.compareTo(a.amount))).take(3).toList(),
      count: mine.length,
      ongoing: ongoing,
    );
  }

  /// "Octubre", "Últimos 7 días".
  final String title;

  /// Contra qué se compara, para usar dentro de una frase: "septiembre",
  /// "los 7 días anteriores".
  final String previousTitle;
  final DateTime start;
  final DateTime end;
  final int income;
  final int expense;
  final int previousExpense;

  /// Gasto por categoría, de mayor a menor.
  final List<(Category, int)> byCategory;

  /// Lo que más cambió frente al periodo anterior, primero.
  final List<CategoryChange> changes;

  /// Los tres gastos más grandes.
  final List<Transaction> biggest;

  /// Movimientos que cuentan en el periodo.
  final int count;

  /// El periodo no ha terminado (el mes en curso).
  final bool ongoing;

  int get saved => income - expense;

  /// Positivo: gastaste más que en el periodo anterior.
  int get expenseChange => expense - previousExpense;

  /// "18 al 24 de octubre".
  String get range => rangeText(start, end);
}

/// "18 al 24 de octubre", "28 de octubre al 3 de noviembre" o, el primer día
/// del mes, "1 de noviembre".
String rangeText(DateTime start, DateTime end) {
  if (start == end) return Dates.dayMonth(end);
  if (start.month == end.month && start.year == end.year) {
    return '${start.day} al ${Dates.dayMonth(end)}';
  }
  return '${Dates.dayMonth(start)} al ${Dates.dayMonth(end)}';
}

/// Los gastos de una categoría entre dos días (ambos incluidos), del más
/// reciente al más antiguo.
List<Transaction> expensesIn(
  String categoryId,
  List<Transaction> all, {
  required DateTime from,
  required DateTime to,
  required Scope scope,
}) =>
    all
        .where(
          (t) =>
              t.kind == TransactionKind.expense &&
              t.categoryId == categoryId &&
              countsInSummary(t, scope) &&
              _within(t, from, to),
        )
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));

bool _within(Transaction t, DateTime from, DateTime to) {
  final d = dateOnly(t.date);
  return !d.isBefore(from) && !d.isAfter(to);
}

/// Si un movimiento entra en los resúmenes de la vista: los traslados y lo que
/// falta por revisar no son gastos ni ingresos.
bool countsInSummary(Transaction t, Scope scope) =>
    t.kind != TransactionKind.transfer &&
    !t.needsReview &&
    t.ownership.visibleIn(scope);

/// "Octubre" o, si es de otro año, "Octubre de 2025".
String monthTitle(DateTime month, DateTime now) {
  final name = Dates.month(month);
  final title = '${name[0].toUpperCase()}${name.substring(1)}';
  return month.year == now.year ? title : '$title de ${month.year}';
}

/// Los últimos 7 días (hoy incluido) contra los 7 anteriores.
PeriodSummary lastSevenDays(List<Transaction> all, DateTime now, Scope scope) {
  final today = dateOnly(now);
  return PeriodSummary.of(
    all,
    title: 'Últimos 7 días',
    previousTitle: 'los 7 días anteriores',
    start: DateTime(today.year, today.month, today.day - 6),
    end: today,
    prevStart: DateTime(today.year, today.month, today.day - 13),
    prevEnd: DateTime(today.year, today.month, today.day - 7),
    scope: scope,
  );
}

/// El mes de [month] (hasta hoy si es el actual) contra el mes anterior
/// completo.
PeriodSummary monthSummary(
  List<Transaction> all,
  DateTime month,
  DateTime now,
  Scope scope,
) {
  final first = DateTime(month.year, month.month);
  final previous = DateTime(month.year, month.month - 1);
  final ongoing = month.year == now.year && month.month == now.month;
  return PeriodSummary.of(
    all,
    title: monthTitle(first, now),
    previousTitle: Dates.month(previous),
    start: first,
    end: ongoing ? dateOnly(now) : DateTime(month.year, month.month + 1, 0),
    prevStart: previous,
    prevEnd: DateTime(month.year, month.month, 0),
    scope: scope,
    ongoing: ongoing,
  );
}

/// Los meses que se pueden mirar, del actual hacia atrás hasta el primero con
/// movimientos.
List<DateTime> monthsWithHistory(List<Transaction> all, DateTime now) {
  var first = DateTime(now.year, now.month);
  for (final t in all) {
    if (t.date.isBefore(first)) first = DateTime(t.date.year, t.date.month);
  }
  return [
    for (
      var m = DateTime(now.year, now.month);
      !m.isBefore(first);
      m = DateTime(m.year, m.month - 1)
    )
      m,
  ];
}

/// Cómo se gastó frente al periodo anterior, en una frase. `null` si no hay
/// con qué comparar.
String? comparisonText(PeriodSummary s) {
  if (s.previousExpense == 0) return null;
  final change = s.expenseChange;
  final amount = Cop.format(change.abs());
  if (s.ongoing) {
    // El mes va por la mitad: se compara con el anterior completo, y se dice.
    if (change == 0) {
      return 'Ya llevas lo mismo que en todo ${s.previousTitle}.';
    }
    return change > 0
        ? 'Ya llevas $amount más que en todo ${s.previousTitle}.'
        : 'Llevas $amount menos que en todo ${s.previousTitle}.';
  }
  if (change == 0) return 'Gastaste lo mismo que en ${s.previousTitle}.';
  return change > 0
      ? 'Gastaste $amount más que en ${s.previousTitle}.'
      : 'Gastaste $amount menos que en ${s.previousTitle}.';
}

/// Texto para mandar por WhatsApp o por correo. Lo lee otra persona: no la
/// trata de tú.
String summaryText(PeriodSummary s) {
  final b = StringBuffer()
    ..writeln('${s.title}${s.ongoing ? ', hasta hoy' : ''} (${s.range})')
    ..writeln('Entró: ${Cop.format(s.income)}')
    ..writeln('Salió: ${Cop.format(s.expense)}')
    ..writeln(
      s.saved >= 0
          ? 'Quedó: ${Cop.format(s.saved)}'
          : 'Se gastó de más: ${Cop.format(-s.saved)}',
    );
  final change = s.expenseChange;
  if (s.previousExpense > 0 && change != 0) {
    final than = s.ongoing
        ? 'en todo ${s.previousTitle}'
        : 'en ${s.previousTitle}';
    b.writeln(
      'Gastos: ${Cop.format(change.abs())} '
      '${change > 0 ? 'más' : 'menos'} que $than.',
    );
  }
  if (s.byCategory.isNotEmpty) {
    b
      ..writeln()
      ..writeln('En qué se fue:');
    for (final (cat, amount) in s.byCategory.take(5)) {
      b.writeln('- ${cat.name}: ${Cop.format(amount)}');
    }
  }
  if (s.biggest.isNotEmpty) {
    b
      ..writeln()
      ..writeln('Gastos más grandes:');
    for (final t in s.biggest) {
      b.writeln('- ${t.title}: ${Cop.format(t.amount)}');
    }
  }
  return b.toString().trimRight();
}

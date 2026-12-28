import 'package:flutter/foundation.dart' show immutable;

import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/transactions/domain/day_range.dart';
import 'package:inti/features/transactions/domain/known_days.dart';
import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:inti/features/transactions/domain/transaction_filter.dart'
    show FlowTotals;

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
    required this.range,
    required this.scope,
    required this.income,
    required this.expense,
    required this.previousExpense,
    required this.seen,
    required this.comparable,
    required this.byCategory,
    required this.changes,
    required this.biggest,
    required this.count,
    required this.toReview,
    required this.ongoing,
  });

  /// Del [start] al [end], ambos incluidos, contra el periodo anterior
  /// ([prevStart] a [prevEnd]). Los traslados y los movimientos por revisar
  /// no cuentan: no son gastos ni ingresos. De los segundos se dice cuántos
  /// son. [known] son los días que Inti conoce.
  factory PeriodSummary.of(
    List<Transaction> all, {
    required DateTime now,
    required String title,
    required String previousTitle,
    required DateTime start,
    required DateTime end,
    required DateTime prevStart,
    required DateTime prevEnd,
    required Scope scope,
    bool ongoing = false,
    KnownDays? known,
  }) {
    final counted = all.where((t) => countsInSummary(t, scope));
    final inside = _within(start, end);
    final insideBefore = _within(prevStart, prevEnd);
    final totals = FlowTotals.of(
      all.where((t) => t.ownership.visibleIn(scope) && inside(t)),
    );
    final mine = counted.where(inside).toList(growable: false);
    final expenses = mine.where((t) => t.isExpense).toList(growable: false);
    final previous = counted.where((t) => t.isExpense && insideBefore(t));
    Map<String, int> perCategory(Iterable<Transaction> list) {
      final out = <String, int>{};
      for (final t in list) {
        // Por la categoría que se muestra: una que no conocemos va en Otros, y
        // al tocar Otros tiene que estar.
        final id = t.category.id;
        out[id] = (out[id] ?? 0) + t.amount;
      }
      return out;
    }

    final days = known ?? KnownDays.of(all, now);
    final used = {
      for (final t in counted)
        if (t.isExpense) t.accountId,
    };
    // Si a un periodo le faltan días, o la cuenta con que se gastó en el otro,
    // parecería que gastó menos. Como con los días, se deja pasar una séptima
    // parte: un café en efectivo no quita la comparación.
    bool whole(DateTime from, DateTime to, Iterable<Transaction> other) {
      if (!days.covers(from, to)) return false;
      if (used.any((id) => days.waits(id, from, to))) return false;
      final lost = {
        for (final id in used)
          if (days.lost(id, from, to)) id,
      };
      if (lost.isEmpty) return true;
      var all = 0;
      var gone = 0;
      for (final t in other) {
        all += t.amount;
        if (lost.contains(t.accountId)) gone += t.amount;
      }
      return gone * 7 <= all;
    }

    final seen = whole(start, end, previous);
    final comparable = seen && whole(prevStart, prevEnd, expenses);
    final spent = perCategory(expenses);
    final before = perCategory(previous);
    final ranked = spent.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final changes =
        [
            for (final id in {...spent.keys, ...before.keys})
              CategoryChange(
                category: Categories.byId(id),
                amount: spent[id] ?? 0,
                previous: before[id] ?? 0,
              ),
          ].where((c) {
            if (!comparable) return false;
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
      range: dayRange(start, end, now),
      scope: scope,
      income: totals.income,
      expense: totals.expense,
      previousExpense: previous.fold(0, (s, t) => s + t.amount),
      seen: seen,
      comparable: comparable,
      byCategory: [for (final e in ranked) (Categories.byId(e.key), e.value)],
      changes: changes,
      biggest: ([
        ...expenses,
      ]..sort((a, b) => b.amount.compareTo(a.amount))).take(3).toList(),
      count: mine.length,
      toReview: totals.toReviewCount,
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

  /// "18 al 24 de octubre". Si es de otro año, lo dice.
  final String range;

  /// De qué parte de la plata habla.
  final Scope scope;
  final int income;
  final int expense;
  final int previousExpense;

  /// Si Inti vio completo este periodo (hasta hoy, si no ha terminado).
  final bool seen;

  /// Si vio completos los dos. A quien empezó el 24 de octubre, noviembre
  /// siempre le parecería carísimo.
  final bool comparable;

  /// Gasto por categoría, de mayor a menor.
  final List<(Category, int)> byCategory;

  /// Lo que más cambió frente al periodo anterior, primero.
  final List<CategoryChange> changes;

  /// Los tres gastos más grandes.
  final List<Transaction> biggest;

  /// Movimientos que cuentan en el periodo.
  final int count;

  /// Los que esperan una respuesta y todavía no suman.
  final int toReview;

  /// El periodo no ha terminado (el mes en curso).
  final bool ongoing;

  /// Dentro de una frase: "octubre", "los últimos 7 días".
  String get inPhrase => title.startsWith('Últimos')
      ? 'los ${_inPhrase(title)}'
      : _inPhrase(title);

  int get saved => income - expense;

  /// Positivo: gastaste más que en el periodo anterior.
  int get expenseChange => expense - previousExpense;
}

/// Los gastos de una categoría entre dos días (ambos incluidos), del más
/// reciente al más antiguo.
List<Transaction> expensesIn(
  String categoryId,
  List<Transaction> all, {
  required DateTime from,
  required DateTime to,
  required Scope scope,
}) {
  final inside = _within(from, to);
  return all
      .where(
        (t) =>
            t.isExpense &&
            t.category.id == categoryId &&
            countsInSummary(t, scope) &&
            inside(t),
      )
      .toList()
    ..sort((a, b) => b.date.compareTo(a.date));
}

/// Si un movimiento cae del día [from] al día [to], ambos incluidos.
bool Function(Transaction t) _within(DateTime from, DateTime to) {
  final end = dayAfter(to);
  return (t) => !t.date.isBefore(from) && t.date.isBefore(end);
}

/// Si un movimiento entra en los resúmenes de la vista: los traslados y lo que
/// falta por revisar no son gastos ni ingresos.
bool countsInSummary(Transaction t, Scope scope) =>
    (t.isExpense || t.isIncome) && t.ownership.visibleIn(scope);

/// "Octubre" o, si es de otro año, "Octubre de 2025".
String monthTitle(DateTime month, DateTime now) {
  final name = Dates.monthOf(month, now);
  return '${name[0].toUpperCase()}${name.substring(1)}';
}

/// Los últimos 7 días (hoy incluido) contra los 7 anteriores.
PeriodSummary lastSevenDays(
  List<Transaction> all,
  DateTime now,
  Scope scope, {
  KnownDays? known,
}) {
  final today = dateOnly(now);
  return PeriodSummary.of(
    all,
    now: now,
    title: 'Últimos 7 días',
    previousTitle: 'los 7 días anteriores',
    start: DateTime(today.year, today.month, today.day - 6),
    end: today,
    prevStart: DateTime(today.year, today.month, today.day - 13),
    prevEnd: DateTime(today.year, today.month, today.day - 7),
    scope: scope,
    known: known,
  );
}

/// El mes de [month] (hasta hoy si es el actual) contra el mes anterior
/// completo.
PeriodSummary monthSummary(
  List<Transaction> all,
  DateTime month,
  DateTime now,
  Scope scope, {
  KnownDays? known,
}) {
  final first = DateTime(month.year, month.month);
  final previous = DateTime(month.year, month.month - 1);
  final ongoing = month.year == now.year && month.month == now.month;
  return PeriodSummary.of(
    all,
    now: now,
    title: monthTitle(first, now),
    previousTitle: Dates.month(previous),
    start: first,
    end: ongoing ? dateOnly(now) : DateTime(month.year, month.month + 1, 0),
    prevStart: previous,
    prevEnd: DateTime(month.year, month.month, 0),
    scope: scope,
    ongoing: ongoing,
    known: known,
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
  if (s.previousExpense == 0 || !s.comparable) return null;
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

/// El nombre del periodo dentro de una frase: "octubre", "últimos 7 días".
String _inPhrase(String title) =>
    '${title[0].toLowerCase()}${title.substring(1)}';

/// Asunto del correo. Si es solo una parte de la plata, dice cuál.
String summarySubject(PeriodSummary s) => switch (s.scope) {
  Scope.all => 'Resumen: ${s.title}',
  Scope.personal => 'Resumen personal: ${_inPhrase(s.title)}',
  Scope.business => 'Resumen del negocio: ${_inPhrase(s.title)}',
};

/// Texto para mandar por WhatsApp o por correo. Lo lee otra persona: no la
/// trata de tú, y si es solo una parte de la plata empieza por decirlo.
String summaryText(PeriodSummary s) {
  final (title, today) = s.scope == Scope.all
      ? (s.title, ', hasta hoy')
      : ('${s.scope.label}, ${_inPhrase(s.title)}', ' hasta hoy');
  final b = StringBuffer()
    ..writeln('$title${s.ongoing ? today : ''} (${s.range})')
    ..writeln('Entró: ${Cop.format(s.income)}')
    ..writeln('Salió: ${Cop.format(s.expense)}')
    ..writeln(
      s.saved >= 0
          ? 'Quedó: ${Cop.format(s.saved)}'
          : 'Se gastó de más: ${Cop.format(-s.saved)}',
    );
  if (s.toReview > 0) {
    final what = s.toReview == 1 ? '1 movimiento' : '${s.toReview} movimientos';
    b.writeln('Sin contar $what por revisar.');
  }
  if (!s.seen) b.writeln('Solo incluye una parte de ${s.inPhrase}.');
  final change = s.expenseChange;
  // Como en la pantalla: con un periodo visto a medias no se compara.
  if (s.comparable && s.previousExpense > 0 && change != 0) {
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

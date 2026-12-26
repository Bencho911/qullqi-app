import 'package:flutter/foundation.dart';

import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

/// Primer día del mes de [d], corrido [by] meses.
DateTime monthStart(DateTime d, [int by = 0]) => DateTime(d.year, d.month + by);

/// Qué tanto tiempo cubre la lista.
enum DateRange {
  /// El mes que se está viendo ([TransactionFilter.month]).
  month('Por mes'),
  last30('Últimos 30 días'),
  all('Todo el historial');

  DateRange(this.label);

  final String label;
}

/// Filtros de una lista de movimientos.
@immutable
class TransactionFilter {
  const TransactionFilter({
    this.query = '',
    this.kind,
    this.range = DateRange.month,
    this.month,
    this.accountIds = const {},
    this.categoryIds = const {},
  });

  final String query;

  /// `null` = todos los tipos.
  final TransactionKind? kind;
  final DateRange range;

  /// Mes que se está viendo; `null` es el actual, aunque el mes cambie con la
  /// app abierta.
  final DateTime? month;
  final Set<String> accountIds;
  final Set<String> categoryIds;

  /// Primer día del mes que se está viendo.
  DateTime monthOn(DateTime now) => monthStart(month ?? now);

  /// `true` si [d] cae en el período, contando desde [now].
  bool covers(DateTime d, DateTime now) => switch (range) {
    DateRange.month => monthStart(d) == monthOn(now),
    DateRange.last30 => daysBetween(d, now) <= 30 && !d.isAfter(now),
    DateRange.all => true,
  };

  /// Cuántos filtros de la hoja hay puestos (no cuenta la búsqueda ni el tipo,
  /// que están a la vista).
  int get sheetCount =>
      (range == DateRange.month ? 0 : 1) +
      accountIds.length +
      categoryIds.length;

  /// Nada esconde movimientos del mes que se está viendo.
  bool get isDefault => !isPartial && range == DateRange.month;

  /// La lista es solo una parte del período: hay una búsqueda o un filtro.
  bool get isPartial =>
      query.isNotEmpty ||
      kind != null ||
      accountIds.isNotEmpty ||
      categoryIds.isNotEmpty;

  /// El mismo filtro en otro mes. El actual se guarda como `null` para que siga
  /// siendo el actual cuando cambie.
  TransactionFilter toMonth(DateTime m, DateTime now) => copyWith(
    range: DateRange.month,
    month: () => monthStart(m) == monthStart(now) ? null : monthStart(m),
  );

  /// Sin búsqueda ni filtros, en el mismo mes.
  TransactionFilter get cleared => TransactionFilter(month: month);

  TransactionFilter copyWith({
    String? query,
    TransactionKind? Function()? kind,
    DateRange? range,
    DateTime? Function()? month,
    Set<String>? accountIds,
    Set<String>? categoryIds,
  }) => TransactionFilter(
    query: query ?? this.query,
    kind: kind == null ? this.kind : kind(),
    range: range ?? this.range,
    month: month == null ? this.month : month(),
    accountIds: accountIds ?? this.accountIds,
    categoryIds: categoryIds ?? this.categoryIds,
  );
}

/// Quita tildes y mayúsculas para buscar "exito" y encontrar "Éxito".
String normalizeForSearch(String s) {
  const from = 'áéíóúüñÁÉÍÓÚÜÑ';
  const to = 'aeiouunaeiouun';
  final b = StringBuffer();
  for (final ch in s.split('')) {
    final i = from.indexOf(ch);
    b.write(i >= 0 ? to[i] : ch);
  }
  return b.toString().toLowerCase().trim();
}

/// Dónde se busca: comercio, categoría, cuenta y nota, ya sin tildes.
String searchTextOf(Transaction t, String accountName) => normalizeForSearch(
  '${t.title} ${t.category.name} $accountName ${t.note ?? ''}',
);

/// Aplica la vista y los filtros. [accountName] da el nombre de la cuenta
/// para que la búsqueda también la encuentre ("nequi"); [searchText] evita
/// volver a prepararlo en cada letra.
List<Transaction> applyFilter(
  List<Transaction> all,
  TransactionFilter f, {
  required Scope scope,
  required DateTime now,
  required String Function(String accountId) accountName,
  String Function(Transaction t)? searchText,
}) {
  final q = normalizeForSearch(f.query);
  return all.where((t) {
    if (!t.ownership.visibleIn(scope)) return false;
    if (f.kind != null && t.kind != f.kind) return false;
    if (!f.covers(t.date, now)) return false;
    if (f.accountIds.isNotEmpty && !f.accountIds.contains(t.accountId)) {
      return false;
    }
    if (f.categoryIds.isNotEmpty && !f.categoryIds.contains(t.categoryId)) {
      return false;
    }
    if (q.isEmpty) return true;
    final text =
        searchText?.call(t) ?? searchTextOf(t, accountName(t.accountId));
    return text.contains(q);
  }).toList();
}

/// Lo que entró, lo que salió y lo que solo cambió de cuenta. Los traslados
/// van aparte: son tu plata moviéndose entre tus cuentas.
@immutable
class FlowTotals {
  const FlowTotals({
    required this.income,
    required this.expense,
    this.moved = 0,
    this.toReview = 0,
    this.toReviewCount = 0,
  });

  factory FlowTotals.of(Iterable<Transaction> list) {
    var income = 0;
    var expense = 0;
    var moved = 0;
    var toReview = 0;
    var toReviewCount = 0;
    for (final t in list) {
      if (t.isTransfer) {
        moved += t.amount;
      } else if (t.isIncome) {
        income += t.amount;
      } else if (t.isExpense) {
        expense += t.amount;
      } else {
        toReview += t.amount;
        toReviewCount++;
      }
    }
    return FlowTotals(
      income: income,
      expense: expense,
      moved: moved,
      toReview: toReview,
      toReviewCount: toReviewCount,
    );
  }

  final int income;
  final int expense;

  /// Traslados entre tus cuentas.
  final int moved;

  /// Lo que llegó como gasto o ingreso y parece un traslado: no suma en
  /// ninguno de los dos hasta que la persona responda.
  final int toReview;
  final int toReviewCount;

  int get net => income - expense;
}

/// Grupo de movimientos de un mismo día.
@immutable
class DayGroup {
  DayGroup(this.label, this.items);

  /// "Hoy", "Ayer" o "21 de octubre".
  final String label;
  final List<Transaction> items;

  late final FlowTotals totals = FlowTotals.of(items);
}

/// Agrupa por día, del más reciente al más antiguo.
List<DayGroup> groupByDay(List<Transaction> list, DateTime now) {
  final sorted = [...list]..sort((a, b) => b.date.compareTo(a.date));
  final groups = <DayGroup>[];
  DateTime? day;
  for (final t in sorted) {
    final d = dateOnly(t.date);
    if (d == day) {
      groups.last.items.add(t);
    } else {
      day = d;
      groups.add(DayGroup(dayLabel(d, now), [t]));
    }
  }
  return groups;
}

/// "Hoy", "Ayer", "21 de octubre" o, si es de otro año, "21 de octubre de
/// 2025".
String dayLabel(DateTime d, DateTime now) => d.year == now.year
    ? Dates.relativeDay(d, now)
    : daysBetween(d, now) <= 1
    ? Dates.relativeDay(d, now)
    : '${Dates.dayMonth(d)} de ${d.year}';

/// "Sábado, 24 de octubre, 14:32". Sin hora si no se sabe (un extracto solo
/// trae el día).
String whenLabel(DateTime d) => d == dateOnly(d)
    ? Dates.longDay(d)
    : '${Dates.longDay(d)}, ${Dates.time(d)}';

/// "octubre" o, si es de otro año, "octubre de 2025".
String monthLabel(DateTime m, DateTime now) =>
    m.year == now.year ? Dates.month(m) : '${Dates.month(m)} de ${m.year}';

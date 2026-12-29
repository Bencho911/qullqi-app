import 'package:flutter/foundation.dart';

import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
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
  bool covers(DateTime d, DateTime now) => _periodOn(now)(d);

  /// [covers] para una lista entera. Armar una fecha es lo más lento de filtrar
  /// miles de movimientos: aquí solo se arman las dos puntas, una vez.
  bool Function(DateTime d) _periodOn(DateTime now) {
    switch (range) {
      case DateRange.month:
        final from = monthOn(now);
        final to = monthStart(from, 1);
        return (d) => !d.isBefore(from) && d.isBefore(to);
      case DateRange.last30:
        // Con hoy son 30, como en el día típico del Inicio. Hoy va entero: con
        // la hora de [now], que es de cuando se abrió la app, lo que se anota
        // después no saldría.
        final from = dayAfter(now, -29);
        final to = dayAfter(now);
        return (d) => !d.isBefore(from) && d.isBefore(to);
      case DateRange.all:
        return (_) => true;
    }
  }

  /// `true` si [t] cumple todo lo que se eligió: las fechas, el tipo, las
  /// cuentas y las categorías. Lo escrito en el buscador va aparte.
  bool picks(Transaction t, DateTime now) => pickerOn(now)(t);

  /// [picks] para una lista entera.
  bool Function(Transaction t) pickerOn(DateTime now) {
    final covers = _periodOn(now);
    return (t) =>
        (kind == null || t.kind == kind) &&
        covers(t.date) &&
        // Un traslado también es de la cuenta a la que llegó.
        (accountIds.isEmpty || accountIds.any(t.touches)) &&
        (categoryIds.isEmpty || categoryIds.contains(t.categoryId));
  }

  /// Pide ver lo mismo que [o]: solo cambia lo escrito en el buscador.
  bool picksLike(TransactionFilter o) =>
      kind == o.kind &&
      range == o.range &&
      month == o.month &&
      setEquals(accountIds, o.accountIds) &&
      setEquals(categoryIds, o.categoryIds);

  /// Cuántos filtros de la hoja hay puestos (no cuenta la búsqueda ni el tipo,
  /// que están a la vista).
  int get sheetCount =>
      (range == DateRange.month ? 0 : 1) +
      accountIds.length +
      categoryIds.length;

  /// Nada esconde movimientos del mes que se está viendo.
  bool get isDefault => !isPartial && range == DateRange.month;

  /// La lista es solo una parte del período: hay una búsqueda o un filtro.
  bool get isPartial => query.trim().isNotEmpty || narrows;

  /// Hay un tipo, una cuenta o una categoría elegidos.
  bool get narrows =>
      kind != null || accountIds.isNotEmpty || categoryIds.isNotEmpty;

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

/// Lo que se escribió en el buscador, listo para comparar.
///
/// Encuentra las palabras en cualquier orden ("chapinero exito") y también el
/// valor, escrito como sea: "85400", "85.400" o "$85.400,00". Es lo que se
/// tiene a la mano cuando llega un mensaje del banco.
@immutable
class SearchQuery {
  factory SearchQuery(String text) {
    final plain = normalizeForSearch(text);
    return SearchQuery._([
      for (final w in plain.split(RegExp(r'\s+')))
        // Un "$" suelto es el comienzo de un valor, no una palabra.
        if (w.contains(RegExp('[a-z0-9]'))) (w, _amountOf(w)),
    ], _amountOf(plain));
  }

  const SearchQuery._(this._words, this._whole);

  /// Cada palabra y, si es un valor, sus cifras.
  final List<(String, String?)> _words;

  /// Lo escrito es solo un valor ("$ 85.400").
  final String? _whole;

  bool get isEmpty => _words.isEmpty;

  static final RegExp _figure = RegExp(r'^\$?[\d.\s]+(?:,\d{0,2})?$');

  /// Las cifras de un valor, sin el signo pesos ni los centavos. Los puntos se
  /// quedan si los trae: con ellos ya se sabe que "85.400" no es el comienzo de
  /// "854.000". `null` si no es un valor.
  static String? _amountOf(String s) =>
      _figure.hasMatch(s) && s.contains(RegExp(r'\d'))
      ? s.split(',').first.replaceAll(RegExp(r'[$\s]'), '')
      : null;

  static bool _startsAs(int amount, String? typed) => switch (typed) {
    null => false,
    final t when t.contains('.') => Cop.format(
      amount,
    ).substring(1).startsWith(t),
    final t => '$amount'.startsWith(t),
  };

  /// Si un movimiento con ese [text] (ver [searchTextOf]) y ese [amount] es lo
  /// que se busca.
  bool matches(String text, int amount) =>
      _startsAs(amount, _whole) ||
      _words.every((w) => text.contains(w.$1) || _startsAs(amount, w.$2));
}

/// Aplica la vista, los filtros y la búsqueda. [accountName] da el nombre de la
/// cuenta para que la búsqueda también la encuentre ("nequi"); [searchText]
/// evita volver a prepararlo en cada letra.
List<Transaction> applyFilter(
  List<Transaction> all,
  TransactionFilter f, {
  required Scope scope,
  required DateTime now,
  required String Function(String accountId) accountName,
  String Function(Transaction t)? searchText,
}) {
  final q = SearchQuery(f.query);
  final picks = f.pickerOn(now);
  return all.where((t) {
    if (!t.ownership.visibleIn(scope) || !picks(t)) return false;
    if (q.isEmpty) return true;
    final text =
        searchText?.call(t) ?? searchTextOf(t, accountName(t.accountId));
    return q.matches(text, t.amount);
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
  DayGroup(this.day, this.now, this.items);

  final DateTime day;
  final DateTime now;
  final List<Transaction> items;

  /// "Hoy", "Ayer" o "21 de octubre". Se arma al mostrarlo: en todo el
  /// historial hay cientos de días y se ven tres.
  late final String label = Dates.relativeDay(day, now);

  late final FlowTotals totals = FlowTotals.of(items);
}

/// Agrupa por día, del más reciente al más antiguo.
List<DayGroup> groupByDay(List<Transaction> list, DateTime now) {
  final sorted = [...list]..sort((a, b) => b.date.compareTo(a.date));
  final groups = <DayGroup>[];
  DateTime? day;
  for (final t in sorted) {
    // Van de atrás para adelante: es del mismo día si no es de antes.
    if (day != null && !t.date.isBefore(day)) {
      groups.last.items.add(t);
    } else {
      day = dateOnly(t.date);
      groups.add(DayGroup(day, now, [t]));
    }
  }
  return groups;
}

/// "Sábado, 24 de octubre, 14:32". Sin hora si no se sabe (un extracto solo
/// trae el día).
String whenLabel(DateTime d, DateTime now) => d == dateOnly(d)
    ? Dates.longDay(d, now)
    : '${Dates.longDay(d, now)}, ${Dates.time(d)}';

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable;

import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:inti/features/transactions/domain/transaction_filter.dart';

/// De qué es la cifra: lo que salió, lo que entró o lo que solo cambió de
/// cuenta.
enum FlowMeasure { spent, received, moved }

/// Lo de un día o, al ver todo el historial, lo de un mes.
@immutable
class FlowBar {
  const FlowBar(this.date, this.amount);

  final DateTime date;
  final int amount;
}

/// Cómo se fue la plata en lo que se está viendo: cuánto, de qué y cómo se
/// repartió en los días.
@immutable
class PeriodFlow {
  const PeriodFlow({
    required this.filter,
    required this.now,
    required this.measure,
    required this.totals,
    required this.count,
    required this.bars,
    required this.today,
    this.subject = '',
    this.place = '',
    this.movedIn = 0,
    this.movedOut = 0,
    this.owner = Ownership.personal,
    this.apart = 0,
  });

  /// [list] son los movimientos de la vista, de cualquier fecha. De [filter]
  /// cuentan las fechas, el tipo, las cuentas y las categorías: la cifra es de
  /// lo que la persona pidió ver. Lo que escribe en el buscador no la cambia.
  ///
  /// [within] es la cuenta, si la lista es la de una sola, y [owner], de quién
  /// es.
  factory PeriodFlow.of(
    Iterable<Transaction> list,
    TransactionFilter filter,
    DateTime now, {
    String Function(String accountId)? accountName,
    String? within,
    Ownership? owner,
  }) {
    final inside = list.where(filter.pickerOn(now)).toList();
    final totals = FlowTotals.of(inside);
    // Entre todas las cuentas un traslado no mueve nada; en una sola, sí.
    final own = within == null ? filter.accountIds : {within};
    var movedIn = 0;
    var movedOut = 0;
    if (own.isNotEmpty) {
      for (final t in inside.where((t) => t.isTransfer)) {
        final effect = own.fold(0, (sum, id) => sum + t.effectOn(id));
        effect > 0 ? movedIn += effect : movedOut -= effect;
      }
    }
    final measure = switch (filter.kind) {
      TransactionKind.expense => FlowMeasure.spent,
      TransactionKind.income => FlowMeasure.received,
      TransactionKind.transfer => FlowMeasure.moved,
      // En una categoría de ingresos, lo que se vino a ver es lo que entró.
      null
          when filter.categoryIds.isNotEmpty &&
              totals.expense == 0 &&
              totals.income > 0 =>
        FlowMeasure.received,
      null => FlowMeasure.spent,
    };
    bool counts(Transaction t) => switch (measure) {
      FlowMeasure.spent => t.isExpense,
      FlowMeasure.received => t.isIncome,
      FlowMeasure.moved => t.isTransfer,
    };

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
        for (var d = 29; d >= 0; d--)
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
    final amounts = <DateTime, int>{};
    var count = 0;
    var apart = 0;
    for (final t in inside.where(counts)) {
      count++;
      if (owner != null && !t.isTransfer && t.ownership != owner) {
        apart += t.amount;
      }
      final key = byMonth ? monthStart(t.date) : dateOnly(t.date);
      amounts[key] = (amounts[key] ?? 0) + t.amount;
    }
    final today = dates.indexOf(current);
    final accounts = [
      if (accountName != null)
        for (final id in filter.accountIds) accountName(id),
    ];
    return PeriodFlow(
      filter: filter,
      now: now,
      measure: measure,
      totals: totals,
      count: count,
      bars: [for (final d in dates) FlowBar(d, amounts[d] ?? 0)],
      today: today < 0 ? null : today,
      subject: _subject(filter, measure, accounts),
      place: _few(accounts, 'cuentas'),
      movedIn: movedIn,
      movedOut: movedOut,
      owner: owner ?? Ownership.personal,
      apart: apart,
    );
  }

  final TransactionFilter filter;
  final DateTime now;
  final FlowMeasure measure;

  /// De todo lo que cumple el filtro.
  final FlowTotals totals;

  /// Cuántos movimientos suman en la cifra.
  final int count;

  /// Una por día (o por mes), en orden.
  final List<FlowBar> bars;

  /// La barra de hoy; `null` si el período ya terminó.
  final int? today;

  /// "en Mercado con Nequi": de qué parte es, si es solo una parte.
  final String subject;

  /// "Nequi": de qué cuentas, si no son todas.
  final String place;

  /// Traslados que llegaron a esas cuentas y que salieron de ellas. Los que van
  /// de una a otra de las mismas no cuentan.
  final int movedIn;
  final int movedOut;

  /// De la cifra de una cuenta de [owner], lo que cuenta en la otra parte de la
  /// plata: un gasto del negocio pagado con la cuenta personal.
  final Ownership owner;
  final int apart;

  /// Lo que cambió la plata de esas cuentas.
  int get change => totals.net + movedIn - movedOut;

  DateRange get range => filter.range;

  /// La cifra.
  int get value => switch (measure) {
    FlowMeasure.spent => totals.expense,
    FlowMeasure.received => totals.income,
    FlowMeasure.moved => totals.moved,
  };

  int get highest => bars.fold(0, (m, b) => math.max(m, b.amount));

  /// "octubre", "los últimos 30 días", "todo el historial".
  String get name => switch (range) {
    DateRange.month => Dates.monthOf(bars.first.date, now),
    DateRange.last30 => 'los últimos 30 días',
    DateRange.all => 'todo el historial',
  };

  /// "en octubre", "desde julio".
  String get when => range == DateRange.all
      ? 'desde ${Dates.monthOf(bars.first.date, now)}'
      : 'en $name';

  String get verb => switch (measure) {
    FlowMeasure.spent => 'Gastaste',
    FlowMeasure.received => 'Entraron',
    FlowMeasure.moved => 'Pasaste',
  };

  /// De qué es la cifra: "Gastaste en octubre", "Gastaste en Mercado con Nequi
  /// en octubre".
  String get title => [verb, if (subject.isNotEmpty) subject, when].join(' ');

  /// Hasta dos nombres; más no caben en un título, y los chips de abajo ya
  /// dicen cuáles son.
  static String _few(List<String> names, String plural) => switch (names) {
    [] => '',
    [final a] => a,
    [final a, final b] when !a.contains(' y ') && !b.contains(' y ') =>
      '$a y $b',
    _ => '${names.length} $plural',
  };

  static String _subject(
    TransactionFilter filter,
    FlowMeasure measure,
    List<String> accounts,
  ) {
    final categories = [
      for (final c in Categories.all)
        if (filter.categoryIds.contains(c.id)) c.name,
    ];
    if (measure == FlowMeasure.moved) {
      return accounts.length == 1
          ? 'entre ${accounts.single} y tus otras cuentas'
          : 'entre tus cuentas';
    }
    final spent = measure == FlowMeasure.spent;
    return [
      if (categories.isNotEmpty) ...[
        if (spent) 'en' else 'por',
        _few(categories, 'categorías'),
      ],
      if (accounts.isNotEmpty) ...[
        if (spent) 'con' else 'a',
        _few(accounts, 'cuentas'),
      ],
    ].join(' ');
  }

  /// Qué acompaña a la cifra: lo que entró o, si se pidió ver solo una parte,
  /// en cuántos movimientos.
  String get caption => _complete(
    measure == FlowMeasure.spent &&
            filter.kind == null &&
            filter.categoryIds.isEmpty
        ? _income
        : _counted,
  );

  /// Lo mismo para una tarjeta: ahí no entra plata, solo se gasta.
  String get cardCaption => _complete(
    expenses > 0
        ? _counted
        : today == null
        ? 'En todo el mes no gastaste con ella.'
        : 'Hasta hoy no has gastado con ella.',
  );

  int get expenses => measure == FlowMeasure.spent ? count : 0;

  String get _until => today == null ? 'En todo el mes' : 'Hasta hoy';

  /// Lo que entró, con su plazo. En una cuenta también cuenta lo que llegó de
  /// las demás, y se dice lo que se pasó a ellas: sin los traslados, no cuadra
  /// con su lista ni con su saldo.
  String get _income {
    final all = totals.income + movedIn;
    final from = movedIn == 0
        ? ''
        : totals.income == 0
        ? ' de tus otras cuentas'
        : ', contando traslados';
    final came = all > 0
        ? '$_until entraron ${Cop.format(all)}$from.'
        : today == null
        ? 'En todo el mes no entró plata.'
        : 'Hasta hoy no ha entrado plata.';
    return movedOut == 0
        ? came
        : '$came Pasaste ${Cop.format(movedOut)} a otras cuentas.';
  }

  String get _counted {
    if (count == 0) {
      return today == null
          ? 'En todo el mes no hubo nada.'
          : 'Hasta hoy no hay nada.';
    }
    final (one, many) = switch (measure) {
      FlowMeasure.spent => ('un gasto', 'gastos'),
      FlowMeasure.received => ('un ingreso', 'ingresos'),
      FlowMeasure.moved => ('un traslado', 'traslados'),
    };
    return '$_until, en ${count == 1 ? one : '$count $many'}.';
  }

  /// Con lo que hace falta para que la cifra cuadre con la lista de abajo y con
  /// las demás: lo que parece un traslado no suma hasta que la persona
  /// responda, y lo del negocio no está en la vista Personal.
  String _complete(String text) {
    final whose = owner == Ownership.personal ? 'del negocio' : 'personales';
    final waiting = totals.toReviewCount;
    return [
      if (apart > 0) 'Incluye ${Cop.format(apart)} $whose.',
      text,
      if (waiting > 0) 'Sin contar $waiting por revisar.',
    ].join(' ');
  }

  /// El dibujo dicho en una frase, para el lector de pantalla.
  String get spoken {
    final filled = bars.where((b) => b.amount > 0).toList();
    final (none, on, most) = switch (measure) {
      FlowMeasure.spent => ('Sin gastos', 'Gastaste', 'gasto'),
      FlowMeasure.received => ('Sin ingresos', 'Entró plata', 'ingresos'),
      FlowMeasure.moved => ('Sin traslados', 'Pasaste plata', 'traslados'),
    };
    if (filled.isEmpty) return '$none en $name.';
    final top = filled.reduce((a, b) => b.amount > a.amount ? b : a);
    final amount = Cop.spoken(top.amount);
    if (range == DateRange.all) {
      return 'El mes con más $most fue ${Dates.monthOf(top.date, now)}, con '
          '$amount.';
    }
    final days = filled.length == 1
        ? '$on un solo día'
        : '$on en ${filled.length} días';
    return '$days. El más alto fue el ${Dates.dayMonth(top.date)}, con '
        '$amount.';
  }
}

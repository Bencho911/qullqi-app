import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable;

import 'package:inti/core/clock/clock.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

/// De qué días sabe Inti lo que pasó.
///
/// Quien empezó el 24 no tiene un octubre completo, y del extracto de
/// septiembre hasta hoy hay un hueco. Repartir un gasto entre días que no se
/// conocen, o comparar con un mes visto a medias, da cifras que nadie gastó.
@immutable
class KnownDays {
  const KnownDays._(this._since, this._statements);

  /// Desde [day] se sabe todo.
  KnownDays.since(DateTime day) : this._(dateOnly(day), const []);

  /// Según [all]: los movimientos de cualquier parte de la plata. Un negocio
  /// que apenas se mueve no es alguien que apenas empieza.
  factory KnownDays.of(Iterable<Transaction> all, DateTime now) {
    // Con miles de movimientos, armar una fecha por cada uno se siente: se
    // arma una por cada día distinto.
    final days = <int, DateTime>{};
    final statements = <(String, int, int), _Span>{};
    for (final t in all) {
      final d = t.date;
      if (d.isAfter(now)) continue;
      if (t.source != TransactionSource.imported) {
        days[(d.year * 100 + d.month) * 100 + d.day] ??= dateOnly(d);
        continue;
      }
      final key = (t.accountId, d.year, d.month);
      final s = statements[key];
      statements[key] = (
        from: s == null || d.isBefore(s.from) ? d : s.from,
        to: s == null || d.isAfter(s.to) ? d : s.to,
      );
    }
    return KnownDays._(_start(days.values.toList()..sort()), [
      for (final s in statements.values) _stretched(s, now),
    ]);
  }

  /// Desde cuándo se sabe todo. `null` si solo hay extractos, o nada.
  final DateTime? _since;

  /// Lo que cubre el extracto de cada cuenta en cada mes.
  final List<_Span> _statements;

  static const int _week = 7;

  /// Sin un solo movimiento en este tiempo, es que dejó de usarla.
  static const int _absence = 45;

  /// Desde el primer movimiento, sin contar los gastos viejos que se anotaron
  /// sueltos: el arriendo del 1 no dice qué pasó desde entonces. Si son tres o
  /// más, no es que apenas empiece: así mueve su plata. Quien vuelve después
  /// de una ausencia empieza otra vez.
  static DateTime? _start(List<DateTime> days) {
    if (days.isEmpty) return null;
    var first = 0;
    for (var i = 1; i < days.length; i++) {
      if (daysBetween(days[i - 1], days[i]) > _absence) first = i;
    }
    var day = first;
    while (day + 1 < days.length &&
        daysBetween(days[day], days[day + 1]) > _week) {
      day++;
    }
    return days[day - first < 3 ? day : first];
  }

  /// De un extracto solo se ven sus movimientos: si el primero es del 5, los
  /// días de antes también estaban. En el mes en curso no se sabe hasta cuándo
  /// llegaba.
  static _Span _stretched(_Span s, DateTime now) {
    final first = DateTime(s.from.year, s.from.month);
    final last = DateTime(s.to.year, s.to.month + 1, 0);
    final from = dayAfter(s.from, -_week);
    final to = dayAfter(s.to, _week);
    return (
      from: from.isBefore(first) ? first : from,
      to: !last.isBefore(dateOnly(now))
          ? dateOnly(s.to)
          : to.isAfter(last)
          ? last
          : to,
    );
  }

  /// Si se sabe qué pasó el día de [date].
  bool has(DateTime date) {
    final day = dateOnly(date);
    return (_since != null && !day.isBefore(_since)) ||
        _statements.any((s) => !day.isBefore(s.from) && !day.isAfter(s.to));
  }

  /// Cuántos días se conocen de [from] a [to], ambos incluidos.
  int countIn(DateTime from, DateTime to) =>
      [for (var i = 0; i <= daysBetween(from, to); i++) dayAfter(from, i)]
          .where(has)
          .length;

  /// Si se conocen casi todos los días de [from] a [to]: falta, como mucho, uno
  /// de cada siete.
  bool covers(DateTime from, DateTime to) {
    final days = math.max(0, daysBetween(from, to) + 1);
    return countIn(from, to) * _week >= days * (_week - 1);
  }
}

typedef _Span = ({DateTime from, DateTime to});

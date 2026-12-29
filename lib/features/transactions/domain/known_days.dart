import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable;

import 'package:inti/core/clock/clock.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

/// De qué días sabe Inti lo que pasó.
///
/// Quien empezó el 24 no tiene un octubre completo, y del extracto de
/// septiembre hasta hoy hay un hueco. Repartir un gasto entre días que no se
/// conocen, o comparar con un mes visto a medias, da cifras que nadie gastó.
@immutable
class KnownDays {
  const KnownDays._(
    this._since,
    this._spans, [
    this._partly = const {},
    this._expired = const {},
  ]);

  /// Desde [day] se sabe todo.
  KnownDays.since(DateTime day) : this._(dateOnly(day), const []);

  /// Según [all]: los movimientos de cualquier parte de la plata. Un negocio
  /// que apenas se mueve no es alguien que apenas empieza.
  ///
  /// [accounts] dice qué bancos siguen conectados. Sin ellas, todos.
  factory KnownDays.of(
    Iterable<Transaction> all,
    DateTime now, {
    Iterable<Account>? accounts,
  }) {
    // Con miles de movimientos, armar una fecha por cada uno se siente: se
    // arma una por cada día distinto.
    final days = <int, DateTime>{};
    final statements = <(String, int, int), _Span>{};
    final banks = <String, _Span>{};
    // Los días en que se anotó algo a mano en cada cuenta.
    final byHand = <String, Map<int, DateTime>>{};
    final tomorrow = dayAfter(now);
    for (final t in all) {
      final d = t.date;
      // Una fecha futura está mal puesta. Se mira el día y no la hora: [now] es
      // de cuando se abrió la app.
      if (!d.isBefore(tomorrow)) continue;
      switch (t.source) {
        case TransactionSource.synced || TransactionSource.notice:
          banks[t.accountId] = _with(banks[t.accountId], d);
        case TransactionSource.manual || TransactionSource.inti:
          final key = (d.year * 100 + d.month) * 100 + d.day;
          final day = days[key] ??= dateOnly(d);
          (byHand[t.accountId] ??= {})[key] = day;
        case TransactionSource.imported:
          final key = (t.accountId, d.year, d.month);
          statements[key] = _with(statements[key], d);
      }
    }
    // Un banco conectado, o del que el teléfono lee los avisos, trae todo
    // desde su primer movimiento, aunque se mueva poco: ahí no hay huecos. El
    // que dejó de actualizarse, solo hasta ese día.
    DateTime? synced;
    final over = <_Span>[];
    // De las que no se sabe todo: la de un banco que dejó de actualizarse, la
    // que solo se conoce por extractos y la que se lleva a mano.
    final partly = <String, List<_Span>>{
      for (final id in {for (final k in statements.keys) k.$1, ...byHand.keys})
        if (!banks.containsKey(id)) id: [],
    };
    for (final MapEntry(key: id, value: seen) in banks.entries) {
      final from = dateOnly(seen.from);
      final until = _stoppedOn(id, seen.to, accounts);
      if (until == null) {
        if (synced == null || from.isBefore(synced)) synced = from;
        continue;
      }
      final span = (from: from, to: dateOnly(until));
      over.add(span);
      partly[id] = [span];
    }
    for (final MapEntry(key: (id, _, _), value: s) in statements.entries) {
      partly[id]?.add(_stretched(s, now));
    }
    // Lo que se siguió anotando a mano en ellas también se sabe, si de verdad
    // se siguió: un gasto suelto no dice qué pasó el resto del mes.
    for (final MapEntry(key: id, value: spans) in partly.entries) {
      final own = [...?byHand[id]?.values]..sort();
      final (:since, :before) = _seasons(own, now);
      spans.addAll([
        ...before,
        if (since != null) (from: since, to: dateOnly(now)),
      ]);
    }
    final (:since, :before) = _seasons(days.values.toList()..sort(), now);
    return KnownDays._(
      synced == null || (since?.isBefore(synced) ?? false) ? since : synced,
      [
        ...before,
        ...over,
        for (final s in statements.values) _stretched(s, now),
      ],
      partly,
      {
        for (final a in accounts ?? const <Account>[])
          if (a.status == ConnectionStatus.needsReconnect) a.id,
      },
    );
  }

  /// Desde cuándo se sabe todo. `null` si solo hay extractos, o nada.
  final DateTime? _since;

  /// Lo que cubre el extracto de cada cuenta en cada mes, las temporadas en que
  /// se anotó a mano antes de [_since] y lo que alcanzó a traer un banco que
  /// dejó de actualizarse.
  final List<_Span> _spans;

  /// Las cuentas de las que no se sabe todo, y lo que se sabe de cada una.
  final Map<String, List<_Span>> _partly;

  /// Las que esperan a que se renueve su permiso.
  final Set<String> _expired;

  static const int _week = 7;

  /// [span] con el día [d] adentro.
  static _Span _with(_Span? span, DateTime d) => (
    from: span == null || d.isBefore(span.from) ? d : span.from,
    to: span == null || d.isAfter(span.to) ? d : span.to,
  );

  /// Hasta cuándo trajo movimientos la cuenta [id], o `null` si sigue
  /// conectada. Con el permiso vencido, hasta la última vez que se actualizó;
  /// si se quitó de Inti, o ahora la lleva la persona, hasta su [last]
  /// movimiento.
  static DateTime? _stoppedOn(
    String id,
    DateTime last,
    Iterable<Account>? accounts,
  ) {
    if (accounts == null) return null;
    final account = accounts.where((a) => a.id == id).firstOrNull;
    if (account == null || account.isManual) return last;
    if (account.status != ConnectionStatus.needsReconnect) return null;
    return account.lastSync.isAfter(last) ? account.lastSync : last;
  }

  /// Desde el primer movimiento, sin contar los gastos viejos que se anotaron
  /// sueltos: el arriendo del 1 no dice qué pasó desde entonces. Si son tres o
  /// más, no es que apenas empiece: así mueve su plata.
  static DateTime? _start(List<DateTime> days) {
    if (days.isEmpty) return null;
    var loose = 0;
    while (loose + 1 < days.length &&
        daysBetween(days[loose], days[loose + 1]) > _week) {
      loose++;
    }
    return days[loose < 3 ? loose : 0];
  }

  /// Las temporadas en que se anotó a mano, según los [days] en que hay algo:
  /// un mes sin nada no es un mes sin gastar. De cada una se sabe hasta su
  /// último movimiento; de la que sigue abierta, hasta hoy.
  ///
  /// Se dejó de anotar si pasan más de dos semanas y es mucho más de lo de
  /// siempre (nueve de cada diez huecos): quien anota una vez al mes no se ha
  /// ido.
  static ({DateTime? since, List<_Span> before}) _seasons(
    List<DateTime> days,
    DateTime now,
  ) {
    final start = _start(days);
    if (start == null) return (since: null, before: const []);
    final own = days.sublist(days.indexOf(start));
    final gaps = [
      for (var i = 1; i < own.length; i++) daysBetween(own[i - 1], own[i]),
    ];
    final usual = gaps.isEmpty
        ? 0
        : ([...gaps]..sort())[(gaps.length - 1) * 9 ~/ 10];
    final most = math.max(2 * _week, 3 * usual);
    final before = <_Span>[];
    var from = start;
    for (final (i, gap) in gaps.indexed) {
      if (gap <= most) continue;
      before.add((from: from, to: own[i]));
      from = own[i + 1];
    }
    // Si lleva todo ese tiempo sin anotar, la última también se acabó.
    final open = daysBetween(own.last, now) <= most;
    if (!open) before.add((from: from, to: own.last));
    return (since: open ? from : null, before: before);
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
        _spans.any((s) => !day.isBefore(s.from) && !day.isAfter(s.to));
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

  /// Si de la cuenta [accountId] faltan, de [from] a [to], más días de los que
  /// se dejan pasar en [covers]: lo que se gastó ahí con ella no está, aunque
  /// otra siga al día.
  bool lost(String accountId, DateTime from, DateTime to) {
    final spans = _partly[accountId];
    if (spans == null) return false;
    final days = daysBetween(from, to) + 1;
    final missing = [for (var i = 0; i < days; i++) dayAfter(from, i)]
        .where(
          (d) => !spans.any((s) => !d.isBefore(s.from) && !d.isAfter(s.to)),
        )
        .length;
    return missing * _week > days;
  }

  /// Si además es porque se le venció el permiso. Se siguió gastando con ella,
  /// y eso falta en todo lo que vino después: aunque en ninguno de los dos
  /// periodos que se comparan se vea nada de ella.
  bool waits(String accountId, DateTime from, DateTime to) =>
      _expired.contains(accountId) && lost(accountId, from, to);
}

typedef _Span = ({DateTime from, DateTime to});

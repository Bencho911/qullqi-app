import 'dart:convert';

import 'package:flutter/foundation.dart' show immutable;

import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/home/domain/home_data.dart';
import 'package:inti/features/home/domain/money_summary.dart';

/// "2026-10-27": un día, sin hora ni zona.
String _isoDay(DateTime d) => dateOnly(d).toIso8601String().substring(0, 10);

/// Un pago próximo tal como lo muestra un widget.
@immutable
class WidgetPayment {
  const WidgetPayment({
    required this.title,
    required this.shortTitle,
    required this.due,
    this.amount,
    this.pastLabel,
    this.calm = false,
  });

  /// [p] como lo diría la app, sin el monto si [showAmount] es `false`.
  factory WidgetPayment.of(UpcomingPayment p, {required bool showAmount}) {
    final dayAfter = DateTime(p.due.year, p.due.month, p.due.day + 1);
    return WidgetPayment(
      title: p.title,
      shortTitle: p.kind == PaymentKind.card
          ? p.title.replaceFirst('Tarjeta ', '')
          : p.title.split(': ').first,
      amount: showAmount ? p.amount : null,
      due: p.due,
      pastLabel: p.overdueOn(dayAfter) ? null : p.dueLabel(dayAfter),
      calm: p.minimumCovered,
    );
  }

  /// "Tarjeta Visa •• 4521".
  final String title;

  /// Lo justo para reconocerlo donde no cabe el nombre entero: "Visa •• 4521",
  /// "Papelería El Norte".
  final String shortTitle;

  /// `null` cuando la persona eligió ocultar los montos.
  final int? amount;

  /// El día que vence. Va la fecha y no cuántos días faltan: el widget sigue en
  /// la pantalla aunque nadie abra Inti, y los cuenta él cada medianoche.
  final DateTime due;

  /// Qué decir cuando la fecha pasa y no se puede asegurar que esté vencido
  /// ("Era hacia el 12 de noviembre"). `null` si es "Venció hace 2 días".
  final String? pastLabel;

  /// Ya no hay prisa: el mínimo de la tarjeta está cubierto.
  final bool calm;

  Map<String, Object?> toJson() => {
    'title': title,
    'shortTitle': shortTitle,
    'amount': amount,
    'due': _isoDay(due),
    'pastLabel': pastLabel,
    'calm': calm,
  };
}

/// Lo que ven los widgets, los atajos y Siri. Es una foto pequeña y
/// autosuficiente: el widget no entra a la app ni consulta nada más.
@immutable
class WidgetSnapshot {
  const WidgetSnapshot({
    required this.updatedAt,
    required this.firstName,
    required this.scopeLabel,
    required this.amountsHidden,
    required this.runsShort,
    required this.unread,
    required this.payments,
    required this.spoken,
    this.available,
    this.perDay,
    this.perDayUntil,
    this.netWorth,
  });

  /// Versión del formato. Si no es la que conoce (la app se acaba de
  /// actualizar), el widget pide abrir Inti en vez de leer mal.
  static const int version = 2;

  /// De cuándo son las cifras. Si nadie abre la app ese día, el widget lo dice.
  final DateTime updatedAt;
  final String firstName;

  /// "Todo", "Personal" o "Negocio".
  final String scopeLabel;

  /// Los montos van en `null`: se muestra "Abre Inti".
  final bool amountsHidden;
  final bool runsShort;

  /// Lo que hay por resolver: el número de la campana.
  final int unread;
  final List<WidgetPayment> payments;

  /// Lo que contesta Siri a "¿Cuánto puedo gastar?".
  final String spoken;

  /// Negativo: es lo que falta para lo que vence.
  final int? available;

  /// Cuánto por día hasta [perDayUntil], el mismo del Inicio. `null` si no
  /// queda nada que repartir.
  final int? perDay;

  /// El último día del mes: pasado, [perDay] ya no dice nada.
  final DateTime? perDayUntil;
  final int? netWorth;

  Map<String, Object?> toJson() => {
    'version': version,
    'updatedAt': updatedAt.toIso8601String(),
    'updatedOn': Dates.dayMonth(updatedAt),
    'firstName': firstName,
    'scopeLabel': scopeLabel,
    'amountsHidden': amountsHidden,
    'runsShort': runsShort,
    'unread': unread,
    'available': available,
    'perDay': perDay,
    'perDayUntil': perDayUntil == null ? null : _isoDay(perDayUntil!),
    'netWorth': netWorth,
    'spoken': spoken,
    'payments': [for (final p in payments) p.toJson()],
  };

  String encode() => jsonEncode(toJson());
}

/// Cuántos pagos caben en el widget más grande.
const int widgetPaymentCount = 5;

/// La foto de [data]. Los pagos son los de los próximos 30 días, del más
/// cercano al más lejano.
WidgetSnapshot buildWidgetSnapshot({
  required HomeData data,
  required int unread,
  required String firstName,
  required bool showAmounts,
}) {
  final soon = data.summary.payments
      .where(
        (p) => daysBetween(data.now, p.due) <= MoneySummary.horizonDaysDefault,
      )
      .take(widgetPaymentCount);
  final shown = showAmounts && data.hasAnyAccount;
  final perDay = shown ? _perDay(data) : null;
  return WidgetSnapshot(
    updatedAt: data.now,
    firstName: firstName,
    scopeLabel: data.scope.label,
    amountsHidden: !showAmounts,
    runsShort: data.forecast.runsShort,
    unread: unread,
    available: shown ? data.summary.available : null,
    perDay: perDay,
    perDayUntil: perDay == null ? null : _endOfMonth(data.now),
    netWorth: shown ? data.summary.netWorth : null,
    spoken: _answer(data, showAmounts: showAmounts),
    payments: [
      for (final p in soon) WidgetPayment.of(p, showAmount: showAmounts),
    ],
  );
}

DateTime _endOfMonth(DateTime now) => DateTime(now.year, now.month + 1, 0);

/// Cuánto por día hasta que acabe el mes: la misma cifra del Inicio, para que
/// el widget y la app nunca digan dos distintas. `null` el último día o si no
/// queda nada disponible.
int? _perDay(HomeData data) {
  final month = data.forecast;
  final says =
      month.daysLeft > 1 && month.perDay > 0 && data.summary.available > 0;
  return says ? month.perDay : null;
}

/// La respuesta a "¿Cuánto puedo gastar?", dicha en voz alta. Se arma aquí, con
/// las palabras y los plazos de la app, y no en Swift, donde nada la prueba.
String _answer(HomeData data, {required bool showAmounts}) {
  if (!showAmounts) return 'Ocultaste los montos. Abre Inti para verlos.';
  if (!data.hasAnyAccount) {
    return 'Aún no tienes cuentas en Inti. Agrega una y te digo cuánto puedes '
        'gastar.';
  }
  // Siri no muestra qué vista está elegida: si es una parte, se dice.
  final part = switch (data.scope) {
    Scope.all => '',
    Scope.personal => 'En lo personal, ',
    Scope.business => 'En tu negocio, ',
  };
  String start(String s) =>
      part.isEmpty ? '${s[0].toUpperCase()}${s.substring(1)}' : '$part$s';
  const horizon = 'los próximos ${MoneySummary.horizonDaysDefault} días';
  final available = data.summary.available;
  if (available < 0) {
    return start(
      'te faltan ${Cop.spoken(-available)} para cubrir lo que vence en '
      '$horizon.',
    );
  }
  if (available == 0) return start('no te queda nada disponible para gastar.');
  final said = StringBuffer(
    start(
      'puedes gastar ${Cop.spoken(available)} después de pagar lo que vence en '
      '$horizon.',
    ),
  );
  if (_perDay(data) case final perDay?) {
    final last = Dates.dayMonth(_endOfMonth(data.now));
    // Como en el Inicio: esa cuenta no descuenta lo que vence después.
    said.write(
      ' Son ${Cop.spoken(perDay)} por día hasta el $last, contando solo lo que '
      'vence en ${Dates.month(data.now)}.',
    );
  }
  if (data.forecast.runsShort) {
    said.write(
      ' Ojo: al ritmo que llevas, te quedas corto antes de que termine '
      '${Dates.month(data.now)}.',
    );
  }
  return '$said';
}

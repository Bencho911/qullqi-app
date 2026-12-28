import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter/widgets.dart' show IconData;

import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/accounts/domain/initials.dart';

/// Tipos de inversión que la persona puede registrar o conectar.
///
/// [risk] dice cómo se comporta esa plata, en palabras simples. Describe; no
/// recomienda.
enum InvestmentKind {
  cdt(
    'CDT',
    AppIcons.bank,
    'Paga una tasa fija, y la plata queda quieta hasta el día en que vence.',
  ),
  fund(
    'Fondo de inversión',
    AppIcons.fund,
    'Su valor sube y baja un poco cada día. No tiene una ganancia fija.',
  ),
  stock(
    'Acciones y ETF',
    AppIcons.stocks,
    'Su precio cambia todos los días. Puede valer menos de lo que pusiste.',
  ),
  crypto(
    'Cripto',
    AppIcons.crypto,
    'Su precio cambia mucho y muy rápido. Puedes perder buena parte de lo '
        'que pusiste.',
  ),
  pension(
    'Pensión voluntaria',
    AppIcons.pension,
    'Es plata para largo plazo: sube y baja con los años. Sacarla antes de '
        'tiempo puede costarte beneficios de impuestos.',
  ),
  other(
    'Otra',
    AppIcons.investments,
    'Su valor puede subir o bajar. Puede valer menos de lo que pusiste.',
  );

  InvestmentKind(this.label, this.icon, this.risk);

  final String label;
  final IconData icon;
  final String risk;
}

/// Una inversión: lo que pusiste, lo que vale hoy y de dónde sale el dato.
@immutable
class Investment {
  const Investment({
    required this.id,
    required this.name,
    required this.kind,
    required this.ownership,
    required this.invested,
    required this.value,
    required this.openedOn,
    required this.status,
    required this.lastSync,
    this.institution,
    this.badge,
    this.maturity,
    this.annualRate,
  });

  final String id;
  final String name;
  final InvestmentKind kind;
  final Ownership ownership;

  /// Lo que pusiste en pesos (el capital).
  final int invested;

  /// Lo que vale hoy en pesos.
  final int value;
  final DateTime openedOn;

  /// `connected` (viene de la entidad), `needsReconnect` o `manual`.
  final ConnectionStatus status;

  /// Última vez que se actualizó el valor.
  final DateTime lastSync;

  /// Entidad donde está ("Bancolombia"); `null` si la registraste a mano.
  final String? institution;
  final String? badge;

  /// Vencimiento (CDT).
  final DateTime? maturity;

  /// Tasa efectiva anual como fracción (0.098 = 9,8 % al año).
  final double? annualRate;

  bool get isManual => status == ConnectionStatus.manual;
  bool get needsReconnect => status == ConnectionStatus.needsReconnect;

  /// Ganancia (o pérdida, si es negativa) en pesos.
  int get gain => value - invested;

  /// Ganancia sobre lo puesto: 0.063 = 6,3 %.
  double get returnRatio => invested <= 0 ? 0 : gain / invested;

  /// Días que faltan para el vencimiento; negativo si ya pasó.
  int? daysToMaturity(DateTime now) =>
      maturity == null ? null : daysBetween(now, maturity!);

  /// "Bancolombia" o el nombre si no hay entidad.
  String get place => institution ?? name;

  String get initials => badge ?? initialsOf(place, orElse: kind.label);

  /// Vencía y se renovó: empieza otro plazo, hasta [until], el mismo día en que
  /// se acababa el anterior.
  ///
  /// [value] es con cuánto se renovó y [added], cuánto de eso es plata nueva.
  /// Lo que pusiste solo cambia por la plata que entra o sale: sin eso, una
  /// renovación con más plata se vería como una ganancia, y sacar una parte,
  /// como una pérdida. [annualRate] es la del plazo nuevo; `null` si no se
  /// sabe.
  Investment renewed({
    required DateTime until,
    required int value,
    required DateTime now,
    int added = 0,
    double? annualRate,
  }) {
    final today = dateOnly(now);
    final start = maturity;
    return copyWith(
      invested: math.min(invested, value - added) + added,
      value: value,
      openedOn: start == null || start.isAfter(today) ? today : start,
      maturity: until,
      annualRate: () => annualRate,
      lastSync: now,
    );
  }

  Investment copyWith({
    Ownership? ownership,
    int? invested,
    int? value,
    DateTime? openedOn,
    ConnectionStatus? status,
    DateTime? lastSync,
    DateTime? maturity,
    double? Function()? annualRate,
  }) => Investment(
    id: id,
    name: name,
    kind: kind,
    ownership: ownership ?? this.ownership,
    invested: invested ?? this.invested,
    value: value ?? this.value,
    openedOn: openedOn ?? this.openedOn,
    status: status ?? this.status,
    lastSync: lastSync ?? this.lastSync,
    institution: institution,
    badge: badge,
    maturity: maturity ?? this.maturity,
    annualRate: annualRate == null ? this.annualRate : annualRate(),
  );
}

/// El mismo día, [months] meses después; si ese mes es más corto, su último
/// día.
DateTime inMonths(DateTime from, int months) {
  final last = DateTime(from.year, from.month + months + 1, 0);
  return DateTime(last.year, last.month, math.min(from.day, last.day));
}

/// Qué parte del portafolio es de un tipo.
@immutable
class KindShare {
  const KindShare({
    required this.kind,
    required this.value,
    required this.ratio,
  });

  final InvestmentKind kind;
  final int value;

  /// 0 a 1 sobre el total.
  final double ratio;
}

/// Resumen de un conjunto de inversiones.
@immutable
class Portfolio {
  const Portfolio({
    required this.items,
    required this.value,
    required this.invested,
    required this.byKind,
  });

  factory Portfolio.of(Iterable<Investment> items) {
    final list = items.toList();
    final value = list.fold<int>(0, (s, i) => s + i.value);
    final invested = list.fold<int>(0, (s, i) => s + i.invested);
    final totals = <InvestmentKind, int>{};
    for (final i in list) {
      totals[i.kind] = (totals[i.kind] ?? 0) + i.value;
    }
    final shares = [
      for (final e in totals.entries)
        KindShare(
          kind: e.key,
          value: e.value,
          ratio: value <= 0 ? 0 : e.value / value,
        ),
    ]..sort((a, b) => b.value.compareTo(a.value));
    return Portfolio(
      items: list,
      value: value,
      invested: invested,
      byKind: shares,
    );
  }

  final List<Investment> items;
  final int value;
  final int invested;

  /// De mayor a menor.
  final List<KindShare> byKind;

  bool get isEmpty => items.isEmpty;
  int get gain => value - invested;
  double get returnRatio => invested <= 0 ? 0 : gain / invested;
}

/// "+4,3 %" o "−6,3 %": la ganancia con signo y una cifra decimal.
String signedPercent(double ratio) {
  final pct = ratio * 100;
  final text = Cop.percent(pct.abs(), decimals: 1);
  if (text.startsWith('0,0')) return text;
  return pct < 0 ? '−$text' : '+$text';
}

/// "Ganaste $473.800", "Perdiste $126.000" o "Sin ganancia ni pérdida".
String gainPhrase(int gain) {
  if (gain == 0) return 'Sin ganancia ni pérdida';
  return gain > 0
      ? 'Ganaste ${Cop.format(gain)}'
      : 'Perdiste ${Cop.format(-gain)}';
}

// ---------------------------------------------------------------------------
// Simulador: cuánto podría crecer lo que aportas. Es una estimación con una
// tasa que elige la persona; nunca una promesa de ganancia.
// ---------------------------------------------------------------------------

/// Tasa mensual equivalente a una tasa efectiva anual (0.08 → ~0.0064).
double monthlyRate(double annualRate) =>
    math.pow(1 + annualRate, 1 / 12).toDouble() - 1;

/// Resultado de una proyección.
@immutable
class Projection {
  const Projection({
    required this.initial,
    required this.monthly,
    required this.months,
    required this.finalValue,
  });

  final int initial;
  final int monthly;
  final int months;

  /// Lo que tendrías al final del plazo.
  final int finalValue;

  /// Lo que habrías puesto de tu bolsillo.
  int get contributed => initial + monthly * months;

  /// Lo que rendiría.
  int get earned => finalValue - contributed;
}

/// Valor al cabo de [months] meses, con aporte al final de cada mes.
double _grow({
  required int initial,
  required int monthly,
  required int months,
  required double annualRate,
}) {
  final r = monthlyRate(annualRate);
  var v = initial.toDouble();
  for (var m = 0; m < months; m++) {
    v = v * (1 + r) + monthly;
  }
  return v;
}

/// Proyecta cuánto tendrías.
Projection projectGrowth({
  required int initial,
  required int monthly,
  required int months,
  required double annualRate,
}) {
  final v = _grow(
    initial: initial,
    monthly: monthly,
    months: months,
    annualRate: annualRate,
  );
  return Projection(
    initial: initial,
    monthly: monthly,
    months: months,
    finalValue: v.round(),
  );
}

/// Valor al final de cada año del plazo (para ver cómo crece).
List<int> yearlyValues({
  required int initial,
  required int monthly,
  required int years,
  required double annualRate,
}) => [
  for (var y = 1; y <= years; y++)
    _grow(
      initial: initial,
      monthly: monthly,
      months: y * 12,
      annualRate: annualRate,
    ).round(),
];

/// Meses que tardas en llegar a [target]. `null` si no llegas en 50 años
/// (por ejemplo, sin aportes ni rendimiento).
int? monthsToReach({
  required int target,
  required int initial,
  required int monthly,
  required double annualRate,
  int maxMonths = 600,
}) {
  if (initial >= target) return 0;
  final r = monthlyRate(annualRate);
  var v = initial.toDouble();
  for (var m = 1; m <= maxMonths; m++) {
    v = v * (1 + r) + monthly;
    if (v >= target) return m;
  }
  return null;
}

/// Cuánto aportar al mes para llegar a [target] en [months] meses.
int monthlyForTarget({
  required int target,
  required int initial,
  required int months,
  required double annualRate,
}) {
  if (months <= 0) return math.max(0, target - initial);
  final r = monthlyRate(annualRate);
  final g = math.pow(1 + r, months).toDouble();
  final needed = target - initial * g;
  if (needed <= 0) return 0;
  final perMonth = r == 0 ? needed / months : needed * r / (g - 1);
  return perMonth.ceil();
}

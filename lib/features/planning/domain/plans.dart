import 'package:flutter/foundation.dart' show immutable;

import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/transactions/domain/known_days.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

/// Porcentaje desde el que un presupuesto avisa ("vas cerca del tope").
const double budgetWarnAt = 0.8;

/// Presupuesto mensual de una categoría.
@immutable
class Budget {
  const Budget({
    required this.id,
    required this.categoryId,
    required this.limit,
    required this.ownership,
  });

  final String id;
  final String categoryId;

  /// Tope del mes en pesos.
  final int limit;
  final Ownership ownership;

  Category get category => Categories.byId(categoryId);

  Budget copyWith({int? limit}) => Budget(
    id: id,
    categoryId: categoryId,
    limit: limit ?? this.limit,
    ownership: ownership,
  );
}

enum BudgetStatus { ok, warning, over }

/// Cómo va un presupuesto en el mes.
@immutable
class BudgetProgress {
  const BudgetProgress({
    required this.budget,
    required this.spent,
    required this.daysLeft,
    required this.elapsed,
  });

  final Budget budget;
  final int spent;

  /// Días que quedan del mes, contando hoy.
  final int daysLeft;

  /// Qué parte del mes ya pasó (0 a 1): dónde va el sol en la barra.
  final double elapsed;

  double get ratio => budget.limit == 0 ? 0 : spent / budget.limit;
  int get left => budget.limit - spent;

  BudgetStatus get status => ratio > 1
      ? BudgetStatus.over
      : ratio >= budgetWarnAt
      ? BudgetStatus.warning
      : BudgetStatus.ok;

  /// Pide atención: se pasó, o está cerca del tope y va más rápido que el
  /// mes. Ir en el 90 % el último día es ir bien.
  bool get offTrack =>
      status == BudgetStatus.over ||
      (status == BudgetStatus.warning && ratio > elapsed);

  /// Lo que puedes gastar por día para no pasarte.
  int get perDay => left <= 0 || daysLeft <= 0 ? 0 : left ~/ daysLeft;
}

/// Primero los que van mal; dentro de cada grupo, el que más avanzó.
int byUrgency(BudgetProgress a, BudgetProgress b) {
  int rank(BudgetProgress p) => p.status == BudgetStatus.over
      ? 0
      : p.offTrack
      ? 1
      : 2;
  final r = rank(a).compareTo(rank(b));
  return r != 0 ? r : b.ratio.compareTo(a.ratio);
}

int _daysInMonth(DateTime d) => DateTime(d.year, d.month + 1, 0).day;

/// Días que quedan del mes de [now], contando hoy.
int daysLeftInMonth(DateTime now) => _daysInMonth(now) - now.day + 1;

/// Qué parte del mes de [now] ya pasó, contando hoy (0 a 1).
double monthElapsed(DateTime now) => now.day / _daysInMonth(now);

bool _sameMonth(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month;

/// Los gastos del mes que cuentan para un presupuesto: los de su categoría y
/// su ámbito, del más reciente al más antiguo.
List<Transaction> countedIn(Budget b, List<Transaction> txs, DateTime now) =>
    txs
        .where(
          (t) =>
              t.isExpense &&
              t.categoryId == b.categoryId &&
              t.ownership == b.ownership &&
              _sameMonth(t.date, now),
        )
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));

/// Gasto del mes en la categoría del presupuesto (solo gastos, en su ámbito).
int spentThisMonth(Budget b, List<Transaction> txs, DateTime now) =>
    countedIn(b, txs, now).fold(0, (s, t) => s + t.amount);

BudgetProgress progressOf(Budget b, List<Transaction> txs, DateTime now) =>
    BudgetProgress(
      budget: b,
      spent: spentThisMonth(b, txs, now),
      daysLeft: daysLeftInMonth(now),
      elapsed: monthElapsed(now),
    );

// ---------------------------------------------------------------------------
// Cuánto se suele gastar
// ---------------------------------------------------------------------------

/// Meses completos que se miran para saber cuánto se suele gastar.
const int habitMonths = 3;

/// Lo que se gasta en una categoría, para ponerle un tope con los pies en la
/// tierra.
@immutable
class SpendingHabit {
  const SpendingHabit({
    required this.thisMonth,
    required this.lastMonth,
    this.typical,
  });

  factory SpendingHabit.of(
    String categoryId,
    Ownership ownership,
    List<Transaction> txs,
    DateTime now, {
    KnownDays? known,
  }) {
    final days = known ?? KnownDays.of(txs, now);
    final own = [
      for (final t in txs)
        if (t.isExpense &&
            t.ownership == ownership &&
            t.categoryId == categoryId)
          t,
    ];
    int inMonth(DateTime m) =>
        own.where((t) => _sameMonth(t.date, m)).fold(0, (s, t) => s + t.amount);
    final accounts = {for (final t in own) t.accountId};
    bool whole(DateTime from, DateTime to) =>
        days.covers(from, to) &&
        !accounts.any((id) => days.waits(id, from, to));

    // Solo los meses que Inti vio completos. Con medio octubre, el tope saldría
    // a la mitad, y dividir por uno que no conoce diría que se gasta menos.
    final totals = [
      for (var k = 1; k <= habitMonths; k++)
        if (DateTime(now.year, now.month - k) case final month
            when whole(month, DateTime(month.year, month.month + 1, 0)))
          (monthsAgo: k, spent: inMonth(month)),
    ];
    // Con un solo mes de gasto no hay costumbre: puede ser algo de una vez.
    final regular = totals.where((m) => m.spent > 0).length >= 2;
    return SpendingHabit(
      thisMonth: inMonth(now),
      lastMonth: totals.where((m) => m.monthsAgo == 1).firstOrNull?.spent ?? 0,
      typical: regular
          ? totals.fold<int>(0, (s, m) => s + m.spent) ~/ totals.length
          : null,
    );
  }

  final int thisMonth;

  /// 0 si Inti no vio el mes pasado completo.
  final int lastMonth;

  /// Promedio al mes, o `null` si no hay al menos dos meses con gasto.
  final int? typical;

  /// La mejor pista que hay de cuánto se gasta, o `null` si no hay ninguna.
  int? get reference =>
      typical ??
      (lastMonth > 0
          ? lastMonth
          : thisMonth > 0
          ? thisMonth
          : null);

  static const int _step = 10000;

  /// Un tope redondo a partir de [reference].
  int? get suggestedLimit =>
      reference == null ? null : (reference! / _step).ceil() * _step;
}

/// Una categoría sin tope en la que se va plata.
typedef BudgetIdea = ({
  Category category,
  Ownership ownership,
  SpendingHabit habit,
});

/// Por dónde empezar a ponerle tope al gasto: las categorías sin presupuesto
/// donde más se va.
List<BudgetIdea> budgetIdeas({
  required List<Transaction> txs,
  required List<Budget> budgets,
  required Scope scope,
  required DateTime now,
  KnownDays? known,
}) {
  final days = known ?? KnownDays.of(txs, now);
  final ideas = <BudgetIdea>[
    for (final o in Ownership.values)
      if (o.visibleIn(scope))
        for (final c in Categories.pickable)
          if (!budgets.any((b) => b.categoryId == c.id && b.ownership == o))
            if (SpendingHabit.of(c.id, o, txs, now, known: days)
                case final habit when habit.reference != null)
              (category: c, ownership: o, habit: habit),
  ];
  return ideas
    ..sort((a, b) => b.habit.reference!.compareTo(a.habit.reference!));
}

// ---------------------------------------------------------------------------
// Metas
// ---------------------------------------------------------------------------

/// Plata que se separó para una meta.
@immutable
class Contribution {
  const Contribution({required this.amount, required this.date});

  final int amount;
  final DateTime date;
}

/// Meta de ahorro.
@immutable
class Goal {
  const Goal({
    required this.id,
    required this.name,
    required this.target,
    required this.ownership,
    required this.contributions,
    this.deadline,
  });

  final String id;
  final String name;
  final int target;
  final Ownership ownership;
  final List<Contribution> contributions;

  /// Fecha para la que se quiere lograr (opcional).
  final DateTime? deadline;

  int get saved => contributions.fold(0, (s, c) => s + c.amount);
  int get missing => (target - saved).clamp(0, target);
  double get ratio => target == 0 ? 0 : (saved / target).clamp(0, 1);
  bool get done => saved >= target;

  Goal withContribution(Contribution c) => Goal(
    id: id,
    name: name,
    target: target,
    ownership: ownership,
    contributions: [c, ...contributions],
    deadline: deadline,
  );

  /// La misma sin [c]: vuelve a como estaba antes de separarlo.
  Goal withoutContribution(Contribution c) => Goal(
    id: id,
    name: name,
    target: target,
    ownership: ownership,
    contributions: [
      for (final other in contributions)
        if (!identical(other, c)) other,
    ],
    deadline: deadline,
  );
}

/// Promedio mensual de lo separado en los últimos 3 meses (el "ritmo").
int monthlyPace(Goal g, DateTime now) {
  final from = DateTime(now.year, now.month - 2);
  final recent = g.contributions
      .where((c) => !c.date.isBefore(from))
      .fold<int>(0, (s, c) => s + c.amount);
  return recent ~/ 3;
}

/// Meses que faltan al ritmo actual. `null` si no hay ritmo.
int? monthsToGoal(Goal g, DateTime now) {
  if (g.done) return 0;
  final pace = monthlyPace(g, now);
  if (pace <= 0) return null;
  return (g.missing / pace).ceil();
}

/// Lo que hay que separar cada mes para llegar a la fecha. `null` sin fecha.
int? monthlyNeeded(Goal g, DateTime now) {
  final d = g.deadline;
  if (d == null || g.done) return null;
  final months = (d.year - now.year) * 12 + d.month - now.month;
  if (months <= 0) return g.missing;
  return (g.missing / months).ceil();
}

/// Cómo va una meta frente a la fecha que se quería.
enum GoalPace {
  /// Ya se completó.
  done,

  /// No se ha separado nada en los últimos meses: no hay con qué calcular.
  stalled,

  /// Avanza y no tiene fecha.
  open,

  /// Llega antes o en el mes que se quería.
  onTime,

  /// A este ritmo llega después.
  late,
}

/// Desde cuántos meses una fecha deja de ser una fecha: "agosto de 2076" no le
/// sirve a nadie.
const int distantMonths = 120;

/// Qué pasa con una meta si se sigue separando igual.
@immutable
class GoalOutlook {
  const GoalOutlook({
    required this.pace,
    required this.monthly,
    this.arrival,
    this.needed,
    this.distant = false,
    this.expired = false,
  });

  factory GoalOutlook.of(Goal g, DateTime now) {
    final months = monthsToGoal(g, now);
    final arrival = months == null
        ? null
        : DateTime(now.year, now.month + months);
    final d = g.deadline;
    final pace = g.done
        ? GoalPace.done
        : arrival == null
        ? GoalPace.stalled
        : d == null
        ? GoalPace.open
        : arrival.isAfter(DateTime(d.year, d.month))
        ? GoalPace.late
        : GoalPace.onTime;
    final expired =
        !g.done && d != null && d.isBefore(DateTime(now.year, now.month));
    return GoalOutlook(
      pace: pace,
      monthly: monthlyPace(g, now),
      arrival: g.done ? null : arrival,
      needed: expired ? null : monthlyNeeded(g, now),
      distant:
          pace != GoalPace.onTime && months != null && months > distantMonths,
      expired: expired,
    );
  }

  final GoalPace pace;

  /// Lo que se separa al mes, en promedio.
  final int monthly;

  /// El mes en que se llegaría.
  final DateTime? arrival;

  /// Lo que habría que separar al mes para llegar a la fecha. `null` sin fecha
  /// o si ya pasó: ningún monto alcanza.
  final int? needed;

  /// A este ritmo faltan más de [distantMonths].
  final bool distant;

  /// El mes en que se quería ya pasó.
  final bool expired;
}

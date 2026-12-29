import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderBase;

import 'package:inti/app/routes.dart';
import 'package:inti/core/async/combine.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/scope/scope_provider.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/planning/data/plans_repository.dart';
import 'package:inti/features/planning/data/savings.dart';
import 'package:inti/features/planning/domain/plans.dart';
import 'package:inti/features/sharing/data/sharing_repositories.dart';
import 'package:inti/features/transactions/data/known_days_provider.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';

/// Las tres partes de Planes. Cada una tiene su dirección: así un enlace desde
/// el Inicio o un aviso abre siempre la que promete.
enum PlanningSection {
  payments('Pagos', Routes.payments),
  budgets('Presupuestos', Routes.budgets),
  goals('Metas', Routes.goals);

  PlanningSection(this.label, this.route);

  final String label;
  final String route;

  /// La que nombra la dirección (`?seccion=metas`), o `null`.
  static PlanningSection? of(String? slug) => slug == null
      ? null
      : values
            .where((s) => Uri.parse(s.route).queryParameters['seccion'] == slug)
            .firstOrNull;
}

/// Los presupuestos de la vista activa.
@immutable
class BudgetsView {
  const BudgetsView({
    required this.now,
    required this.scope,
    required this.items,
    required this.ideas,
  });

  final DateTime now;
  final Scope scope;

  /// Primero los que van mal.
  final List<BudgetProgress> items;

  /// Categorías sin tope en las que se va plata, de mayor a menor.
  final List<BudgetIdea> ideas;

  int get limit => items.fold(0, (s, b) => s + b.budget.limit);
  int get spent => items.fold(0, (s, b) => s + b.spent);
  int get left => limit - spent;
  double get ratio => limit == 0 ? 0 : spent / limit;
}

final List<ProviderBase<Object?>> budgetSources = [
  budgetsProvider,
  transactionsProvider,
];

final budgetsViewProvider = Provider<AsyncValue<BudgetsView>>((ref) {
  final budgets = ref.watch(budgetsProvider);
  final txs = ref.watch(transactionsProvider);
  final scope = ref.watch(scopeProvider);
  final now = ref.watch(nowProvider);
  return combineAsync([budgets, txs], () {
    final list = txs.requireValue;
    return BudgetsView(
      now: now,
      scope: scope,
      items: [
        for (final b in budgets.requireValue)
          if (b.ownership.visibleIn(scope)) progressOf(b, list, now),
      ]..sort(byUrgency),
      ideas: budgetIdeas(
        txs: list,
        budgets: budgets.requireValue,
        scope: scope,
        now: now,
        known: ref.watch(knownDaysProvider),
      ),
    );
  });
});

/// Las metas de la vista activa.
@immutable
class GoalsView {
  const GoalsView({
    required this.now,
    required this.scope,
    required this.goals,
    required this.savings,
    required this.inAccounts,
    this.noAccounts = false,
  });

  final DateTime now;
  final Scope scope;

  /// Primero las que siguen en camino.
  final List<Goal> goals;

  /// Lo separado, con la parte de las metas compartidas.
  final Savings savings;

  /// Lo que hay en las cuentas de la vista, o `null` si no se sabe (no han
  /// cargado, o no hay ninguna).
  final int? inAccounts;

  /// La vista no tiene cuentas: lo separado está donde la persona lo guarde.
  final bool noAccounts;

  int get saved => savings.total;

  /// Ni metas propias ni plata separada en las compartidas. Con solo una meta
  /// en pareja hay cifra: es la misma que dice el Inicio.
  bool get isEmpty => goals.isEmpty && saved == 0;

  /// Se separó más de lo que hay: parte de esa plata ya se gastó.
  bool get overcommitted => inAccounts != null && saved > inAccounts!;
}

final List<ProviderBase<Object?>> goalSources = [
  goalsProvider,
  sharedGoalsProvider,
];

final goalsViewProvider = Provider<AsyncValue<GoalsView>>((ref) {
  final goals = ref.watch(goalsProvider);
  final savings = ref.watch(savingsProvider);
  final scope = ref.watch(scopeProvider);
  final now = ref.watch(nowProvider);
  // Las cuentas solo sirven para avisar si lo separado ya no está: si faltan,
  // las metas se ven igual.
  final accounts = ref.watch(accountsProvider).value;
  return combineAsync([goals, savings], () {
    final mine = goals.requireValue
        .where((g) => g.ownership.visibleIn(scope))
        .toList();
    final wallets = accounts?.where(
      (a) => a.kind.isLiquid && a.ownership.visibleIn(scope),
    );
    return GoalsView(
      now: now,
      scope: scope,
      goals: [...mine.where((g) => !g.done), ...mine.where((g) => g.done)],
      savings: savings.requireValue,
      inAccounts: wallets == null || wallets.isEmpty
          ? null
          : wallets.fold<int>(0, (s, a) => s + a.balance),
      noAccounts: wallets?.isEmpty ?? false,
    );
  });
});

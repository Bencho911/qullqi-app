import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/freshness.dart';
import 'package:inti/app/not_found_page.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/app/shell/scope_switcher.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/scope/scope_provider.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/reports/domain/summaries.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/day_range.dart';
import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:inti/features/transactions/presentation/transaction_tile.dart';

/// Los gastos de una categoría en un periodo del resumen.
///
/// No pasa por la pestaña Movimientos: cambiarle los filtros desde aquí la
/// dejaría distinta sin que nadie lo pidiera. Se calcula cada vez, para que un
/// gasto que se cambió de categoría deje de aparecer.
class CategoryExpensesPage extends ConsumerWidget {
  const CategoryExpensesPage({
    required this.categoryId,
    super.key,
    this.from,
    this.to,
  });

  final String categoryId;

  /// Si el enlace no trae fechas, el mes en curso.
  final DateTime? from;
  final DateTime? to;

  /// "3 gastos del negocio": en Todo no hace falta decir de quién son.
  static String _count(int n, Scope scope) {
    final noun = n == 1 ? '1 gasto' : '$n gastos';
    return switch (scope) {
      Scope.all => noun,
      Scope.personal => n == 1 ? '$noun personal' : '$noun personales',
      Scope.business => '$noun del negocio',
    };
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Un enlace viejo o dañado: mostrar otra categoría sería mentir.
    if (!Categories.all.any((c) => c.id == categoryId)) {
      return const NotFoundPage();
    }
    final now = ref.watch(nowProvider);
    final scope = ref.watch(scopeProvider);
    final start = from ?? DateTime(now.year, now.month);
    final end = to ?? dateOnly(now);
    final category = Categories.byId(categoryId);
    final txs = ref.watch(transactionsProvider);
    final all = txs.value;
    if (all == null) {
      void retry() => ref.invalidate(transactionsProvider);
      return AppPage.sky(
        title: category.name,
        actions: const [ScopeAction()],
        header: txs.hasError ? const SizedBox.shrink() : const SkySkeleton(),
        children: [
          AsyncView<List<Transaction>>(
            value: txs,
            what: 'estos gastos',
            onRetry: retry,
            loading: Padding(
              padding: const EdgeInsets.only(top: AppSpace.xs),
              child: SkeletonRows(onRetry: retry),
            ),
            builder: (_) => const SizedBox.shrink(),
          ),
        ],
      );
    }

    final expenses = expensesIn(
      category.id,
      all,
      from: start,
      to: end,
      scope: scope,
    );
    final when = '${start == end ? 'el' : 'del'} ${dayRange(start, end, now)}';
    if (expenses.isEmpty) {
      // Pasa al cambiar de categoría el único gasto que había.
      final where = scope == Scope.all ? '' : ' en ${scope.label}';
      return AppPage.sky(
        title: category.name,
        actions: const [ScopeAction()],
        header: const SizedBox.shrink(),
        children: [
          FreshnessNotice([transactionsProvider]),
          StateView(
            mood: StateMood.nothing,
            title: 'No hay gastos en ${category.name}',
            message:
                '${when[0].toUpperCase()}${when.substring(1)} no hubo '
                'ninguno$where.',
            actionLabel: 'Volver',
            onAction: context.leave,
          ),
        ],
      );
    }
    final accounts = ref.watch(accountsProvider).value ?? const [];
    final count = expenses.length;
    return AppPage.sky(
      title: category.name,
      actions: const [ScopeAction()],
      header: Padding(
        padding: const EdgeInsets.only(bottom: AppSpace.lg),
        child: Figure(
          // En otra vista es otra cifra: no cuenta desde la anterior.
          key: ValueKey(scope),
          label: 'Gastaste en ${category.name}',
          value: expenses.fold(0, (s, t) => s + t.amount),
          caption: 'En ${_count(count, scope)}, $when.',
        ),
      ),
      slivers: [
        SliverToBoxAdapter(child: FreshnessNotice([transactionsProvider])),
        const SliverToBoxAdapter(child: SizedBox(height: AppSpace.xs)),
        SliverList.separated(
          itemCount: count,
          itemBuilder: (context, i) => TransactionTile(
            transaction: expenses[i],
            accounts: accounts,
            now: now,
            onTap: () =>
                unawaited(context.push(Routes.transaction(expenses[i].id))),
          ),
          separatorBuilder: (context, i) => const RowDivider(),
        ),
      ],
    );
  }
}

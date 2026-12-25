import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/scope/scope_provider.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/reports/domain/summaries.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(nowProvider);
    final start = from ?? DateTime(now.year, now.month);
    final end = to ?? dateOnly(now);
    final category = Categories.byId(categoryId);
    final txs = ref.watch(transactionsProvider);
    final all = txs.value;
    if (all == null) {
      return AppPage(
        title: category.name,
        children: [
          AsyncView<List<Transaction>>(
            value: txs,
            what: 'estos gastos',
            onRetry: () => ref.invalidate(transactionsProvider),
            loading: const SkeletonRows(),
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
      scope: ref.watch(scopeProvider),
    );
    final range = rangeText(start, end);
    if (expenses.isEmpty) {
      // Pasa al cambiar de categoría el único gasto que había.
      return AppPage(title: category.name, subtitle: 'Sin gastos del $range.');
    }
    final accounts = ref.watch(accountsProvider).value ?? const [];
    final total = expenses.fold<int>(0, (s, t) => s + t.amount);
    final count = expenses.length;
    return AppPage(
      title: category.name,
      subtitle:
          '${Cop.format(total)} en $count ${count == 1 ? 'gasto' : 'gastos'}, '
          'del $range.',
      slivers: [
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

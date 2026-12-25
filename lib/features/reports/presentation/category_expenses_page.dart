import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/reports/domain/summaries.dart';
import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:inti/features/transactions/presentation/transaction_tile.dart';

/// Abre los gastos de una categoría en un periodo, encima del resumen.
///
/// No pasa por la pestaña Movimientos: cambiarle los filtros desde aquí la
/// dejaría distinta sin que nadie lo pidiera.
void openCategoryExpenses(
  BuildContext context, {
  required Category category,
  required PeriodSummary period,
  required List<Transaction> transactions,
}) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => CategoryExpensesPage(
        category: category,
        period: period,
        transactions: transactions,
      ),
    ),
  );
}

class CategoryExpensesPage extends ConsumerWidget {
  const CategoryExpensesPage({
    required this.category,
    required this.period,
    required this.transactions,
    super.key,
  });

  final Category category;
  final PeriodSummary period;
  final List<Transaction> transactions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(nowProvider);
    final accounts = ref.watch(accountsProvider).value ?? const [];
    final total = transactions.fold<int>(0, (s, t) => s + t.amount);
    final count = transactions.length;
    return AppPage(
      title: category.name,
      subtitle:
          '${Cop.format(total)} en $count ${count == 1 ? 'gasto' : 'gastos'}, '
          'del ${period.range}.',
      slivers: [
        SliverList.separated(
          itemCount: count,
          itemBuilder: (context, i) => TransactionTile(
            transaction: transactions[i],
            accounts: accounts,
            now: now,
            onTap: () =>
                unawaited(context.push(Routes.transaction(transactions[i].id))),
          ),
          separatorBuilder: (context, i) => const RowDivider(),
        ),
      ],
    );
  }
}

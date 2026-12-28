import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:inti/features/transactions/domain/transaction_filter.dart';
import 'package:inti/features/transactions/presentation/transaction_tile.dart';
import 'package:inti/features/transactions/presentation/transactions_controller.dart';

/// La lista por día, con el total de cada uno. Solo construye lo que se ve: el
/// historial completo puede tener miles de movimientos.
class TransactionsList extends StatelessWidget {
  const TransactionsList({
    required this.view,
    super.key,
    this.showOwnership = false,
    this.within,
    this.owner,
  });

  final TransactionsView view;
  final bool showOwnership;

  /// La cuenta que se está mirando, si la lista es de una sola.
  final String? within;

  /// De quién es esa cuenta.
  final Ownership? owner;

  @override
  Widget build(BuildContext context) {
    final entries = view.entries;
    return SliverList.builder(
      itemCount: entries.length,
      itemBuilder: (context, i) {
        final entry = entries[i];
        if (entry is! Transaction) return _DayHeader(entry as DayGroup);
        final last = i + 1 == entries.length || entries[i + 1] is DayGroup;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TransactionTile(
              transaction: entry,
              accounts: view.accounts,
              now: view.now,
              showDay: false,
              showOwnership: showOwnership,
              within: within,
              owner: owner,
              onTap: () => context.push(Routes.transaction(entry.id)),
            ),
            if (!last) const RowDivider(),
          ],
        );
      },
    );
  }
}

/// "Hoy" y cuánto se fue ese día. Si solo entró plata, cuánto entró.
class _DayHeader extends StatelessWidget {
  const _DayHeader(this.group);

  final DayGroup group;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = group.totals;
    final (verb, amount) = t.expense > 0
        ? ('Gastaste', t.expense)
        : t.income > 0
        ? ('Entraron', t.income)
        : t.moved > 0
        ? ('Pasaste', t.moved)
        // Todavía no es gasto ni ingreso: falta la respuesta.
        : ('Por revisar', t.toReview);
    return Semantics(
      header: true,
      label: '${group.label}. $verb ${Cop.spoken(amount)}',
      excludeSemantics: true,
      child: Padding(
        padding: AppSpace.side.copyWith(top: AppSpace.lg, bottom: AppSpace.xxs),
        child: SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: AppSpace.md,
            children: [
              Text(
                group.label,
                style: AppTypography.label.copyWith(color: c.ink),
              ),
              Text(
                '$verb ${Cop.format(amount)}',
                style: AppTypography.small.copyWith(
                  color: c.inkMuted,
                  fontFeatures: AppTypography.tabular,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

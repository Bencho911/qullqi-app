import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/reports/domain/summaries.dart';
import 'package:inti/features/reports/presentation/category_expenses_page.dart';
import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:inti/features/transactions/presentation/category_style.dart';
import 'package:inti/features/transactions/presentation/transaction_tile.dart';

/// En qué se fue la plata. Tocar una categoría muestra sus gastos.
class WhereItWent extends StatelessWidget {
  const WhereItWent({
    required this.summary,
    required this.all,
    required this.scope,
    super.key,
  });

  final PeriodSummary summary;
  final List<Transaction> all;
  final Scope scope;

  @override
  Widget build(BuildContext context) {
    final s = summary;
    return Section(
      title: 'En qué se fue',
      first: true,
      children: [
        if (s.byCategory.isEmpty)
          const SectionNote('No hubo gastos.')
        else
          RankedBars(
            items: [
              for (final (category, amount) in s.byCategory)
                RankedItem(
                  label: category.name,
                  value: amount,
                  note: _share(amount, s.expense),
                  icon: category.icon,
                  onTap: () => openCategoryExpenses(
                    context,
                    category: category,
                    period: s,
                    transactions: s.expensesIn(category, all, scope),
                  ),
                ),
            ],
          ),
      ],
    );
  }

  /// "28 %", o "menos de 1 %" para lo que redondearía a cero.
  static String _share(int part, int total) {
    final percent = part * 100 / total;
    return percent < 1 ? 'menos de 1 %' : Cop.percent(percent);
  }
}

/// Qué cambió frente al periodo anterior, dicho en frases.
class WhatChanged extends StatelessWidget {
  const WhatChanged(this.summary, {super.key});

  final PeriodSummary summary;

  static const int _shown = 3;

  @override
  Widget build(BuildContext context) {
    final s = summary;
    final overall = comparisonText(s);
    final known = s.changes.where((c) => !c.isNew).toList();
    final fresh = [
      for (final c in s.changes)
        if (c.isNew) c.category.name,
    ];
    return Section(
      title: 'Qué cambió',
      children: [
        if (overall == null)
          SectionNote(
            'Aún no hay con qué comparar: no vemos gastos en '
            '${s.previousTitle}.',
          )
        else ...[
          Padding(
            padding: AppSpace.side.copyWith(bottom: AppSpace.xs),
            child: Text(
              overall,
              style: AppTypography.body.copyWith(color: context.colors.ink),
            ),
          ),
          RowGroup(
            children: [
              for (final change in known.take(_shown))
                RowTile(
                  leading: CategoryIcon(change.category),
                  title: _phrase(change),
                  titleMaxLines: 3,
                  subtitle:
                      'En ${s.previousTitle} fueron '
                      '${Cop.format(change.previous)}',
                ),
            ],
          ),
          if (fresh.isNotEmpty)
            SectionNote(
              'En ${s.previousTitle} no gastaste en ${_list(fresh)}.',
            ),
        ],
      ],
    );
  }

  /// "Software, Otros ni Salud"; si son muchas, las que más pesan.
  static String _list(List<String> names) {
    if (names.length == 1) return names.first;
    if (names.length <= _shown) {
      return '${names.take(names.length - 1).join(', ')} ni ${names.last}';
    }
    final rest = names.length - _shown;
    return '${names.take(_shown).join(', ')} ni en '
        '${rest == 1 ? 'otra categoría' : 'otras $rest categorías'}';
  }

  String _phrase(CategoryChange c) {
    final name = c.category.name;
    final amount = Cop.format(c.difference.abs());
    if (c.amount == 0) return 'Esta vez no gastaste en $name';
    if (summary.ongoing) return 'Ya llevas $amount más en $name';
    return c.difference > 0
        ? 'Gastaste $amount más en $name'
        : 'Gastaste $amount menos en $name';
  }
}

/// Los gastos que más pesaron.
class BiggestExpenses extends ConsumerWidget {
  const BiggestExpenses({required this.summary, required this.now, super.key});

  final PeriodSummary summary;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Section(
    title: 'Los gastos más grandes',
    children: [
      RowGroup(
        children: [
          for (final t in summary.biggest)
            TransactionTile(
              transaction: t,
              accounts: ref.watch(accountsProvider).value ?? const [],
              now: now,
              onTap: () => unawaited(context.push(Routes.transaction(t.id))),
            ),
        ],
      ),
    ],
  );
}

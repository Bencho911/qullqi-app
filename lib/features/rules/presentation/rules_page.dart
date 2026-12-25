import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/rules/data/rules_provider.dart';
import 'package:inti/features/rules/domain/category_rule.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:inti/features/transactions/presentation/category_style.dart';

/// "1 movimiento" / "3 movimientos".
String movementsLabel(int n) => n == 1 ? '1 movimiento' : '$n movimientos';

/// Reglas de categorías: lo que Inti clasifica sola.
class RulesPage extends ConsumerWidget {
  const RulesPage({super.key});

  static const int _suggestions = 3;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rules = ref.watch(categoryRulesProvider);
    final txs = ref.watch(transactionsProvider);
    void create() => unawaited(context.push(Routes.newRule));

    final unsorted = txs.hasValue
        ? unsortedMerchants(txs.requireValue, rules)
        : const <UnsortedMerchant>[];
    final suggestions = [
      if (unsorted.isNotEmpty)
        SliverToBoxAdapter(
          child: Section(
            title: 'Siguen en Otros',
            children: [
              RowGroup(
                children: [
                  for (final m in unsorted.take(_suggestions))
                    RowTile(
                      leading: const CategoryIcon(Categories.other),
                      title: m.title,
                      titleMaxLines: 5,
                      subtitle:
                          '${movementsLabel(m.count)}. Dile a Inti a dónde van',
                      onTap: () => unawaited(
                        context.push(
                          '${Routes.newRule}?comercio='
                          '${Uri.encodeQueryComponent(m.title)}',
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
    ];

    if (rules.isEmpty) {
      return AppPage(
        title: 'Reglas de categorías',
        showTitle: false,
        slivers: [
          SliverToBoxAdapter(
            child: StateView(
              title: 'Enséñale a clasificar',
              message:
                  'Di una vez a qué categoría va un comercio. Lo que registres '
                  'o importes de ahí en adelante llega ya clasificado.',
              actionLabel: 'Crear regla',
              onAction: create,
            ),
          ),
          ...suggestions,
        ],
      );
    }
    return AppPage(
      title: 'Reglas de categorías',
      subtitle: 'Así clasifica Inti lo que registras o importas.',
      footer: ActionBar(
        primary: AppButton(label: 'Crear regla', onPressed: create),
      ),
      slivers: [
        if (txs.hasError && !txs.hasValue)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(bottom: AppSpace.sm),
              child: InlineNotice(
                icon: AppIcons.offline,
                title: 'No pudimos contar tus movimientos',
                message: 'Las reglas siguen funcionando.',
                actionLabel: 'Reintentar',
                onAction: () => ref.invalidate(transactionsProvider),
              ),
            ),
          ),
        SliverList.separated(
          itemCount: rules.length,
          itemBuilder: (context, i) => _RuleRow(
            rule: rules[i],
            covered: txs.hasValue
                ? coveredBy(rules[i], txs.requireValue).length
                : null,
            counting: txs.isLoading && !txs.hasValue,
          ),
          separatorBuilder: (context, i) => const RowDivider(),
        ),
        ...suggestions,
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.only(top: AppSpace.lg),
            child: TrustNote(
              'Lo que clasifiques a mano siempre manda. Si dos reglas nombran '
              'el mismo comercio, gana la más específica.',
              icon: AppIcons.info,
            ),
          ),
        ),
      ],
    );
  }
}

class _RuleRow extends StatelessWidget {
  const _RuleRow({
    required this.rule,
    required this.covered,
    required this.counting,
  });

  final CategoryRule rule;

  /// Cuántos movimientos nombra, o `null` si aún no se sabe.
  final int? covered;
  final bool counting;

  @override
  Widget build(BuildContext context) => RowTile(
    leading: CategoryIcon(rule.category),
    title: 'Los movimientos de ${rule.keyword} van a ${rule.category.name}',
    titleMaxLines: 5,
    subtitle: switch (covered) {
      final n? when n > 0 => 'Cubre ${movementsLabel(n)}',
      0 => 'Aún no cubre ninguno',
      _ => counting ? 'Contando movimientos…' : null,
    },
    onTap: () => unawaited(
      context.push(
        Routes.newRuleFor(keyword: rule.keyword, categoryId: rule.categoryId),
      ),
    ),
  );
}

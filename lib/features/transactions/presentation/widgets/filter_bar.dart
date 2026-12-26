import 'package:flutter/material.dart';

import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:inti/features/transactions/domain/transaction_filter.dart';
import 'package:inti/features/transactions/presentation/filter_sheet.dart';
import 'package:inti/features/transactions/presentation/transactions_controller.dart';

/// Qué se ve en la lista: el tipo a un toque y el resto en su hoja. Lo que se
/// eligió en la hoja queda debajo, cada uno con su manera de quitarlo.
class FilterBar extends StatelessWidget {
  const FilterBar({
    required this.source,
    required this.filter,
    required this.accounts,
    required this.onFilter,
    super.key,
    this.showOwnership = false,
  });

  final TransactionsSource source;
  final TransactionFilter filter;

  /// Las que se pueden elegir en la vista activa.
  final List<Account> accounts;

  /// Marca las cuentas del negocio en la hoja.
  final bool showOwnership;
  final ValueChanged<TransactionFilter> onFilter;

  static const _kinds = <(TransactionKind?, String)>[
    (null, 'Todos'),
    (TransactionKind.expense, 'Gastos'),
    (TransactionKind.income, 'Ingresos'),
    (TransactionKind.transfer, 'Traslados'),
  ];

  Future<void> _open(BuildContext context) async {
    final picked = await showFilterSheet(
      context,
      source: source,
      filter: filter,
      accounts: accounts,
      showOwnership: showOwnership,
    );
    if (picked == null) return;
    onFilter(picked);
    // La cifra es otra: se vuelve arriba, donde dice de qué es.
    if (context.mounted) Scrollable.maybeOf(context)?.position.jumpTo(0);
  }

  /// Lo elegido en la hoja, con el filtro que queda al quitarlo.
  List<(String, TransactionFilter)> get _active => [
    if (filter.range != DateRange.month)
      (filter.range.label, filter.copyWith(range: DateRange.month)),
    for (final a in source.accounts)
      if (filter.accountIds.contains(a.id))
        (
          a.shortName,
          filter.copyWith(accountIds: {...filter.accountIds}..remove(a.id)),
        ),
    for (final c in Categories.all)
      if (filter.categoryIds.contains(c.id))
        (
          c.name,
          filter.copyWith(categoryIds: {...filter.categoryIds}..remove(c.id)),
        ),
  ];

  @override
  Widget build(BuildContext context) {
    final active = _active;
    final n = active.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: AppSpace.xs),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: AppSpace.side,
          child: Row(
            spacing: AppSpace.xs,
            children: [
              AppChip(
                label: n == 0 ? 'Filtros' : 'Filtros $n',
                // En un teléfono ancho, con ícono, "Traslados" quedaría justo
                // fuera de la vista y nada diría que hay más.
                icon: MediaQuery.sizeOf(context).width < 380
                    ? AppIcons.filter
                    : null,
                semanticLabel: switch (n) {
                  0 => 'Filtros',
                  1 => 'Filtros, 1 puesto',
                  _ => 'Filtros, $n puestos',
                },
                onTap: () => _open(context),
              ),
              for (final (kind, label) in _kinds)
                AppChip(
                  label: label,
                  selected: filter.kind == kind,
                  exclusive: true,
                  onTap: () {
                    if (filter.kind == kind) return;
                    Haptics.select();
                    onFilter(filter.copyWith(kind: () => kind));
                  },
                ),
            ],
          ),
        ),
        if (n > 0)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: AppSpace.side,
            child: Row(
              spacing: AppSpace.xs,
              children: [
                for (final (label, without) in active)
                  AppChip(
                    label: label,
                    trailingIcon: AppIcons.close,
                    semanticLabel: 'Quitar el filtro $label',
                    onTap: () {
                      Haptics.select();
                      onFilter(without);
                    },
                  ),
                if (n > 1)
                  AppButton.text(
                    label: 'Quitar filtros',
                    onPressed: () => onFilter(
                      filter.copyWith(
                        range: DateRange.month,
                        accountIds: const {},
                        categoryIds: const {},
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

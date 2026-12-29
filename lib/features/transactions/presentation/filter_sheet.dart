import 'package:flutter/material.dart';

import 'package:inti/core/format/dates.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:inti/features/transactions/domain/transaction_filter.dart';
import 'package:inti/features/transactions/presentation/transactions_controller.dart';
import 'package:inti/features/transactions/presentation/widgets/list_states.dart';

/// Hoja de filtros. Trabaja sobre un borrador: la lista no cambia hasta tocar
/// "Ver 12 movimientos", que ya dice cuántos quedan. Cerrarla los deja como
/// estaban (devuelve `null`).
Future<TransactionFilter?> showFilterSheet(
  BuildContext context, {
  required TransactionsSource source,
  required TransactionFilter filter,
  required List<Account> accounts,
  bool showOwnership = false,
}) {
  final draft = ValueNotifier(filter);
  return showAppSheet<TransactionFilter>(
    context,
    title: 'Filtros',
    builder: (context) => ValueListenableBuilder(
      valueListenable: draft,
      builder: (context, f, _) => _Options(
        filter: f,
        now: source.now,
        accounts: accounts,
        showOwnership: showOwnership,
        onChanged: (next) => draft.value = next,
      ),
    ),
    footer: (context) => ValueListenableBuilder(
      valueListenable: draft,
      builder: (context, f, _) => _Actions(
        count: source.matching(f).length,
        canClear: f.sheetCount > 0,
        onApply: () => Navigator.of(context).pop(f),
        onClear: () => draft.value = f.copyWith(
          range: DateRange.month,
          accountIds: const {},
          categoryIds: const {},
        ),
      ),
    ),
  );
}

class _Options extends StatelessWidget {
  const _Options({
    required this.filter,
    required this.now,
    required this.accounts,
    required this.showOwnership,
    required this.onChanged,
  });

  final TransactionFilter filter;
  final DateTime now;
  final List<Account> accounts;

  /// Marca las del negocio, cuando se ven junto a las personales.
  final bool showOwnership;
  final ValueChanged<TransactionFilter> onChanged;

  @override
  Widget build(BuildContext context) {
    final f = filter;
    final month = Dates.month(f.monthOn(now));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Group(
          title: 'Cuándo',
          child: ChoiceChips<DateRange>(
            selected: f.range,
            options: [
              for (final r in DateRange.values)
                Choice(
                  r,
                  r == DateRange.month
                      ? '${month[0].toUpperCase()}${month.substring(1)}'
                      : r.label,
                ),
            ],
            onSelected: (r) => onChanged(f.copyWith(range: r)),
          ),
        ),
        if (accounts.length > 1)
          _Group(
            title: 'Cuentas',
            child: MultiChips<String>(
              selected: f.accountIds,
              options: [
                for (final a in accounts)
                  Choice(
                    a.id,
                    showOwnership && a.ownership == Ownership.business
                        ? '${a.shortName}, negocio'
                        : a.shortName,
                  ),
              ],
              onChanged: (ids) => onChanged(f.copyWith(accountIds: ids)),
            ),
          ),
        _Group(
          title: 'Categorías',
          child: MultiChips<String>(
            selected: f.categoryIds,
            options: [
              for (final c in Categories.pickable)
                Choice(c.id, c.name, icon: c.icon),
            ],
            onChanged: (ids) => onChanged(f.copyWith(categoryIds: ids)),
          ),
        ),
      ],
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpace.md),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(header: true, child: FieldLabel(title, spoken: true)),
        child,
      ],
    ),
  );
}

class _Actions extends StatelessWidget {
  const _Actions({
    required this.count,
    required this.canClear,
    required this.onApply,
    required this.onClear,
  });

  final int count;
  final bool canClear;
  final VoidCallback onApply;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (canClear) ...[
        AppButton.text(
          label: 'Quitar filtros',
          expand: true,
          onPressed: onClear,
        ),
        const SizedBox(height: AppSpace.xxs),
      ],
      // Se anuncia cada vez que cambia: es la respuesta a lo que se eligió.
      MergeSemantics(
        child: Semantics(
          liveRegion: true,
          child: AppButton(
            label: count > 0
                ? 'Ver ${movementsLabel(count)}'
                : canClear
                ? 'Nada con estos filtros'
                : 'Aplicar',
            onPressed: count == 0 && canClear ? null : onApply,
          ),
        ),
      ),
    ],
  );
}

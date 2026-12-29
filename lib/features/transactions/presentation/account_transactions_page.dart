import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/freshness.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/async/combine.dart';
import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/accounts/presentation/refresh_accounts.dart';
import 'package:inti/features/add/domain/add_prefill.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction_filter.dart';
import 'package:inti/features/transactions/presentation/transactions_controller.dart';
import 'package:inti/features/transactions/presentation/widgets/list_states.dart';
import 'package:inti/features/transactions/presentation/widgets/period_header.dart';
import 'package:inti/features/transactions/presentation/widgets/transactions_list.dart';
import 'package:inti/features/transactions/presentation/widgets/transactions_search.dart';

/// Los movimientos de una sola cuenta: su mes, su buscador y su lista. No toca
/// los filtros de la pestaña Movimientos.
class AccountTransactionsPage extends ConsumerWidget {
  const AccountTransactionsPage({required this.id, super.key});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(accountTransactionsViewProvider(id));
    final filters = ref.read(accountFilterProvider(id).notifier);
    final value = view.value;
    final account = value?.accounts.where((a) => a.id == id).firstOrNull;
    return AppPage.sky(
      title: account?.shortName ?? 'Movimientos',
      onRefresh: value == null
          ? null
          : () => refreshAccounts(context, ref, sources: accountSources),
      header: switch (view) {
        AsyncValue(:final value?) when !value.isEmpty => PeriodHeader(
          view: value,
          account: account,
          onFilter: filters.set,
        ),
        AsyncValue(hasValue: true) || AsyncError() => const SizedBox.shrink(),
        _ => const PeriodLoading(),
      },
      slivers: switch (view) {
        AsyncValue(:final value?) when value.isEmpty => [
          SliverToBoxAdapter(child: _Empty(account: account)),
          SliverToBoxAdapter(child: FreshnessNotice(accountSources)),
        ],
        AsyncValue(:final value?) => [
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PeriodGround(flow: value.flow),
                FreshnessNotice(accountSources),
                TransactionsSearch(
                  hint: isLargeText(context)
                      ? 'Buscar'
                      : 'Comercio, nota o valor',
                  value: value.filter.query,
                  onChanged: (q) =>
                      filters.set(value.filter.copyWith(query: q)),
                ),
                if (value.filter.range != DateRange.month)
                  _RangeChip(
                    label: value.filter.range.label,
                    onClear: () => filters.set(
                      value.filter.copyWith(range: DateRange.month),
                    ),
                  ),
                if (value.filter.query.trim().isNotEmpty && value.count > 0)
                  ListResults(view: value),
              ],
            ),
          ),
          if (value.count == 0)
            SliverToBoxAdapter(
              child: ListNothing(view: value, onFilter: filters.set),
            )
          else ...[
            TransactionsList(
              view: value,
              within: id,
              owner: account?.ownership,
            ),
            SliverToBoxAdapter(
              child: ListEnd(view: value, onFilter: filters.set),
            ),
          ],
        ],
        AsyncError() => [
          SliverToBoxAdapter(
            child: LoadError(
              what: 'los movimientos de esta cuenta',
              retrying: view.isLoading,
              onRetry: () =>
                  retryAll(ref, [transactionsProvider, accountsProvider]),
            ),
          ),
        ],
        _ => [
          SliverToBoxAdapter(
            child: LoadingRows(
              what: 'los movimientos de esta cuenta',
              count: 6,
              onRetry: () =>
                  retryAll(ref, [transactionsProvider, accountsProvider]),
            ),
          ),
        ],
      },
    );
  }
}

/// Se está viendo más que un mes: lo dice y deja volver.
class _RangeChip extends StatelessWidget {
  const _RangeChip({required this.label, required this.onClear});

  final String label;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) => Padding(
    padding: AppSpace.side.copyWith(top: AppSpace.xs),
    child: Align(
      alignment: AlignmentDirectional.centerStart,
      child: AppChip(
        label: label,
        trailingIcon: AppIcons.close,
        semanticLabel: 'Quitar el filtro $label',
        onTap: () {
          Haptics.select();
          onClear();
        },
      ),
    ),
  );
}

/// La cuenta existe, pero aún no trae historia; o ya no está en Inti.
class _Empty extends StatelessWidget {
  const _Empty({required this.account});

  final Account? account;

  @override
  Widget build(BuildContext context) {
    final a = account;
    if (a == null) {
      return StateView(
        mood: StateMood.nothing,
        title: 'Esta cuenta ya no está en Inti',
        message: 'Puede que la hayas quitado. Tus demás cuentas siguen igual.',
        actionLabel: 'Ver tus cuentas',
        onAction: () => context.go(Routes.accounts),
      );
    }
    return StateView(
      title: 'Aún no hay movimientos en ${a.shortName}',
      message: a.isManual
          ? 'Anota lo que gastes o trae lo que ya pasó con el extracto.'
          : 'En cuanto el banco los mande, los ves aquí.',
      actionLabel: 'Registrar gasto',
      onAction: () =>
          context.push(Routes.addExpense, extra: AddPrefill(accountId: a.id)),
      secondaryLabel: 'Importar extracto',
      onSecondary: () => context.push(Routes.importStatementTo(a.id)),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/async/combine.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/accounts/presentation/refresh_accounts.dart';
import 'package:inti/features/add/domain/add_prefill.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/presentation/transactions_controller.dart';
import 'package:inti/features/transactions/presentation/widgets/from_to.dart';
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
      onRefresh: value == null ? null : () => refreshAccounts(context, ref),
      header: switch (view) {
        AsyncValue(:final value?) when !value.isEmpty => PeriodHeader(
          view: value,
          title: account == null
              ? null
              : keepEnding(
                  'Gastaste con ${account.shortName} en ${value.flow.name}',
                ),
          card: account?.isCard ?? false,
          onFilter: filters.set,
        ),
        AsyncValue(hasValue: true) || AsyncError() => const SizedBox.shrink(),
        _ => const PeriodHeaderSkeleton(),
      },
      slivers: switch (view) {
        AsyncValue(:final value?) when value.isEmpty => [
          SliverToBoxAdapter(child: _Empty(account: account)),
        ],
        AsyncValue(:final value?) => [
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PeriodGround(flow: value.flow),
                TransactionsSearch(
                  hint: 'Comercio o nota',
                  value: value.filter.query,
                  onChanged: (q) =>
                      filters.set(value.filter.copyWith(query: q)),
                ),
                if (value.filter.isPartial && value.count > 0)
                  ListResults(view: value),
              ],
            ),
          ),
          if (value.count == 0)
            SliverToBoxAdapter(
              child: ListNothing(view: value, onFilter: filters.set),
            )
          else ...[
            TransactionsList(view: value, showAccount: false),
            SliverToBoxAdapter(
              child: ListEnd(view: value, onFilter: filters.set),
            ),
          ],
        ],
        AsyncError() => [
          SliverToBoxAdapter(
            child: LoadError(
              what: 'los movimientos de esta cuenta',
              onRetry: () =>
                  retryAll(ref, [transactionsProvider, accountsProvider]),
            ),
          ),
        ],
        _ => [
          SliverToBoxAdapter(
            child: Semantics(
              label: 'Cargando los movimientos de esta cuenta',
              liveRegion: true,
              child: const Padding(
                padding: EdgeInsets.only(top: AppSpace.xl),
                child: SkeletonRows(count: 6),
              ),
            ),
          ),
        ],
      },
    );
  }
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
      title: keepEnding('Aún no hay movimientos en ${a.shortName}'),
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

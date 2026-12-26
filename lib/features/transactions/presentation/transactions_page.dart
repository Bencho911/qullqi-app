import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/app/shell/tab_page.dart';
import 'package:inti/core/async/combine.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/scope/scope_provider.dart';
import 'package:inti/core/theme/app_colors.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/presentation/refresh_accounts.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction_filter.dart';
import 'package:inti/features/transactions/presentation/transactions_controller.dart';
import 'package:inti/features/transactions/presentation/widgets/filter_bar.dart';
import 'package:inti/features/transactions/presentation/widgets/list_states.dart';
import 'package:inti/features/transactions/presentation/widgets/period_header.dart';
import 'package:inti/features/transactions/presentation/widgets/transactions_list.dart';
import 'package:inti/features/transactions/presentation/widgets/transactions_search.dart';

/// Movimientos: cuánto se fue este mes, en qué días y en qué.
class TransactionsPage extends ConsumerWidget {
  const TransactionsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(transactionsViewProvider);
    final scope = ref.watch(scopeProvider);
    final filters = ref.read(transactionFilterProvider.notifier);
    return TabPage(
      title: 'Movimientos',
      onRefresh: view.hasValue
          ? () => refreshAccounts(context, ref, sources: accountSources)
          : null,
      header: switch (view) {
        AsyncValue(:final value?) when !value.isEmpty => PeriodHeader(
          // Al cambiar de vista es otra cifra.
          key: ValueKey(scope),
          view: value,
          onFilter: filters.set,
        ),
        AsyncValue(hasValue: true) || AsyncError() => const SizedBox.shrink(),
        _ => const SkySkeleton(info: true, chart: 92),
      },
      slivers: switch (view) {
        AsyncValue(:final value?) when value.isEmpty => [
          SliverToBoxAdapter(child: _NeverAny(scope: scope)),
        ],
        AsyncValue(:final value?) => [
          SliverToBoxAdapter(
            child: _Tools(view: value, onFilter: filters.set),
          ),
          if (value.count == 0)
            SliverToBoxAdapter(
              child: ListNothing(view: value, onFilter: filters.set),
            )
          else ...[
            TransactionsList(view: value, showOwnership: scope == Scope.all),
            SliverToBoxAdapter(
              child: ListEnd(view: value, onFilter: filters.set),
            ),
          ],
        ],
        AsyncError() => [
          SliverToBoxAdapter(
            child: LoadError(
              what: 'tus movimientos',
              onRetry: () =>
                  retryAll(ref, [transactionsProvider, accountsProvider]),
            ),
          ),
        ],
        _ => [
          SliverToBoxAdapter(
            child: Semantics(
              label: 'Cargando tus movimientos',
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

/// Lo que va entre la cifra y la lista: el eje de los días, el buscador, los
/// filtros y lo que falta por revisar.
class _Tools extends ConsumerWidget {
  const _Tools({required this.view, required this.onFilter});

  final TransactionsView view;
  final ValueChanged<TransactionFilter> onFilter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final f = view.filter;
    final scope = ref.watch(scopeProvider);
    final toReview = view.source.all.where((t) => t.needsReview).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PeriodGround(flow: view.flow),
        TransactionsSearch(
          // Con letra grande, la pista completa se corta.
          hint: isLargeText(context) ? 'Buscar' : 'Comercio o cuenta',
          value: f.query,
          onChanged: (q) => onFilter(f.copyWith(query: q)),
          trailing: CircleButton(
            icon: AppIcons.more,
            tooltip: 'Más opciones',
            onTap: () => _showMore(context),
          ),
        ),
        FilterBar(
          source: view.source,
          filter: f,
          accounts: [
            for (final a in view.accounts)
              if (a.ownership.visibleIn(scope)) a,
          ],
          onFilter: onFilter,
        ),
        if (view.source.stale)
          const Padding(
            padding: EdgeInsets.only(top: AppSpace.xs),
            child: InlineNotice(
              icon: AppIcons.offline,
              title: 'No pudimos actualizar tus movimientos',
              message: 'Ves lo último que guardamos.',
            ),
          ),
        // Al buscar, o al mirar un mes que ya pasó, no viene al caso.
        if (toReview > 0 && !f.isPartial && view.flow.today != null)
          _ReviewRow(count: toReview),
        if (f.isPartial && view.count > 0) ListResults(view: view),
      ],
    );
  }

  /// Lo que se hace de vez en cuando con los movimientos.
  void _showMore(BuildContext context) {
    final router = GoRouter.of(context);
    unawaited(
      showAppSheet<void>(
        context,
        title: 'Más opciones',
        builder: (context) {
          void open(String route) {
            Navigator.of(context).pop();
            unawaited(router.push<void>(route));
          }

          return RowGroup(
            children: [
              RowTile(
                leading: const LeadingIcon(AppIcons.summary),
                title: 'Resumen',
                subtitle: 'Qué entró, qué salió y en qué se fue',
                onTap: () => open(Routes.summaries),
              ),
              RowTile(
                leading: const LeadingIcon(AppIcons.rules),
                title: 'Reglas',
                subtitle: 'Ponen la categoría sola según el comercio',
                onTap: () => open(Routes.rules),
              ),
              RowTile(
                leading: const LeadingIcon(AppIcons.import),
                title: 'Importar extracto',
                subtitle: 'El PDF, Excel o CSV que descargas de tu banco',
                onTap: () => open(Routes.importStatement),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Traslados que cuentan como gasto hasta que se confirmen.
class _ReviewRow extends StatelessWidget {
  const _ReviewRow({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.xs),
      child: RowTile(
        leading: LeadingIcon(
          AppIcons.transfer,
          tint: Tint(c.transfer, c.transferSoft),
        ),
        title: count == 1
            ? '1 traslado por revisar'
            : '$count traslados por revisar',
        subtitle: 'Dinos si esa plata pasó entre tus cuentas',
        onTap: () => context.push(Routes.reviewTransfers),
      ),
    );
  }
}

/// Todavía no hay historia que mostrar en esta vista.
class _NeverAny extends ConsumerWidget {
  const _NeverAny({required this.scope});

  final Scope scope;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final total = ref.watch(transactionsProvider).value?.length ?? 0;
    if (scope != Scope.all && total > 0) {
      final other = scope == Scope.personal ? Scope.business : Scope.personal;
      return StateView(
        title: 'Nada en ${scope.label} todavía',
        message: total == 1
            ? 'El movimiento que tienes está en ${other.label}.'
            : 'Los $total movimientos que tienes están en ${other.label}.',
        actionLabel: 'Ver ${other.label}',
        onAction: () =>
            unawaited(ref.read(scopeProvider.notifier).select(other)),
        secondaryLabel: 'Registrar gasto',
        onSecondary: () => context.push(Routes.addExpense),
      );
    }
    return StateView(
      title: 'Aquí verás en qué se va tu plata',
      message:
          'Conecta tu banco y los movimientos llegan solos, o anota el primero '
          'a mano.',
      actionLabel: 'Conectar un banco',
      onAction: () => context.push(Routes.connectAccount),
      secondaryLabel: 'Registrar gasto',
      onSecondary: () => context.push(Routes.addExpense),
    );
  }
}

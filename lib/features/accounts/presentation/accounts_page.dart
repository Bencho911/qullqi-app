import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/app/shell/tab_page.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/scope/scope_provider.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/accounts/presentation/refresh_accounts.dart';
import 'package:inti/features/accounts/presentation/widgets/account_row.dart';
import 'package:inti/features/accounts/presentation/widgets/accounts_header.dart';
import 'package:inti/features/accounts/presentation/widgets/accounts_sections.dart';

/// Cuentas: qué tienes, qué debes y dónde está.
class AccountsPage extends ConsumerWidget {
  const AccountsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts = ref.watch(accountsProvider);
    return TabPage(
      title: 'Cuentas',
      onRefresh: (accounts.value ?? const []).isEmpty
          ? null
          : () => refreshAccounts(context, ref),
      header: const AccountsHeader(),
      slivers: switch (accounts) {
        AsyncValue(:final value?) => _content(
          ref,
          value,
          stale: accounts.hasError,
        ),
        AsyncError() => [
          SliverToBoxAdapter(
            child: LoadError(
              what: 'tus cuentas',
              onRetry: () => ref.invalidate(accountsProvider),
            ),
          ),
        ],
        _ => [
          SliverToBoxAdapter(
            child: Semantics(
              label: 'Cargando tus cuentas',
              liveRegion: true,
              child: const Padding(
                padding: EdgeInsets.only(top: AppSpace.xl),
                child: SkeletonRows(count: 5),
              ),
            ),
          ),
        ],
      },
    );
  }

  List<Widget> _content(
    WidgetRef ref,
    List<Account> all, {
    required bool stale,
  }) {
    final scope = ref.watch(scopeProvider);
    final now = ref.watch(nowProvider);
    // De mayor a menor, como en el Inicio: cada cuenta sale en el mismo lugar.
    final mine = all.where((a) => a.ownership.visibleIn(scope)).toList()
      ..sort((a, b) => b.balance.compareTo(a.balance));
    final cash = mine.where((a) => !a.isCard).toList();
    final cards = mine.where((a) => a.isCard).toList();
    final debt = cards.fold<int>(0, (s, a) => s + a.debt);

    List<Widget> group(Widget title, List<Account> accounts) => [
      SliverToBoxAdapter(child: title),
      SliverList.separated(
        itemCount: accounts.length,
        itemBuilder: (context, i) => AccountRow(
          account: accounts[i],
          now: now,
          showOwnership: scope == Scope.all,
        ),
        separatorBuilder: (_, _) => const RowDivider(),
      ),
    ];

    return [
      if (stale)
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.only(top: AppSpace.md),
            child: InlineNotice(
              icon: AppIcons.offline,
              title: 'No pudimos actualizar tus cuentas',
              message:
                  'Ves lo último que guardamos. Desliza hacia abajo para '
                  'intentar de nuevo.',
            ),
          ),
        ),
      if (mine.isEmpty)
        SliverToBoxAdapter(
          child: all.isEmpty
              ? const _NoAccountsYet()
              : _NoneInScope(scope: scope, elsewhere: all.length),
        ),
      if (cash.isNotEmpty)
        ...group(
          Section(
            title: 'Tus cuentas',
            first: true,
            trailing: GroupTotal(
              cash.fold<int>(0, (s, a) => s + a.balance),
              key: ValueKey(('cuentas', scope)),
            ),
            children: const [],
          ),
          cash,
        ),
      if (cards.isNotEmpty) ...[
        ...group(
          Section(
            title: 'Tarjetas',
            first: cash.isEmpty,
            trailing: GroupTotal(
              debt,
              owed: true,
              key: ValueKey(('tarjetas', scope)),
            ),
            children: const [],
          ),
          cards,
        ),
        if (debt > 0) const SliverToBoxAdapter(child: DebtPlanLink()),
      ],
      const SliverToBoxAdapter(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InvestmentsSection(),
            PeopleSection(),
            AddAccountSection(),
          ],
        ),
      ),
    ];
  }
}

/// Todavía no hay ninguna cuenta: dos formas de empezar.
class _NoAccountsYet extends StatelessWidget {
  const _NoAccountsYet();

  @override
  Widget build(BuildContext context) => StateView(
    title: 'Reúne tu plata aquí',
    message:
        'Conecta tu banco y verás todos tus saldos juntos. Si usas efectivo, '
        'empieza por ahí.',
    actionLabel: 'Conectar un banco',
    onAction: () => context.push(Routes.connectAccount),
    secondaryLabel: 'Empezar con efectivo',
    onSecondary: () => context.push(Routes.manualAccount),
  );
}

/// Hay cuentas, pero en la otra parte: ofrece ir a verlas.
class _NoneInScope extends ConsumerWidget {
  const _NoneInScope({required this.scope, required this.elsewhere});

  final Scope scope;

  /// Cuántas hay en la otra parte.
  final int elsewhere;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final other = scope == Scope.business ? Scope.personal : Scope.business;
    return StateView(
      mood: StateMood.nothing,
      title: 'No tienes cuentas en ${scope.label}',
      message:
          '${elsewhere == 1 ? 'La que tienes está' : 'Las $elsewhere que '
                    'tienes están'} en ${other.label}. Si alguna va aquí, '
          'ábrela y cámbiala en sus ajustes.',
      actionLabel: 'Ver ${other.label}',
      onAction: () => unawaited(ref.read(scopeProvider.notifier).select(other)),
      secondaryLabel: 'Conectar un banco',
      onSecondary: () => context.push(Routes.connectAccount),
    );
  }
}

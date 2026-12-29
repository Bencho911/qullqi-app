import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/async/combine.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/presentation/transaction_tile.dart';

/// Movimientos que se muestran en el detalle (el resto, en su pantalla).
const int _shown = 5;

/// Los últimos movimientos de una cuenta.
///
/// Si no cargan, lo dice: no puede parecer que la cuenta no tiene ninguno.
class AccountMovements extends ConsumerWidget {
  const AccountMovements({
    required this.account,
    super.key,
    this.first = false,
  });

  final Account account;
  final bool first;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(nowProvider);
    final all = ref.watch(transactionsProvider).settled;
    final mine = all.value
        ?.where((t) => t.touches(account.id))
        .take(_shown)
        .toList();
    final some = mine != null && mine.isNotEmpty;
    return Section(
      title: 'Últimos movimientos',
      first: first,
      action: some ? 'Ver todos' : null,
      actionLabel: 'Ver todos los movimientos de ${account.spokenName}',
      onAction: () => context.push(Routes.accountTransactions(account.id)),
      children: [
        if (some)
          RowGroup(
            children: [
              for (final t in mine)
                TransactionTile(
                  transaction: t,
                  accounts: const [],
                  now: now,
                  within: account.id,
                  owner: account.ownership,
                  onTap: () => context.push(Routes.transaction(t.id)),
                ),
            ],
          )
        else if (mine != null)
          SectionNote(
            account.isManual
                ? 'Aún no hay ninguno. Lo que registres en esta cuenta sale '
                      'aquí.'
                : 'Aún no hay movimientos en esta '
                      '${account.isCard ? 'tarjeta' : 'cuenta'}.',
          )
        else if (all.hasError)
          InlineNotice(
            icon: AppIcons.offline,
            title: 'No pudimos cargar los movimientos',
            message: 'La cifra de arriba no depende de ellos.',
            actionLabel: 'Reintentar',
            busyLabel: all.isLoading ? 'Cargando…' : null,
            onAction: () => ref.invalidate(transactionsProvider),
          )
        else
          Semantics(
            label: 'Cargando los movimientos',
            liveRegion: true,
            child: SkeletonRows(
              count: 3,
              onRetry: () => ref.invalidate(transactionsProvider),
            ),
          ),
      ],
    );
  }
}

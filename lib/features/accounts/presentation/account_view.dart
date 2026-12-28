import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/freshness.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/accounts/presentation/data_age.dart';
import 'package:inti/features/accounts/presentation/refresh_accounts.dart';
import 'package:inti/features/accounts/presentation/widgets/account_card.dart';
import 'package:inti/features/accounts/presentation/widgets/account_movements.dart';
import 'package:inti/features/accounts/presentation/widgets/account_settings.dart';
import 'package:inti/features/accounts/presentation/widgets/identity_header.dart';
import 'package:inti/features/add/domain/add_prefill.dart';
import 'package:inti/features/move_money/domain/move_preset.dart';
import 'package:inti/features/transactions/domain/foreign_money.dart';

/// Una cuenta: cuánto hay, de cuándo es ese dato y qué ha pasado en ella.
class AccountView extends ConsumerWidget {
  const AccountView({
    required this.account,
    required this.onRemoved,
    super.key,
  });

  final Account account;

  /// Ya se quitó o se eliminó: hay que salir de aquí.
  final VoidCallback onRemoved;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = account;
    final now = ref.watch(nowProvider);
    final expired = a.status == ConnectionStatus.needsReconnect;
    final unnamedCash =
        a.kind == AccountKind.cash && a.institution == a.kind.label;
    return AppPage.sky(
      title: a.shortName,
      onRefresh: a.isManual
          ? null
          : () => refreshAccounts(context, ref, sources: accountSources),
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          IdentityHeader(
            badge: AccountBadge(a, size: identityBadgeSize),
            title: a.shortName,
            subtitle: unnamedCash ? null : a.detail,
            semanticLabel: unnamedCash
                ? null
                : '${a.shortName}. ${a.spokenDetail}',
          ),
          Figure(
            label: a.isManual ? 'Saldo' : 'Saldo ${dataAge(a.lastSync, now)}',
            value: a.balance,
            caption: a.isForeign
                ? '${foreignText(a.foreignBalance!, a.currency)}, a '
                      '${Cop.format(a.rate.round())} cada uno.'
                : a.isManual
                ? 'La llevas tú: cambia con lo que registras.'
                : null,
          ),
          const SizedBox(height: AppSpace.lg),
        ],
      ),
      footer: expired
          ? ActionBar(
              primary: AppButton(
                label: 'Reconectar ${a.institution}',
                icon: AppIcons.syncing,
                onPressed: () => context.push(Routes.reconnect(a.id)),
              ),
            )
          : a.paymentsEnabled
          ? ActionBar(
              primary: AppButton(
                label: 'Mover plata',
                icon: AppIcons.transfer,
                onPressed: () => context.push(
                  Routes.moveMoney,
                  extra: MovePreset(fromId: a.id),
                ),
              ),
            )
          : a.isManual
          // La cuenta que se lleva a mano solo cambia con lo que se registra.
          ? ActionBar(
              primary: AppButton(
                label: 'Registrar gasto',
                icon: AppIcons.add,
                onPressed: () => context.push(
                  Routes.addExpense,
                  extra: AddPrefill(accountId: a.id),
                ),
              ),
            )
          : null,
      children: [
        FreshnessNotice(accountSources),
        if (expired)
          Padding(
            padding: const EdgeInsets.only(top: AppSpace.md),
            child: InlineNotice(
              tone: MessageTone.danger,
              icon: AppIcons.disconnect,
              title: 'Venció el permiso de ${a.institution}',
              message:
                  'Reconéctala para ver el saldo de hoy y los movimientos '
                  'nuevos.',
            ),
          ),
        AccountMovements(account: a, first: true),
        AccountSettings(account: a, onRemoved: onRemoved),
      ],
    );
  }
}

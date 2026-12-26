import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/money/money.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/business/data/business_back_office.dart';
import 'package:inti/features/business/data/invoices_repository.dart';

/// "Tengo negocio o soy independiente". Apagarlo esconde cuentas y plata: antes
/// dice exactamente cuáles, y después se puede deshacer.
class BusinessTile extends ConsumerWidget {
  const BusinessTile({super.key});

  Future<void> _set(BuildContext context, WidgetRef ref, bool on) async {
    // El aviso de deshacer dura más que esta pantalla.
    final container = ProviderScope.containerOf(context, listen: false);
    Future<void> save({required bool on}) => container
        .read(sessionProvider.notifier)
        .update(container.read(currentUserProvider).copyWith(hasBusiness: on));

    if (on) {
      await runOrExplain(
        context,
        () => save(on: true),
        failed: 'No pudimos cambiarlo. Tu negocio sigue oculto.',
      );
      return;
    }
    final sure = await showAppSheet<bool>(
      context,
      title: '¿Ocultar tu negocio?',
      builder: (_) => const _WhatHides(),
    );
    if (!(sure ?? false) || !context.mounted) return;
    await changeAndTell(
      context,
      () => save(on: false),
      done: 'Ocultamos tu negocio',
      undo: () => save(on: true),
      undone: 'Tu negocio está otra vez a la vista',
      failed: 'No pudimos cambiarlo. Tu negocio sigue a la vista.',
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SwitchTile(
      leading: const LeadingIcon(AppIcons.business),
      title: 'Tengo negocio o soy independiente',
      subtitle: 'Separa sus cuentas, facturas e IVA de tu plata personal.',
      value: ref.watch(currentUserProvider).hasBusiness,
      onChanged: (on) => unawaited(_set(context, ref, on)),
    );
  }
}

/// Lo que se deja de ver, con sus cantidades. Si algo no ha cargado, no se
/// inventa: se nombra sin cifra.
class _WhatHides extends ConsumerWidget {
  const _WhatHides();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final accounts = [
      ...?ref
          .watch(accountsProvider)
          .value
          ?.where((a) => a.ownership == Ownership.business),
    ];
    final liquid = accounts.where((a) => a.kind.isLiquid).toList();
    final cards = accounts.where((a) => a.isCard).toList();
    final invoices = ref.watch(invoicesProvider).value?.length ?? 0;
    final bills =
        ref.watch(billsProvider).value?.where((b) => b.paidOn == null).length ??
        0;
    int sum(List<Account> list) => list.fold(0, (s, a) => s + a.balance);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: AppSpace.side.copyWith(bottom: AppSpace.xs),
          child: Text(
            'Dejas de ver esto en toda la app, y tu disponible y tu '
            'patrimonio ya no lo cuentan:',
            style: AppTypography.body.copyWith(color: c.inkMuted),
          ),
        ),
        FactList(
          children: [
            if (liquid.isEmpty && cards.isEmpty)
              const FactRow('Cuentas del negocio', 'Todas')
            else ...[
              if (liquid.isNotEmpty)
                FactRow(
                  liquid.length == 1
                      ? '1 cuenta del negocio'
                      : '${liquid.length} cuentas del negocio',
                  Cop.format(sum(liquid)),
                ),
              if (cards.isNotEmpty)
                FactRow(
                  cards.length == 1
                      ? '1 tarjeta del negocio'
                      : '${cards.length} tarjetas del negocio',
                  'Debes ${Cop.format(sum(cards))}',
                ),
            ],
            if (invoices > 0) FactRow('Facturas de clientes', '$invoices'),
            if (bills > 0) FactRow('Pagos pendientes', '$bills'),
          ],
        ),
        Padding(
          padding: AppSpace.side.copyWith(top: AppSpace.sm),
          child: Text(
            'No se borra nada. Si lo enciendes otra vez, vuelve todo.',
            style: AppTypography.strong.copyWith(color: c.ink),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.gutter,
            AppSpace.lg,
            AppSpace.gutter,
            0,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppButton(
                label: 'Ocultar mi negocio',
                onPressed: () => Navigator.of(context).pop(true),
              ),
              const SizedBox(height: AppSpace.xs),
              AppButton.secondary(
                label: 'Mejor no',
                onPressed: () => Navigator.of(context).pop(false),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/freshness.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/app/shell/scope_switcher.dart';
import 'package:inti/core/async/combine.dart';
import 'package:inti/core/scope/scope_provider.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/presentation/refresh_accounts.dart';
import 'package:inti/features/accounts/presentation/widgets/accounts_sections.dart';
import 'package:inti/features/investments/data/investments_repository.dart';
import 'package:inti/features/networth/data/net_worth_provider.dart';
import 'package:inti/features/networth/domain/net_worth.dart';
import 'package:inti/features/networth/domain/net_worth_history.dart';
import 'package:inti/features/networth/presentation/widgets/net_worth_header.dart';

/// Patrimonio: cuánto vale lo tuyo, cómo ha cambiado y de qué está hecho.
class NetWorthPage extends ConsumerStatefulWidget {
  const NetWorthPage({super.key});

  @override
  ConsumerState<NetWorthPage> createState() => _NetWorthPageState();
}

class _NetWorthPageState extends ConsumerState<NetWorthPage> {
  HistoryRange _range = HistoryRange.quarter;

  @override
  Widget build(BuildContext context) {
    final worth = ref.watch(netWorthProvider);
    final history = ref.watch(netWorthHistoryProvider).value;
    final scope = ref.watch(scopeProvider);
    return AppPage.sky(
      title: 'Patrimonio',
      actions: const [ScopeAction()],
      onRefresh: worth.hasValue
          ? () => refreshAccounts(context, ref, sources: netWorthSources)
          : null,
      header: switch (worth) {
        AsyncData(:final value) when value.incomplete || history == null =>
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpace.lg),
            child: Figure(
              key: ValueKey(scope),
              label: value.incomplete ? 'Patrimonio incompleto' : 'Patrimonio',
              value: value.total,
              caption: value.incomplete
                  ? 'Falta sumar tus inversiones: no las pudimos cargar.'
                  : 'Lo que tienes menos lo que debes.',
            ),
          ),
        AsyncData() => NetWorthHeader(
          key: ValueKey(scope),
          points: stepsOf(
            lastDays(history!.forScope(scope), _range.days),
            _range.steps,
          ),
          range: _range,
          estimated: history.estimated,
        ),
        AsyncError() => const SizedBox.shrink(),
        _ => const SkySkeleton(chart: AppSpace.xxl, ground: 160),
      },
      children: switch (worth) {
        AsyncData(:final value) => [
          FreshnessNotice(netWorthSources),
          if (!value.incomplete && history != null) ...[
            const SizedBox(height: AppSpace.sm),
            ChoiceChips<HistoryRange>(
              label: 'Desde cuándo',
              options: [
                for (final r in HistoryRange.values) Choice(r, r.label),
              ],
              selected: _range,
              onSelected: (r) => setState(() => _range = r),
            ),
            if (history.estimated)
              const Padding(
                padding: EdgeInsets.only(top: AppSpace.sm),
                child: TrustNote(
                  'Los días anteriores son un estimado: Inti todavía no '
                  'guarda tu historia y la calcula con tus saldos de hoy.',
                  icon: AppIcons.info,
                ),
              ),
          ],
          _Have(worth: value),
          _Owe(debt: value.debt),
        ],
        AsyncError(:final isLoading) => [
          LoadError(
            what: 'tu patrimonio',
            retrying: isLoading,
            onRetry: () => retryAll(ref, netWorthSources),
          ),
        ],
        _ => [
          LoadingRows(
            what: 'tu patrimonio',
            count: 3,
            onRetry: () => retryAll(ref, netWorthSources),
          ),
        ],
      },
    );
  }
}

/// Lo que suma. Cada fila lleva a donde está esa plata.
class _Have extends ConsumerWidget {
  const _Have({required this.worth});

  final NetWorth worth;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scope = ref.watch(scopeProvider);
    final invested = worth.invested;
    return Section(
      title: 'Lo que tienes',
      trailing: GroupTotal(worth.have, key: ValueKey(('tienes', scope))),
      children: [
        RowGroup(
          children: [
            RowTile(
              leading: const LeadingIcon(AppIcons.wallet),
              title: 'En tus cuentas',
              value: MoneyText(
                worth.inAccounts,
                key: ValueKey(('cuentas', scope)),
              ),
              onTap: () => context.go(Routes.accounts),
            ),
            if (invested != null)
              RowTile(
                leading: const LeadingIcon(AppIcons.investments),
                title: 'En inversiones',
                value: MoneyText(
                  invested,
                  key: ValueKey(('inversiones', scope)),
                ),
                onTap: () => context.push(Routes.investments),
              ),
          ],
        ),
        if (invested == null)
          MissingInvestments(
            retrying: ref.watch(investmentsProvider).isLoading,
          ),
      ],
    );
  }
}

/// Lo que resta.
class _Owe extends ConsumerWidget {
  const _Owe({required this.debt});

  final int debt;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (debt == 0) {
      return const Section(
        title: 'Lo que debes',
        children: [SectionNote('No debes nada en tarjetas.')],
      );
    }
    return Section(
      title: 'Lo que debes',
      children: [
        RowTile(
          leading: const LeadingIcon(AppIcons.card),
          title: 'En tarjetas',
          subtitle: 'Mira cómo terminar antes',
          value: MoneyText(
            debt,
            key: ValueKey(('debes', ref.watch(scopeProvider))),
          ),
          onTap: () => context.push(Routes.debtPlan),
        ),
      ],
    );
  }
}

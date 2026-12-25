import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/app/shell/scope_switcher.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/scope/scope_provider.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/presentation/widgets/sky_skeleton.dart';
import 'package:inti/features/investments/data/investments_repository.dart';
import 'package:inti/features/investments/domain/investment.dart';
import 'package:inti/features/investments/presentation/refresh_investments.dart';
import 'package:inti/features/investments/presentation/widgets/investment_row.dart';

/// Días antes del vencimiento en que una inversión se destaca arriba.
const int _noticeDays = 30;

/// Inversiones: cuánto valen, cuánto han ganado y cuáles son.
class InvestmentsPage extends ConsumerWidget {
  const InvestmentsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final investments = ref.watch(investmentsProvider);
    final scope = ref.watch(scopeProvider);
    final all = investments.value;
    final mine =
        (all ?? const <Investment>[])
            .where((i) => i.ownership.visibleIn(scope))
            .toList()
          ..sort((a, b) => b.value.compareTo(a.value));
    if (mine.isEmpty) {
      return AppPage.sky(
        title: 'Inversiones',
        actions: const [ScopeAction()],
        header: investments.hasValue || investments.hasError
            ? const SizedBox.shrink()
            : const SkySkeleton(parts: true),
        children: [
          AsyncView(
            value: investments,
            what: 'tus inversiones',
            onRetry: () => ref.invalidate(investmentsProvider),
            loading: const LoadingRows(count: 5),
            builder: (value) => value.isEmpty
                ? const _NoneYet()
                : _NoneInScope(scope: scope, elsewhere: value.length),
          ),
        ],
      );
    }
    final now = ref.watch(nowProvider);
    final p = Portfolio.of(mine);
    return AppPage.sky(
      title: 'Inversiones',
      actions: const [ScopeAction()],
      onRefresh: () => refreshInvestments(context, ref),
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Figure(
            // Al cambiar de vista es otra cifra: aparece, no cuenta.
            key: ValueKey(scope),
            label: 'Tus inversiones valen',
            value: p.value,
          ),
          GainBar(invested: p.invested, value: p.value),
          const SizedBox(height: AppSpace.lg),
        ],
      ),
      slivers: [
        SliverList.separated(
          itemCount: mine.length,
          itemBuilder: (context, i) => InvestmentRow(
            investment: mine[i],
            now: now,
            showOwnership: scope == Scope.all,
            onTap: () => context.push(Routes.investment(mine[i].id)),
          ),
          separatorBuilder: (_, _) => const RowDivider(),
        ),
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (p.byKind.length > 1) _ByKind(portfolio: p),
              const _Simulate(),
              const _AddInvestment(),
            ],
          ),
        ),
      ],
      children: [
        if (investments.hasError)
          const Padding(
            padding: EdgeInsets.only(top: AppSpace.md),
            child: InlineNotice(
              icon: AppIcons.offline,
              title: 'No pudimos actualizar tus inversiones',
              message: 'Ves los últimos valores que guardamos.',
            ),
          ),
        _MaturityNotice(investments: mine, now: now),
        Section(
          title: mine.length == 1 ? 'Tu inversión' : 'Tus inversiones',
          count: mine.length == 1 ? null : mine.length,
          first: true,
          children: const [],
        ),
      ],
    );
  }
}

/// La inversión que vence más pronto, si es dentro de poco.
class _MaturityNotice extends StatelessWidget {
  const _MaturityNotice({required this.investments, required this.now});

  final List<Investment> investments;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final soon = investments.where((i) {
      final days = i.daysToMaturity(now);
      return days != null && days >= 0 && days <= _noticeDays;
    }).toList()..sort((a, b) => a.maturity!.compareTo(b.maturity!));
    final next = soon.firstOrNull;
    if (next == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.md),
      child: InlineNotice(
        icon: AppIcons.pending,
        tone: next.daysToMaturity(now)! <= maturityUrgentDays
            ? MessageTone.warning
            : MessageTone.info,
        title:
            '${next.name} ${Dates.dueLabel(next.maturity!, now).toLowerCase()}',
        message:
            'Ese día puedes renovarlo o retirar la plata en ${next.place}.',
        actionLabel: 'Ver ${next.name}',
        onAction: () => context.push(Routes.investment(next.id)),
      ),
    );
  }
}

/// En qué tipo de inversión está cada peso.
class _ByKind extends StatelessWidget {
  const _ByKind({required this.portfolio});

  final Portfolio portfolio;

  @override
  Widget build(BuildContext context) => Section(
    title: 'En qué está',
    children: [
      RankedBars(
        items: [
          for (final s in portfolio.byKind)
            RankedItem(
              label: s.kind.label,
              value: s.value,
              note: Cop.percent(s.ratio * 100),
              icon: s.kind.icon,
            ),
        ],
      ),
    ],
  );
}

class _Simulate extends StatelessWidget {
  const _Simulate();

  @override
  Widget build(BuildContext context) => Section(
    title: 'Hacer cuentas',
    children: [
      RowTile(
        leading: const LeadingIcon(AppIcons.simulate),
        title: 'Simular una inversión',
        subtitle: 'Cuánto podría crecer lo que pones cada mes',
        onTap: () => context.push(Routes.simulator),
      ),
    ],
  );
}

class _AddInvestment extends StatelessWidget {
  const _AddInvestment();

  @override
  Widget build(BuildContext context) => Section(
    title: 'Agregar una inversión',
    children: [
      RowGroup(
        children: [
          RowTile(
            leading: const LeadingIcon(AppIcons.connect),
            title: 'Conectar un banco o fondo',
            subtitle: 'No tienes que escribir cuánto vale',
            onTap: () => context.push(Routes.connectInvestment),
          ),
          RowTile(
            leading: const LeadingIcon(AppIcons.edit),
            title: 'Agregarla a mano',
            subtitle: 'Cripto, una cooperativa o lo que no se conecta',
            onTap: () => context.push(Routes.addInvestment),
          ),
        ],
      ),
      const SizedBox(height: AppSpace.lg),
      const TrustNote(
        'Inti solo muestra lo que tienes: no compra ni vende. Lo que ganaste '
        'antes no asegura lo que vas a ganar.',
        icon: AppIcons.info,
      ),
    ],
  );
}

/// Todavía no hay ninguna.
class _NoneYet extends StatelessWidget {
  const _NoneYet();

  @override
  Widget build(BuildContext context) => Column(
    children: [
      StateView(
        title: 'Suma lo que tienes invertido',
        message:
            'CDT, fondos, acciones, cripto o pensión voluntaria. Verás cuánto '
            'vale todo junto y cuánto has ganado.',
        actionLabel: 'Conectar un banco o fondo',
        onAction: () => context.push(Routes.connectInvestment),
        secondaryLabel: 'Agregarla a mano',
        onSecondary: () => context.push(Routes.addInvestment),
      ),
      const _Simulate(),
    ],
  );
}

/// Hay inversiones, pero en la otra parte: ofrece ir a verlas.
class _NoneInScope extends ConsumerWidget {
  const _NoneInScope({required this.scope, required this.elsewhere});

  final Scope scope;
  final int elsewhere;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final other = scope == Scope.business ? Scope.personal : Scope.business;
    return StateView(
      mood: StateMood.nothing,
      title: 'No tienes inversiones en ${scope.label}',
      message: elsewhere == 1
          ? 'La que tienes está en ${other.label}.'
          : 'Las $elsewhere que tienes están en ${other.label}.',
      actionLabel: 'Ver ${other.label}',
      onAction: () => unawaited(ref.read(scopeProvider.notifier).select(other)),
      secondaryLabel: 'Agregar una inversión',
      onSecondary: () => context.push(Routes.addInvestment),
    );
  }
}

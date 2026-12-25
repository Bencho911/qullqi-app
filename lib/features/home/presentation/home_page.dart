import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/app/shell/tab_page.dart';
import 'package:inti/core/async/combine.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/scope/scope_provider.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/presentation/refresh_accounts.dart';
import 'package:inti/features/accounts/presentation/widgets/account_card.dart';
import 'package:inti/features/business/presentation/widgets/business_summary.dart';
import 'package:inti/features/home/domain/home_data.dart';
import 'package:inti/features/home/domain/horizon.dart';
import 'package:inti/features/home/domain/money_summary.dart';
import 'package:inti/features/home/presentation/widgets/forecast_card.dart';
import 'package:inti/features/home/presentation/widgets/horizon_chart.dart';
import 'package:inti/features/home/presentation/widgets/horizon_header.dart';
import 'package:inti/features/home/presentation/widgets/payment_row.dart';
import 'package:inti/features/home/presentation/widgets/pending_section.dart';
import 'package:inti/features/planning/data/plans_repository.dart';
import 'package:inti/features/transactions/presentation/transaction_tile.dart';

/// Pagos que se muestran en el Inicio (el resto, en Planes).
const int _paymentsShown = 3;

/// Inicio: cuánto puedes gastar, qué falta por ordenar y qué viene.
class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(homeDataProvider);
    final scope = ref.watch(scopeProvider);
    final saved = (ref.watch(goalsProvider).value ?? const [])
        .where((g) => g.ownership.visibleIn(scope))
        .fold<int>(0, (sum, g) => sum + g.saved);
    return TabPage(
      title: 'Inicio',
      onRefresh: data.hasValue ? () => refreshAccounts(context, ref) : null,
      header: switch (data) {
        AsyncData(:final value) when value.hasAnyAccount => HorizonHeader(
          // Al cambiar de vista es otra cifra: aparece, no cuenta desde la
          // anterior.
          key: ValueKey(value.scope),
          horizon: Horizon.of(value.summary, value.now),
          onExplain: () => _explain(context, value.summary, saved: saved),
        ),
        AsyncData() || AsyncError() => const SizedBox.shrink(),
        _ => const _HeaderSkeleton(),
      },
      children: switch (data) {
        AsyncData(:final value) when !value.hasAnyAccount => [
          StateView(
            title: 'Empieza con una cuenta',
            message:
                'Conecta tu banco y verás cuánto puedes gastar de verdad. Si '
                'usas efectivo, empieza por ahí.',
            actionLabel: 'Conectar un banco',
            onAction: () => context.push(Routes.connectAccount),
            secondaryLabel: 'Empezar con efectivo',
            onSecondary: () => context.push(Routes.manualAccount),
          ),
        ],
        AsyncData(:final value) => _content(context, ref, value),
        AsyncError() => [
          LoadError(
            what: 'tus cuentas',
            onRetry: () => retryAll(ref, homeSources),
          ),
        ],
        _ => [
          const SizedBox(height: AppSpace.xl),
          Semantics(
            label: 'Cargando tu inicio',
            liveRegion: true,
            child: const SkeletonRows(count: 5),
          ),
        ],
      },
    );
  }

  List<Widget> _content(BuildContext context, WidgetRef ref, HomeData d) {
    final s = d.summary;
    final horizon = Horizon.of(s, d.now);
    final soon = [for (final step in horizon.steps) step.payment];
    final all = d.scope == Scope.all;
    return [
      HorizonGround(
        horizon: horizon,
        child: all
            ? _Split(
                byOwnership: d.byOwnership,
                color: HorizonGround.foregroundOf(context, horizon),
              )
            : null,
      ),
      if (d.stale)
        const Padding(
          padding: EdgeInsets.only(top: AppSpace.md),
          child: InlineNotice(
            icon: AppIcons.offline,
            title: 'No pudimos actualizar tus cuentas',
            message:
                'Ves lo último que guardamos. Desliza hacia abajo para '
                'intentar de nuevo.',
          ),
        ),
      const PendingSection(),
      Section(
        title: 'Lo que viene',
        action: soon.length > _paymentsShown ? 'Ver todo' : null,
        actionLabel: 'Ver los ${soon.length} pagos que vienen',
        onAction: () => context.go(Routes.payments),
        children: [
          if (soon.isEmpty)
            SectionNote(
              'No tienes pagos de aquí al '
              '${Dates.dayMonth(horizon.dateOf(horizon.days))}.',
            )
          else
            RowGroup(
              children: [
                for (final p in soon.take(_paymentsShown))
                  PaymentRow(payment: p, now: d.now),
              ],
            ),
        ],
      ),
      if (d.scope == Scope.business)
        BusinessSummaryCard(month: d.business, now: d.now)
      // Quien ve todo junto también llega al negocio sin cambiar de vista.
      else if (all && ref.watch(currentUserProvider).hasBusiness)
        Section(
          title: 'Tu negocio',
          action: 'Ver todo',
          actionLabel: 'Ver todo lo de tu negocio',
          onAction: () => context.push(Routes.businessHub),
          children: [OwedRow(d.business)],
        ),
      MonthSection(
        forecast: d.forecast,
        summary: s,
        now: d.now,
        onSeeBudgets: () => context.go(Routes.budgets),
      ),
      Section(
        title: 'Últimos movimientos',
        action: 'Ver todo',
        actionLabel: 'Ver todos tus movimientos',
        onAction: () => context.go(Routes.transactions),
        children: [
          if (d.recent.isEmpty)
            const SectionNote('Aún no hay movimientos aquí.')
          else
            RowGroup(
              children: [
                for (final t in d.recent)
                  TransactionTile(
                    transaction: t,
                    accounts: d.accounts,
                    now: d.now,
                    showOwnership: all,
                    onTap: () => context.push(Routes.transaction(t.id)),
                  ),
              ],
            ),
        ],
      ),
      Section(
        title: 'Tus cuentas',
        action: 'Ver todo',
        actionLabel: 'Ver todas tus cuentas',
        onAction: () => context.go(Routes.accounts),
        children: [AccountCarousel(accounts: d.accounts, showOwnership: all)],
      ),
    ];
  }

  /// [saved] es lo separado para metas: sigue en las cuentas y por eso no se
  /// resta, pero conviene saberlo.
  Future<void> _explain(
    BuildContext context,
    MoneySummary s, {
    required int saved,
  }) {
    return showAppSheet<void>(
      context,
      title: 'Cómo calculamos tu disponible',
      builder: (context) {
        final c = context.colors;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: AppSpace.side.copyWith(bottom: AppSpace.xs),
              child: Text(
                'Lo que tienes en tus cuentas menos lo que vence en los '
                'próximos 30 días: tarjetas, pagos fijos e impuestos. El cupo '
                'de tus tarjetas no cuenta: no es tu plata.',
                style: AppTypography.body.copyWith(color: c.inkMuted),
              ),
            ),
            FactList(
              children: [
                FactRow.money('En tus cuentas', s.liquid),
                FactRow.money('Vence en 30 días', -s.committed),
                FactRow.money(
                  'Disponible para gastar',
                  s.available,
                  emphasis: true,
                ),
              ],
            ),
            if (saved > 0)
              Padding(
                padding: const EdgeInsets.only(
                  top: AppSpace.sm,
                  bottom: AppSpace.md,
                ),
                child: InlineNotice(
                  icon: AppIcons.goal,
                  title: 'Separaste ${Cop.format(saved)} para tus metas',
                  message:
                      'Esa plata sigue en tus cuentas y dentro del '
                      'disponible. Tenla en cuenta antes de gastar.',
                  actionLabel: 'Ver metas',
                  onAction: () {
                    Navigator.of(context).pop();
                    context.go(Routes.goals);
                  },
                ),
              ),
          ],
        );
      },
    );
  }
}

/// En la vista Todo, cuánto del disponible es tuyo y cuánto del negocio.
/// Tocar una parte la abre.
class _Split extends ConsumerWidget {
  const _Split({required this.byOwnership, required this.color});

  final Map<Ownership, int> byOwnership;
  final Color color;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Widget part(Ownership o, Scope scope) {
      final value = byOwnership[o]!;
      return Expanded(
        child: Semantics(
          container: true,
          button: true,
          label: '${o.label}: ${Cop.spoken(value)}',
          hint: 'Ver solo ${o.label.toLowerCase()}',
          child: InkWell(
            onTap: () =>
                unawaited(ref.read(scopeProvider.notifier).select(scope)),
            child: ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpace.gutter,
                  AppSpace.xxs,
                  AppSpace.gutter,
                  AppSpace.md,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      o.label,
                      style: AppTypography.small.copyWith(color: color),
                    ),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        Cop.format(value),
                        style: AppTypography.heading.copyWith(color: color),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Material(
      type: MaterialType.transparency,
      child: IntrinsicHeight(
        child: Row(
          children: [
            part(Ownership.personal, Scope.personal),
            VerticalDivider(
              color: color.withValues(alpha: 0.3),
              width: 1,
              endIndent: AppSpace.md,
            ),
            part(Ownership.business, Scope.business),
          ],
        ),
      ),
    );
  }
}

/// La cabecera mientras carga: mismas medidas, sin cifras.
class _HeaderSkeleton extends StatelessWidget {
  const _HeaderSkeleton();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: AppSpace.side,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(height: 14),
              Skeleton(width: 168, height: 20, onSky: true),
              SizedBox(height: AppSpace.md),
              Skeleton(width: 264, height: 44, onSky: true),
              SizedBox(height: AppSpace.md),
              Skeleton(width: 300, onSky: true),
              SizedBox(height: 74),
            ],
          ),
        ),
        ColoredBox(
          color: c.skySoft,
          child: const SizedBox(width: double.infinity, height: 84),
        ),
      ],
    );
  }
}

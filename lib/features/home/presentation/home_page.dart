import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/freshness.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/app/shell/tab_page.dart';
import 'package:inti/core/async/combine.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/scope/scope_provider.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/presentation/refresh_accounts.dart';
import 'package:inti/features/accounts/presentation/widgets/account_card.dart';
import 'package:inti/features/business/domain/business.dart';
import 'package:inti/features/business/presentation/widgets/business_summary.dart';
import 'package:inti/features/home/data/horizon_hint.dart';
import 'package:inti/features/home/domain/home_data.dart';
import 'package:inti/features/home/domain/horizon.dart';
import 'package:inti/features/home/presentation/widgets/explain_sheet.dart';
import 'package:inti/features/home/presentation/widgets/forecast_card.dart';
import 'package:inti/features/home/presentation/widgets/horizon_chart.dart';
import 'package:inti/features/home/presentation/widgets/horizon_header.dart';
import 'package:inti/features/home/presentation/widgets/payment_row.dart';
import 'package:inti/features/home/presentation/widgets/pending_section.dart';
import 'package:inti/features/notifications/presentation/notice_row.dart';
import 'package:inti/features/planning/data/savings.dart';
import 'package:inti/features/transactions/presentation/transaction_tile.dart';

/// Pagos que se muestran en el Inicio (el resto, en Planes).
const int _paymentsShown = 3;

/// Inicio: cuánto puedes gastar, qué falta por ordenar y qué viene.
class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(homeDataProvider);
    // Se piden desde ya: al abrir la explicación, lo separado para metas está.
    ref.watch(savingsProvider);
    return TabPage(
      title: 'Inicio',
      onRefresh: data.hasValue
          ? () => refreshAccounts(context, ref, sources: homeSources)
          : null,
      header: switch (data) {
        AsyncData(:final value) when value.hasAnyAccount => HorizonHeader(
          // Al cambiar de vista es otra cifra: aparece, no cuenta desde la
          // anterior.
          key: ValueKey(value.scope),
          horizon: Horizon.of(value.summary, value.now),
          onExplain: () => unawaited(explainAvailable(context, value.summary)),
        ),
        AsyncData() || AsyncError() => const SizedBox.shrink(),
        _ => const _LoadingHeader(),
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
          // Una factura se registra sin tener cuentas, y a ella se vuelve por
          // aquí.
          if (value.scope != Scope.personal &&
              ref.watch(currentUserProvider).hasBusiness)
            _Business(value.business),
        ],
        AsyncData(:final value) => _content(context, ref, value),
        AsyncError() => [
          LoadError(
            what: 'tus cuentas',
            retrying: data.isLoading,
            onRetry: () => retryAll(ref, homeSources),
          ),
        ],
        _ => const [NoticesSkeleton(what: 'tu inicio', count: 5, live: true)],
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
      FreshnessNotice(homeSources),
      PendingSection(
        inTrouble:
            horizon.end < 0 || horizon.steps.any((s) => s.overdue(d.now)),
      ),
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
        _Business(d.business),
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
}

/// Lo que te deben y la entrada a todo lo del negocio.
class _Business extends StatelessWidget {
  const _Business(this.month);

  final BusinessMonth month;

  @override
  Widget build(BuildContext context) => Section(
    title: 'Tu negocio',
    action: 'Ver todo',
    actionLabel: 'Ver todo lo de tu negocio',
    onAction: () => context.push(Routes.businessHub),
    children: [OwedRow(month)],
  );
}

/// El encabezado mientras carga, con las medidas del que llega (la frase en dos
/// líneas, el paisaje, el eje y el reparto): al llegar nada salta.
class _LoadingHeader extends ConsumerWidget {
  const _LoadingHeader();

  /// Paisaje con pagos, y cuánto de él suele ser tierra.
  static const double _chart = 180;
  static const double _earth = 60;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    double line(TextStyle s) =>
        MediaQuery.textScalerOf(context).scale(s.fontSize!) * s.height!;
    final all = ref.watch(scopeProvider) == Scope.all;
    final hint = ref.watch(horizonHintProvider);
    return SkySkeleton(
      info: true,
      chart: line(AppTypography.body) + _chart - _earth,
      ground:
          _earth +
          line(AppTypography.micro) +
          AppSpace.sm +
          (hint ? line(AppTypography.small) + AppSpace.xs : 0) +
          (all
              ? AppSpace.xxs +
                    line(AppTypography.small) +
                    line(AppTypography.heading) +
                    AppSpace.md
              : 0),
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
          child: RowInk(
            // El suelo es oscuro de día y claro de noche: el tono y el aro
            // salen del color de su texto.
            tone: color.withValues(alpha: 0.16),
            ring: color,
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
                        softWrap: false,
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

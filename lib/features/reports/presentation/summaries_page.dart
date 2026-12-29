import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/freshness.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/app/shell/scope_switcher.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/scope/scope_provider.dart';
import 'package:inti/core/share/share_service.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/reports/domain/summaries.dart';
import 'package:inti/features/reports/presentation/widgets/summary_header.dart';
import 'package:inti/features/reports/presentation/widgets/summary_sections.dart';
import 'package:inti/features/transactions/data/known_days_provider.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

/// Resumen: qué entró, qué salió, en qué se fue y qué cambió. Un periodo a la
/// vez, listo para compartir.
class SummariesPage extends ConsumerStatefulWidget {
  const SummariesPage({super.key, this.month});

  /// Con qué mes abrir; por defecto, el actual.
  final DateTime? month;

  @override
  ConsumerState<SummariesPage> createState() => _SummariesPageState();
}

class _SummariesPageState extends ConsumerState<SummariesPage> {
  /// Los últimos 7 días van en la misma fila que los meses.
  static const int _week = -1;
  static const String _title = 'Resumen';

  /// Lo que eligió la persona: un puesto en la lista de meses (0 es el actual)
  /// o [_week].
  int? _chosen;

  /// El mes pedido en el enlace; si no tiene movimientos, el actual.
  int _asked(List<DateTime> months) {
    final m = widget.month;
    final i = m == null
        ? 0
        : months.indexWhere((x) => x.year == m.year && x.month == m.month);
    return i < 0 ? 0 : i;
  }

  @override
  Widget build(BuildContext context) {
    final txs = ref.watch(transactionsProvider);
    final scope = ref.watch(scopeProvider);
    final now = ref.watch(nowProvider);
    final all = txs.value;
    if (all == null) {
      void retry() => ref.invalidate(transactionsProvider);
      return AppPage.sky(
        title: _title,
        actions: const [ScopeAction()],
        header: txs.hasError
            ? const SizedBox.shrink()
            : const SummaryHeaderLoading(),
        children: [
          AsyncView<List<Transaction>>(
            value: txs,
            what: 'tu resumen',
            onRetry: retry,
            loading: Padding(
              padding: const EdgeInsets.only(top: AppSpace.lg),
              child: SkeletonRows(onRetry: retry),
            ),
            builder: (_) => const SizedBox.shrink(),
          ),
        ],
      );
    }

    final months = monthsWithHistory(all, now);
    final period = _chosen ?? _asked(months);
    final known = ref.watch(knownDaysProvider);
    final summary = period == _week
        ? lastSevenDays(all, now, scope, known: known)
        : monthSummary(all, months[period], now, scope, known: known);
    final periods = ChoiceChips<int>(
      label: 'Periodo',
      scroll: true,
      onSky: true,
      options: [
        const Choice(_week, 'Últimos 7 días'),
        for (final (i, m) in months.indexed) Choice(i, monthTitle(m, now)),
      ],
      selected: period,
      onSelected: (p) => setState(() => _chosen = p),
    );

    if (summary.count == 0) {
      return AppPage.sky(
        title: _title,
        actions: const [ScopeAction()],
        header: periods,
        children: [
          FreshnessNotice([transactionsProvider]),
          const BehindNotice(),
          _Nothing(
            summary: summary,
            scope: scope,
            week: period == _week,
            onCurrent: period == 0 ? null : () => setState(() => _chosen = 0),
          ),
        ],
      );
    }
    return AppPage.sky(
      title: _title,
      actions: const [ScopeAction()],
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          periods,
          SummaryBalance(summary: summary, scope: scope),
        ],
      ),
      footer: ActionBar(primary: _ShareButton(summary)),
      children: [
        FreshnessNotice([transactionsProvider]),
        const BehindNotice(),
        WhereItWent(summary),
        WhatChanged(summary),
        // Con un solo gasto, ya está arriba.
        if (summary.biggest.length > 1)
          BiggestExpenses(summary: summary, now: now),
      ],
    );
  }
}

/// Va aparte para que en iPad la hoja de compartir salga del botón.
class _ShareButton extends ConsumerWidget {
  const _ShareButton(this.summary);

  final PeriodSummary summary;

  @override
  Widget build(BuildContext context, WidgetRef ref) => AppButton(
    label: 'Compartir resumen',
    icon: AppIcons.share,
    onPressed: () => unawaited(
      shareText(
        context,
        ref,
        summaryText(summary),
        subject: summarySubject(summary),
        copied: 'Copiamos el resumen para que lo envíes',
      ),
    ),
  );
}

/// El periodo no tiene movimientos en esta vista.
class _Nothing extends StatelessWidget {
  const _Nothing({
    required this.summary,
    required this.scope,
    required this.week,
    required this.onCurrent,
  });

  final PeriodSummary summary;
  final Scope scope;
  final bool week;

  /// Vuelve al mes actual; `null` si ya es el que se ve.
  final VoidCallback? onCurrent;

  @override
  Widget build(BuildContext context) {
    final where = scope == Scope.all ? '' : ' en ${scope.label}';
    final current = onCurrent == null;
    return StateView(
      mood: current ? StateMood.empty : StateMood.nothing,
      title: current
          ? 'Tu mes empieza aquí'
          : week
          ? 'Los últimos 7 días no tienen movimientos$where'
          : '${summary.title} no tiene movimientos$where',
      message: summary.toReview > 0
          ? summary.toReview == 1
                ? 'Hay 1 movimiento por revisar, que todavía no suma.'
                : 'Hay ${summary.toReview} movimientos por revisar, que '
                      'todavía no suman.'
          : current
          ? 'Con el primer gasto o ingreso$where ves en qué se te va la plata.'
          : 'No vemos plata que haya entrado o salido.',
      actionLabel: current ? 'Registrar gasto' : 'Ver este mes',
      onAction: onCurrent ?? () => unawaited(context.push(Routes.addExpense)),
    );
  }
}

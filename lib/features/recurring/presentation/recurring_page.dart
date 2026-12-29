import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/freshness.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/app/shell/scope_switcher.dart';
import 'package:inti/core/async/combine.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/scope/scope_provider.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/theme/app_colors.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/recurring/data/recurring_provider.dart';
import 'package:inti/features/recurring/domain/recurring.dart';

/// Días antes de un cobro en que se marca como cercano.
const int _soonDays = 3;

/// "Se cobra el 28 de octubre", "Se cobra mañana".
String nextChargeLabel(RecurringCharge c, DateTime now) {
  final days = daysBetween(now, c.nextDate);
  if (days < 0) {
    return 'Debía llegar el ${Dates.dayMonth(c.nextDate)}';
  }
  if (days == 0) return 'Se cobra hoy';
  if (days == 1) return 'Se cobra mañana';
  return 'Se cobra el ${Dates.dayMonth(c.nextDate)}';
}

/// Cobros que se repiten: cuánto suman al mes, cuáles subieron y cuándo llega
/// cada uno.
class RecurringPage extends ConsumerWidget {
  const RecurringPage({super.key});

  static const String _title = 'Cobros que se repiten';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recurring = ref.watch(recurringProvider);
    final scope = ref.watch(scopeProvider);
    final now = ref.watch(nowProvider);
    final all = recurring.value;
    if (all == null) {
      return AppPage.sky(
        title: _title,
        actions: const [ScopeAction()],
        header: recurring.hasError
            ? const SizedBox.shrink()
            : const SkySkeleton(),
        children: [
          if (recurring.hasError)
            LoadError(
              what: 'tus cobros',
              retrying: recurring.isLoading,
              onRetry: () => retryAll(ref, recurringSources),
            )
          else
            const LoadingRows(what: 'tus cobros', count: 5),
        ],
      );
    }
    final charges = all.where((c) => c.ownership.visibleIn(scope)).toList();
    final dismissed = ref
        .watch(dismissedRecurringProvider)
        .where((c) => c.ownership.visibleIn(scope))
        .toList();
    if (charges.isEmpty) {
      return AppPage.sky(
        title: _title,
        actions: const [ScopeAction()],
        header: const SizedBox.shrink(),
        children: [
          _Empty(
            // Sin negocio no hay otra vista: el botón no haría nada.
            elsewhere:
                all.isNotEmpty && ref.watch(currentUserProvider).hasBusiness,
            scope: scope,
          ),
          if (dismissed.isNotEmpty) _Dismissed(dismissed),
          FreshnessNotice(recurringSources),
        ],
      );
    }
    final raised = charges.where((c) => c.priceUp).toList();
    final same = charges.where((c) => !c.priceUp).toList();
    final total = monthlyTotal(charges);
    return AppPage.sky(
      title: _title,
      actions: const [ScopeAction()],
      header: Padding(
        padding: const EdgeInsets.only(bottom: AppSpace.lg),
        child: Figure(
          key: ValueKey(scope),
          label: 'Te cobran cada mes',
          value: total,
          caption: 'Son ${Cop.format(total * 12)} al año.',
        ),
      ),
      slivers: [
        SliverToBoxAdapter(child: FreshnessNotice(recurringSources)),
        for (final (title, list) in [
          ('Subieron de precio', raised),
          (raised.isEmpty ? 'Próximos cobros' : 'Siguen igual', same),
        ])
          if (list.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: Section(
                title: title,
                count: list.length,
                first: list == raised || raised.isEmpty,
                children: const [],
              ),
            ),
            SliverList.separated(
              itemCount: list.length,
              itemBuilder: (context, i) => _ChargeRow(
                charge: list[i],
                now: now,
                showOwnership: scope == Scope.all,
              ),
              separatorBuilder: (context, i) => const RowDivider(),
            ),
          ],
        if (dismissed.isNotEmpty)
          SliverToBoxAdapter(child: _Dismissed(dismissed)),
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.only(top: AppSpace.lg),
            child: TrustNote(
              'Los detectamos en tus movimientos: el mismo comercio, cada mes. '
              'Todavía no los restamos de tu disponible para gastar.',
              icon: AppIcons.info,
            ),
          ),
        ),
      ],
    );
  }
}

/// Los que la persona dijo que no son fijos y siguen llegando, para volver a
/// contarlos.
class _Dismissed extends ConsumerWidget {
  const _Dismissed(this.charges);

  final List<RecurringCharge> charges;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(dismissedChargesProvider.notifier);
    return Section(
      title: 'Dijiste que no son fijos',
      children: [
        RowGroup(
          children: [
            for (final r in charges)
              RowTile(
                leading: const LeadingIcon(AppIcons.undo),
                title: r.title,
                subtitle: 'Volver a contarlo',
                value: Text(
                  Cop.format(r.amount),
                  semanticsLabel: Cop.spoken(r.amount),
                  style: AppTypography.amount.copyWith(
                    color: context.colors.inkMuted,
                  ),
                ),
                showChevron: false,
                onTap: () => unawaited(
                  changeAndTell(
                    context,
                    () => notifier.remove(r.id),
                    done: '${r.title} vuelve a tus cobros que se repiten',
                    undo: () => notifier.add(r.id),
                    undone: 'Ya no contamos ${r.title} como cobro fijo',
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _ChargeRow extends ConsumerWidget {
  const _ChargeRow({
    required this.charge,
    required this.now,
    required this.showOwnership,
  });

  final RecurringCharge charge;
  final DateTime now;
  final bool showOwnership;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final r = charge;
    final days = daysBetween(now, r.nextDate);
    final soon = days >= 0 && days <= _soonDays;
    final business = showOwnership && r.ownership == Ownership.business;
    return RowTile(
      onTap: () => unawaited(_showHistory(context, ref, r, now)),
      semanticLabel: Cop.spokenRow([
        r.title,
        '${Cop.spoken(r.amount)} al mes',
        if (r.priceUp) 'Subió ${Cop.spoken(r.change!)}',
        nextChargeLabel(r, now),
        if (business) 'Negocio',
      ]),
      // El día del cobro, como en la lista de pagos.
      leading: LeadingText(
        '${r.nextDate.day}',
        tint: soon ? Tint(c.warning, c.warningSoft) : null,
      ),
      title: r.title,
      subtitle: nextChargeLabel(r, now),
      tags: [
        if (r.priceUp)
          Tag('Subió ${Cop.format(r.change!)}', tone: TagTone.warning),
        if (business) const Tag('Negocio', tone: TagTone.business),
      ],
      value: Text(
        Cop.format(r.amount),
        style: AppTypography.amount.copyWith(color: c.ink),
      ),
      actions: true,
    );
  }
}

/// Deja de contarlo entre los cobros que se repiten: sale del total y ya no se
/// avisa. Inti lo dedujo de los movimientos y se puede equivocar.
Future<void> _notFixed(BuildContext context, WidgetRef ref, RecurringCharge r) {
  final dismissed = ref.read(dismissedChargesProvider.notifier);
  return changeAndTell(
    context,
    () => dismissed.add(r.id),
    done: 'Ya no contamos ${r.title} como cobro fijo',
    undo: () => dismissed.remove(r.id),
    undone: '${r.title} vuelve a tus cobros que se repiten',
  );
}

/// Los últimos cobros de un comercio: si subió, se ve cuándo.
Future<void> _showHistory(
  BuildContext context,
  WidgetRef ref,
  RecurringCharge r,
  DateTime now,
) => showAppSheet<void>(
  context,
  title: r.title,
  builder: (sheet) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SectionNote('${nextChargeLabel(r, now)}. Así ha llegado:'),
      FactList(
        children: [
          for (final t in r.history.take(6))
            FactRow.money(Dates.day(t.date, now), t.amount),
        ],
      ),
      SectionNote(
        'Si ya no lo usas, date de baja en ${r.title}: Inti no puede hacerlo '
        'por ti. Cuando deje de llegar, sale de esta lista.',
      ),
      const SizedBox(height: AppSpace.sm),
      Padding(
        padding: AppSpace.side,
        child: AppButton(
          label: 'Ver el último movimiento',
          onPressed: () {
            Navigator.of(sheet).pop();
            unawaited(context.push(Routes.transaction(r.history.first.id)));
          },
        ),
      ),
      const SizedBox(height: AppSpace.xs),
      Padding(
        padding: AppSpace.side,
        child: AppButton.secondary(
          label: 'No es un cobro fijo',
          onPressed: () {
            Navigator.of(sheet).pop();
            unawaited(_notFixed(context, ref, r));
          },
        ),
      ),
    ],
  ),
);

class _Empty extends ConsumerWidget {
  const _Empty({required this.elsewhere, required this.scope});

  /// Hay cobros, pero en la otra parte de la plata.
  final bool elsewhere;
  final Scope scope;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final other = scope == Scope.business ? Scope.personal : Scope.business;
    return StateView(
      mood: elsewhere ? StateMood.nothing : StateMood.empty,
      title: elsewhere
          ? 'Nada se repite en ${scope.label}'
          : 'Aún no vemos cobros que se repitan',
      message:
          'Cuando un mismo cobro llegue mes a mes lo ves aquí, y si sube de '
          'precio te lo decimos.',
      actionLabel: elsewhere ? 'Ver ${other.label}' : 'Ver tus movimientos',
      onAction: elsewhere
          ? () => unawaited(ref.read(scopeProvider.notifier).select(other))
          : () => context.go(Routes.transactions),
    );
  }
}

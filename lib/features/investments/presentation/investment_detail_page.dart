import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/theme/app_colors.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/domain/rates.dart';
import 'package:inti/features/accounts/presentation/data_age.dart';
import 'package:inti/features/accounts/presentation/widgets/identity_header.dart';
import 'package:inti/features/investments/data/investments_repository.dart';
import 'package:inti/features/investments/domain/investment.dart';
import 'package:inti/features/investments/presentation/refresh_investments.dart';
import 'package:inti/features/investments/presentation/widgets/investment_gate.dart';
import 'package:inti/features/investments/presentation/widgets/investment_row.dart';

/// Una inversión: cuánto vale, cuánto ha ganado y cuándo se puede retirar.
class InvestmentDetailPage extends ConsumerStatefulWidget {
  const InvestmentDetailPage({required this.id, super.key});

  final String id;

  @override
  ConsumerState<InvestmentDetailPage> createState() =>
      _InvestmentDetailPageState();
}

class _InvestmentDetailPageState extends ConsumerState<InvestmentDetailPage>
    with BusyAction {
  /// La que se acaba de quitar: mientras la pantalla se cierra se sigue
  /// viendo, en vez de pasar por "ya no está".
  Investment? _removed;
  bool _removing = false;

  InvestmentsRepository get _repo => ref.read(investmentsRepositoryProvider);

  Future<void> _reconnect(Investment i) async {
    final ok = await runBusy(
      () => _repo.reconnect(i.id),
      failed:
          'No pudimos reconectar ${i.place}. Sigues viendo el último valor.',
    );
    if (ok && mounted) showToast(context, 'Reconectamos ${i.place}');
  }

  Future<void> _remove(Investment i) async {
    if (busy) return;
    final verb = i.isManual ? 'Eliminar' : 'Quitar';
    final sure = await confirmDestructive(
      context,
      title: '¿$verb ${i.name}?',
      message: i.isManual
          ? 'Se borra de Inti y deja de contar en tu patrimonio. Tu plata no '
                'se mueve.'
          : 'Sale de Inti y deja de contar en tu patrimonio. Tu inversión '
                'sigue igual en ${i.place}.',
      confirmLabel: '$verb ${i.name}',
    );
    if (!sure || !mounted) return;
    setState(() => _removing = true);
    final ok = await runBusy(
      () => _repo.remove(i.id),
      failed: i.isManual
          ? 'No pudimos eliminar ${i.name}. Sigue aquí.'
          : 'No pudimos quitar ${i.name}. Sigue aquí.',
    );
    if (!mounted) return;
    setState(() => _removing = false);
    if (!ok) return;
    showToast(
      context,
      i.isManual ? 'Eliminamos ${i.name}' : 'Quitamos ${i.name}',
    );
    setState(() => _removed = i);
    context.leave();
  }

  @override
  Widget build(BuildContext context) {
    final investments = ref.watch(investmentsProvider);
    final i =
        _removed ??
        investments.value?.where((i) => i.id == widget.id).firstOrNull;
    if (i == null) {
      return InvestmentGate(title: 'Inversión', investments: investments);
    }
    final now = ref.watch(nowProvider);
    final subtitle = i.institution == null
        ? i.kind.label
        : '${i.kind.label} en ${i.institution}';
    return AppPage.sky(
      title: i.name,
      onRefresh: i.isManual ? null : () => refreshInvestments(context, ref),
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          IdentityHeader(
            badge: InvestmentBadge(i, size: identityBadgeSize),
            title: i.name,
            subtitle: subtitle,
          ),
          Figure(label: 'Valor ${dataAge(i.lastSync, now)}', value: i.value),
          GainBar(invested: i.invested, value: i.value),
          const SizedBox(height: AppSpace.lg),
        ],
      ),
      footer: i.needsReconnect
          ? ActionBar(
              primary: AppButton(
                label: 'Reconectar ${i.place}',
                icon: AppIcons.syncing,
                loading: busy && !_removing,
                loadingLabel: 'Reconectando…',
                onPressed: () => _reconnect(i),
              ),
            )
          : i.isManual
          ? ActionBar(
              primary: AppButton(
                label: 'Actualizar valor',
                icon: AppIcons.edit,
                onPressed: () => context.push(Routes.updateInvestment(i.id)),
              ),
            )
          : null,
      children: [
        if (i.needsReconnect)
          Padding(
            padding: const EdgeInsets.only(top: AppSpace.md),
            child: InlineNotice(
              tone: MessageTone.warning,
              icon: AppIcons.disconnect,
              title: 'Venció el permiso de ${i.place}',
              message: 'Reconéctala para ver cuánto vale hoy.',
            ),
          ),
        if (i.maturity != null) _Maturity(investment: i, now: now),
        _Behavior(investment: i, now: now),
        _More(
          investment: i,
          removing: _removing,
          onRemove: () => unawaited(_remove(i)),
        ),
      ],
    );
  }
}

/// Qué puede pasar con esta plata, en palabras simples.
class _Behavior extends StatelessWidget {
  const _Behavior({required this.investment, required this.now});

  final Investment investment;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final i = investment;
    return Section(
      title: 'Cómo se comporta',
      first: i.maturity == null,
      children: [
        SectionNote(i.kind.risk),
        FactList(
          children: [
            if (i.annualRate != null) FactRow('Paga', perYear(i.annualRate!)),
            // Con vencimiento, la fecha de inicio ya está en su barra.
            if (i.maturity == null)
              FactRow(
                i.isManual ? 'La anotaste el' : 'La abriste el',
                dayWithYear(i.openedOn, now),
              ),
          ],
        ),
      ],
    );
  }
}

/// Lo que se puede hacer además: simular y quitarla.
class _More extends StatelessWidget {
  const _More({
    required this.investment,
    required this.removing,
    required this.onRemove,
  });

  final Investment investment;
  final bool removing;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final i = investment;
    return Section(
      title: 'Más',
      children: [
        RowGroup(
          children: [
            RowTile(
              leading: const LeadingIcon(AppIcons.simulate),
              title: 'Simular una inversión',
              subtitle: 'Empieza con lo que vale esta',
              onTap: () => context.push(
                Routes.simulatorFrom(initial: i.value, rate: i.annualRate),
              ),
            ),
            RowTile(
              leading: LeadingIcon(
                i.isManual ? AppIcons.delete : AppIcons.disconnect,
                tint: Tint(c.dangerInk, c.dangerSoft),
              ),
              title: i.isManual ? 'Eliminar ${i.name}' : 'Quitar ${i.name}',
              subtitle: removing
                  ? 'Un momento…'
                  : 'Deja de contar en tu patrimonio',
              showChevron: false,
              onTap: onRemove,
            ),
          ],
        ),
        const SizedBox(height: AppSpace.lg),
        const TrustNote(
          'Inti solo la muestra: no compra, no vende ni mueve tu plata.',
        ),
      ],
    );
  }
}

/// Cuánto falta para que venza: el plazo como barra y el sol en hoy.
class _Maturity extends StatelessWidget {
  const _Maturity({required this.investment, required this.now});

  final Investment investment;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final i = investment;
    final due = i.maturity!;
    final left = daysBetween(now, due);
    final total = daysBetween(i.openedOn, due);
    final done = daysBetween(i.openedOn, now).clamp(0, total < 0 ? 0 : total);
    final style = AppTypography.small.copyWith(color: context.colors.inkMuted);
    return Section(
      title: 'Cuándo vence',
      first: true,
      trailing: Tag(
        Dates.dueLabel(due, now),
        tone: left < 0
            ? TagTone.danger
            : left <= maturityUrgentDays
            ? TagTone.warning
            : TagTone.neutral,
      ),
      children: [
        if (left >= 0 && total > 0) ...[
          Padding(
            padding: AppSpace.side.copyWith(top: AppSpace.xs),
            child: PaceMeter(
              value: done / total,
              today: done / total,
              height: 12,
              semanticLabel: 'Plazo: van $done de $total días',
            ),
          ),
          Padding(
            padding: AppSpace.side.copyWith(top: AppSpace.xxs),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: AppSpace.md,
              children: [
                Text(dayWithYear(i.openedOn, now), style: style),
                Text(dayWithYear(due, now), style: style),
              ],
            ),
          ),
          const SizedBox(height: AppSpace.sm),
          TodayLegend('Hoy: van $done de $total días.'),
        ],
        SectionNote(
          left < 0
              ? 'Venció el ${dayWithYear(due, now)}. Mira en ${i.place} si se '
                    'renovó o si ya te devolvieron la plata.'
              : 'Ese día puedes renovarlo o retirar la plata en ${i.place}.',
        ),
      ],
    );
  }
}

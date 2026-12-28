import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/freshness.dart';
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
import 'package:inti/features/investments/presentation/widgets/maturity_field.dart';
import 'package:inti/features/investments/presentation/widgets/renew_sheet.dart';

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

  /// La fecha que dice el banco. En el que se lleva a mano nadie más la sabe.
  Future<void> _changeMaturity(Investment i) async {
    final now = ref.read(clockProvider)();
    final day = await pickMaturity(
      context,
      now: now,
      // Pudo vencer después de anotarlo.
      first: i.openedOn,
      initial: i.maturity,
    );
    if (day == null || day == i.maturity || !mounted) return;
    // "Deshacer" se puede tocar después de salir de aquí.
    final repo = _repo;
    await changeAndTell(
      context,
      () => repo.update(i.copyWith(maturity: day)),
      done:
          '${i.name} ${day.isBefore(dateOnly(now)) ? 'venció' : 'vence'} el '
          '${Dates.day(day, now)}',
      undo: () => repo.update(i),
      undone: '${i.name} quedó como estaba',
      failed: 'No pudimos cambiar la fecha. Sigue como estaba.',
    );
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
    // Cómo quedó se dice aunque ya no esté en esta pantalla.
    final lasting = lastingContext(context);
    setState(() => _removing = true);
    final ok = await runBusy(
      () => _repo.remove(i.id),
      failed: i.isManual
          ? 'No pudimos eliminar ${i.name}. Sigue aquí.'
          : 'No pudimos quitar ${i.name}. Sigue aquí.',
    );
    if (mounted) setState(() => _removing = false);
    if (!ok) return;
    if (lasting.mounted) {
      showToast(
        lasting,
        i.isManual ? 'Eliminamos ${i.name}' : 'Quitamos ${i.name}',
      );
    }
    if (mounted && context.leaveGone()) setState(() => _removed = i);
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
        FreshnessNotice([investmentsProvider]),
        if (i.needsReconnect)
          Padding(
            padding: const EdgeInsets.only(top: AppSpace.md),
            child: InlineNotice(
              tone: MessageTone.danger,
              icon: AppIcons.disconnect,
              title: 'Venció el permiso de ${i.place}',
              message: 'Reconéctala para ver cuánto vale hoy.',
            ),
          ),
        if (i.maturity != null)
          _Maturity(
            investment: i,
            now: now,
            onChange: i.isManual ? () => unawaited(_changeMaturity(i)) : null,
          )
        else if (_asksDate(i))
          _NoMaturity(onSet: () => unawaited(_changeMaturity(i))),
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

/// Un CDT a mano sin fecha: hay que preguntarla para poder avisar. En uno
/// conectado la trae el banco.
bool _asksDate(Investment i) =>
    i.isManual && i.kind == InvestmentKind.cdt && i.maturity == null;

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
      first: i.maturity == null && !_asksDate(i),
      children: [
        SectionNote(i.kind.risk),
        FactList(
          children: [
            if (i.annualRate != null) FactRow('Paga', perYear(i.annualRate!)),
            // Con vencimiento, la fecha de inicio ya está en su barra.
            if (i.maturity == null)
              FactRow(
                i.isManual ? 'La anotaste el' : 'La abriste el',
                Dates.day(i.openedOn, now),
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
                  ? (i.isManual ? 'Eliminando…' : 'Quitando…')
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

/// No se sabe cuándo vence, y sin eso no hay aviso.
class _NoMaturity extends StatelessWidget {
  const _NoMaturity({required this.onSet});

  final VoidCallback onSet;

  @override
  Widget build(BuildContext context) => Section(
    title: 'Cuándo vence',
    first: true,
    children: [
      const SectionNote(
        'Falta la fecha. Si la pones, te avisamos una semana antes.',
      ),
      _MaturityAction(label: 'Poner la fecha', onTap: onSet),
    ],
  );
}

/// Un botón de texto alineado con lo que hay encima.
class _MaturityAction extends StatelessWidget {
  const _MaturityAction({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: Padding(
      // El botón trae su aire: su texto queda en el margen.
      padding: const EdgeInsets.only(left: AppSpace.gutter - AppSpace.sm),
      child: AppButton.text(label: label, onPressed: onTap),
    ),
  );
}

/// Cuánto falta para que venza: el plazo como barra y una raya en hoy. El que
/// se lleva a mano se puede corregir y, ya vencido, renovar: un CDT que nadie
/// retira suele renovarse solo.
class _Maturity extends StatelessWidget {
  const _Maturity({required this.investment, required this.now, this.onChange});

  final Investment investment;
  final DateTime now;

  /// Cambiar la fecha; `null` si la trae el banco.
  final VoidCallback? onChange;

  @override
  Widget build(BuildContext context) {
    final i = investment;
    final due = i.maturity!;
    final left = daysBetween(now, due);
    final total = daysBetween(i.openedOn, due);
    final done = daysBetween(i.openedOn, now).clamp(0, total < 0 ? 0 : total);
    final style = AppTypography.small.copyWith(color: context.colors.inkMuted);
    // De uno a mano solo se sabe desde cuándo está anotado, no cuándo se abrió.
    final since = i.isManual ? ' desde el ${Dates.day(i.openedOn, now)}' : '';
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
                Text(Dates.day(i.openedOn, now), style: style),
                Text(Dates.day(due, now), style: style),
              ],
            ),
          ),
          const SizedBox(height: AppSpace.sm),
          TodayLegend('Hoy: van $done de $total días$since.'),
        ],
        SectionNote(
          left < 0
              ? 'Venció el ${Dates.day(due, now)}. Mira en ${i.place} si se '
                    'renovó o si ya te devolvieron la plata.'
              : 'Ese día puedes renovarlo o retirar la plata en ${i.place}.',
        ),
        if (onChange != null && left <= 0)
          Padding(
            padding: AppSpace.side.copyWith(
              top: AppSpace.xs,
              bottom: AppSpace.xs,
            ),
            child: AppButton.secondary(
              label: 'Lo renové',
              onPressed: () => unawaited(renewInvestment(context, i)),
            ),
          ),
        if (onChange case final change?)
          _MaturityAction(label: 'Cambiar vencimiento', onTap: change),
      ],
    );
  }
}

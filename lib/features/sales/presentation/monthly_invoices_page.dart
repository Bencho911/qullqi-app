import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/freshness.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/format/sentences.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/business/presentation/widgets/lists.dart';
import 'package:inti/features/business/presentation/widgets/totals.dart';
import 'package:inti/features/sales/data/billing.dart';
import 'package:inti/features/sales/data/sales_repositories.dart';
import 'package:inti/features/sales/domain/sales.dart';

/// Qué hace Inti con una factura mensual, y qué no.
const monthlyInvoicesNote =
    'La registras cada mes con un toque. Inti no la emite ante la DIAN ni se '
    'la envía a tu cliente.';

/// Lo que se puede hacer con una factura mensual desde su hoja.
enum _MonthlyAction { register, toggle, delete }

/// Facturas mensuales: las que registras cada mes al mismo cliente.
class RecurringInvoicesPage extends ConsumerStatefulWidget {
  const RecurringInvoicesPage({super.key});

  @override
  ConsumerState<RecurringInvoicesPage> createState() =>
      _RecurringInvoicesPageState();
}

class _RecurringInvoicesPageState extends ConsumerState<RecurringInvoicesPage>
    with BusyAction {
  /// Las que se están registrando: su fila lo muestra.
  final Set<String> _working = {};

  void _create() => unawaited(context.push(Routes.newInvoiceTemplate));

  Future<void> _open(InvoiceTemplate t, DateTime now) async {
    final action = await showAppSheet<_MonthlyAction>(
      context,
      title: t.client,
      builder: (_) => _MonthlySheet(t, now: now),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case _MonthlyAction.register:
        await _register(t, now);
      case _MonthlyAction.toggle:
        await _toggle(t);
      case _MonthlyAction.delete:
        final billing = ref.read(billingProvider);
        late final InvoiceTemplate gone;
        await removeWithUndo(
          context,
          what: 'la factura mensual de ${t.client}',
          remove: () async => gone = await billing.removeMonthly(t),
          restore: () => billing.restoreMonthly(gone),
        );
    }
  }

  Future<void> _register(InvoiceTemplate t, DateTime now) async {
    if (!_working.add(t.id)) return;
    final billing = ref.read(billingProvider);
    final router = GoRouter.of(context);
    final due = t.monthToRegister(now);
    final month = Dates.month(due);
    // Cómo quedó se dice aunque ya no esté en esta pantalla.
    final lasting = lastingContext(context);
    String? id;
    setState(() {});
    final ok = await runBusy(
      () async => id = await billing.registerMonth(t.id, month: due),
      failed:
          'No pudimos registrar la de $month. Intenta de nuevo: no se va a '
          'repetir.',
      inTurn: true,
    );
    _working.remove(t.id);
    if (mounted) setState(() {});
    if (!ok || !lasting.mounted) return;
    showToast(
      lasting,
      id == null
          ? 'La de $month ya estaba registrada'
          : 'Registramos la de $month. Envíasela tú a ${t.client}',
      actionLabel: id == null ? null : 'Ver factura',
      onAction: id == null
          ? null
          : () => unawaited(router.push(Routes.invoice(id!))),
    );
  }

  Future<void> _toggle(InvoiceTemplate t) async {
    final billing = ref.read(billingProvider);
    final lasting = lastingContext(context);
    final ok = await runOrExplain(
      lasting,
      () => billing.setMonthlyActive(t, active: !t.active),
      failed: t.active
          ? 'No pudimos pausarla. Sigue activa.'
          : 'No pudimos reanudarla. Sigue en pausa.',
    );
    if (!ok || !lasting.mounted) return;
    showToast(
      lasting,
      t.active
          ? 'Pausamos la factura mensual de ${t.client}'
          : 'Reanudamos la factura mensual de ${t.client}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final templates = ref.watch(invoiceTemplatesProvider);
    final now = ref.watch(nowProvider);
    final month = Dates.month(now);
    final all = templates.value ?? const <InvoiceTemplate>[];
    void retry() => ref.invalidate(invoiceTemplatesProvider);

    List<InvoiceTemplate> of(bool Function(InvoiceTemplate t) test) =>
        all.where(test).toList()
          ..sort((a, b) => a.dayOfMonth.compareTo(b.dayOfMonth));
    final last = DateTime(now.year, now.month - 1);
    bool missed(InvoiceTemplate t) =>
        t.pendingThisMonth(now) && t.monthToRegister(now) == last;
    final groups = [
      ('Sin registrar de ${Dates.month(last)}', of(missed)),
      (
        'Por registrar en $month',
        of((t) => t.pendingThisMonth(now) && !missed(t)),
      ),
      ('Registradas en $month', of((t) => t.active && t.issuedThisMonth(now))),
      ('En pausa', of((t) => !t.active)),
    ].where((g) => g.$2.isNotEmpty).toList();

    return AppPage.sky(
      title: 'Facturas mensuales',
      header: switch (templates) {
        AsyncValue(:final value?) when value.isNotEmpty => _Monthly(value, now),
        AsyncValue(hasValue: false, hasError: false) => const SkySkeleton(),
        _ => const SizedBox.shrink(),
      },
      footer: all.isEmpty
          ? null
          : ActionBar(
              primary: AppButton(
                label: 'Crear factura mensual',
                icon: AppIcons.add,
                onPressed: _create,
              ),
            ),
      slivers: [
        for (final (n, (title, items)) in groups.indexed)
          SliverGroup(
            title: title,
            count: items.length,
            first: n == 0,
            builder: (i) => _MonthlyRow(
              items[i],
              now: now,
              working: _working.contains(items[i].id),
              onTap: () => _open(items[i], now),
            ),
          ),
        if (all.isNotEmpty)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.only(top: AppSpace.lg),
              child: TrustNote(monthlyInvoicesNote, icon: AppIcons.info),
            ),
          ),
      ],
      children: [
        AsyncView(
          value: templates,
          what: 'tus facturas mensuales',
          onRetry: retry,
          loading: LoadingRows(onRetry: retry),
          builder: (value) => value.isEmpty
              ? StateView(
                  title: 'Escríbela una vez',
                  message:
                      'Si le cobras lo mismo cada mes a un cliente, guárdala '
                      'aquí y regístrala con un toque. Inti no la emite ante '
                      'la DIAN ni se la envía.',
                  actionLabel: 'Crear factura mensual',
                  onAction: _create,
                )
              : const SizedBox.shrink(),
        ),
        FreshnessNotice([invoiceTemplatesProvider]),
      ],
    );
  }
}

/// Cuánto suma lo fijo de cada mes y qué falta por registrar.
class _Monthly extends StatelessWidget {
  const _Monthly(this.all, this.now);

  final List<InvoiceTemplate> all;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final active = all.where((t) => t.active).toList();
    final pending = active.where((t) => t.pendingThisMonth(now)).toList();
    final month = Dates.month(now);
    final missing = monthsToRegister(pending, now);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.lg),
      child: Figure(
        label: 'Facturas cada mes',
        value: active.fold(0, (s, t) => s + t.total),
        caption: active.isEmpty
            ? 'Todas están en pausa.'
            : pending.isEmpty
            ? active.length == 1
                  ? 'La de $month ya está registrada.'
                  : 'Las ${active.length} de $month ya están registradas.'
            : pending.length == 1
            ? 'Te falta registrar una de $missing.'
            : 'Te falta registrar ${pending.length} de $missing.',
      ),
    );
  }
}

class _MonthlyRow extends StatelessWidget {
  const _MonthlyRow(
    this.template, {
    required this.now,
    required this.working,
    required this.onTap,
  });

  final InvoiceTemplate template;
  final DateTime now;
  final bool working;
  final VoidCallback onTap;

  /// Cuándo toca la que falta o, si ya se registró, la próxima. `null` en
  /// pausa: no toca ninguna.
  String? _when() {
    if (working) return 'Registrando…';
    if (!template.active) return null;
    if (!template.pendingThisMonth(now)) {
      return 'La próxima, el ${Dates.day(template.nextIssue(now), now)}';
    }
    final day = template.dayToRegister(now);
    return switch (daysBetween(now, day)) {
      < 0 => 'Tocaba el ${Dates.dayMonth(day)}',
      0 => 'Toca hoy',
      _ => 'Toca el ${Dates.dayMonth(day)}',
    };
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = template;
    final when = _when();
    final late =
        t.pendingThisMonth(now) && daysBetween(now, t.dayToRegister(now)) < 0;
    return RowTile(
      onTap: working ? null : onTap,
      actions: !working,
      semanticLabel: Cop.spokenRow([
        t.client,
        t.concept,
        'Los ${t.dayOfMonth} de cada mes',
        ?when,
        Cop.spoken(t.total),
      ]),
      leading: LeadingText('${t.dayOfMonth}'),
      title: t.client,
      subtitle: sentences([t.concept, ?when]),
      subtitleColor: late && !working ? c.warning : null,
      value: RowAmount(t.total, muted: !t.active),
    );
  }
}

class _MonthlySheet extends StatelessWidget {
  const _MonthlySheet(this.template, {required this.now});

  final InvoiceTemplate template;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = template;
    final month = Dates.month(t.monthToRegister(now));
    void choose(_MonthlyAction a) => Navigator.of(context).pop(a);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FactList(
          children: [
            FactRow('Concepto', t.concept),
            FactRow.money(t.chargesIva ? 'Valor con IVA' : 'Valor', t.total),
            FactRow('Día del mes', '${t.dayOfMonth}'),
            FactRow('Plazo para pagarte', '${t.termDays} días'),
          ],
        ),
        Padding(
          padding: AppSpace.side.copyWith(top: AppSpace.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpace.xs,
            children: [
              if (t.pendingThisMonth(now))
                AppButton(
                  label: 'Registrar la de $month',
                  onPressed: () => choose(_MonthlyAction.register),
                ),
              AppButton.secondary(
                label: t.active ? 'Pausar' : 'Reanudar',
                icon: t.active ? AppIcons.pause : AppIcons.play,
                onPressed: () => choose(_MonthlyAction.toggle),
              ),
              AppButton.text(
                label: 'Eliminar factura mensual',
                color: c.danger,
                expand: true,
                onPressed: () => choose(_MonthlyAction.delete),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

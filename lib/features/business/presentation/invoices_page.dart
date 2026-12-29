import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/freshness.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/business/data/business_back_office.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/business/domain/business.dart';
import 'package:inti/features/business/domain/reconcile.dart';
import 'package:inti/features/business/presentation/widgets/due_landscape.dart';
import 'package:inti/features/business/presentation/widgets/lists.dart';
import 'package:inti/features/business/presentation/widgets/totals.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction_filter.dart'
    show normalizeForSearch;

/// Facturas: cuánto te deben, qué ya se venció y qué viene.
class InvoicesPage extends ConsumerStatefulWidget {
  const InvoicesPage({super.key});

  @override
  ConsumerState<InvoicesPage> createState() => _InvoicesPageState();
}

class _InvoicesPageState extends ConsumerState<InvoicesPage> {
  String _query = '';

  bool _matches(Invoice i) {
    final q = normalizeForSearch(_query);
    return q.isEmpty ||
        normalizeForSearch('${i.client} ${i.number} ${i.concept ?? ''}')
            .contains(q);
  }

  void _create() => unawaited(context.push(Routes.newInvoice));

  @override
  Widget build(BuildContext context) {
    final invoices = ref.watch(invoicesProvider);
    final now = ref.watch(nowProvider);
    final all = invoices.value ?? const <Invoice>[];
    final shown = all.where(_matches).toList();
    void retry() => ref.invalidate(invoicesProvider);

    List<Invoice> of(InvoiceStatus s) =>
        shown.where((i) => i.statusAt(now) == s).toList()
          ..sort((a, b) => a.due.compareTo(b.due));
    final groups = [
      ('Vencidas', of(InvoiceStatus.overdue)),
      ('Por vencer', of(InvoiceStatus.pending)),
      (
        'Pagadas',
        of(InvoiceStatus.paid)..sort((a, b) => b.paidOn!.compareTo(a.paidOn!)),
      ),
    ].where((g) => g.$2.isNotEmpty).toList();

    return AppPage.sky(
      title: 'Facturas',
      header: switch (invoices) {
        AsyncValue(:final value?) when value.isNotEmpty => _Owed(value, now),
        AsyncValue(hasValue: false, hasError: false) => dueSkeleton,
        _ => const SizedBox.shrink(),
      },
      footer: all.isEmpty
          ? null
          : ActionBar(
              primary: AppButton(
                label: 'Registrar factura',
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
            builder: (i) => _InvoiceRow(items[i], now: now),
          ),
      ],
      children: [
        AsyncView(
          value: invoices,
          what: 'tus facturas',
          onRetry: retry,
          loading: LoadingRows(onRetry: retry),
          builder: (value) => value.isEmpty
              ? StateView(
                  title: 'Anota lo que te deben',
                  message:
                      'Registra tus facturas y mira cuánto te deben y cuál se '
                      'vence primero. Cuando te paguen, el ingreso queda en tu '
                      'cuenta.',
                  actionLabel: 'Registrar factura',
                  onAction: _create,
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Los pagos por confirmar salen de los movimientos.
                    FreshnessNotice([invoicesProvider, transactionsProvider]),
                    const BehindNotice(scope: Scope.business),
                    const _MatchNotice(),
                    if (value.length >= searchFrom)
                      Padding(
                        padding: AppSpace.side.copyWith(top: AppSpace.md),
                        child: SearchField(
                          hint: 'Cliente, número o concepto',
                          value: _query,
                          onChanged: (q) => setState(() => _query = q),
                        ),
                      ),
                    if (shown.isEmpty)
                      _NothingFound(
                        query: _query,
                        onClear: () => setState(() => _query = ''),
                      ),
                  ],
                ),
        ),
        // Vacía también puede ser la de ayer.
        if (all.isEmpty) FreshnessNotice([invoicesProvider]),
      ],
    );
  }
}

/// Lo que te deben, y cuándo debería entrar.
class _Owed extends StatelessWidget {
  const _Owed(this.all, this.now);

  final List<Invoice> all;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final open = all.where((i) => i.paidOn == null).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Figure(
          label: 'Te deben',
          value: open.fold(0, (s, i) => s + i.total),
          caption: owedCaption(all, now),
        ),
        if (open.isEmpty)
          const SizedBox(height: AppSpace.lg)
        else
          DueLandscape(
            now: now,
            items: [
              for (final i in open)
                (name: i.client, amount: i.total, due: i.due),
            ],
          ),
      ],
    );
  }
}

/// "1 de 2 facturas ya se venció", o cuándo vence la próxima. Recibe [all], no
/// solo las que se deben: que nadie deba no es lo mismo que no tener ninguna.
String owedCaption(List<Invoice> all, DateTime now) {
  if (all.isEmpty) return 'Aún no registras facturas.';
  final open = all.where((i) => i.paidOn == null).toList();
  if (open.isEmpty) return 'Nadie te debe: tus facturas están pagadas.';
  final n = open.length;
  final late = open
      .where((i) => i.statusAt(now) == InvoiceStatus.overdue)
      .length;
  if (late == 0) {
    return nextDue(
      open.reduce((a, b) => a.due.isBefore(b.due) ? a : b).due,
      now: now,
      count: n,
      one: 'Es una factura',
      first: 'La primera',
    );
  }
  if (n == 1) return 'Es una factura y ya se venció.';
  if (late == n) return 'Las $n facturas ya se vencieron.';
  return late == 1
      ? '1 de $n facturas ya se venció.'
      : '$late de $n facturas ya se vencieron.';
}

/// Un depósito parece pagar una de estas facturas: antes de cobrar, conviene
/// confirmarlo.
class _MatchNotice extends ConsumerWidget {
  const _MatchNotice();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final matches =
        ref.watch(reconcileSuggestionsProvider).value ??
        const <ReconcileSuggestion>[];
    if (matches.isEmpty) return const SizedBox.shrink();
    final one = matches.length == 1;
    final amount = Cop.format(matches.first.deposit.amount);
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.md),
      child: InlineNotice(
        icon: AppIcons.reconcile,
        title: one
            ? '1 pago por confirmar'
            : '${matches.length} pagos por confirmar',
        message: one
            ? 'Entraron $amount y parecen de ${matches.first.invoice.client}'
            : 'Entraron depósitos que parecen de estas facturas.',
        actionLabel: one ? 'Revisar el pago' : 'Revisar los pagos',
        onAction: () => context.push(Routes.reconcile),
      ),
    );
  }
}

class _NothingFound extends StatelessWidget {
  const _NothingFound({required this.query, required this.onClear});

  final String query;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Padding(
      padding: const EdgeInsets.only(top: AppSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionNote('Ninguna factura coincide con «$query».'),
          Padding(
            padding: const EdgeInsets.only(left: AppSpace.xs),
            child: AppButton.text(label: 'Borrar búsqueda', onPressed: onClear),
          ),
        ],
      ),
    ),
  );
}

class _InvoiceRow extends StatelessWidget {
  const _InvoiceRow(this.invoice, {required this.now});

  final Invoice invoice;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final i = invoice;
    final paid = i.paidOn != null;
    final when = paid
        ? 'Pagada el ${Dates.day(i.paidOn!, now)}'
        : Dates.dueLabel(i.due, now);
    return RowTile(
      onTap: () => context.push(Routes.invoice(i.id)),
      semanticLabel: Cop.spokenRow([
        i.client,
        'Factura ${i.number}',
        when,
        Cop.spoken(i.total),
      ]),
      leading: paid
          ? const LeadingIcon(AppIcons.check)
          : DueDay(i.due, now: now),
      title: i.client,
      subtitle: '${i.number}. $when',
      subtitleColor: i.statusAt(now) == InvoiceStatus.overdue
          ? context.colors.danger
          : null,
      value: RowAmount(i.total, muted: paid),
    );
  }
}

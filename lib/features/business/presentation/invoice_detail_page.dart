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
import 'package:inti/core/share/share_service.dart';
import 'package:inti/core/theme/app_colors.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/business/data/business_back_office.dart';
import 'package:inti/features/business/data/business_ledger.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/business/domain/business.dart';
import 'package:inti/features/business/domain/reconcile.dart';
import 'package:inti/features/business/presentation/widgets/ask_account.dart';
import 'package:inti/features/business/presentation/widgets/term_meter.dart';
import 'package:inti/features/sales/data/billing.dart';
import 'package:inti/features/sales/data/sales_repositories.dart';
import 'package:inti/features/sales/domain/sales.dart';
import 'package:inti/features/sales/presentation/payment_link_sheet.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/presentation/transaction_tile.dart';

/// Una factura: cuánto es, cuándo vence y qué hacer para que te paguen.
class InvoiceDetailPage extends ConsumerWidget {
  const InvoiceDetailPage({required this.id, super.key});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final invoices = ref.watch(invoicesProvider);
    final invoice = invoices.value?.where((i) => i.id == id).firstOrNull;
    if (invoice != null) return _InvoiceView(invoice);
    void retry() => ref.invalidate(invoicesProvider);
    return AppPage.sky(
      title: 'Factura',
      header: invoices.hasValue || invoices.hasError
          ? const SizedBox.shrink()
          : termSkeleton,
      children: [
        AsyncView(
          value: invoices,
          what: 'la factura',
          onRetry: retry,
          loading: LoadingRows(onRetry: retry),
          builder: (_) => StateView(
            mood: StateMood.nothing,
            title: 'Esta factura ya no está',
            message: 'Puede que la hayas eliminado.',
            actionLabel: 'Ver facturas',
            onAction: () => context.pushReplacement(Routes.invoices),
          ),
        ),
      ],
    );
  }
}

/// El mensaje que se le manda al cliente. Amable siempre: puede que ya haya
/// pagado y no se haya visto.
String reminderText(Invoice i, DateTime now) {
  final bill = 'la ${i.forClient} por ${Cop.format(i.total)}';
  final day = Dates.day(i.due, now);
  return switch (i.statusAt(now)) {
    InvoiceStatus.overdue =>
      'Hola. Te escribo por $bill, que venció el $day. ¿Me ayudas a '
          'revisarla? Si ya la pagaste, mándame el comprobante y la doy por '
          'pagada. ¡Gracias!',
    _ =>
      'Hola. Te recuerdo $bill, que vence el $day. Si ya la pagaste, no '
          'tengas en cuenta este mensaje. ¡Gracias!',
  };
}

class _InvoiceView extends ConsumerStatefulWidget {
  const _InvoiceView(this.invoice);

  final Invoice invoice;

  @override
  ConsumerState<_InvoiceView> createState() => _InvoiceViewState();
}

class _InvoiceViewState extends ConsumerState<_InvoiceView> with BusyAction {
  Invoice get _invoice => widget.invoice;

  Future<void> _collect() async {
    final i = _invoice;
    final account = await askAccount(
      context,
      ref,
      title: '¿A qué cuenta entró la plata?',
    );
    if (account == null || !mounted) return;
    final ledger = ref.read(businessLedgerProvider);
    // Cómo quedó se dice aunque ya no esté en esta pantalla.
    final lasting = lastingContext(context);
    final ok = await runBusy(
      () => ledger.collect(i.id, accountId: account.id),
      failed: 'No pudimos registrar el pago. La factura sigue sin pagar.',
    );
    if (!ok || !lasting.mounted) return;
    showUndo(
      lasting,
      'Entraron ${Cop.format(i.total)} a ${account.shortName}',
      undo: () => ledger.undoCollect(i.id),
      undone: 'La factura ${i.number} sigue sin pagar',
      failed: 'No pudimos deshacerlo. La factura sigue pagada.',
    );
  }

  Future<void> _confirm(ReconcileSuggestion s) async {
    final ledger = ref.read(businessLedgerProvider);
    final lasting = lastingContext(context);
    final ok = await runBusy(
      () => ledger.confirm(s),
      failed: 'No pudimos confirmar el pago. La factura sigue sin pagar.',
    );
    if (!ok || !lasting.mounted) return;
    showUndo(
      lasting,
      'La factura ${s.invoice.number} quedó pagada',
      undo: () => ledger.undoConfirm(s),
      undone: 'La factura ${s.invoice.number} sigue sin pagar',
      failed: 'No pudimos deshacerlo. La factura sigue pagada.',
    );
  }

  Future<void> _dismiss(ReconcileSuggestion s) async {
    final dismissed = ref.read(dismissedReconcileProvider.notifier);
    final lasting = lastingContext(context);
    final ok = await runBusy(
      () => dismissed.add(s.id),
      failed: 'No pudimos guardar tu respuesta. Intenta de nuevo.',
    );
    if (!ok || !lasting.mounted) return;
    showUndo(
      lasting,
      'Listo, no es el de ${s.invoice.number}',
      undo: () => dismissed.remove(s.id),
      undone: 'Te lo preguntamos otra vez',
    );
  }

  Future<void> _remind(BuildContext button) => shareText(
    button,
    ref,
    reminderText(_invoice, ref.read(nowProvider)),
    subject: 'Recordatorio de tu ${_invoice.forClient}',
    copied: 'Copiamos el recordatorio para que lo pegues en un mensaje',
  );

  /// Se marcó por error, o el pago se devolvió.
  Future<void> _stillOwed() async {
    final i = _invoice;
    final ledger = ref.read(businessLedgerProvider);
    final lasting = lastingContext(context);
    late final Reopened reopened;
    final ok = await runBusy(
      () async => reopened = await ledger.stillOwed(i),
      failed: 'No pudimos cambiarla. La factura sigue pagada.',
    );
    if (!ok || !lasting.mounted) return;
    showUndo(
      lasting,
      'La factura ${i.number} vuelve a quedar pendiente',
      undo: reopened.undo,
      undone: 'La factura ${i.number} quedó pagada otra vez',
      failed: 'No pudimos deshacerlo. La factura sigue sin pagar.',
    );
  }

  Future<void> _delete() async {
    final i = _invoice;
    final billing = ref.read(billingProvider);
    final root = lastingContext(context);
    late final RemovedInvoice removed;
    context.leave();
    await removeWithUndo(
      root,
      what: 'la factura ${i.number}',
      remove: () async => removed = await billing.remove(i),
      restore: () => billing.restore(removed),
    );
  }

  /// Si salió de una cotización o de una mensual, eliminarla también las toca.
  String _whatDeletingDoes() {
    final id = _invoice.id;
    final now = ref.watch(nowProvider);
    final quotes = ref.watch(quotesProvider).value ?? const [];
    final templates = ref.watch(invoiceTemplatesProvider).value ?? const [];
    // Su mensual, como va a quedar, si la que falta es la de esta factura: la
    // de un mes que ya pasó no se vuelve a ofrecer.
    final monthly = [
      for (final t in templates.where((t) => t.lastInvoiceId == id))
        if (t.released() case final free
            when free.pendingThisMonth(now) &&
                t.issuedIn(free.monthToRegister(now)))
          free,
    ];
    final origin = quotes.any((q) => q.invoiceId == id)
        ? 'Su cotización vuelve a esperar respuesta'
        : monthly.isNotEmpty
        ? 'La de ${monthsToRegister(monthly, now)} vuelve a quedar por '
              'registrar'
        : null;
    return _invoice.paidOn == null
        ? origin ?? 'Deja de contar en lo que te deben y en tu IVA'
        : sentences(['El movimiento del pago se queda', ?origin]);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final i = _invoice;
    final now = ref.watch(nowProvider);
    final status = i.statusAt(now);
    final match =
        (ref.watch(reconcileSuggestionsProvider).value ??
                const <ReconcileSuggestion>[])
            .where((s) => s.invoice.id == i.id)
            .firstOrNull;
    // Se cargan desde ya: al tocar "Ya me pagaron" la lista abre de una.
    ref.watch(accountsProvider);

    return AppPage.sky(
      title: 'Factura ${i.number}',
      header: Padding(
        padding: const EdgeInsets.only(bottom: AppSpace.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpace.md,
          children: [
            Figure(
              label: i.client,
              value: i.total,
              caption: status == InvoiceStatus.paid
                  ? 'Pagada el ${Dates.day(i.paidOn!, now)}.'
                  : '${Dates.dueLabel(i.due, now)}.',
              captionColor: status == InvoiceStatus.overdue ? c.danger : null,
            ),
            if (status != InvoiceStatus.paid)
              TermMeter(
                from: i.issued,
                to: i.due,
                now: now,
                semanticLabel: 'Plazo para que te pague',
              ),
          ],
        ),
      ),
      footer: status == InvoiceStatus.paid
          ? null
          : match != null
          ? ActionBar(
              primary: AppButton(
                label: 'Sí, es este pago',
                loading: busy,
                loadingLabel: 'Confirmando…',
                onPressed: () => _confirm(match),
              ),
              secondary: AppButton.secondary(
                label: 'No es este pago',
                onPressed: busy ? null : () => _dismiss(match),
              ),
            )
          : ActionBar(
              primary: AppButton(
                label: 'Ya me pagaron',
                loading: busy,
                loadingLabel: 'Registrando el pago…',
                onPressed: _collect,
              ),
              secondary: Builder(
                builder: (button) => AppButton.secondary(
                  label: 'Recordarle',
                  icon: AppIcons.send,
                  onPressed: () => _remind(button),
                ),
              ),
            ),
      children: [
        FreshnessNotice([
          invoicesProvider,
          transactionsProvider,
          paymentLinksProvider,
        ]),
        if (match != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpace.md),
            child: InlineNotice(
              icon: AppIcons.reconcile,
              title: 'Parece que ya te pagó',
              message:
                  'El ${Dates.day(match.deposit.date, now)} entraron '
                  '${Cop.format(match.deposit.amount)}: '
                  '«${match.deposit.title}». ¿Es el pago de esta factura?',
            ),
          ),
        const SizedBox(height: AppSpace.sm),
        FactList(
          children: [
            if (i.concept != null) FactRow('Concepto', i.concept!),
            // El de Inti lo dice: en la factura real hay otro.
            FactRow(i.ownNumber ? 'Número' : 'Número en Inti', i.number),
            FactRow.money('Valor', i.base),
            if (i.chargesIva)
              FactRow.money('IVA del 19 %', i.iva)
            else
              const FactRow('IVA', 'No cobra'),
            // Sin pagar, las dos fechas están en los extremos del plazo.
            if (status == InvoiceStatus.paid) ...[
              FactRow('La hiciste el', Dates.day(i.issued, now)),
              FactRow('Vencía el', Dates.day(i.due, now)),
            ],
          ],
        ),
        if (status == InvoiceStatus.paid) _Payment(i, now: now),
        Section(
          title: 'Opciones',
          children: [
            RowGroup(
              children: [
                if (status != InvoiceStatus.paid)
                  _LinkRow(i, now: now)
                else
                  RowTile(
                    leading: const LeadingIcon(AppIcons.undo),
                    title: 'Todavía no me pagan',
                    subtitle: 'Vuelve a contar en lo que te deben',
                    showChevron: false,
                    onTap: busy ? null : _stillOwed,
                  ),
                RowTile(
                  leading: LeadingIcon(
                    AppIcons.delete,
                    tint: Tint(c.dangerInk, c.dangerSoft),
                  ),
                  title: 'Eliminar factura',
                  subtitle: _whatDeletingDoes(),
                  showChevron: false,
                  onTap: busy ? null : _delete,
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}

/// El movimiento con el que se pagó, para llegar a él.
class _Payment extends ConsumerWidget {
  const _Payment(this.invoice, {required this.now});

  final Invoice invoice;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final payment = (ref.watch(transactionsProvider).value ?? const [])
        .where((t) => invoicesPaidBy(t, [invoice]).isNotEmpty)
        .firstOrNull;
    if (payment == null) return const SizedBox.shrink();
    return Section(
      title: 'El pago',
      children: [
        TransactionTile(
          transaction: payment,
          accounts: ref.watch(accountsProvider).value ?? const [],
          now: now,
          onTap: () => context.push(Routes.transaction(payment.id)),
        ),
      ],
    );
  }
}

/// Su enlace de pago, o crear uno. Si ya tiene uno activo no se hace otro.
class _LinkRow extends ConsumerWidget {
  const _LinkRow(this.invoice, {required this.now});

  final Invoice invoice;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final link = (ref.watch(paymentLinksProvider).value ?? const [])
        .where(
          (l) =>
              l.invoiceId == invoice.id &&
              l.statusAt(now) == PaymentLinkStatus.active,
        )
        .firstOrNull;
    return RowTile(
      leading: const LeadingIcon(AppIcons.paymentLink),
      title: link == null ? 'Crear enlace de pago' : 'Enlace de pago activo',
      subtitle: link == null
          ? 'Con el valor de esta factura'
          : Dates.dueLabel(link.expiresAt, now),
      onTap: () => link == null
          ? unawaited(context.push(Routes.newPaymentLinkFor(invoice.id)))
          : unawaited(showPaymentLink(context, ref, link)),
    );
  }
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/freshness.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/share/share_service.dart';
import 'package:inti/core/theme/app_colors.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/business/presentation/widgets/totals.dart';
import 'package:inti/features/sales/data/billing.dart';
import 'package:inti/features/sales/data/sales_repositories.dart';
import 'package:inti/features/sales/domain/sales.dart';

/// Una cotización: qué se propuso, por cuánto y qué dijo el cliente.
class QuoteDetailPage extends ConsumerWidget {
  const QuoteDetailPage({required this.id, super.key});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final quotes = ref.watch(quotesProvider);
    final quote = quotes.value?.where((q) => q.id == id).firstOrNull;
    if (quote != null) return _QuoteView(quote);
    return AppPage.sky(
      title: 'Cotización',
      header: quotes.hasValue || quotes.hasError
          ? const SizedBox.shrink()
          : const SkySkeleton(),
      children: [
        AsyncView(
          value: quotes,
          what: 'la cotización',
          onRetry: () => ref.invalidate(quotesProvider),
          loading: const LoadingRows(),
          builder: (_) => StateView(
            mood: StateMood.nothing,
            title: 'Esta cotización ya no está',
            message: 'Puede que la hayas eliminado.',
            actionLabel: 'Ver cotizaciones',
            onAction: () => context.pushReplacement(Routes.quotes),
          ),
        ),
      ],
    );
  }
}

/// La cotización como mensaje: se entiende en WhatsApp sin abrir nada.
String quoteText(Quote q) {
  String line(QuoteLine l) {
    final each = l.quantity == 1
        ? ''
        : ', ${l.quantity} por ${Cop.format(l.unitPrice)}';
    return '${l.description}$each: ${Cop.format(l.amount)}';
  }

  final until = Dates.day(q.validUntil, q.issued);
  return [
    'Hola. Esta es la cotización ${q.number} para ${q.client}:',
    '',
    for (final l in q.lines) line(l),
    if (q.chargesIva) 'IVA del 19 %: ${Cop.format(q.iva)}',
    'Total: ${Cop.format(q.total)}',
    '',
    'Es válida hasta el $until. Si tienes dudas, escríbeme.',
  ].join('\n');
}

class _QuoteView extends ConsumerStatefulWidget {
  const _QuoteView(this.quote);

  final Quote quote;

  @override
  ConsumerState<_QuoteView> createState() => _QuoteViewState();
}

class _QuoteViewState extends ConsumerState<_QuoteView> with BusyAction {
  Quote get _quote => widget.quote;

  Future<void> _accept() async {
    final id = _quote.id;
    final billing = ref.read(billingProvider);
    final router = GoRouter.of(context);
    late final String invoiceId;
    final ok = await runBusy(
      () async => invoiceId = await billing.accept(id),
      failed:
          'No pudimos registrar la factura. Intenta de nuevo: no se va a '
          'repetir.',
    );
    if (!ok || !mounted) return;
    // Se dibuja ya aceptada antes de abrir la factura encima. Si cambia justo
    // cuando la tapan, con el teléfono acostado el lector de pantalla se queda
    // sin leerla al volver.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    final invoice = Routes.invoice(invoiceId);
    showUndo(
      context,
      'Registramos su factura',
      undo: () async {
        // La factura que se abrió deja de existir: se vuelve a la cotización.
        if (router.state.matchedLocation == invoice) router.pop();
        await billing.undoAccept(id);
      },
      undone: 'La cotización sigue esperando respuesta',
      failed: 'No pudimos deshacerlo. La factura sigue en tu lista.',
    );
    unawaited(router.push<void>(invoice));
  }

  Future<void> _setStatus(
    QuoteStatus status, {
    required String done,
    required String failed,
  }) async {
    final q = _quote;
    final repo = ref.read(quotesRepositoryProvider);
    final ok = await runBusy(
      () => repo.setStatus(q.id, status),
      failed: failed,
    );
    if (!ok || !mounted) return;
    showUndo(
      context,
      done,
      undo: () => repo.setStatus(q.id, q.status),
      undone: 'La cotización ${q.number} quedó como estaba',
    );
  }

  static const _sentDone = 'Quedó como enviada';
  static const _sentFailed = 'No pudimos guardarlo. Sigue como borrador.';

  Future<void> _markSent() =>
      _setStatus(QuoteStatus.sent, done: _sentDone, failed: _sentFailed);

  Future<void> _reject() => _setStatus(
    QuoteStatus.rejected,
    done: 'Quedó como rechazada',
    failed: 'No pudimos guardarlo. Sigue esperando respuesta.',
  );

  Future<void> _share(BuildContext button) => _quote.status == QuoteStatus.draft
      ? _shareDraft(button)
      : shareText(
          button,
          ref,
          quoteText(_quote),
          subject: 'Cotización ${_quote.number}',
          copied: 'Copiamos la cotización para que la pegues en un mensaje',
        );

  /// Al volver de compartir un borrador se ofrece marcarlo como enviado, en el
  /// mismo paso. No se marca solo: abrir las opciones para compartir no prueba
  /// que se envió.
  Future<void> _shareDraft(BuildContext button) async {
    final q = _quote;
    final repo = ref.read(quotesRepositoryProvider);
    final root = lastingContext(context);
    final box = button.findRenderObject()! as RenderBox;
    final bool shown;
    try {
      shown = await ref
          .read(shareServiceProvider)
          .text(
            quoteText(q),
            subject: 'Cotización ${q.number}',
            // En iPad las opciones salen del botón.
            origin: box.localToGlobal(Offset.zero) & box.size,
          );
    } on Object {
      if (!root.mounted) return;
      return showToast(
        root,
        'No pudimos abrir las opciones para compartir. Intenta de nuevo.',
        kind: ToastKind.failed,
      );
    }
    if (!root.mounted) return;
    showToast(
      root,
      shown
          ? '¿Ya se la enviaste a ${q.client}?'
          : 'Copiamos la cotización para que la pegues en un mensaje',
      kind: ToastKind.info,
      actionLabel: 'Ya se la envié',
      onAction: () => unawaited(
        changeAndTell(
          root,
          () => repo.setStatus(q.id, QuoteStatus.sent),
          done: _sentDone,
          undo: () => repo.setStatus(q.id, QuoteStatus.draft),
          undone: 'La cotización ${q.number} quedó como estaba',
          failed: _sentFailed,
        ),
      ),
    );
  }

  Future<void> _delete() async {
    final q = _quote;
    final repo = ref.read(quotesRepositoryProvider);
    final root = lastingContext(context);
    context.leave();
    await removeWithUndo(
      root,
      what: 'la cotización ${q.number}',
      remove: () => repo.delete(q.id),
      restore: () => repo.restore(q),
    );
  }

  Widget _shareButton({required bool primary}) => Builder(
    builder: (button) {
      void share() => unawaited(_share(button));
      return primary
          ? AppButton(
              label: 'Compartir cotización',
              icon: AppIcons.share,
              onPressed: share,
            )
          : AppButton.secondary(
              label: 'Compartir cotización',
              icon: AppIcons.share,
              onPressed: share,
            );
    },
  );

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final q = _quote;
    final now = ref.watch(nowProvider);
    final status = q.statusAt(now);
    final until = Dates.day(q.validUntil, now);
    final open = status == QuoteStatus.sent || status == QuoteStatus.expired;

    return AppPage.sky(
      title: 'Cotización ${q.number}',
      header: Padding(
        padding: const EdgeInsets.only(bottom: AppSpace.lg),
        child: Figure(
          label: q.client,
          value: q.total,
          caption: switch (status) {
            QuoteStatus.draft =>
              'Es un borrador: aún no se la envías. Vence el $until.',
            QuoteStatus.sent => 'Esperas su respuesta hasta el $until.',
            QuoteStatus.expired => 'Se venció el $until sin respuesta.',
            QuoteStatus.accepted => 'La aceptó y ya tiene su factura.',
            QuoteStatus.rejected => 'No la aceptó.',
          },
        ),
      ),
      footer: switch (status) {
        QuoteStatus.draft => ActionBar(
          primary: _shareButton(primary: true),
          secondary: AppButton.secondary(
            label: 'Ya se la envié',
            loading: busy,
            loadingLabel: 'Guardando…',
            onPressed: _markSent,
          ),
        ),
        QuoteStatus.sent || QuoteStatus.expired => ActionBar(
          primary: AppButton(
            label: 'El cliente la aceptó',
            loading: busy,
            loadingLabel: 'Registrando la factura…',
            onPressed: _accept,
          ),
          secondary: _shareButton(primary: false),
        ),
        QuoteStatus.accepted when q.invoiceId != null => ActionBar(
          primary: AppButton(
            label: 'Ver la factura',
            icon: AppIcons.invoice,
            onPressed: () => context.push(Routes.invoice(q.invoiceId!)),
          ),
        ),
        _ => null,
      },
      children: [
        FreshnessNotice([quotesProvider]),
        Section(
          title: 'Lo que le cotizas',
          first: true,
          children: [
            RowGroup(
              withLeading: false,
              children: [
                for (final l in q.lines)
                  RowTile(
                    title: l.description,
                    titleMaxLines: 3,
                    subtitle: l.quantity == 1
                        ? null
                        : '${l.quantity} por ${Cop.format(l.unitPrice)}',
                    value: RowAmount(l.amount),
                  ),
                if (q.chargesIva)
                  RowTile(title: 'IVA del 19 %', value: RowAmount(q.iva))
                else
                  const RowTile(title: 'Sin IVA'),
                FactRow('La hiciste el', Dates.day(q.issued, now)),
              ],
            ),
          ],
        ),
        Section(
          title: 'Opciones',
          children: [
            RowGroup(
              children: [
                if (open)
                  RowTile(
                    leading: const LeadingIcon(AppIcons.blocked),
                    title: 'El cliente la rechazó',
                    subtitle: 'Sale de las que esperan respuesta',
                    showChevron: false,
                    onTap: busy ? null : _reject,
                  ),
                RowTile(
                  leading: LeadingIcon(
                    AppIcons.delete,
                    tint: Tint(c.dangerInk, c.dangerSoft),
                  ),
                  title: 'Eliminar cotización',
                  subtitle: q.invoiceId == null
                      ? 'Sale de tu lista'
                      : 'Su factura se queda',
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

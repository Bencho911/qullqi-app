import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/data/one_step.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/business/domain/business.dart';
import 'package:inti/features/business/domain/terms.dart';
import 'package:inti/features/sales/data/sales_repositories.dart';
import 'package:inti/features/sales/domain/sales.dart';
import 'package:inti/features/transactions/data/ledger.dart'
    show moneyLineProvider;

/// Días que tiene el cliente para pagar la factura que sale de una cotización.
const int quoteTermDays = 15;

/// Lo que se quitó al eliminar una factura, para poder devolverlo todo.
@immutable
class RemovedInvoice {
  const RemovedInvoice(this.invoice, {this.quote, this.template});

  final Invoice invoice;

  /// De dónde salió, como estaba.
  final Quote? quote;
  final InvoiceTemplate? template;
}

/// Las facturas que no se escriben a mano: la que sale de una cotización
/// aceptada y la de cada mes.
///
/// Son dos pasos (crear la factura y anotar de dónde salió) en una sola
/// acción que se puede repetir: la solicitud lleva un id fijo, así un doble
/// toque o un reintento devuelve la misma factura en vez de crear otra.
///
/// Al eliminarla pasa al revés: su cotización vuelve a esperar respuesta, o su
/// mes vuelve a quedar por registrar. Si no, no habría cómo rehacerla.
///
/// Va en la fila de lo que mueve plata: una factura no se elimina mientras se
/// está cobrando.
class Billing {
  Billing({
    required this.invoices,
    required this.quotes,
    required this.templates,
    required this.now,
    InLine? line,
  }) : _line = line ?? InLine();

  final InvoicesRepository invoices;
  final QuotesRepository quotes;
  final InvoiceTemplatesRepository templates;
  final DateTime Function() now;
  final InLine _line;

  /// [steps], cuando le toque. Un doble toque es un solo pedido.
  Future<T> _run<T>(
    String document,
    String action,
    Future<T> Function() steps,
  ) => _line.run(steps, request: (document, action));

  Future<bool> _exists(String invoiceId) async =>
      (await currentOf(invoices.watch())).any((i) => i.id == invoiceId);

  Future<Quote> _quote(String id) async =>
      (await currentOf(quotes.watch())).firstWhere((q) => q.id == id);

  Future<void> _delete(Invoice i) => askOnce(
    () => invoices.delete(i.id),
    done: () async => !await _exists(i.id),
  );

  Future<void> _reopenQuote(String id) => askOnce(
    () => quotes.reopen(id),
    done: () async => (await _quote(id)).invoiceId == null,
  );

  /// Anota con [note] de dónde salió [invoice], que se acaba de crear. Si no se
  /// puede, la factura no se queda: la app diría que no se registró, y estaría
  /// en la lista.
  Future<String> _noted(Invoice invoice, Future<void> Function() note) async {
    try {
      await note();
    } on Object {
      if (invoice.paidOn == null) await invoices.delete(invoice.id);
      rethrow;
    }
    return invoice.id;
  }

  /// El cliente aceptó: registra la factura y devuelve su id.
  Future<String> accept(String quoteId) =>
      _run('cotizacion:$quoteId', 'aceptar', () async {
        final q = await _quote(quoteId);
        if (q.invoiceId case final id?) {
          if (await _exists(id)) return id;
          // Se eliminó desde otro lado: se registra de nuevo.
          await quotes.reopen(quoteId);
        }
        final invoice = await invoices.create(
          client: q.client,
          concept: q.concept,
          base: q.base,
          chargesIva: q.chargesIva,
          due: daysAfter(now(), quoteTermDays),
          requestId: 'cotizacion:$quoteId',
        );
        return await _noted(
          invoice,
          () => askOnce(
            () => quotes.linkInvoice(quoteId, invoice.id),
            done: () async => (await _quote(quoteId)).invoiceId == invoice.id,
          ),
        );
      });

  /// Deshace [accept]: elimina la factura y la cotización vuelve a esperar
  /// respuesta.
  Future<void> undoAccept(String quoteId) =>
      _run('cotizacion:$quoteId', 'deshacer', () async {
        final q = await _quote(quoteId);
        final invoice = (await currentOf(invoices.watch()))
            .where((i) => i.id == q.invoiceId)
            .firstOrNull;
        if (invoice != null) await _delete(invoice);
        try {
          await _reopenQuote(quoteId);
        } on Object {
          if (invoice != null) await invoices.restore(invoice);
          rethrow;
        }
      });

  /// Deja [quote] como [status]. Una que ya se aceptó tiene su factura y no
  /// cambia más.
  Future<void> setStatus(Quote quote, QuoteStatus status) =>
      _run('cotizacion:${quote.id}', status.name, () async {
        final q = await _quote(quote.id);
        if (q.status == QuoteStatus.accepted) {
          throw StateError('Esa cotización ya se aceptó');
        }
        await quotes.setStatus(q.id, status);
      });

  /// Elimina [quote]. Si tenía factura, la factura se queda. Devuelve cómo
  /// estaba, para poder devolverla igual.
  Future<Quote> removeQuote(Quote quote) =>
      _run('cotizacion:${quote.id}', 'eliminar', () async {
        final gone = await _quote(quote.id);
        await quotes.delete(quote.id);
        return gone;
      });

  /// Deshace [removeQuote].
  Future<void> restoreQuote(Quote quote) =>
      _run('cotizacion:${quote.id}', 'devolver', () => quotes.restore(quote));

  /// Registra la factura de este mes y devuelve su id, o `null` si ya estaba
  /// registrada.
  Future<String?> registerMonth(String templateId) =>
      _run('mensual:$templateId', 'registrar', () async {
        final t = (await currentOf(templates.watch()))
            .firstWhere((t) => t.id == templateId);
        final today = dateOnly(now());
        if (t.issuedThisMonth(today)) {
          final id = t.lastInvoiceId;
          if (id == null || await _exists(id)) return null;
          // Se eliminó desde otro lado: el mes sigue sin su factura.
          await templates.release(templateId);
        }
        final invoice = await invoices.create(
          client: t.client,
          concept: t.concept,
          base: t.base,
          chargesIva: t.chargesIva,
          due: daysAfter(today, t.termDays),
          requestId: 'mensual:$templateId:${today.year}-${today.month}',
        );
        return await _noted(
          invoice,
          () => templates.markIssued(templateId, invoiceId: invoice.id),
        );
      });

  /// Elimina la factura [shown] y libera de dónde salió. Queda todo o no queda
  /// nada.
  Future<RemovedInvoice> remove(Invoice shown) => _run(
    'factura:${shown.id}',
    'eliminar',
    () async {
      final (all, offers, monthly) = await (
        currentOf(invoices.watch()),
        currentOf(quotes.watch()),
        currentOf(templates.watch()),
      ).wait;
      // Como está ahora y no como se veía: mientras tanto pudo pagarse.
      final invoice = all.firstWhere((i) => i.id == shown.id);
      final quote = offers.where((q) => q.invoiceId == invoice.id).firstOrNull;
      final template = monthly
          .where((t) => t.lastInvoiceId == invoice.id)
          .firstOrNull;
      await _delete(invoice);
      try {
        if (quote != null) await _reopenQuote(quote.id);
        if (template != null) await templates.release(template.id);
      } on Object {
        await invoices.restore(invoice);
        rethrow;
      }
      return RemovedInvoice(invoice, quote: quote, template: template);
    },
  );

  /// Deshace [remove]: vuelve la factura, y con ella su cotización aceptada o
  /// su mes registrado.
  Future<void> restore(RemovedInvoice removed) =>
      _run('factura:${removed.invoice.id}', 'devolver', () async {
        final RemovedInvoice(:invoice, :quote, :template) = removed;
        await invoices.restore(invoice);
        try {
          if (quote != null) await quotes.linkInvoice(quote.id, invoice.id);
          if (template != null) {
            await templates.markIssued(
              template.id,
              invoiceId: invoice.id,
              on: template.lastIssued,
            );
          }
        } on Object {
          await invoices.delete(invoice.id);
          rethrow;
        }
      });
}

final billingProvider = Provider<Billing>(
  (ref) => Billing(
    invoices: ref.watch(invoicesRepositoryProvider),
    quotes: ref.watch(quotesRepositoryProvider),
    templates: ref.watch(invoiceTemplatesRepositoryProvider),
    now: ref.watch(clockProvider),
    line: ref.watch(moneyLineProvider),
  ),
);

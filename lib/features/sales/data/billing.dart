import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/data/one_step.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/business/domain/business.dart';
import 'package:inti/features/business/domain/terms.dart';
import 'package:inti/features/sales/data/sales_repositories.dart';
import 'package:inti/features/sales/domain/sales.dart';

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
class Billing {
  Billing({
    required this.invoices,
    required this.quotes,
    required this.templates,
    required this.now,
  });

  final InvoicesRepository invoices;
  final QuotesRepository quotes;
  final InvoiceTemplatesRepository templates;
  final DateTime Function() now;
  final _once = OneAtATime();

  Future<bool> _exists(String invoiceId) async =>
      (await currentOf(invoices.watch())).any((i) => i.id == invoiceId);

  /// El cliente aceptó: registra la factura y devuelve su id.
  Future<String> accept(String quoteId) =>
      _once.run('cotizacion:$quoteId', 'aceptar', () async {
        final q = (await currentOf(quotes.watch()))
            .firstWhere((q) => q.id == quoteId);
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
        await quotes.linkInvoice(quoteId, invoice.id);
        return invoice.id;
      });

  /// Deshace [accept]: elimina la factura y la cotización vuelve a esperar
  /// respuesta.
  Future<void> undoAccept(String quoteId) =>
      _once.run('cotizacion:$quoteId', 'deshacer', () async {
        final q = (await currentOf(quotes.watch()))
            .firstWhere((q) => q.id == quoteId);
        if (q.invoiceId case final id?) await invoices.delete(id);
        await quotes.reopen(quoteId);
      });

  /// Registra la factura de este mes y devuelve su id, o `null` si ya estaba
  /// registrada.
  Future<String?> registerMonth(String templateId) =>
      _once.run('mensual:$templateId', 'registrar', () async {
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
        await templates.markIssued(templateId, invoiceId: invoice.id);
        return invoice.id;
      });

  /// Elimina [invoice] y libera de dónde salió. Queda todo o no queda nada.
  Future<RemovedInvoice> remove(Invoice invoice) =>
      _once.run('factura:${invoice.id}', 'eliminar', () async {
        final quote = (await currentOf(quotes.watch()))
            .where((q) => q.invoiceId == invoice.id)
            .firstOrNull;
        final template = (await currentOf(templates.watch()))
            .where((t) => t.lastInvoiceId == invoice.id)
            .firstOrNull;
        await invoices.delete(invoice.id);
        try {
          if (quote != null) await quotes.reopen(quote.id);
          if (template != null) await templates.release(template.id);
        } on Object {
          await invoices.restore(invoice);
          rethrow;
        }
        return RemovedInvoice(invoice, quote: quote, template: template);
      });

  /// Deshace [remove]: vuelve la factura, y con ella su cotización aceptada o
  /// su mes registrado.
  Future<void> restore(RemovedInvoice removed) =>
      _once.run('factura:${removed.invoice.id}', 'devolver', () async {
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
  ),
);

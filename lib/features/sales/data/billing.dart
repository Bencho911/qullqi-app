import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/data/one_step.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/business/domain/terms.dart';
import 'package:inti/features/sales/data/sales_repositories.dart';

/// Días que tiene el cliente para pagar la factura que sale de una cotización.
const int quoteTermDays = 15;

/// Las facturas que no se escriben a mano: la que sale de una cotización
/// aceptada y la de cada mes.
///
/// Son dos pasos (crear la factura y anotar de dónde salió) en una sola
/// acción que se puede repetir: la solicitud lleva un id fijo, así un doble
/// toque o un reintento devuelve la misma factura en vez de crear otra.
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

  /// El cliente aceptó: registra la factura y devuelve su id.
  Future<String> accept(String quoteId) =>
      _once.run('cotizacion:$quoteId', 'aceptar', () async {
        final q = (await currentOf(quotes.watch()))
            .firstWhere((q) => q.id == quoteId);
        if (q.invoiceId case final id?) return id;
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
        if (t.issuedThisMonth(today)) return null;
        final invoice = await invoices.create(
          client: t.client,
          concept: t.concept,
          base: t.base,
          chargesIva: t.chargesIva,
          due: daysAfter(today, t.termDays),
          requestId: 'mensual:$templateId:${today.year}-${today.month}',
        );
        await templates.markIssued(templateId);
        return invoice.id;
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

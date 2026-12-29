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
/// aceptada y la de cada mes. Un doble toque o un reintento devuelve la misma
/// en vez de crear otra.
///
/// Al eliminarla pasa al revés: su cotización vuelve a esperar respuesta, o su
/// mes vuelve a quedar por registrar. Si no, no habría cómo rehacerla.
abstract interface class Billing {
  /// El cliente aceptó: registra la factura y devuelve su id.
  Future<String> accept(String quoteId);

  /// Deshace [accept]: elimina la factura y la cotización vuelve a esperar
  /// respuesta.
  Future<void> undoAccept(String quoteId);

  /// Deja [quote] como [status] y devuelve cómo quedó: una que ya se aceptó
  /// tiene su factura y no cambia más.
  Future<QuoteStatus> setStatus(Quote quote, QuoteStatus status);

  /// Elimina [quote]. Si tenía factura, la factura se queda. Devuelve cómo
  /// estaba, para poder devolverla igual.
  Future<Quote> removeQuote(Quote quote);

  /// Deshace [removeQuote]. Si mientras no estaba se eliminó su factura, vuelve
  /// esperando respuesta.
  Future<void> restoreQuote(Quote quote);

  /// Registra la factura de [month] (si no se dice, la que toca) y devuelve su
  /// id, o `null` si ya estaba registrada.
  Future<String?> registerMonth(String templateId, {DateTime? month});

  /// Pausa [monthly] o la reanuda.
  Future<void> setMonthlyActive(
    InvoiceTemplate monthly, {
    required bool active,
  });

  /// Elimina [monthly]. Sus facturas se quedan. Devuelve cómo estaba, para
  /// poder devolverla igual.
  Future<InvoiceTemplate> removeMonthly(InvoiceTemplate monthly);

  /// Deshace [removeMonthly]. Si mientras no estaba se eliminó su última
  /// factura, ese mes vuelve por registrar.
  Future<void> restoreMonthly(InvoiceTemplate monthly);

  /// Elimina la factura [shown] y libera de dónde salió. Queda todo o no queda
  /// nada.
  Future<RemovedInvoice> remove(Invoice shown);

  /// Deshace [remove]: vuelve la factura, y con ella su cotización aceptada o
  /// su mes registrado.
  Future<void> restore(RemovedInvoice removed);
}

/// Sin servidor son dos pasos (crear la factura y anotar de dónde salió), y la
/// solicitud lleva un id fijo para no repetirla.
///
/// Va en la fila de lo que mueve plata: una factura no se elimina mientras se
/// está cobrando. Y antes de dar un paso por fallido se mira si quedó: deshacer
/// lo que sí se guardó borraría la factura de un mes que ya dice que la tiene.
class LocalBilling implements Billing {
  LocalBilling({
    required this.invoices,
    required this.quotes,
    required this.templates,
    required this.now,
    InLine? line,
  }) : _line = line ?? InLine();

  final LocalInvoices invoices;
  final LocalQuotes quotes;
  final LocalInvoiceTemplates templates;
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

  Future<InvoiceTemplate> _monthly(String id) async =>
      (await currentOf(templates.watch())).firstWhere((t) => t.id == id);

  Future<void> _delete(Invoice i) => askOnce(
    () => invoices.delete(i.id),
    done: () async => !await _exists(i.id),
  );

  Future<void> _bringBack(Invoice i) =>
      askOnce(() => invoices.restore(i), done: () => _exists(i.id));

  Future<void> _reopenQuote(String id) => askOnce(
    () => quotes.reopen(id),
    done: () async => (await _quote(id)).invoiceId == null,
  );

  Future<void> _linkQuote(String id, String invoiceId) => askOnce(
    () => quotes.linkInvoice(id, invoiceId),
    done: () async => (await _quote(id)).invoiceId == invoiceId,
  );

  Future<void> _markIssued(String id, String invoiceId, {DateTime? on}) =>
      askOnce(
        () => templates.markIssued(id, invoiceId: invoiceId, on: on),
        done: () async => (await _monthly(id)).lastInvoiceId == invoiceId,
      );

  /// El mes de [t] vuelve a quedar por registrar.
  Future<void> _release(InvoiceTemplate t) => askOnce(
    () => templates.release(t.id),
    done: () async => (await _monthly(t.id)).lastInvoiceId != t.lastInvoiceId,
  );

  /// Crea la factura de la solicitud [requestId]. Si falla se pide una vez más:
  /// si solo se perdió la respuesta, devuelve la misma y no crea otra.
  Future<Invoice> _create({
    required String requestId,
    required String client,
    required String concept,
    required int base,
    required bool chargesIva,
    required DateTime due,
  }) async {
    Future<Invoice> ask() => invoices.create(
      client: client,
      concept: concept,
      base: base,
      chargesIva: chargesIva,
      due: due,
      requestId: requestId,
    );
    try {
      return await ask();
    } on Object {
      return await ask();
    }
  }

  /// Anota con [note] de dónde salió [invoice], que se acaba de crear. Si no se
  /// puede, la factura no se queda: la app diría que no se registró, y estaría
  /// en la lista.
  Future<String> _noted(Invoice invoice, Future<void> Function() note) async {
    try {
      await note();
    } on Object {
      if (invoice.paidOn == null) await _delete(invoice);
      rethrow;
    }
    return invoice.id;
  }

  @override
  Future<String> accept(String quoteId) =>
      _run('cotizacion:$quoteId', 'aceptar', () async {
        final q = await _quote(quoteId);
        if (q.invoiceId case final id?) {
          if (await _exists(id)) return id;
          // Se eliminó desde otro lado: se registra de nuevo.
          await _reopenQuote(quoteId);
        }
        final invoice = await _create(
          client: q.client,
          concept: q.concept,
          base: q.base,
          chargesIva: q.chargesIva,
          due: daysAfter(now(), quoteTermDays),
          requestId: 'cotizacion:$quoteId',
        );
        return await _noted(invoice, () => _linkQuote(quoteId, invoice.id));
      });

  @override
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
          if (invoice != null) await _bringBack(invoice);
          rethrow;
        }
      });

  @override
  Future<QuoteStatus> setStatus(Quote quote, QuoteStatus status) =>
      _run('cotizacion:${quote.id}', status.name, () async {
        final q = await _quote(quote.id);
        if (q.status == QuoteStatus.accepted) return q.status;
        await askOnce(
          () => quotes.setStatus(q.id, status),
          done: () async => (await _quote(q.id)).status == status,
        );
        return status;
      });

  @override
  Future<Quote> removeQuote(Quote quote) =>
      _run('cotizacion:${quote.id}', 'eliminar', () async {
        final gone = await _quote(quote.id);
        await askOnce(
          () => quotes.delete(quote.id),
          done: () async =>
              !(await currentOf(quotes.watch())).any((q) => q.id == quote.id),
        );
        return gone;
      });

  @override
  Future<void> restoreQuote(Quote quote) =>
      _run('cotizacion:${quote.id}', 'devolver', () async {
        await askOnce(
          () => quotes.restore(quote),
          done: () async =>
              (await currentOf(quotes.watch())).any((q) => q.id == quote.id),
        );
        if (quote.invoiceId case final id? when !await _exists(id)) {
          await _reopenQuote(quote.id);
        }
      });

  @override
  Future<String?> registerMonth(String templateId, {DateTime? month}) =>
      _run('mensual:$templateId', 'registrar $month', () async {
        final t = await _monthly(templateId);
        final today = dateOnly(now());
        final due = month ?? t.monthToRegister(today);
        if (t.issuedIn(due)) {
          final id = t.lastInvoiceId;
          if (id == null || await _exists(id)) return null;
          // Se eliminó desde otro lado: el mes sigue sin su factura.
          await _release(t);
        }
        final invoice = await _create(
          client: t.client,
          concept: t.concept,
          base: t.base,
          chargesIva: t.chargesIva,
          due: daysAfter(today, t.termDays),
          requestId: 'mensual:$templateId:${due.year}-${due.month}',
        );
        // La del mes pasado queda en su mes: la de este sigue por registrar.
        final late = due.isBefore(DateTime(today.year, today.month));
        final on = late ? DateTime(due.year, due.month + 1, 0) : null;
        return await _noted(
          invoice,
          () => _markIssued(templateId, invoice.id, on: on),
        );
      });

  @override
  Future<void> setMonthlyActive(
    InvoiceTemplate monthly, {
    required bool active,
  }) => _run(
    'mensual:${monthly.id}',
    active ? 'reanudar' : 'pausar',
    () => askOnce(
      () => templates.setActive(monthly.id, active: active),
      done: () async => (await _monthly(monthly.id)).active == active,
    ),
  );

  @override
  Future<InvoiceTemplate> removeMonthly(InvoiceTemplate monthly) =>
      _run('mensual:${monthly.id}', 'eliminar', () async {
        final gone = await _monthly(monthly.id);
        await askOnce(
          () => templates.delete(monthly.id),
          done: () async =>
              !(await currentOf(templates.watch()))
                  .any((t) => t.id == monthly.id),
        );
        return gone;
      });

  @override
  Future<void> restoreMonthly(InvoiceTemplate monthly) =>
      _run('mensual:${monthly.id}', 'devolver', () async {
        await askOnce(
          () => templates.restore(monthly),
          done: () async =>
              (await currentOf(templates.watch()))
                  .any((t) => t.id == monthly.id),
        );
        if (monthly.lastInvoiceId case final id? when !await _exists(id)) {
          await _release(monthly);
        }
      });

  @override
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
        if (template != null) await _release(template);
      } on Object {
        await _bringBack(invoice);
        rethrow;
      }
      return RemovedInvoice(invoice, quote: quote, template: template);
    },
  );

  @override
  Future<void> restore(RemovedInvoice removed) =>
      _run('factura:${removed.invoice.id}', 'devolver', () async {
        final RemovedInvoice(:invoice, :quote, :template) = removed;
        await _bringBack(invoice);
        try {
          if (quote != null) await _linkQuote(quote.id, invoice.id);
          if (template != null) {
            await _markIssued(template.id, invoice.id, on: template.lastIssued);
          }
        } on Object {
          await _delete(invoice);
          rethrow;
        }
      });
}

final billingProvider = Provider<Billing>(
  (ref) => LocalBilling(
    invoices: ref.watch(invoicesRepositoryProvider) as LocalInvoices,
    quotes: ref.watch(quotesRepositoryProvider) as LocalQuotes,
    templates:
        ref.watch(invoiceTemplatesRepositoryProvider) as LocalInvoiceTemplates,
    now: ref.watch(clockProvider),
    line: ref.watch(moneyLineProvider),
  ),
);

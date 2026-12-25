import 'package:flutter_test/flutter_test.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/business/data/one_step.dart';
import 'package:inti/features/business/domain/business.dart';
import 'package:inti/features/sales/data/billing.dart';
import 'package:inti/features/sales/data/sales_repositories.dart';
import 'package:inti/features/sales/domain/sales.dart';

DateTime _now() => DateTime(2026, 10, 24, 14, 45);
const _latency = Duration(milliseconds: 4);

/// Falla las primeras [failures] veces que se guarda de dónde salió la
/// factura, cuando ya está creada.
class _FlakyQuotes extends MockQuotesRepository {
  _FlakyQuotes(this.failures) : super(now: _now, latency: _latency);

  int failures;

  @override
  Future<void> linkInvoice(String id, String invoiceId) async {
    if (failures-- > 0) throw Exception('sin red');
    await super.linkInvoice(id, invoiceId);
  }
}

class _FlakyTemplates extends MockInvoiceTemplatesRepository {
  _FlakyTemplates(this.failures) : super(now: _now, latency: _latency);

  int failures;

  @override
  Future<void> markIssued(String id) async {
    if (failures-- > 0) throw Exception('sin red');
    await super.markIssued(id);
  }
}

class _World {
  _World({int quotes = 0, int templates = 0})
    : quotes = _FlakyQuotes(quotes),
      templates = _FlakyTemplates(templates);

  final invoices = MockInvoicesRepository(now: _now, latency: _latency);
  final _FlakyQuotes quotes;
  final _FlakyTemplates templates;

  late final billing = Billing(
    invoices: invoices,
    quotes: quotes,
    templates: templates,
    now: _now,
  );

  Future<List<Invoice>> of(String client) async => [
    for (final i in await currentOf(invoices.watch()))
      if (i.client == client) i,
  ];

  Future<Quote> quote(String id) async =>
      (await currentOf(quotes.watch())).firstWhere((q) => q.id == id);

  /// Una factura mensual a la que ya le tocaba en octubre.
  Future<String> monthly() async {
    final t = await templates.create(
      client: 'Cliente Mensual',
      concept: 'Hosting',
      base: 500000,
      chargesIva: false,
      dayOfMonth: 10,
      termDays: 30,
    );
    return t.id;
  }
}

void main() {
  group('Aceptar una cotización', () {
    test('registra la factura con lo que se cotizó', () async {
      final w = _World();
      final id = await w.billing.accept('q-3');
      final invoice = (await currentOf(w.invoices.watch()))
          .firstWhere((i) => i.id == id);
      expect(invoice.client, 'Estudio Alameda S.A.S.');
      expect(invoice.concept, 'Diseño de marca y Manual de uso');
      expect(invoice.base, 2400000);
      expect(invoice.due, DateTime(2026, 11, 8));
      final quote = await w.quote('q-3');
      expect(quote.status, QuoteStatus.accepted);
      expect(quote.invoiceId, id);
    });

    test('un doble toque registra una sola factura', () async {
      final w = _World();
      final before = (await w.of('Estudio Alameda S.A.S.')).length;
      final ids = await Future.wait([
        w.billing.accept('q-3'),
        w.billing.accept('q-3'),
      ]);
      expect(ids.toSet(), hasLength(1));
      expect(await w.billing.accept('q-3'), ids.first);
      expect(await w.of('Estudio Alameda S.A.S.'), hasLength(before + 1));
    });

    test('si falla a la mitad, el reintento usa la misma factura', () async {
      final w = _World(quotes: 1);
      final before = (await w.of('Estudio Alameda S.A.S.')).length;
      await expectLater(w.billing.accept('q-3'), throwsException);
      final id = await w.billing.accept('q-3');
      expect(await w.of('Estudio Alameda S.A.S.'), hasLength(before + 1));
      expect((await w.quote('q-3')).invoiceId, id);
    });

    test('deshacer quita la factura y vuelve a esperar respuesta', () async {
      final w = _World();
      final before = (await w.of('Estudio Alameda S.A.S.')).length;
      await w.billing.accept('q-3');
      await w.billing.undoAccept('q-3');
      expect(await w.of('Estudio Alameda S.A.S.'), hasLength(before));
      final quote = await w.quote('q-3');
      expect(quote.status, QuoteStatus.sent);
      expect(quote.invoiceId, isNull);
      // Y si al final sí la acepta, se registra de nuevo.
      await w.billing.accept('q-3');
      expect(await w.of('Estudio Alameda S.A.S.'), hasLength(before + 1));
    });

    test('una aceptada no vuelve a cambiar de estado ni de factura', () async {
      final w = _World();
      final id = await w.billing.accept('q-3');
      await w.quotes.setStatus('q-3', QuoteStatus.rejected);
      await w.quotes.linkInvoice('q-3', 'otra');
      final quote = await w.quote('q-3');
      expect(quote.status, QuoteStatus.accepted);
      expect(quote.invoiceId, id);
    });
  });

  group('Registrar la factura del mes', () {
    test('un doble toque registra una sola', () async {
      final w = _World();
      final id = await w.monthly();
      await Future.wait([
        w.billing.registerMonth(id),
        w.billing.registerMonth(id),
      ]);
      final invoice = (await w.of('Cliente Mensual')).single;
      expect(invoice.concept, 'Hosting');
      expect(invoice.due, DateTime(2026, 11, 23));
    });

    test('la de este mes ya registrada no se repite', () async {
      final w = _World();
      final id = await w.monthly();
      expect(await w.billing.registerMonth(id), isNotNull);
      expect(await w.billing.registerMonth(id), isNull);
      expect(await w.of('Cliente Mensual'), hasLength(1));
    });

    test('si falla a la mitad, el reintento no crea otra', () async {
      final w = _World(templates: 1);
      final id = await w.monthly();
      await expectLater(w.billing.registerMonth(id), throwsException);
      expect(await w.billing.registerMonth(id), isNotNull);
      expect(await w.of('Cliente Mensual'), hasLength(1));
    });
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/data/one_step.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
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
  Future<void> markIssued(String id, {String? invoiceId, DateTime? on}) async {
    if (failures-- > 0) throw Exception('sin red');
    await super.markIssued(id, invoiceId: invoiceId, on: on);
  }

  @override
  Future<void> release(String id) async {
    if (failures-- > 0) throw Exception('sin red');
    await super.release(id);
  }
}

/// Un servidor que guarda todo, pero pierde la respuesta del envío [lost].
class _Lossy {
  _Lossy(this.lost);

  final int lost;
  int sent = 0;

  Future<T> reply<T>(Future<T> Function() save) async {
    final saved = await save();
    if (sent++ == lost) throw Exception('se perdió la respuesta');
    return saved;
  }
}

class _LossyInvoices extends MockInvoicesRepository {
  _LossyInvoices(this.net) : super(now: _now, latency: Duration.zero);

  final _Lossy net;

  @override
  Future<Invoice> create({
    required String client,
    required int base,
    required bool chargesIva,
    required DateTime due,
    String? concept,
    String? number,
    DateTime? issued,
    String? requestId,
  }) => net.reply(
    () => super.create(
      client: client,
      base: base,
      chargesIva: chargesIva,
      due: due,
      concept: concept,
      number: number,
      issued: issued,
      requestId: requestId,
    ),
  );

  @override
  Future<void> delete(String id) => net.reply(() => super.delete(id));

  @override
  Future<void> restore(Invoice invoice) =>
      net.reply(() => super.restore(invoice));
}

class _LossyQuotes extends MockQuotesRepository {
  _LossyQuotes(this.net) : super(now: _now, latency: Duration.zero);

  final _Lossy net;

  @override
  Future<void> linkInvoice(String id, String invoiceId) =>
      net.reply(() => super.linkInvoice(id, invoiceId));

  @override
  Future<void> reopen(String id) => net.reply(() => super.reopen(id));

  @override
  Future<void> setStatus(String id, QuoteStatus status) =>
      net.reply(() => super.setStatus(id, status));

  @override
  Future<void> delete(String id) => net.reply(() => super.delete(id));

  @override
  Future<void> restore(Quote quote) => net.reply(() => super.restore(quote));
}

class _LossyTemplates extends MockInvoiceTemplatesRepository {
  _LossyTemplates(this.net) : super(now: _now, latency: Duration.zero);

  final _Lossy net;

  @override
  Future<void> markIssued(String id, {String? invoiceId, DateTime? on}) =>
      net.reply(() => super.markIssued(id, invoiceId: invoiceId, on: on));

  @override
  Future<void> release(String id) => net.reply(() => super.release(id));

  @override
  Future<void> setActive(String id, {required bool active}) =>
      net.reply(() => super.setActive(id, active: active));

  @override
  Future<void> delete(String id) => net.reply(() => super.delete(id));

  @override
  Future<void> restore(InvoiceTemplate template) =>
      net.reply(() => super.restore(template));
}

class _World {
  _World({int quotes = 0, int templates = 0})
    : quotes = _FlakyQuotes(quotes),
      templates = _FlakyTemplates(templates);

  final invoices = MockInvoicesRepository(now: _now, latency: _latency);
  final _FlakyQuotes quotes;
  final _FlakyTemplates templates;

  late final billing = LocalBilling(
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

  Future<InvoiceTemplate> template(String id) async =>
      (await currentOf(templates.watch())).firstWhere((t) => t.id == id);

  Future<Invoice> invoice(String id) async =>
      (await currentOf(invoices.watch())).firstWhere((i) => i.id == id);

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

    test('la del mes pasado queda en su mes, y la de este sigue', () async {
      final w = _World();
      final id = await w.monthly();
      final september = DateTime(2026, 9);
      final late = await w.billing.registerMonth(id, month: september);
      expect((await w.template(id)).lastIssued, DateTime(2026, 9, 30));
      expect((await w.template(id)).pendingThisMonth(_now()), isTrue);
      // Repetir la misma no registra la que sigue.
      expect(await w.billing.registerMonth(id, month: september), isNull);
      expect(await w.billing.registerMonth(id), isNot(anyOf(isNull, late)));
      expect(await w.of('Cliente Mensual'), hasLength(2));
    });

    test('si falla a la mitad, el reintento no crea otra', () async {
      final w = _World(templates: 1);
      final id = await w.monthly();
      await expectLater(w.billing.registerMonth(id), throwsException);
      expect(await w.billing.registerMonth(id), isNotNull);
      expect(await w.of('Cliente Mensual'), hasLength(1));
    });
  });

  group('Eliminar una factura libera de dónde salió', () {
    test('la mensual vuelve a estar pendiente y se puede rehacer', () async {
      final w = _World();
      final id = await w.monthly();
      final first = await w.invoice((await w.billing.registerMonth(id))!);
      await w.billing.remove(first);
      expect((await w.template(id)).pendingThisMonth(_now()), isTrue);
      final again = await w.billing.registerMonth(id);
      expect(again, isNotNull);
      expect(again, isNot(first.id));
      expect(await w.of('Cliente Mensual'), hasLength(1));
    });

    test('deshacerlo devuelve la factura y deja el mes registrado', () async {
      final w = _World();
      final id = await w.monthly();
      final invoice = await w.invoice((await w.billing.registerMonth(id))!);
      final removed = await w.billing.remove(invoice);
      await w.billing.restore(removed);
      final template = await w.template(id);
      expect(template.lastIssued, DateTime(2026, 10, 24));
      expect(template.lastInvoiceId, invoice.id);
      expect(await w.billing.registerMonth(id), isNull);
      expect(await w.of('Cliente Mensual'), hasLength(1));
    });

    test('la mensual sigue recordando la del mes anterior', () async {
      final w = _World();
      final id = await w.monthly();
      final september = DateTime(2026, 9, 10);
      await w.templates.markIssued(id, invoiceId: 'f-30', on: september);
      final invoice = await w.invoice((await w.billing.registerMonth(id))!);

      final removed = await w.billing.remove(invoice);
      final before = await w.template(id);
      expect(before.lastIssued, september);
      expect(before.lastInvoiceId, 'f-30');
      expect(before.pendingThisMonth(_now()), isTrue);

      // Se devuelve y se vuelve a eliminar: siempre queda igual.
      await w.billing.restore(removed);
      expect((await w.template(id)).lastInvoiceId, invoice.id);
      await w.billing.remove(invoice);
      expect((await w.template(id)).lastIssued, september);
    });

    test('la cotización deja de decir que tiene factura', () async {
      final w = _World();
      final invoice = await w.invoice(await w.billing.accept('q-3'));
      final removed = await w.billing.remove(invoice);
      expect((await w.quote('q-3')).status, QuoteStatus.sent);
      expect((await w.quote('q-3')).invoiceId, isNull);

      await w.billing.restore(removed);
      expect((await w.quote('q-3')).status, QuoteStatus.accepted);
      expect((await w.quote('q-3')).invoiceId, invoice.id);
      expect((await w.invoice(invoice.id)).total, invoice.total);
    });

    test('una escrita a mano no toca nada más', () async {
      final w = _World();
      final before = await w.template('tpl-studio');
      await w.billing.remove(await w.invoice('f-42'));
      expect((await w.template('tpl-studio')).lastIssued, before.lastIssued);
      expect((await w.quote('q-3')).status, QuoteStatus.sent);
    });

    test('si no se puede liberar, la factura se queda', () async {
      final w = _World();
      final id = await w.monthly();
      final invoice = await w.invoice((await w.billing.registerMonth(id))!);
      w.templates.failures = 1;
      await expectLater(w.billing.remove(invoice), throwsException);
      expect(await w.of('Cliente Mensual'), hasLength(1));
      expect((await w.template(id)).pendingThisMonth(_now()), isFalse);
    });

    test('eliminar la mensual y, mientras no está, su factura', () async {
      final w = _World();
      final id = await w.monthly();
      final invoice = await w.invoice((await w.billing.registerMonth(id))!);
      final gone = await w.billing.removeMonthly(await w.template(id));
      await w.billing.remove(invoice);
      await w.billing.restoreMonthly(gone);
      // Si dijera que octubre ya se registró, no habría cómo rehacerla.
      expect((await w.template(id)).pendingThisMonth(_now()), isTrue);
      expect(await w.billing.registerMonth(id), isNotNull);
      expect(await w.of('Cliente Mensual'), hasLength(1));
    });

    test('lo mismo con una cotización', () async {
      final w = _World();
      final invoice = await w.invoice(await w.billing.accept('q-3'));
      final gone = await w.billing.removeQuote(await w.quote('q-3'));
      await w.billing.remove(invoice);
      await w.billing.restoreQuote(gone);
      expect((await w.quote('q-3')).status, QuoteStatus.sent);
      expect((await w.quote('q-3')).invoiceId, isNull);
    });

    test('si se eliminó desde otro lado, también se puede rehacer', () async {
      final w = _World();
      final quoted = await w.billing.accept('q-3');
      await w.invoices.delete(quoted);
      final again = await w.billing.accept('q-3');
      expect(again, isNot(quoted));
      expect((await w.quote('q-3')).invoiceId, again);
      expect((await w.invoice(again)).base, 2400000);

      final id = await w.monthly();
      await w.invoices.delete((await w.billing.registerMonth(id))!);
      expect(await w.billing.registerMonth(id), isNotNull);
      expect(await w.of('Cliente Mensual'), hasLength(1));
    });
  });

  // Si se da por fallido un paso que sí se guardó, lo que sigue es deshacerlo a
  // medias: la factura se borraba y el mes seguía diciendo que la tenía.
  group('Si se pierde la respuesta de cualquier paso, queda hecho', () {
    /// Repite [act] perdiendo una respuesta distinta cada vez, hasta que ya no
    /// haya más que perder.
    void losing(
      String name,
      Future<void> Function(
        Billing billing,
        Future<List<Invoice>> Function() invoices,
        Future<Quote?> Function() quote,
        Future<InvoiceTemplate?> Function() monthly,
      )
      act,
    ) => test(name, () async {
      for (var lost = 0; ; lost++) {
        final net = _Lossy(lost);
        final invoices = _LossyInvoices(net);
        final quotes = _LossyQuotes(net);
        final templates = _LossyTemplates(net);
        final made = await templates.create(
          client: 'Cliente Mensual',
          concept: 'Hosting',
          base: 500000,
          chargesIva: false,
          dayOfMonth: 10,
          termDays: 30,
        );
        await act(
          LocalBilling(
            invoices: invoices,
            quotes: quotes,
            templates: templates,
            now: _now,
          ),
          () => currentOf(invoices.watch()),
          () async =>
              (await currentOf(quotes.watch()))
                  .where((q) => q.id == 'q-3')
                  .firstOrNull,
          () async =>
              (await currentOf(templates.watch()))
                  .where((t) => t.id == made.id)
                  .firstOrNull,
        );
        if (net.sent <= lost) return expect(lost, greaterThan(0));
      }
    });

    losing('la factura del mes', (billing, invoices, quote, monthly) async {
      final id = await billing.registerMonth((await monthly())!.id);
      expect((await monthly())!.lastInvoiceId, id);
      expect((await invoices()).where((i) => i.id == id), hasLength(1));
      expect(
        (await invoices()).where((i) => i.client == 'Cliente Mensual'),
        hasLength(1),
      );
      // Eliminarla y deshacerlo.
      final invoice = (await invoices()).firstWhere((i) => i.id == id);
      final gone = await billing.remove(invoice);
      expect((await monthly())!.pendingThisMonth(_now()), isTrue);
      await billing.restore(gone);
      expect((await monthly())!.lastInvoiceId, id);
      expect((await invoices()).where((i) => i.id == id), hasLength(1));
    });

    losing('la de una cotización', (billing, invoices, quote, monthly) async {
      final id = await billing.accept('q-3');
      expect((await quote())!.invoiceId, id);
      expect((await invoices()).where((i) => i.id == id), hasLength(1));
      await billing.undoAccept('q-3');
      expect((await quote())!.status, QuoteStatus.sent);
      expect((await invoices()).where((i) => i.id == id), isEmpty);
      final again = await billing.accept('q-3');
      final gone = await billing.remove(
        (await invoices()).firstWhere((i) => i.id == again),
      );
      await billing.restore(gone);
      expect((await quote())!.invoiceId, again);
    });

    losing('lo que se decide de una cotización', (
      billing,
      invoices,
      quote,
      monthly,
    ) async {
      final q = (await quote())!;
      expect(
        await billing.setStatus(q, QuoteStatus.rejected),
        QuoteStatus.rejected,
      );
      expect((await quote())!.status, QuoteStatus.rejected);
      final gone = await billing.removeQuote(q);
      expect(await quote(), isNull);
      await billing.restoreQuote(gone);
      expect((await quote())!.status, QuoteStatus.rejected);
    });

    losing('lo que se decide de una mensual', (
      billing,
      invoices,
      quote,
      monthly,
    ) async {
      final t = (await monthly())!;
      await billing.setMonthlyActive(t, active: false);
      expect((await monthly())!.active, isFalse);
      final gone = await billing.removeMonthly(t);
      expect(await monthly(), isNull);
      await billing.restoreMonthly(gone);
      // Vuelve como estaba y no como se veía.
      expect((await monthly())!.active, isFalse);
    });
  });

  test('rechazar la que se está aceptando no la cambia', () async {
    final w = _World();
    final seen = await w.quote('q-3');
    final accepted = w.billing.accept('q-3');
    expect(
      await w.billing.setStatus(seen, QuoteStatus.rejected),
      QuoteStatus.accepted,
    );
    expect((await w.quote('q-3')).invoiceId, await accepted);
  });
}

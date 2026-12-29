import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/data/latency.dart';
import 'package:inti/core/data/memory_list.dart';
import 'package:inti/features/business/domain/business.dart';

/// Facturas del negocio. Se cobran con `BusinessLedger` y se eliminan con
/// `Billing`.
abstract interface class InvoicesRepository {
  Stream<List<Invoice>> watch();

  /// Registra una factura.
  ///
  /// [number] es el de la factura real; sin él, Inti le pone uno. [issued] es
  /// el día en que se hizo; sin él, hoy.
  ///
  /// Con [requestId], repetir la misma solicitud devuelve la factura que ya se
  /// creó en vez de otra igual. Si esa se eliminó, crea una nueva.
  Future<Invoice> create({
    required String client,
    required int base,
    required bool chargesIva,
    required DateTime due,
    String? concept,
    String? number,
    DateTime? issued,
    String? requestId,
  });
}

/// Lo que además necesitan las versiones locales: los pasos sueltos.
///
/// Un servidor no los ofrece: que una factura esté pagada sale de su pago, y
/// eliminarla cambia en el mismo pedido la cotización o el mes de donde salió.
abstract interface class LocalInvoices implements InvoicesRepository {
  /// La deja pagada (hoy, o el día [on]). Si ya lo estaba, no cambia nada.
  Future<void> markPaid(String id, {DateTime? on});

  /// Vuelve a dejarla sin pagar.
  Future<void> reopen(String id);

  Future<void> delete(String id);

  /// Devuelve una factura eliminada. Si ya está, no cambia nada.
  Future<void> restore(Invoice invoice);
}

final invoicesRepositoryProvider = Provider<InvoicesRepository>((ref) {
  final repo = MockInvoicesRepository(
    now: ref.watch(clockProvider),
    latency: ref.watch(mockLatencyProvider),
    demo: ref.watch(demoDataProvider),
  );
  ref.onDispose(repo.dispose);
  return repo;
});

final invoicesProvider = StreamProvider<List<Invoice>>(
  (ref) => ref.watch(invoicesRepositoryProvider).watch(),
);

class MockInvoicesRepository implements LocalInvoices {
  MockInvoicesRepository({
    required this.now,
    required this.latency,
    bool demo = true,
  }) : _store = MemoryList(
         initial: demo ? _seed(now()) : const [],
         latency: latency,
       );

  final DateTime Function() now;
  final Duration latency;
  final MemoryList<Invoice> _store;

  /// Factura que salió de cada solicitud con id.
  final _byRequest = <String, String>{};

  /// Consecutivo del último id. No se repite aunque la factura se elimine: un
  /// "Deshacer" devolvería una por otra.
  int _lastId = 42;

  /// El número que sigue en la cuenta de Inti, saltando los que ya puso la
  /// persona.
  String _nextNumber() {
    var next =
        _store.items
            .where((i) => !i.ownNumber)
            .map((i) => int.tryParse(i.number.replaceAll(RegExp(r'\D'), '')))
            .whereType<int>()
            .fold(0, math.max) +
        1;
    String shown() => 'F-${next.toString().padLeft(4, '0')}';
    while (invoiceNumbered(shown(), _store.items) != null) {
      next++;
    }
    return shown();
  }

  @override
  Stream<List<Invoice>> watch() => _store.watch();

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
  }) async {
    await _store.roundTrip();
    final made = _byRequest[requestId];
    final same = _store.items.where((i) => i.id == made).firstOrNull;
    if (same != null) return same;
    final own = number?.trim() ?? '';
    final invoice = Invoice(
      id: 'f-${++_lastId}',
      client: client.trim(),
      number: own.isEmpty ? _nextNumber() : own,
      ownNumber: own.isNotEmpty,
      concept: (concept?.trim().isEmpty ?? true) ? null : concept!.trim(),
      base: base,
      chargesIva: chargesIva,
      issued: dateOnly(issued ?? now()),
      due: dateOnly(due),
      registeredOn: now(),
    );
    if (requestId != null) _byRequest[requestId] = invoice.id;
    _store.prepend(invoice);
    return invoice;
  }

  @override
  Future<void> markPaid(String id, {DateTime? on}) async {
    await _store.roundTrip();
    _store.update(
      (i) => i.id == id && i.paidOn == null,
      (i) => i.paid(on ?? now()),
    );
  }

  @override
  Future<void> reopen(String id) async {
    await _store.roundTrip();
    _store.update((i) => i.id == id, (i) => i.reopened());
  }

  @override
  Future<void> delete(String id) async {
    await _store.roundTrip();
    _store.removeWhere((i) => i.id == id);
  }

  @override
  Future<void> restore(Invoice invoice) async {
    await _store.roundTrip();
    if (_store.items.any((i) => i.id == invoice.id)) return;
    _store.prepend(invoice);
  }

  void dispose() => _store.dispose();

  static List<Invoice> _seed(DateTime now) {
    final today = dateOnly(now);
    DateTime d(int days) => today.add(Duration(days: days));
    return [
      Invoice(
        id: 'f-42',
        client: 'Estudio Alameda S.A.S.',
        number: 'F-0042',
        concept: 'Asesoría de marca de octubre',
        base: 1500000,
        chargesIva: true,
        issued: d(-6),
        due: d(4),
      ),
      Invoice(
        id: 'f-41',
        client: 'Café Origen S.A.S.',
        number: 'F-0041',
        concept: 'Fotografía de producto',
        base: 900000,
        chargesIva: true,
        issued: d(-21),
        due: d(-4),
      ),
      Invoice(
        id: 'f-40',
        client: 'Studio Norte',
        number: 'F-0040',
        concept: 'Rediseño del sitio web',
        base: 2000000,
        chargesIva: true,
        issued: d(-34),
        due: d(-19),
        paidOn: d(-20),
      ),
    ];
  }
}

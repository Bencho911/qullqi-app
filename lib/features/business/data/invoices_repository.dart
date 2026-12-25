import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/data/latency.dart';
import 'package:inti/core/data/memory_list.dart';
import 'package:inti/features/business/domain/business.dart';

/// Facturas del negocio.
abstract interface class InvoicesRepository {
  Stream<List<Invoice>> watch();

  /// Registra una factura. Con [requestId], repetir la misma solicitud
  /// devuelve la factura que ya se creó en vez de otra igual.
  Future<Invoice> create({
    required String client,
    required int base,
    required bool chargesIva,
    required DateTime due,
    String? concept,
    String? requestId,
  });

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
  );
  ref.onDispose(repo.dispose);
  return repo;
});

final invoicesProvider = StreamProvider<List<Invoice>>(
  (ref) => ref.watch(invoicesRepositoryProvider).watch(),
);

class MockInvoicesRepository implements InvoicesRepository {
  MockInvoicesRepository({required this.now, required this.latency})
    : _store = MemoryList(initial: _seed(now()), latency: latency);

  final DateTime Function() now;
  final Duration latency;
  final MemoryList<Invoice> _store;

  /// Factura que salió de cada solicitud con id.
  final _byRequest = <String, String>{};

  @override
  Stream<List<Invoice>> watch() => _store.watch();

  @override
  Future<Invoice> create({
    required String client,
    required int base,
    required bool chargesIva,
    required DateTime due,
    String? concept,
    String? requestId,
  }) async {
    await _store.roundTrip();
    final made = _byRequest[requestId];
    final same = _store.items.where((i) => i.id == made).firstOrNull;
    if (same != null) return same;
    final next =
        _store.items
            .map((i) => int.tryParse(i.number.replaceAll(RegExp(r'\D'), '')))
            .whereType<int>()
            .fold(0, (m, n) => n > m ? n : m) +
        1;
    final invoice = Invoice(
      id: 'f-$next',
      client: client.trim(),
      number: 'F-${next.toString().padLeft(4, '0')}',
      concept: (concept?.trim().isEmpty ?? true) ? null : concept!.trim(),
      base: base,
      chargesIva: chargesIva,
      issued: dateOnly(now()),
      due: dateOnly(due),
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

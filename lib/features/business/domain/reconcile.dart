import 'package:flutter/foundation.dart' show immutable;

import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/business/domain/business.dart';
import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:inti/features/transactions/domain/transaction_filter.dart'
    show normalizeForSearch;

const _collected = 'pago-factura-';

/// Id del ingreso que se anota al decir "ya me pagaron". Sale de la factura:
/// repetirlo no lo duplica, y con él se llega de una al otro.
String invoicePaymentId(String invoiceId) => '$_collected$invoiceId';

const _noted = 'Factura ';

/// La nota con la que un depósito dice qué factura pagó. Con ella se llega de
/// la factura a su pago y el mismo depósito no se usa dos veces.
String paymentNote(Invoice i) => '$_noted${i.number}';

/// Lo que sigue es parte del mismo número: "Factura FE-12" no está en
/// "Factura FE-123" ni en "Factura FE-12-3".
final _goesOn = RegExp(r'^[-/.]?[\p{L}\d]', unicode: true);

bool _mentions(String note, String mark) {
  for (var at = note.indexOf(mark); at >= 0; at = note.indexOf(mark, at + 1)) {
    if (!_goesOn.hasMatch(note.substring(at + mark.length))) return true;
  }
  return false;
}

/// Las facturas de [invoices] que pagó [t].
///
/// Solo cuenta la plata que entró: la nota de un gasto puede nombrar la factura
/// de un proveedor, con un número igual.
List<Invoice> invoicesPaidBy(Transaction t, Iterable<Invoice> invoices) {
  if (t.kind != TransactionKind.income) return const [];
  final note = t.note ?? '';
  // Lo barato primero: casi ningún movimiento nombra una factura.
  final noted = note.contains(_noted);
  if (!noted && !t.id.startsWith(_collected)) return const [];
  return [
    for (final i in invoices)
      if (t.id == invoicePaymentId(i.id) ||
          noted && _mentions(note, paymentNote(i)))
        i,
  ];
}

/// Qué tan segura es la coincidencia.
enum MatchConfidence {
  /// El depósito es justo el valor de la factura.
  exact,

  /// Se parece: el cliente aparece en el depósito y el valor casi coincide.
  likely,
}

/// Un depósito que parece pagar una factura abierta.
@immutable
class ReconcileSuggestion {
  const ReconcileSuggestion({
    required this.invoice,
    required this.deposit,
    required this.confidence,
  });

  final Invoice invoice;
  final Transaction deposit;
  final MatchConfidence confidence;

  String get id => '${invoice.id}:${deposit.id}';

  /// Cuánto entró de más frente a la factura; negativo si entró de menos.
  int get difference => deposit.amount - invoice.total;

  /// Si el banco nombra al cliente en el depósito.
  bool get namesClient => _names(deposit, invoice.client);
}

/// Diferencia máxima, como fracción del valor, para llamar "parecido".
const double _likelyTolerance = 0.05;

/// Palabras que no sirven para reconocer a un cliente.
const _noise = {'s.a.s.', 'sas', 'ltda', 'sa', 'de', 'la', 'el', 'los'};

/// Primera palabra con la que se reconoce a un cliente: de "Café Origen
/// S.A.S.", "cafe".
String _clientKey(String client) {
  for (final w in normalizeForSearch(client).split(RegExp(r'\s+'))) {
    if (w.length >= 4 && !_noise.contains(w)) return w;
  }
  return '';
}

bool _names(Transaction deposit, String client) {
  final key = _clientKey(client);
  return key.isNotEmpty && normalizeForSearch(deposit.title).contains(key);
}

/// Cruza facturas sin pagar con depósitos del negocio que llegaron después de
/// registrarlas. Un depósito se usa una sola vez y gana el de mismo valor.
List<ReconcileSuggestion> suggestMatches({
  required List<Invoice> invoices,
  required List<Transaction> transactions,
  required DateTime now,
  Set<String> dismissed = const {},
}) {
  final paid = invoices.where((i) => i.paidOn != null).toList();
  final deposits = transactions
      .where(
        (t) =>
            t.kind == TransactionKind.income &&
            t.ownership == Ownership.business &&
            !t.needsReview &&
            // Ya pagó otra: con dos facturas iguales, no vale para ambas.
            invoicesPaidBy(t, paid).isEmpty,
      )
      .toList();
  final open = invoices.where((i) => i.paidOn == null).toList()
    ..sort((a, b) => a.issued.compareTo(b.issued));
  final used = <String>{};
  final out = <ReconcileSuggestion>[];
  for (final i in open) {
    Transaction? exact;
    Transaction? likely;
    for (final d in deposits) {
      if (used.contains(d.id)) continue;
      if (dismissed.contains('${i.id}:${d.id}')) continue;
      if (dateOnly(d.date).isBefore(dateOnly(i.issued))) continue;
      if (daysBetween(d.date, now) < 0) continue;
      if (d.amount == i.total) {
        exact ??= d;
      } else if ((d.amount - i.total).abs() <= i.total * _likelyTolerance &&
          _names(d, i.client)) {
        likely ??= d;
      }
    }
    final pick = exact ?? likely;
    if (pick == null) continue;
    used.add(pick.id);
    out.add(
      ReconcileSuggestion(
        invoice: i,
        deposit: pick,
        confidence: exact != null
            ? MatchConfidence.exact
            : MatchConfidence.likely,
      ),
    );
  }
  return out;
}

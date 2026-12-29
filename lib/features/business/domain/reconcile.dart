import 'package:flutter/foundation.dart' show immutable;

import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/sentences.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/business/domain/business.dart';
import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:inti/features/transactions/domain/transaction_filter.dart'
    show normalizeForSearch;

const _collected = 'pago-factura-';

/// Id del ingreso que se anota al decir "ya me pagaron". Sale de la factura:
/// repetirlo no lo duplica, y con él se llega de una al otro.
String invoicePaymentId(String invoiceId) => '$_collected$invoiceId';

/// Si ese ingreso se anotó con "ya me pagaron": se corrige desde su factura.
bool isInvoicePayment(String id) => id.startsWith(_collected);

const _noted = 'Factura ';

/// La nota con la que un depósito dice qué factura pagó. Con ella se llega de
/// la factura a su pago y el mismo depósito no se usa dos veces.
String paymentNote(Invoice i) => '$_noted${i.number}';

/// Lo que sigue es parte del mismo número: "Factura FE-12" no está en
/// "Factura FE-123" ni en "Factura FE-12-3".
const _sameNumber = r'[-/.]?[\p{L}\d]';
final _goesOn = RegExp('^$_sameNumber', unicode: true);

bool _mentions(String note, String mark) {
  for (var at = note.indexOf(mark); at >= 0; at = note.indexOf(mark, at + 1)) {
    if (!_goesOn.hasMatch(note.substring(at + mark.length))) return true;
  }
  return false;
}

/// [note] con la factura que se pagó. Si ya la nombraba (era el pago de otra
/// con el mismo número, que se eliminó), queda igual.
String withPaymentNote(String? note, Invoice i) {
  final mark = paymentNote(i);
  return note != null && _mentions(note, mark)
      ? note
      : sentences([?note, mark]);
}

/// [note] sin lo que dice que pagó [i]: ese depósito era de otra cosa.
String withoutPaymentNote(String note, Invoice i) {
  final left = note
      .replaceAll(
        RegExp(
          '${RegExp.escape(paymentNote(i))}(?!$_sameNumber)[.]?\\s*',
          unicode: true,
        ),
        '',
      )
      .trim();
  // El punto que las separaba. De varias frases, el último sí es de la persona.
  final alone = left.indexOf('.') == left.length - 1;
  return left != note.trim() && left.isNotEmpty && alone
      ? left.substring(0, left.length - 1)
      : left;
}

/// Lo que se guarda al escribir [written] en un depósito que decía [note] y
/// pagó [paid]: conserva la frase que lo une con cada factura. Sin ella, la
/// factura se quedaría sin su pago.
String noteKeeping(
  String written, {
  required String note,
  required Iterable<Invoice> paid,
}) => sentences([
  paid.fold(written, withoutPaymentNote),
  for (final i in paid)
    if (withoutPaymentNote(note, i) != note) paymentNote(i),
]);

/// Las facturas de [invoices] que pagó [t]: la que dice su
/// [Transaction.invoiceId] o, sin él, las que nombra su nota.
///
/// Solo cuenta la plata que entró: la nota de un gasto puede nombrar la factura
/// de un proveedor, con un número igual.
List<Invoice> invoicesPaidBy(Transaction t, Iterable<Invoice> invoices) {
  if (t.kind != TransactionKind.income) return const [];
  if (t.invoiceId case final id?) {
    return [
      for (final i in invoices)
        if (i.id == id) i,
    ];
  }
  final note = t.note ?? '';
  // Lo barato primero: casi ningún movimiento nombra una factura.
  final noted = note.contains(_noted);
  if (!noted && !isInvoicePayment(t.id)) return const [];
  return [
    for (final i in invoices)
      if (t.id == invoicePaymentId(i.id) ||
          noted && _mentions(note, paymentNote(i)))
        i,
  ];
}

/// Las que nombra la nota de [t] porque las pagó: esa frase la puso Inti. Con
/// [Transaction.invoiceId] no hace falta, y todo lo que dice es de la persona.
List<Invoice> invoicesNotedIn(Transaction t, Iterable<Invoice> invoices) =>
    t.invoiceId == null ? invoicesPaidBy(t, invoices) : const [];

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

/// Se parece, pero no trae el mismo valor (ver [_fit]).
const int _similar = 3;

/// Qué tan bien calza un depósito con una factura. Si trae el mismo valor: 0 si
/// su nota ya dice que es esa, 1 si nombra al cliente y 2 si no. Si se parece,
/// [_similar]. `null` si no calza.
int? _fit(Transaction deposit, Invoice i) {
  final gap = (deposit.amount - i.total).abs();
  if (gap == 0) {
    if (invoicesPaidBy(deposit, [i]).isNotEmpty) return 0;
    return _names(deposit, i.client) ? 1 : 2;
  }
  final similar = gap <= i.total * _likelyTolerance;
  return similar && _names(deposit, i.client) ? _similar : null;
}

/// Un depósito que calza con una factura: qué tan bien, y el puesto de ella
/// entre las que se deben, de la más vieja a la más nueva.
typedef _Candidate = ({int fit, int order, ReconcileSuggestion match});

/// De lo más seguro a lo menos (ver [suggestMatches]).
int _bestFirst(_Candidate a, _Candidate b) {
  final byFit = a.fit.compareTo(b.fit);
  if (byFit != 0) return byFit;
  final byGap = a.match.difference.abs().compareTo(b.match.difference.abs());
  if (byGap != 0) return byGap;
  final byInvoice = a.order.compareTo(b.order);
  if (byInvoice != 0) return byInvoice;
  return a.match.deposit.date.compareTo(b.match.deposit.date);
}

/// Cruza facturas sin pagar con depósitos del negocio que llegaron desde el día
/// en que se hicieron. Cada depósito se propone para una sola factura.
///
/// Se reparten de lo más seguro a lo menos: primero lo que cuadra exacto y
/// después lo que se parece, de la menor diferencia a la mayor. Así una factura
/// vieja no se queda con el pago justo de otra. Si dos cuadran igual, el primer
/// depósito es de la primera factura.
List<ReconcileSuggestion> suggestMatches({
  required List<Invoice> invoices,
  required List<Transaction> transactions,
  required DateTime now,
  Set<String> dismissed = const {},
}) {
  final paid = invoices.where((i) => i.paidOn != null).toList();
  final open = invoices.where((i) => i.paidOn == null).toList()
    ..sort((a, b) => a.issued.compareTo(b.issued));
  // Un "ya me pagaron" que se está guardando: el ingreso ya se anotó y la
  // factura todavía se debe. No es una pista, es lo que se acaba de decir.
  final saving = {for (final i in open) invoicePaymentId(i.id)};
  final deposits = transactions
      .where(
        (t) =>
            t.isIncome &&
            t.ownership == Ownership.business &&
            !saving.contains(t.id) &&
            // Ya pagó otra: con dos facturas iguales, no vale para ambas.
            invoicesPaidBy(t, paid).isEmpty,
      )
      .toList();
  final candidates = <_Candidate>[
    for (final (order, i) in open.indexed)
      for (final d in deposits)
        if (_fit(d, i) case final fit?
            when !dismissed.contains('${i.id}:${d.id}') &&
                !dateOnly(d.date).isBefore(dateOnly(i.issued)) &&
                daysBetween(d.date, now) >= 0)
          (
            fit: fit,
            order: order,
            match: ReconcileSuggestion(
              invoice: i,
              deposit: d,
              confidence: fit < _similar
                  ? MatchConfidence.exact
                  : MatchConfidence.likely,
            ),
          ),
  ]..sort(_bestFirst);

  final found = <int, ReconcileSuggestion>{};
  final used = <String>{};
  for (final c in candidates) {
    if (found.containsKey(c.order) || !used.add(c.match.deposit.id)) continue;
    found[c.order] = c.match;
  }
  return [for (final order in found.keys.toList()..sort()) found[order]!];
}

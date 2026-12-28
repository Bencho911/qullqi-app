import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable;

import 'package:inti/core/clock/clock.dart';
import 'package:inti/features/business/domain/business.dart' show ivaOf;

// ---------------------------------------------------------------------------
// Cotizaciones
// ---------------------------------------------------------------------------

enum QuoteStatus {
  /// Aún no se le manda al cliente.
  draft('Borrador'),

  /// Esperando respuesta.
  sent('Enviada'),
  accepted('Aceptada'),
  rejected('Rechazada'),

  /// Se pasó la fecha sin respuesta.
  expired('Vencida');

  QuoteStatus(this.label);

  /// En una palabra, para la copia de tus datos. Las pantallas lo dicen con su
  /// fecha.
  final String label;
}

/// Un producto o servicio de una cotización.
@immutable
class QuoteLine {
  const QuoteLine({
    required this.description,
    required this.amount,
    this.quantity = 1,
  });

  final String description;

  /// Valor de todas las unidades, antes de IVA.
  final int amount;
  final int quantity;

  /// Valor de cada una.
  int get unitPrice => amount ~/ quantity;
}

/// Propuesta de precio a un cliente.
@immutable
class Quote {
  const Quote({
    required this.id,
    required this.client,
    required this.number,
    required this.lines,
    required this.chargesIva,
    required this.issued,
    required this.validUntil,
    required this.status,
    this.invoiceId,
  });

  final String id;
  final String client;

  /// "C-0003".
  final String number;
  final List<QuoteLine> lines;
  final bool chargesIva;
  final DateTime issued;
  final DateTime validUntil;
  final QuoteStatus status;

  /// Factura en que se convirtió, si la aceptó.
  final String? invoiceId;

  int get base => lines.fold(0, (s, l) => s + l.amount);
  int get iva => chargesIva ? ivaOf(base) : 0;
  int get total => base + iva;

  /// Qué se cotizó, en una frase: "Diseño de marca y Manual de uso".
  String get concept {
    final names = [for (final l in lines) l.description];
    return names.length < 2
        ? names.join()
        : '${names.take(names.length - 1).join(', ')} y ${names.last}';
  }

  /// Una cotización enviada que pasó su fecha queda vencida.
  QuoteStatus statusAt(DateTime now) =>
      status == QuoteStatus.sent && daysBetween(now, validUntil) < 0
      ? QuoteStatus.expired
      : status;

  /// La misma, otra vez esperando respuesta y sin factura.
  Quote reopened() => Quote(
    id: id,
    client: client,
    number: number,
    lines: lines,
    chargesIva: chargesIva,
    issued: issued,
    validUntil: validUntil,
    status: QuoteStatus.sent,
  );

  Quote copyWith({QuoteStatus? status, String? invoiceId}) => Quote(
    id: id,
    client: client,
    number: number,
    lines: lines,
    chargesIva: chargesIva,
    issued: issued,
    validUntil: validUntil,
    status: status ?? this.status,
    invoiceId: invoiceId ?? this.invoiceId,
  );
}

// ---------------------------------------------------------------------------
// Facturas mensuales
// ---------------------------------------------------------------------------

/// Factura que se registra todos los meses al mismo cliente. Inti no la
/// registra sola ni la envía: la guarda para hacerlo con un toque.
@immutable
class InvoiceTemplate {
  const InvoiceTemplate({
    required this.id,
    required this.client,
    required this.concept,
    required this.base,
    required this.chargesIva,
    required this.dayOfMonth,
    required this.termDays,
    this.active = true,
    this.lastIssued,
    this.lastInvoiceId,
    this.before,
  });

  final String id;
  final String client;
  final String concept;
  final int base;
  final bool chargesIva;

  /// Día del mes en que toca registrarla (1 a 28).
  final int dayOfMonth;

  /// Días que tiene el cliente para pagar.
  final int termDays;
  final bool active;

  /// Última vez que se registró, y la factura que quedó (si se sabe).
  final DateTime? lastIssued;
  final String? lastInvoiceId;

  /// La vez anterior a esa: si la última se elimina, vuelve a ser la última.
  final ({DateTime on, String? invoiceId})? before;

  int get iva => chargesIva ? ivaOf(base) : 0;
  int get total => base + iva;

  bool issuedThisMonth(DateTime now) =>
      lastIssued != null &&
      lastIssued!.year == now.year &&
      lastIssued!.month == now.month;

  /// Si la de este mes está activa y aún no se registra.
  bool pendingThisMonth(DateTime now) => active && !issuedThisMonth(now);

  /// Si ya llegó el día y la de este mes sigue sin registrar.
  bool isDueAt(DateTime now) =>
      pendingThisMonth(now) && daysBetween(now, dayThisMonth(now)) <= 0;

  /// El día en que toca registrar la de este mes.
  DateTime dayThisMonth(DateTime now) => _dayIn(DateTime(now.year, now.month));

  /// La próxima fecha: este mes si aún no pasa y no se registró, y si no, el
  /// mes siguiente.
  DateTime nextIssue(DateTime now) {
    final thisMonth = dayThisMonth(now);
    return !issuedThisMonth(now) && !thisMonth.isBefore(dateOnly(now))
        ? thisMonth
        : _dayIn(DateTime(now.year, now.month + 1));
  }

  /// Un día que el mes no tiene cae en el último.
  DateTime _dayIn(DateTime month) {
    final last = DateTime(month.year, month.month + 1, 0).day;
    return DateTime(month.year, month.month, math.min(dayOfMonth, last));
  }

  InvoiceTemplate copyWith({bool? active}) => _with(
    active: active ?? this.active,
    lastIssued: lastIssued,
    lastInvoiceId: lastInvoiceId,
    before: before,
  );

  /// La misma, ya registrada el día [on].
  InvoiceTemplate issued(DateTime on, {String? invoiceId}) => _with(
    active: active,
    lastIssued: on,
    lastInvoiceId: invoiceId,
    before: switch (lastIssued) {
      final last? => (on: last, invoiceId: lastInvoiceId),
      null => null,
    },
  );

  /// La misma, con su mes otra vez por registrar: como estaba antes de
  /// registrarlo.
  InvoiceTemplate released() => _with(
    active: active,
    lastIssued: before?.on,
    lastInvoiceId: before?.invoiceId,
  );

  InvoiceTemplate _with({
    required bool active,
    DateTime? lastIssued,
    String? lastInvoiceId,
    ({DateTime on, String? invoiceId})? before,
  }) => InvoiceTemplate(
    id: id,
    client: client,
    concept: concept,
    base: base,
    chargesIva: chargesIva,
    dayOfMonth: dayOfMonth,
    termDays: termDays,
    active: active,
    lastIssued: lastIssued,
    lastInvoiceId: lastInvoiceId,
    before: before,
  );
}

// ---------------------------------------------------------------------------
// Enlaces de pago
// ---------------------------------------------------------------------------

enum PaymentLinkStatus {
  active('Activo'),
  paid('Pagado'),

  /// Se pasó la fecha sin que lo pagaran.
  expired('Vencido'),

  /// Lo desactivaste.
  cancelled('Desactivado');

  PaymentLinkStatus(this.label);

  /// En una palabra, también para la copia de tus datos.
  final String label;
}

/// Lo que un enlace todavía no hace. Está en un solo sitio para cambiarlo
/// cuando exista el aliado que procesa los pagos.
const paymentLinksNotYet = 'Los enlaces todavía no reciben pagos';
const paymentLinksMeanwhile =
    'Puedes crearlos y compartirlos, pero falta conectar a quien procesa los '
    'pagos. Mientras tanto, tu cliente te paga como siempre.';

/// Enlace para que un cliente pague un valor.
@immutable
class PaymentLink {
  const PaymentLink({
    required this.id,
    required this.concept,
    required this.amount,
    required this.createdAt,
    required this.expiresAt,
    required this.status,
    required this.url,
    this.client,
    this.invoiceId,
  });

  final String id;
  final String concept;
  final int amount;
  final DateTime createdAt;
  final DateTime expiresAt;
  final PaymentLinkStatus status;
  final String url;
  final String? client;

  /// Factura que cobra, si es de una.
  final String? invoiceId;

  /// Un enlace activo que pasó su fecha queda vencido.
  PaymentLinkStatus statusAt(DateTime now) =>
      status == PaymentLinkStatus.active && daysBetween(now, expiresAt) < 0
      ? PaymentLinkStatus.expired
      : status;

  PaymentLink copyWith({PaymentLinkStatus? status}) => PaymentLink(
    id: id,
    concept: concept,
    amount: amount,
    createdAt: createdAt,
    expiresAt: expiresAt,
    status: status ?? this.status,
    url: url,
    client: client,
    invoiceId: invoiceId,
  );
}

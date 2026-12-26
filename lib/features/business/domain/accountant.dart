import 'package:flutter/foundation.dart' show immutable;

import 'package:inti/core/format/dates.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/business/domain/bill.dart';
import 'package:inti/features/business/domain/business.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

enum InviteStatus {
  /// Aún no la acepta.
  pending('Invitación pendiente'),

  /// Puede ver el negocio.
  active('Con acceso'),

  /// Le quitaste el acceso.
  revoked('Sin acceso');

  InviteStatus(this.label);

  /// En una frase corta, para la copia de tus datos.
  final String label;
}

/// Alguien a quien le diste acceso de solo lectura a tu negocio.
@immutable
class AccountantInvite {
  const AccountantInvite({
    required this.id,
    required this.email,
    required this.createdAt,
    required this.status,
  });

  final String id;
  final String email;
  final DateTime createdAt;
  final InviteStatus status;

  AccountantInvite copyWith({InviteStatus? status}) => AccountantInvite(
    id: id,
    email: email,
    createdAt: createdAt,
    status: status ?? this.status,
  );
}

/// Periodos que se pueden exportar.
enum ExportPeriod {
  thisMonth('Este mes'),
  lastMonth('Mes pasado'),
  thisYear('Este año');

  ExportPeriod(this.label);

  final String label;

  /// Primer día del periodo.
  DateTime start(DateTime now) => switch (this) {
    ExportPeriod.thisMonth => DateTime(now.year, now.month),
    ExportPeriod.lastMonth => DateTime(now.year, now.month - 1),
    ExportPeriod.thisYear => DateTime(now.year),
  };

  bool contains(DateTime d, DateTime now) {
    final from = start(now);
    return d.year == from.year &&
        (this == ExportPeriod.thisYear || d.month == from.month);
  }

  /// "octubre de 2026", "2026".
  String nameAt(DateTime now) {
    final from = start(now);
    return this == ExportPeriod.thisYear
        ? '${from.year}'
        : '${Dates.month(from)} de ${from.year}';
  }

  /// "inti-movimientos-octubre-2026.csv".
  String fileName(DateTime now) =>
      'inti-movimientos-${nameAt(now).replaceAll(' de ', '-')}.csv';
}

/// Columnas del archivo para el contador.
final String accountantCsvHeader = const [
  'Tipo',
  'Fecha',
  'Descripción',
  'Cliente o proveedor',
  'Categoría',
  'Valor antes de IVA',
  'IVA',
  'Total',
  'Estado',
].join(';');

/// Escapa una celda de CSV: comas, comillas y saltos van entre comillas. El
/// espacio que no se parte es cosa de la pantalla: aquí va uno común.
String csvCell(String text) {
  final v = text.replaceAll('\u00A0', ' ');
  final needsQuotes = v.contains(RegExp('[,;"\n\r]'));
  final escaped = v.replaceAll('"', '""');
  return needsQuotes ? '"$escaped"' : escaped;
}

/// Un texto que empieza como fórmula se leería como fórmula en Excel, y los
/// nombres de los depósitos los escriben otros: el apóstrofo lo deja en texto.
String _text(String v) => v.startsWith(RegExp(r'[=+\-@\t\r]')) ? "'$v" : v;

String _date(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

/// Resultado de armar el archivo.
@immutable
class AccountantExport {
  const AccountantExport({
    required this.csv,
    required this.invoices,
    required this.bills,
    required this.movements,
  });

  final String csv;

  /// Cuántas filas hay de cada cosa.
  final int invoices;
  final int bills;
  final int movements;

  /// Filas sin contar la cabecera.
  int get rows => invoices + bills + movements;
}

/// Arma el archivo con lo del negocio en el periodo: facturas, pagos a
/// proveedores y movimientos. No incluye saldos ni datos de acceso.
///
/// Separa con punto y coma, que es lo que espera Excel en español.
AccountantExport buildAccountantExport({
  required List<Invoice> invoices,
  required List<Bill> bills,
  required List<Transaction> transactions,
  required ExportPeriod period,
  required DateTime now,
}) {
  final sales = invoices.where((i) => period.contains(i.issued, now)).toList();
  final purchases = bills.where((b) => period.contains(b.due, now)).toList();
  final movements = transactions
      .where(
        (t) =>
            t.ownership == Ownership.business &&
            t.kind != TransactionKind.transfer &&
            !t.needsReview &&
            period.contains(t.date, now),
      )
      .toList();
  final rows = <(DateTime, List<String>)>[
    for (final i in sales)
      (
        i.issued,
        [
          'venta',
          _date(i.issued),
          ['Factura ${i.number}', ?i.concept].join(': '),
          _text(i.client),
          '',
          '${i.base}',
          '${i.iva}',
          '${i.total}',
          if (i.paidOn == null) 'por cobrar' else 'pagada',
        ],
      ),
    for (final b in purchases)
      (
        b.due,
        [
          'compra',
          _date(b.due),
          _text(b.concept),
          _text(b.supplier),
          Categories.byId(b.categoryId).name,
          '',
          '',
          '${b.amount}',
          if (b.paidOn == null) 'por pagar' else 'pagada',
        ],
      ),
    for (final t in movements)
      (
        t.date,
        [
          if (t.kind == TransactionKind.income) 'ingreso' else 'gasto',
          _date(t.date),
          _text(t.title),
          '',
          t.category.name,
          '',
          '',
          '${t.amount}',
          'registrado',
        ],
      ),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  return AccountantExport(
    csv: [
      accountantCsvHeader,
      for (final r in rows) r.$2.map(csvCell).join(';'),
    ].join('\n'),
    invoices: sales.length,
    bills: purchases.length,
    movements: movements.length,
  );
}

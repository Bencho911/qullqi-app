import 'dart:convert';

import 'package:flutter/foundation.dart' show immutable;

import 'package:inti/core/session/session.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/business/domain/accountant.dart';
import 'package:inti/features/business/domain/bill.dart';
import 'package:inti/features/business/domain/business.dart';
import 'package:inti/features/commitments/domain/commitment.dart';
import 'package:inti/features/investments/domain/investment.dart';
import 'package:inti/features/planning/domain/plans.dart';
import 'package:inti/features/profile/data/devices_repository.dart';
import 'package:inti/features/rules/domain/category_rule.dart';
import 'package:inti/features/sales/domain/sales.dart';
import 'package:inti/features/sharing/domain/sharing.dart';
import 'package:inti/features/taxes/domain/tax_calendar.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

/// Copia de los datos de la persona, tal como los guarda Inti.
@immutable
class DataExport {
  const DataExport({required this._document, required this.counts});

  final Map<String, Object?> _document;

  /// Cuántos registros hay de cada cosa (solo las que tienen alguno).
  final Map<String, int> counts;

  /// Los datos completos, en JSON legible. Se arma al pedirlo: con años de
  /// movimientos no es gratis.
  String get json => const JsonEncoder.withIndent('  ').convert(_document);

  int get total => counts.values.fold(0, (s, n) => s + n);
}

String? _date(DateTime? d) => d?.toIso8601String().split('T').first;

/// "14:45", o `null` si solo se sabe el día.
String? _time(DateTime d) =>
    d.hour == 0 && d.minute == 0 ? null : d.toIso8601String().substring(11, 16);

String _connection(ConnectionStatus s) => switch (s) {
  ConnectionStatus.connected => 'Conectada',
  ConnectionStatus.needsReconnect => 'Venció el permiso',
  ConnectionStatus.manual => 'La llevas a mano',
};

String _origin(TransactionSource s) => switch (s) {
  TransactionSource.synced => 'Lo trajo el banco',
  TransactionSource.notice => 'Lo trajo un aviso del banco',
  TransactionSource.manual => 'Lo registraste',
  TransactionSource.imported => 'Vino de un extracto',
  TransactionSource.inti => 'Lo hiciste desde Inti',
};

/// Arma la copia de datos: todo lo que Inti guarda de la persona, campo por
/// campo (lo cuida `data_export_test.dart`). No incluye PIN, contraseña ni las
/// llaves de los bancos: esos nunca salen del teléfono ni del servidor.
///
/// [settings] es cómo tiene la app y [answers], lo que ya respondió ("no se
/// repite", "ya lo pagué"): también viven en el teléfono y también son suyos.
DataExport buildDataExport({
  required AppUser user,
  required DateTime now,
  required List<Account> accounts,
  required List<Transaction> transactions,
  required List<Budget> budgets,
  required List<Goal> goals,
  required List<CategoryRule> rules,
  required List<Investment> investments,
  required List<Invoice> invoices,
  required List<Bill> bills,
  List<Commitment> commitments = const [],
  List<SharedGroup> groups = const [],
  List<SharedExpense> groupExpenses = const [],
  List<Settlement> settlements = const [],
  List<PersonDebt> personDebts = const [],
  List<SharedGoal> sharedGoals = const [],
  List<Quote> quotes = const [],
  List<InvoiceTemplate> invoiceTemplates = const [],
  List<PaymentLink> paymentLinks = const [],
  List<AccountantInvite> accountants = const [],
  List<SignedDevice> devices = const [],
  TaxDocument? taxDocument,
  Map<String, Object?> settings = const {},
  Map<String, Iterable<String>> answers = const {},
}) {
  String groupName(String id) =>
      groups.where((g) => g.id == id).firstOrNull?.name ?? id;
  String personName(String groupId, String id) =>
      groups.where((g) => g.id == groupId).firstOrNull?.member(id)?.label ?? id;

  final sections = <String, List<Map<String, Object?>>>{
    'cuentas': [
      for (final a in accounts)
        {
          'id': a.id,
          'banco': a.institution,
          'nombre': a.nickname,
          'tipo': a.kind.label,
          'ultimos4': a.last4,
          'ambito': a.ownership.label,
          'saldo': a.balance,
          'moneda': a.currency.code,
          'cambio': a.rate,
          'estado': _connection(a.status),
          'actualizada': _date(a.lastSync),
          'puede_mover_plata': a.paymentsEnabled,
          if (a.isCard) ...{
            'cupo': a.creditLimit,
            'pago_total': a.statementBalance,
            'pago_minimo': a.minimumPayment,
            'minimo_que_pidio': a.askedMinimum,
            'fecha_de_pago': _date(a.paymentDue),
            'tasa_anual': a.interestRate,
          },
        },
    ],
    'movimientos': [
      for (final t in transactions)
        {
          'id': t.id,
          'fecha': _date(t.date),
          'hora': _time(t.date),
          'descripcion': t.title,
          'valor': t.amount,
          'tipo': t.kind.label,
          'sentido': _direction(t),
          'cuenta': t.accountId,
          'otra_cuenta': t.counterpartId,
          'categoria': t.category.name,
          'ambito': t.ownership.label,
          'nota': t.note,
          'origen': _origin(t.source),
          'por_revisar': t.needsReview,
          'en_camino': t.pending,
          'valor_en_otra_moneda': t.original?.amount,
          'moneda': t.original?.currency.code,
          'factura': t.invoiceId,
          'pago_a_proveedor': t.billId,
        },
    ],
    'pagos_fijos': [
      for (final p in commitments)
        {
          'id': p.id,
          'nombre': p.title,
          'tipo': p.kind == CommitmentKind.tax ? 'Impuesto' : 'Pago fijo',
          'valor': p.amount,
          'vence': _date(p.due),
          'dia_de_pago': p.payDay ?? p.due.day,
          'ambito': p.ownership.label,
        },
    ],
    'presupuestos': [
      for (final b in budgets)
        {
          'id': b.id,
          'categoria': b.category.name,
          'tope': b.limit,
          'ambito': b.ownership.label,
        },
    ],
    'metas': [
      for (final g in goals)
        {
          'id': g.id,
          'nombre': g.name,
          'meta': g.target,
          'ahorrado': g.saved,
          'fecha': _date(g.deadline),
          'ambito': g.ownership.label,
          'separado': [
            for (final c in g.contributions)
              {'valor': c.amount, 'fecha': _date(c.date)},
          ],
        },
    ],
    'reglas': [
      for (final r in rules)
        {'palabra': r.keyword, 'categoria': r.category.name},
    ],
    'inversiones': [
      for (final i in investments)
        {
          'id': i.id,
          'nombre': i.name,
          'tipo': i.kind.label,
          'banco': i.institution,
          'ambito': i.ownership.label,
          'puesto': i.invested,
          'valor': i.value,
          'desde': _date(i.openedOn),
          'vence': _date(i.maturity),
          'tasa_anual': i.annualRate,
          'estado': _connection(i.status),
          'actualizada': _date(i.lastSync),
        },
    ],
    'grupos': [
      for (final g in groups)
        {
          'id': g.id,
          'nombre': g.name,
          'tipo': g.kind.label,
          'personas': [for (final m in g.members) m.label],
          'salieron': [for (final m in g.former) m.label],
          'creado': _date(g.createdAt),
        },
    ],
    'gastos_de_grupo': [
      for (final e in groupExpenses)
        {
          'id': e.id,
          'grupo': groupName(e.groupId),
          'descripcion': e.title,
          'valor': e.amount,
          'pago': personName(e.groupId, e.paidBy),
          'fecha': _date(e.date),
          // Una lista y no un mapa: en un grupo puede haber dos Lauras.
          'reparto': [
            for (final s in e.shares.entries)
              {'persona': personName(e.groupId, s.key), 'valor': s.value},
          ],
        },
    ],
    'pagos_entre_personas': [
      for (final s in settlements)
        {
          'id': s.id,
          'grupo': groupName(s.groupId),
          'de': personName(s.groupId, s.from),
          'para': personName(s.groupId, s.to),
          'valor': s.amount,
          'fecha': _date(s.date),
        },
    ],
    'deudas_con_personas': [
      for (final d in personDebts)
        {
          'id': d.id,
          'persona': d.person,
          'sentido': d.direction.label,
          'concepto': d.concept,
          'valor': d.amount,
          'fecha': _date(d.date),
          'pagada': _date(d.settledOn),
        },
    ],
    'metas_compartidas': [
      for (final g in sharedGoals)
        {
          'id': g.id,
          'nombre': g.name,
          'meta': g.target,
          'ahorrado': g.saved,
          'personas': [for (final m in g.members) m.label],
          'fecha': _date(g.deadline),
          'aportes': [
            for (final c in g.contributions)
              {
                'persona': g.member(c.personId)?.label ?? c.personId,
                'valor': c.amount,
                'fecha': _date(c.date),
              },
          ],
        },
    ],
    'facturas': [
      for (final i in invoices)
        {
          'id': i.id,
          'numero': i.number,
          // Si no, es el que le puso Inti.
          'numero_de_tu_factura': i.ownNumber,
          'cliente': i.client,
          'concepto': i.concept,
          'valor': i.base,
          'cobra_iva': i.chargesIva,
          'iva': i.iva,
          'total': i.total,
          'registrada': _date(i.issued),
          'anotada_en_inti': _date(i.registeredOn),
          'vence': _date(i.due),
          'pagada': _date(i.paidOn),
        },
    ],
    'facturas_mensuales': [
      for (final t in invoiceTemplates)
        {
          'id': t.id,
          'cliente': t.client,
          'concepto': t.concept,
          'valor': t.base,
          'cobra_iva': t.chargesIva,
          'iva': t.iva,
          'total': t.total,
          'dia': t.dayOfMonth,
          'plazo_dias': t.termDays,
          'activa': t.active,
          'activa_desde': _date(t.activeSince),
          'ultima': _date(t.lastIssued),
          'ultima_factura': t.lastInvoiceId,
        },
    ],
    'cotizaciones': [
      for (final q in quotes)
        {
          'id': q.id,
          'numero': q.number,
          'cliente': q.client,
          'renglones': [
            for (final l in q.lines)
              {
                'descripcion': l.description,
                'cantidad': l.quantity,
                'valor': l.amount,
              },
          ],
          'valor': q.base,
          'cobra_iva': q.chargesIva,
          'iva': q.iva,
          'total': q.total,
          'fecha': _date(q.issued),
          'vence': _date(q.validUntil),
          'estado': q.statusAt(now).label,
          'factura': q.invoiceId,
        },
    ],
    'enlaces_de_pago': [
      for (final l in paymentLinks)
        {
          'id': l.id,
          'concepto': l.concept,
          'cliente': l.client,
          'valor': l.amount,
          'creado': _date(l.createdAt),
          'vence': _date(l.expiresAt),
          'estado': l.statusAt(now).label,
          'enlace': l.url,
          'factura': l.invoiceId,
        },
    ],
    'pagos_a_proveedores': [
      for (final b in bills)
        {
          'id': b.id,
          'proveedor': b.supplier,
          'concepto': b.concept,
          'valor': b.amount,
          'categoria': Categories.byId(b.categoryId).name,
          'comprada': _date(b.boughtOn),
          'vence': _date(b.due),
          'pagada': _date(b.paidOn),
        },
    ],
    'contadores': [
      for (final a in accountants)
        {
          'id': a.id,
          'correo': a.email,
          'desde': _date(a.createdAt),
          'estado': a.status.label,
        },
    ],
  };
  return DataExport(
    document: {
      'version': 1,
      'generado': _date(now),
      'persona': {
        'nombre': user.fullName,
        'correo': user.email,
        'celular': user.phone,
        'tiene_negocio': user.hasBusiness,
        // El de Impuestos, si lo escribió.
        'documento': taxDocument == null
            ? null
            : {
                'tipo': taxDocument.type.label,
                // Completo solo está en el teléfono donde se escribió.
                (taxDocument.isValid ? 'numero' : 'termina_en'):
                    taxDocument.number,
              },
      },
      ...sections,
      'otros_dispositivos_con_tu_cuenta': [
        for (final d in devices)
          {
            'id': d.id,
            'nombre': d.name,
            'tableta': d.isTablet,
            'ultima_vez': d.lastSeen,
          },
      ],
      'ajustes': settings,
      'respuestas': {for (final e in answers.entries) e.key: e.value.toList()},
    },
    counts: {
      for (final e in sections.entries)
        if (e.value.isNotEmpty) e.key: e.value.length,
    },
  );
}

/// Separador de columnas. Con el teléfono y el computador en español de
/// Colombia, Excel espera punto y coma: con comas todo cae en una columna.
const String _separator = ';';

/// Si la plata entró a la cuenta o salió de ella. En un traslado, el tipo solo
/// no lo dice.
String _direction(Transaction t) => t.comesIn ? 'entra' : 'sale';

/// Cabecera del archivo de movimientos.
const List<String> _transactionColumns = [
  'fecha',
  'descripcion',
  'cuenta',
  'categoria',
  'tipo',
  'ambito',
  'valor',
  'nota',
  'sentido',
  'otra_cuenta',
];

/// La primera línea del archivo de movimientos.
final String transactionsCsvHeader = _transactionColumns.join(_separator);

/// Un texto que empieza como fórmula se ejecutaría al abrir el archivo, y el
/// nombre de un movimiento lo escribe otro (viene del banco o de un extracto).
/// El apóstrofo lo deja en texto, igual que en el archivo del contador.
String _plain(String v) => v.startsWith(RegExp(r'[=+\-@\t\r]')) ? "'$v" : v;

/// Los movimientos para abrir en Excel, del más reciente al más antiguo.
String transactionsCsv(
  List<Transaction> transactions,
  String Function(String accountId) accountName,
) {
  final sorted = [...transactions]..sort((a, b) => b.date.compareTo(a.date));
  return [
    transactionsCsvHeader,
    for (final t in sorted)
      [
        _date(t.date) ?? '',
        _plain(t.title),
        _plain(accountName(t.accountId)),
        t.category.name,
        t.kind.label,
        t.ownership.label,
        '${t.amount}',
        _plain(t.note ?? ''),
        _direction(t),
        if (t.counterpartId case final id?) _plain(accountName(id)) else '',
      ].map(csvCell).join(_separator),
  ].join('\n');
}

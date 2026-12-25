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
import 'package:inti/features/rules/domain/category_rule.dart';
import 'package:inti/features/sales/domain/sales.dart';
import 'package:inti/features/sharing/domain/sharing.dart';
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

/// Arma la copia de datos. No incluye PIN, contraseña ni permisos con
/// bancos: esos nunca salen del teléfono ni del servidor.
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
          'tipo': a.kind.label,
          'ultimos4': a.last4,
          'ambito': a.ownership.label,
          'saldo': a.balance,
          'moneda': a.currency.code,
        },
    ],
    'movimientos': [
      for (final t in transactions)
        {
          'id': t.id,
          'fecha': _date(t.date),
          'descripcion': t.title,
          'valor': t.amount,
          'tipo': t.kind.label,
          'cuenta': t.accountId,
          'categoria': t.category.name,
          'ambito': t.ownership.label,
          'nota': t.note,
        },
    ],
    'pagos_fijos': [
      for (final p in commitments)
        {
          'nombre': p.title,
          'valor': p.amount,
          'vence': _date(p.due),
          'ambito': p.ownership.label,
        },
    ],
    'presupuestos': [
      for (final b in budgets)
        {
          'categoria': b.category.name,
          'tope': b.limit,
          'ambito': b.ownership.label,
        },
    ],
    'metas': [
      for (final g in goals)
        {
          'nombre': g.name,
          'meta': g.target,
          'ahorrado': g.saved,
          'fecha': _date(g.deadline),
        },
    ],
    'reglas': [
      for (final r in rules)
        {'palabra': r.keyword, 'categoria': r.category.name},
    ],
    'inversiones': [
      for (final i in investments)
        {
          'nombre': i.name,
          'tipo': i.kind.label,
          'banco': i.institution,
          'puesto': i.invested,
          'valor': i.value,
        },
    ],
    'grupos': [
      for (final g in groups)
        {
          'nombre': g.name,
          'personas': [for (final m in g.members) m.label],
          'creado': _date(g.createdAt),
        },
    ],
    'gastos_de_grupo': [
      for (final e in groupExpenses)
        {
          'grupo': groupName(e.groupId),
          'descripcion': e.title,
          'valor': e.amount,
          'pago': personName(e.groupId, e.paidBy),
          'fecha': _date(e.date),
        },
    ],
    'pagos_entre_personas': [
      for (final s in settlements)
        {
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
          'nombre': g.name,
          'meta': g.target,
          'ahorrado': g.saved,
          'personas': [for (final m in g.members) m.label],
          'fecha': _date(g.deadline),
        },
    ],
    'facturas': [
      for (final i in invoices)
        {
          'numero': i.number,
          'cliente': i.client,
          'concepto': i.concept,
          'valor': i.base,
          'iva': i.iva,
          'total': i.total,
          'registrada': _date(i.issued),
          'vence': _date(i.due),
          'pagada': _date(i.paidOn),
        },
    ],
    'facturas_mensuales': [
      for (final t in invoiceTemplates)
        {
          'cliente': t.client,
          'concepto': t.concept,
          'total': t.total,
          'dia': t.dayOfMonth,
          'activa': t.active,
        },
    ],
    'cotizaciones': [
      for (final q in quotes)
        {
          'numero': q.number,
          'cliente': q.client,
          'total': q.total,
          'fecha': _date(q.issued),
          'vence': _date(q.validUntil),
          'estado': q.status.label,
        },
    ],
    'enlaces_de_pago': [
      for (final l in paymentLinks)
        {
          'concepto': l.concept,
          'cliente': l.client,
          'valor': l.amount,
          'creado': _date(l.createdAt),
          'vence': _date(l.expiresAt),
          'estado': l.status.label,
        },
    ],
    'pagos_a_proveedores': [
      for (final b in bills)
        {
          'proveedor': b.supplier,
          'concepto': b.concept,
          'valor': b.amount,
          'vence': _date(b.due),
          'pagada': _date(b.paidOn),
        },
    ],
    'contadores': [
      for (final a in accountants)
        {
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
      },
      ...sections,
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
];

/// La primera línea del archivo de movimientos.
final String transactionsCsvHeader = _transactionColumns.join(_separator);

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
        t.title,
        accountName(t.accountId),
        t.category.name,
        t.kind.label,
        t.ownership.label,
        '${t.amount}',
        t.note ?? '',
      ].map(csvCell).join(_separator),
  ].join('\n');
}

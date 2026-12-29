import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/money/currency.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/business/domain/accountant.dart';
import 'package:inti/features/business/domain/bill.dart';
import 'package:inti/features/business/domain/business.dart';
import 'package:inti/features/commitments/domain/commitment.dart';
import 'package:inti/features/investments/domain/investment.dart';
import 'package:inti/features/planning/domain/plans.dart';
import 'package:inti/features/privacy/domain/data_export.dart';
import 'package:inti/features/profile/data/devices_repository.dart';
import 'package:inti/features/rules/domain/category_rule.dart';
import 'package:inti/features/sales/domain/sales.dart';
import 'package:inti/features/sharing/domain/sharing.dart';
import 'package:inti/features/taxes/domain/tax_calendar.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

import '../../helpers/pump.dart';

/// Un día distinto para cada campo: así se sabe cuál salió.
DateTime day(int n) => DateTime(2027, 1, n);
String shown(int n) => '2027-01-${'$n'.padLeft(2, '0')}';

const laura = Person(id: 'p-laura', name: 'Laura');
const pedro = Person(id: 'p-pedro', name: 'Pedro');

/// Una copia con un registro de cada cosa y todos sus campos llenos.
final Map<String, dynamic> copy = jsonDecode(
  buildDataExport(
    user: testUser,
    now: testNow,
    accounts: [
      Account(
        id: 'a-visa',
        institution: 'Davivienda',
        nickname: 'Visa',
        badge: 'DV',
        kind: AccountKind.creditCard,
        last4: '4521',
        ownership: Ownership.business,
        balance: 1234001,
        status: ConnectionStatus.needsReconnect,
        lastSync: day(1),
        creditLimit: 5000002,
        statementBalance: 400003,
        minimumPayment: 40004,
        askedMinimum: 60021,
        paymentDue: day(2),
        paymentsEnabled: true,
        interestRate: 0.275,
        currency: Currency.usd,
        rate: 4105,
      ),
    ],
    transactions: [
      Transaction(
        id: 't-1',
        title: 'Traslado a Nequi',
        amount: 300005,
        kind: TransactionKind.transfer,
        accountId: 'a-visa',
        categoryId: 'traslado',
        ownership: Ownership.business,
        date: DateTime(2027, 1, 3, 14, 45),
        needsReview: true,
        note: 'Para el viaje',
        source: TransactionSource.inti,
        incoming: true,
        counterpartId: 'a-nequi',
        pending: true,
        original: (currency: Currency.eur, amount: 17.18),
        invoiceId: 'f-55',
        billId: 'bl-44',
      ),
    ],
    commitments: [
      Commitment(
        id: 'c-1',
        title: 'Arriendo',
        amount: 1200006,
        due: day(4),
        ownership: Ownership.business,
        kind: CommitmentKind.tax,
        payDay: 31,
      ),
    ],
    budgets: const [
      Budget(
        id: 'b-1',
        categoryId: 'mercado',
        limit: 90007,
        ownership: Ownership.business,
      ),
    ],
    goals: [
      Goal(
        id: 'g-1',
        name: 'Cartagena',
        target: 600008,
        ownership: Ownership.business,
        contributions: [Contribution(amount: 50009, date: day(5))],
        deadline: day(6),
      ),
    ],
    rules: const [CategoryRule(keyword: 'Rappi', categoryId: 'mercado')],
    investments: [
      Investment(
        id: 'i-1',
        name: 'CDT a un año',
        kind: InvestmentKind.cdt,
        ownership: Ownership.business,
        invested: 3000010,
        value: 3100011,
        openedOn: day(7),
        status: ConnectionStatus.manual,
        lastSync: day(8),
        institution: 'Bancolombia',
        badge: 'BC',
        maturity: day(9),
        annualRate: 0.098,
      ),
    ],
    groups: [
      SharedGroup(
        id: 'gr-1',
        name: 'Casa',
        kind: GroupKind.trip,
        members: const [laura],
        former: const [pedro],
        createdAt: day(10),
      ),
    ],
    groupExpenses: [
      SharedExpense(
        id: 'e-1',
        groupId: 'gr-1',
        title: 'Mercado',
        amount: 80012,
        paidBy: 'p-laura',
        shares: const {'p-laura': 50013, 'p-pedro': 29999},
        date: day(11),
      ),
    ],
    settlements: [
      Settlement(
        id: 's-1',
        groupId: 'gr-1',
        from: 'p-pedro',
        to: 'p-laura',
        amount: 29014,
        date: day(12),
      ),
    ],
    personDebts: [
      PersonDebt(
        id: 'd-1',
        person: 'Andrés',
        amount: 70015,
        direction: DebtDirection.iOwe,
        concept: 'Almuerzo',
        date: day(13),
        settledOn: day(14),
      ),
    ],
    sharedGoals: [
      SharedGoal(
        id: 'sg-1',
        name: 'Fin de año',
        target: 900016,
        members: const [laura],
        contributions: [
          SharedContribution(
            personId: 'p-laura',
            amount: 100017,
            date: day(15),
          ),
        ],
        deadline: day(16),
      ),
    ],
    invoices: [
      Invoice(
        id: 'f-1',
        client: 'Café Origen',
        number: 'F-0042',
        ownNumber: true,
        concept: 'Diseño de marca',
        base: 1000000,
        chargesIva: true,
        issued: day(17),
        due: day(18),
        paidOn: day(19),
        registeredOn: day(29),
      ),
    ],
    invoiceTemplates: [
      InvoiceTemplate(
        id: 'tpl-1',
        client: 'Studio Norte',
        concept: 'Mantenimiento',
        base: 800000,
        chargesIva: true,
        dayOfMonth: 5,
        termDays: 21,
        active: false,
        activeSince: day(30),
        lastIssued: day(20),
        lastInvoiceId: 'f-66',
      ),
    ],
    quotes: [
      Quote(
        id: 'q-1',
        client: 'Boutique',
        number: 'C-0003',
        lines: const [
          QuoteLine(description: 'Manual de uso', amount: 450018, quantity: 3),
        ],
        chargesIva: true,
        issued: day(21),
        validUntil: day(22),
        status: QuoteStatus.accepted,
        invoiceId: 'f-77',
      ),
    ],
    paymentLinks: [
      PaymentLink(
        id: 'pl-1',
        concept: 'Anticipo',
        amount: 250019,
        createdAt: day(23),
        expiresAt: day(24),
        status: PaymentLinkStatus.paid,
        url: 'https://pago.inti.app/l/qa7k2',
        client: 'Tienda Sur',
        invoiceId: 'f-88',
      ),
    ],
    bills: [
      Bill(
        id: 'bl-1',
        supplier: 'Imprenta',
        concept: 'Empaques',
        amount: 330020,
        due: day(25),
        boughtOn: day(28),
        categoryId: 'software',
        paidOn: day(26),
      ),
    ],
    accountants: [
      AccountantInvite(
        id: 'ac-1',
        email: 'conta@correo.co',
        createdAt: day(27),
        status: InviteStatus.revoked,
      ),
    ],
    devices: const [
      SignedDevice(
        id: 'dv-1',
        name: 'iPad de la casa',
        lastSeen: 'Medellín, hace 3 días',
        isTablet: true,
      ),
    ],
    taxDocument: const TaxDocument(
      type: TaxDocumentType.nit,
      number: '901234567',
    ),
    settings: const {'vibracion': false},
    answers: const {
      'pagos_que_ya_hizo': {'arriendo@2026-11-1'},
    },
  ).json,
) as Map<String, dynamic>;

Map<String, dynamic> first(String section) =>
    (copy[section] as List<dynamic>).first as Map<String, dynamic>;

/// Cada clase que Inti guarda, dónde está y qué debe leerse en la copia por
/// cada uno de sus campos. Lo que va en `null` no sale a propósito: es un
/// dibujo, no un dato.
///
/// Si agregas un campo a una de estas clases, esta prueba falla hasta que lo
/// pongas en `buildDataExport` y aquí: la app promete "todo lo que guardamos".
final Map<String, (String file, String section, Map<String, Object?> fields)>
saved = {
  'Account': (
    'accounts/domain/account.dart',
    'cuentas',
    {
      'id': 'a-visa',
      'institution': 'Davivienda',
      'kind': 'Tarjeta de crédito',
      'last4': '4521',
      'ownership': 'Negocio',
      'balance': 1234001,
      'status': 'Venció el permiso',
      'lastSync': shown(1),
      'nickname': 'Visa',
      'badge': null,
      'creditLimit': 5000002,
      'statementBalance': 400003,
      'minimumPayment': 40004,
      'askedMinimum': 60021,
      'paymentDue': shown(2),
      'interestRate': 0.275,
      'paymentsEnabled': true,
      'currency': 'USD',
      'rate': 4105,
    },
  ),
  'Transaction': (
    'transactions/domain/transaction.dart',
    'movimientos',
    {
      'id': 't-1',
      'title': 'Traslado a Nequi',
      'amount': 300005,
      'kind': 'Traslado',
      'accountId': 'a-visa',
      'categoryId': 'Traslado',
      'ownership': 'Negocio',
      'date': shown(3),
      'needsReview': true,
      'note': 'Para el viaje',
      'source': 'Lo hiciste desde Inti',
      'incoming': 'entra',
      'counterpartId': 'a-nequi',
      'pending': true,
      'original': 17.18,
      'invoiceId': 'f-55',
      'billId': 'bl-44',
    },
  ),
  'Commitment': (
    'commitments/domain/commitment.dart',
    'pagos_fijos',
    {
      'id': 'c-1',
      'title': 'Arriendo',
      'amount': 1200006,
      'due': shown(4),
      'ownership': 'Negocio',
      'kind': 'Impuesto',
      'payDay': 31,
    },
  ),
  'Budget': (
    'planning/domain/plans.dart',
    'presupuestos',
    {
      'id': 'b-1',
      'categoryId': 'Mercado',
      'limit': 90007,
      'ownership': 'Negocio',
    },
  ),
  'Goal': (
    'planning/domain/plans.dart',
    'metas',
    {
      'id': 'g-1',
      'name': 'Cartagena',
      'target': 600008,
      'ownership': 'Negocio',
      'contributions': 50009,
      'deadline': shown(6),
    },
  ),
  'Contribution': (
    'planning/domain/plans.dart',
    'metas',
    {'amount': 50009, 'date': shown(5)},
  ),
  'CategoryRule': (
    'rules/domain/category_rule.dart',
    'reglas',
    {'keyword': 'Rappi', 'categoryId': 'Mercado'},
  ),
  'Investment': (
    'investments/domain/investment.dart',
    'inversiones',
    {
      'id': 'i-1',
      'name': 'CDT a un año',
      'kind': 'CDT',
      'ownership': 'Negocio',
      'invested': 3000010,
      'value': 3100011,
      'openedOn': shown(7),
      'status': 'La llevas a mano',
      'lastSync': shown(8),
      'institution': 'Bancolombia',
      'badge': null,
      'maturity': shown(9),
      'annualRate': 0.098,
    },
  ),
  'SharedGroup': (
    'sharing/domain/sharing.dart',
    'grupos',
    {
      'id': 'gr-1',
      'name': 'Casa',
      'kind': 'Viaje',
      'members': 'Laura',
      'createdAt': shown(10),
      'former': 'Pedro',
    },
  ),
  'SharedExpense': (
    'sharing/domain/sharing.dart',
    'gastos_de_grupo',
    {
      'id': 'e-1',
      'groupId': 'Casa',
      'title': 'Mercado',
      'amount': 80012,
      'paidBy': 'Laura',
      'shares': 50013,
      'date': shown(11),
    },
  ),
  'Settlement': (
    'sharing/domain/sharing.dart',
    'pagos_entre_personas',
    {
      'id': 's-1',
      'groupId': 'Casa',
      'from': 'Pedro',
      'to': 'Laura',
      'amount': 29014,
      'date': shown(12),
    },
  ),
  'PersonDebt': (
    'sharing/domain/sharing.dart',
    'deudas_con_personas',
    {
      'id': 'd-1',
      'person': 'Andrés',
      'amount': 70015,
      'direction': 'Debes',
      'concept': 'Almuerzo',
      'date': shown(13),
      'settledOn': shown(14),
    },
  ),
  'SharedGoal': (
    'sharing/domain/sharing.dart',
    'metas_compartidas',
    {
      'id': 'sg-1',
      'name': 'Fin de año',
      'target': 900016,
      'members': 'Laura',
      'contributions': 100017,
      'deadline': shown(16),
    },
  ),
  'SharedContribution': (
    'sharing/domain/sharing.dart',
    'metas_compartidas',
    {'personId': 'Laura', 'amount': 100017, 'date': shown(15)},
  ),
  'Invoice': (
    'business/domain/business.dart',
    'facturas',
    {
      'id': 'f-1',
      'client': 'Café Origen',
      'number': 'F-0042',
      'ownNumber': true,
      'concept': 'Diseño de marca',
      'base': 1000000,
      'chargesIva': 190000,
      'issued': shown(17),
      'due': shown(18),
      'paidOn': shown(19),
      'registeredOn': shown(29),
    },
  ),
  'InvoiceTemplate': (
    'sales/domain/sales.dart',
    'facturas_mensuales',
    {
      'id': 'tpl-1',
      'client': 'Studio Norte',
      'concept': 'Mantenimiento',
      'base': 800000,
      'chargesIva': 152000,
      'dayOfMonth': 5,
      'termDays': 21,
      'active': false,
      'activeSince': shown(30),
      'lastIssued': shown(20),
      'lastInvoiceId': 'f-66',
    },
  ),
  'Quote': (
    'sales/domain/sales.dart',
    'cotizaciones',
    {
      'id': 'q-1',
      'client': 'Boutique',
      'number': 'C-0003',
      'lines': 'Manual de uso',
      'chargesIva': true,
      'issued': shown(21),
      'validUntil': shown(22),
      'status': 'Aceptada',
      'invoiceId': 'f-77',
    },
  ),
  'QuoteLine': (
    'sales/domain/sales.dart',
    'cotizaciones',
    {'description': 'Manual de uso', 'amount': 450018, 'quantity': 3},
  ),
  'PaymentLink': (
    'sales/domain/sales.dart',
    'enlaces_de_pago',
    {
      'id': 'pl-1',
      'concept': 'Anticipo',
      'amount': 250019,
      'createdAt': shown(23),
      'expiresAt': shown(24),
      'status': 'Pagado',
      'url': 'https://pago.inti.app/l/qa7k2',
      'client': 'Tienda Sur',
      'invoiceId': 'f-88',
    },
  ),
  'Bill': (
    'business/domain/bill.dart',
    'pagos_a_proveedores',
    {
      'id': 'bl-1',
      'supplier': 'Imprenta',
      'concept': 'Empaques',
      'amount': 330020,
      'due': shown(25),
      'boughtOn': shown(28),
      'categoryId': 'Software',
      'paidOn': shown(26),
    },
  ),
  'SignedDevice': (
    'profile/data/devices_repository.dart',
    'otros_dispositivos_con_tu_cuenta',
    {
      'id': 'dv-1',
      'name': 'iPad de la casa',
      'lastSeen': 'Medellín, hace 3 días',
      'isTablet': true,
    },
  ),
  'AccountantInvite': (
    'business/domain/accountant.dart',
    'contadores',
    {
      'id': 'ac-1',
      'email': 'conta@correo.co',
      'createdAt': shown(27),
      'status': 'Sin acceso',
    },
  ),
};

/// Un archivo de la app, con los saltos de línea de siempre (en Windows, git
/// los puede traer distintos).
String source(String path) =>
    File(path).readAsStringSync().replaceAll('\r\n', '\n');

/// Los campos que declara una clase, leídos de su archivo.
Set<String> fieldsOf(String file, String name) {
  final code = source('lib/features/$file');
  final from = code.indexOf('class $name {');
  expect(from, greaterThanOrEqualTo(0), reason: 'no está $name en $file');
  final body = code.substring(from, code.indexOf('\n}', from));
  return {
    for (final m in RegExp(
      r'^  final [\w<>, ?]+ (\w+);$',
      multiLine: true,
    ).allMatches(body))
      m.group(1)!,
  };
}

/// Lo que se lee en un registro, también lo que lleva adentro.
Iterable<Object?> valuesIn(Object? v) => switch (v) {
  final Map<String, dynamic> m => m.values.expand(valuesIn),
  final List<dynamic> l => l.expand(valuesIn),
  _ => [v],
};

/// La misma copia, con lo que se mandó y ya se venció sin respuesta.
Map<String, dynamic> _late() => jsonDecode(
  buildDataExport(
    user: testUser,
    now: testNow,
    accounts: const [],
    transactions: const [],
    budgets: const [],
    goals: const [],
    rules: const [],
    investments: const [],
    invoices: const [],
    bills: const [],
    quotes: [
      Quote(
        id: 'q-9',
        client: 'Boutique',
        number: 'C-0009',
        lines: const [QuoteLine(description: 'Logo', amount: 450000)],
        chargesIva: false,
        issued: DateTime(2026, 9),
        validUntil: DateTime(2026, 9, 24),
        status: QuoteStatus.sent,
      ),
    ],
    paymentLinks: [
      PaymentLink(
        id: 'pl-9',
        concept: 'Anticipo',
        amount: 250000,
        createdAt: DateTime(2026, 9),
        expiresAt: DateTime(2026, 9, 24),
        status: PaymentLinkStatus.active,
        url: 'https://pago.inti.app/l/zz9',
      ),
    ],
  ).json,
) as Map<String, dynamic>;

void main() {
  test('lo que se venció sale vencido, como en la app', () {
    final late = _late();
    String state(String section) =>
        ((late[section] as List).single as Map)['estado'] as String;
    expect(state('cotizaciones'), QuoteStatus.expired.label);
    expect(state('enlaces_de_pago'), PaymentLinkStatus.expired.label);
  });

  group('La copia trae todo lo que se guarda', () {
    for (final MapEntry(key: name, value: (file, section, fields))
        in saved.entries) {
      test(name, () {
        expect(
          fieldsOf(file, name),
          fields.keys.toSet(),
          reason:
              '$name cambió de campos: ponlos en buildDataExport y en esta '
              'prueba',
        );
        // Cada valor se gasta al encontrarlo: dos casillas en "sí" piden dos.
        final said = valuesIn(first(section)).toList();
        for (final e in fields.entries) {
          if (e.value == null) continue;
          expect(said, contains(e.value), reason: '$name.${e.key}');
          said.remove(e.value);
        }
      });
    }

    test('el documento, los ajustes y lo que ya respondió', () {
      final person = copy['persona'] as Map<String, dynamic>;
      expect(person['documento'], {'tipo': 'NIT', 'numero': '901234567'});
      expect(copy['ajustes'], {'vibracion': false});
      expect(copy['respuestas'], {
        'pagos_que_ya_hizo': ['arriendo@2026-11-1'],
      });
    });

    test('el reparto dice cuánto le toca a cada quien', () {
      expect(first('gastos_de_grupo')['reparto'], [
        {'persona': 'Laura', 'valor': 50013},
        {'persona': 'Pedro', 'valor': 29999},
      ]);
    });

    test('la hora sale solo si se sabe', () {
      expect(first('movimientos')['hora'], '14:45');
    });

    test('lo que se cobró en otra moneda dice en cuál', () {
      final t = first('movimientos');
      expect((t['valor_en_otra_moneda'], t['moneda']), (17.18, 'EUR'));
    });

    test('cada lista de datos en memoria tiene su sección', () {
      // Los flujos que leen los repositorios: si aparece uno nuevo, hay que
      // decidir qué pasa con él en la copia.
      final sources = <String>{};
      for (final f in Directory('lib/features').listSync(recursive: true)) {
        if (f is! File || !f.path.endsWith('.dart')) continue;
        for (final m in RegExp(
          r'final (\w+) = (?:Stream|Future)Provider<\s*List<',
        ).allMatches(source(f.path))) {
          sources.add(m.group(1)!);
        }
      }
      final page = source('lib/features/privacy/data/my_data.dart');
      // Lo contesta el teléfono cada vez: no es algo que Inti guarde.
      sources.remove('phoneAllowsNoticesProvider');
      for (final s in sources) {
        expect(page, contains('  $s,\n'), reason: '$s no está en la copia');
      }
      expect(sources, hasLength(greaterThan(15)));
    });
  });

  group('El archivo para Excel', () {
    Transaction movement(String title, {String? note, String? other}) =>
        Transaction(
          id: 'x',
          title: title,
          amount: 1000,
          kind: TransactionKind.transfer,
          accountId: '@cuenta',
          categoryId: 'traslado',
          ownership: Ownership.personal,
          date: DateTime(2026, 10, 24),
          note: note,
          counterpartId: other,
        );

    String row(Transaction t) =>
        transactionsCsv([t], (id) => id).split('\n').last;

    test('un texto que empieza como fórmula sale como texto', () {
      final cells = row(
        movement(
          '=HYPERLINK("http://malo.co")',
          note: '+57 300',
          other: '-Uber',
        ),
      ).split(';');
      expect(cells[1], '''"'=HYPERLINK(""http://malo.co"")"''');
      expect(cells[2], "'@cuenta");
      expect(cells[7], "'+57 300");
      expect(cells[9], "'-Uber");
    });

    test('un nombre común queda igual', () {
      expect(row(movement('Éxito Chapinero')), contains(';Éxito Chapinero;'));
    });

    test('un traslado dice si entró o salió, y la otra cuenta', () {
      expect(transactionsCsvHeader, endsWith(';sentido;otra_cuenta'));
      expect(row(movement('A Nequi', other: 'nequi')), endsWith(';sale;nequi'));
    });
  });
}

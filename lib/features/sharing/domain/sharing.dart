import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter/widgets.dart' show IconData;

import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/features/transactions/domain/transaction_filter.dart'
    show normalizeForSearch;

/// Identificador de quien usa la app dentro de un grupo.
const String meId = 'me';

/// Un nombre sin tildes, mayúsculas ni espacios de más. Así se comparan en toda
/// el área: "andres" y "Andrés" son la misma persona.
String nameKey(String name) =>
    normalizeForSearch(name).replaceAll(RegExp(r'\s+'), ' ');

/// Si dos nombres son de la misma persona.
bool sameName(String a, String b) => nameKey(a) == nameKey(b);

/// Si alguien se escribió a sí mismo: "tú", "yo".
bool isMyself(String name) => const {'tu', 'yo'}.contains(nameKey(name));

/// Una persona de un grupo o de una meta compartida.
@immutable
class Person {
  const Person({required this.id, required this.name});

  final String id;
  final String name;

  bool get isMe => id == meId;

  /// "Tú" o el nombre. Dentro de una frase, "tú" cambia el verbo: ver
  /// `wording.dart`.
  String get label => isMe ? 'Tú' : name;
}

// ---------------------------------------------------------------------------
// Grupos y gastos compartidos
// ---------------------------------------------------------------------------

enum GroupKind {
  home('Hogar', AppIcons.home),
  trip('Viaje', AppIcons.trip),
  event('Salida', AppIcons.plan);

  GroupKind(this.label, this.icon);

  final String label;
  final IconData icon;
}

/// Personas con las que compartes gastos: la casa, un viaje, una salida.
@immutable
class SharedGroup {
  const SharedGroup({
    required this.id,
    required this.name,
    required this.kind,
    required this.members,
    required this.createdAt,
    this.former = const [],
  });

  final String id;
  final String name;
  final GroupKind kind;

  /// Quienes participan hoy. "Tú" siempre va de primero.
  final List<Person> members;
  final DateTime createdAt;

  /// Quienes ya salieron. Sus gastos y lo que falta por pagar siguen contando:
  /// salir de un grupo no borra una deuda.
  final List<Person> former;

  /// Alguien del grupo, aunque ya haya salido.
  Person? member(String id) =>
      [...members, ...former].where((m) => m.id == id).firstOrNull;

  /// Quien se llama así y está hoy en el grupo.
  Person? memberNamed(String name) => _named(members, name);

  /// Quien se llama así y ya salió. Si lo agregan otra vez es la misma persona:
  /// vuelve con sus gastos y con lo que falta por pagar, y no queda dos veces.
  Person? formerNamed(String name) => _named(former, name);

  static Person? _named(List<Person> people, String name) =>
      people.where((p) => sameName(p.label, name)).firstOrNull;

  /// Entra al grupo, o vuelve si ya había salido. Quien ya está no se repite.
  SharedGroup withMember(Person p) => members.any((m) => m.id == p.id)
      ? this
      : _with(
          members: [...members, p],
          former: [
            for (final f in former)
              if (f.id != p.id) f,
          ],
        );

  /// Pasa a [former]: deja de aparecer en los gastos nuevos.
  SharedGroup withoutMember(String id) => _with(
    members: [
      for (final m in members)
        if (m.id != id) m,
    ],
    former: [
      ...former,
      for (final m in members)
        if (m.id == id) m,
    ],
  );

  SharedGroup _with({
    required List<Person> members,
    required List<Person> former,
  }) => SharedGroup(
    id: id,
    name: name,
    kind: kind,
    members: members,
    createdAt: createdAt,
    former: former,
  );
}

/// Reparte [amount] en partes iguales sin perder pesos: lo que no cuadra
/// exacto va de a uno a las primeras personas.
Map<String, int> splitEvenly(int amount, List<String> people) {
  if (people.isEmpty) return const {};
  final base = amount ~/ people.length;
  final extra = amount - base * people.length;
  return {for (final (i, p) in people.indexed) p: base + (i < extra ? 1 : 0)};
}

/// Cómo se reparte un gasto mientras se arma.
@immutable
class ExpenseSplit {
  const ExpenseSplit({required this.shares, required this.left});

  /// Quien tiene un valor en [fixed] pone eso; lo que queda va en partes
  /// iguales entre las demás [people]. Así el reparto cuadra solo.
  factory ExpenseSplit.of({
    required int amount,
    required List<String> people,
    Map<String, int> fixed = const {},
  }) {
    final set = {for (final p in people) p: ?fixed[p]};
    final others = [
      for (final p in people)
        if (!set.containsKey(p)) p,
    ];
    final left = amount - set.values.fold<int>(0, (sum, v) => sum + v);
    final even = splitEvenly(left > 0 ? left : 0, others);
    return ExpenseSplit(
      shares: {for (final p in people) p: set[p] ?? even[p]!},
      left: left > 0 && others.isNotEmpty ? 0 : left,
    );
  }

  /// Cuánto le toca a cada quien.
  final Map<String, int> shares;

  /// Lo que falta por repartir. Negativo: lo repartido pasa del total.
  final int left;

  bool get exact => left == 0;
}

/// Un gasto que pagó una persona y se reparte entre varias.
@immutable
class SharedExpense {
  const SharedExpense({
    required this.id,
    required this.groupId,
    required this.title,
    required this.amount,
    required this.paidBy,
    required this.shares,
    required this.date,
  });

  /// En partes iguales entre [participants] (ver [splitEvenly]).
  factory SharedExpense.equal({
    required String id,
    required String groupId,
    required String title,
    required int amount,
    required String paidBy,
    required List<String> participants,
    required DateTime date,
  }) => SharedExpense(
    id: id,
    groupId: groupId,
    title: title,
    amount: amount,
    paidBy: paidBy,
    shares: splitEvenly(amount, participants),
    date: date,
  );

  final String id;
  final String groupId;
  final String title;
  final int amount;
  final String paidBy;

  /// Cuánto le toca a cada persona; suma [amount].
  final Map<String, int> shares;
  final DateTime date;
}

/// Un pago entre dos personas del grupo para quedar a mano.
@immutable
class Settlement {
  const Settlement({
    required this.id,
    required this.groupId,
    required this.from,
    required this.to,
    required this.amount,
    required this.date,
  });

  final String id;
  final String groupId;

  /// Quien paga.
  final String from;

  /// Quien recibe.
  final String to;
  final int amount;
  final DateTime date;
}

/// Quién le paga a quién, y cuánto.
@immutable
class Transfer {
  const Transfer({required this.from, required this.to, required this.amount});

  final String from;
  final String to;
  final int amount;

  @override
  bool operator ==(Object other) =>
      other is Transfer &&
      other.from == from &&
      other.to == to &&
      other.amount == amount;

  @override
  int get hashCode => Object.hash(from, to, amount);
}

/// Saldo de cada persona: positivo, le deben; negativo, debe.
Map<String, int> balancesOf(
  SharedGroup group,
  List<SharedExpense> expenses,
  List<Settlement> settlements,
) {
  final b = {for (final m in group.members) m.id: 0};
  for (final e in expenses.where((e) => e.groupId == group.id)) {
    b[e.paidBy] = (b[e.paidBy] ?? 0) + e.amount;
    for (final s in e.shares.entries) {
      b[s.key] = (b[s.key] ?? 0) - s.value;
    }
  }
  for (final s in settlements.where((s) => s.groupId == group.id)) {
    // Quien paga un saldo sube; quien lo recibe baja.
    b[s.from] = (b[s.from] ?? 0) + s.amount;
    b[s.to] = (b[s.to] ?? 0) - s.amount;
  }
  return b;
}

class _Pending {
  _Pending(this.id, this.left);

  final String id;
  int left;
}

/// Los pagos mínimos que dejan a todos a mano: quien más debe le paga a quien
/// más le deben, y así hasta cuadrar.
List<Transfer> simplifyDebts(Map<String, int> balances) {
  final debtors = [
    for (final e in balances.entries)
      if (e.value < 0) _Pending(e.key, -e.value),
  ]..sort((a, b) => b.left.compareTo(a.left));
  final creditors = [
    for (final e in balances.entries)
      if (e.value > 0) _Pending(e.key, e.value),
  ]..sort((a, b) => b.left.compareTo(a.left));
  final out = <Transfer>[];
  var i = 0;
  var j = 0;
  while (i < debtors.length && j < creditors.length) {
    final d = debtors[i];
    final c = creditors[j];
    final pay = d.left < c.left ? d.left : c.left;
    out.add(Transfer(from: d.id, to: c.id, amount: pay));
    d.left -= pay;
    c.left -= pay;
    if (d.left == 0) i++;
    if (c.left == 0) j++;
  }
  return out;
}

// ---------------------------------------------------------------------------
// Deudas entre personas
// ---------------------------------------------------------------------------

enum DebtDirection {
  theyOweMe('Te deben'),
  iOwe('Debes');

  DebtDirection(this.label);

  final String label;
}

/// Lo que hace falta para anotar una deuda.
@immutable
class DebtDraft {
  const DebtDraft({
    required this.person,
    required this.amount,
    required this.direction,
    this.concept = '',
    this.date,
  });

  final String person;
  final int amount;
  final DebtDirection direction;

  /// Para qué fue. Puede ir vacío.
  final String concept;

  /// Desde cuándo; si no se dice, hoy.
  final DateTime? date;
}

/// Plata que te deben o que debes a una persona, fuera de un grupo.
@immutable
class PersonDebt {
  const PersonDebt({
    required this.id,
    required this.person,
    required this.amount,
    required this.direction,
    required this.concept,
    required this.date,
    this.settledOn,
  });

  final String id;
  final String person;
  final int amount;
  final DebtDirection direction;
  final String concept;
  final DateTime date;
  final DateTime? settledOn;

  bool get settled => settledOn != null;

  PersonDebt settle(DateTime when) => _settledOn(when);

  /// Vuelve a quedar pendiente.
  PersonDebt reopen() => _settledOn(null);

  PersonDebt _settledOn(DateTime? when) => PersonDebt(
    id: id,
    person: person,
    amount: amount,
    direction: direction,
    concept: concept,
    date: date,
    settledOn: when,
  );
}

/// Resumen de las deudas abiertas.
@immutable
class DebtTotals {
  const DebtTotals({required this.owedToMe, required this.iOwe});

  factory DebtTotals.of(Iterable<PersonDebt> debts) {
    var owedToMe = 0;
    var iOwe = 0;
    for (final d in debts.where((d) => !d.settled)) {
      if (d.direction == DebtDirection.theyOweMe) {
        owedToMe += d.amount;
      } else {
        iOwe += d.amount;
      }
    }
    return DebtTotals(owedToMe: owedToMe, iOwe: iOwe);
  }

  final int owedToMe;
  final int iOwe;

  /// Positivo: en total te deben a ti.
  int get net => owedToMe - iOwe;

  /// Nadie le debe a nadie.
  bool get even => owedToMe == 0 && iOwe == 0;
}

// ---------------------------------------------------------------------------
// Dividir una cuenta
// ---------------------------------------------------------------------------

/// Resultado de dividir una cuenta entre varias personas.
@immutable
class BillSplit {
  const BillSplit({
    required this.bill,
    required this.tip,
    required this.total,
    required this.perPerson,
    required this.people,
  });

  /// [tipPercent] va de 0 a 100. Cada persona paga igual; si no cuadra
  /// exacto, se sube al peso siguiente para que nunca falte plata.
  factory BillSplit.of({
    required int bill,
    required int people,
    int tipPercent = 0,
  }) {
    final n = people < 1 ? 1 : people;
    final tip = (bill * tipPercent / 100).round();
    final total = bill + tip;
    return BillSplit(
      bill: bill,
      tip: tip,
      total: total,
      perPerson: (total / n).ceil(),
      people: n,
    );
  }

  final int bill;
  final int tip;
  final int total;
  final int perPerson;
  final int people;
}

// ---------------------------------------------------------------------------
// Metas compartidas
// ---------------------------------------------------------------------------

@immutable
class SharedContribution {
  const SharedContribution({
    required this.personId,
    required this.amount,
    required this.date,
  });

  final String personId;
  final int amount;
  final DateTime date;
}

/// Meta de ahorro entre varias personas.
@immutable
class SharedGoal {
  const SharedGoal({
    required this.id,
    required this.name,
    required this.target,
    required this.members,
    required this.contributions,
    this.deadline,
  });

  final String id;
  final String name;
  final int target;
  final List<Person> members;
  final List<SharedContribution> contributions;
  final DateTime? deadline;

  int get saved => contributions.fold(0, (s, c) => s + c.amount);
  int get missing => (target - saved).clamp(0, target);
  double get ratio => target == 0 ? 0 : (saved / target).clamp(0, 1);
  bool get done => saved >= target;

  /// Cuánto ha puesto cada persona.
  Map<String, int> get byMember => {
    for (final m in members)
      m.id: contributions
          .where((c) => c.personId == m.id)
          .fold(0, (s, c) => s + c.amount),
  };

  /// Cuánto le tocaría a cada una para llegar, en partes iguales.
  int get fairShare => members.isEmpty ? 0 : (target / members.length).ceil();

  Person? member(String id) => members.where((m) => m.id == id).firstOrNull;

  SharedGoal withContribution(SharedContribution c) =>
      _with([c, ...contributions]);

  /// La misma sin [c]: vuelve a como estaba antes de separarlo.
  SharedGoal withoutContribution(SharedContribution c) => _with([
    for (final other in contributions)
      if (!identical(other, c)) other,
  ]);

  SharedGoal _with(List<SharedContribution> contributions) => SharedGoal(
    id: id,
    name: name,
    target: target,
    members: members,
    contributions: contributions,
    deadline: deadline,
  );
}

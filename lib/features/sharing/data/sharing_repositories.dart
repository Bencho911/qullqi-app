import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/data/latency.dart';
import 'package:inti/core/data/memory_list.dart';
import 'package:inti/features/sharing/domain/sharing.dart';

/// "Tú" siempre va de primero en un grupo.
const Person _me = Person(id: meId, name: 'Tú');

List<Person> _people(List<String> names, String prefix) => [
  _me,
  for (final (i, n) in names.indexed) Person(id: '$prefix-$i', name: n.trim()),
];

/// Lo que salió de cada solicitud con número. Repetirla devuelve lo mismo, como
/// lo hará el servidor: si la respuesta se pierde, reintentar no guarda otro
/// igual.
class _Requests {
  final _made = <String, Object>{};

  /// Lo que ya salió de [id] o, si es la primera vez, lo que guarde [save].
  T once<T extends Object>(String? id, T Function() save) {
    if (id == null) return save();
    if (_made[id] case final T done) return done;
    return _made[id] = save();
  }
}

// ---------------------------------------------------------------------------
// Grupos
// ---------------------------------------------------------------------------

/// Grupos, sus gastos y sus pagos.
///
/// Lo que se crea acepta un `requestId`: repetir la misma solicitud devuelve lo
/// que ya se guardó en vez de otro igual.
abstract interface class GroupsRepository {
  Stream<List<SharedGroup>> watchGroups();
  Stream<List<SharedExpense>> watchExpenses();
  Stream<List<Settlement>> watchSettlements();

  Future<SharedGroup> createGroup({
    required String name,
    required GroupKind kind,
    required List<String> otherMembers,
    String? requestId,
  });

  /// Agrega a alguien: cuenta para los gastos que vengan, no para los de antes.
  ///
  /// Quien ya estuvo en el grupo vuelve con sus cuentas, como con
  /// [restoreMember]: nadie queda dos veces con el mismo nombre.
  Future<void> addMember({required String groupId, required String name});

  /// Saca a alguien. Sus gastos y lo que falta por pagar siguen en las
  /// cuentas; solo deja de aparecer en los gastos nuevos.
  Future<void> removeMember({
    required String groupId,
    required String personId,
  });

  /// Deshace [removeMember].
  Future<void> restoreMember({
    required String groupId,
    required String personId,
  });

  /// Reparte en partes iguales entre [participants] o, si no es igual para
  /// todos, según [shares], que tiene que sumar [amount].
  Future<SharedExpense> addExpense({
    required String groupId,
    required String title,
    required int amount,
    required String paidBy,
    required List<String> participants,
    Map<String, int>? shares,
    String? requestId,
  });

  Future<void> deleteExpense(String id);

  /// Deshace [deleteExpense]: el gasto vuelve igual y con su fecha.
  Future<void> restoreExpense(String id);

  /// [from] le pagó [amount] a [to].
  Future<void> settle({
    required String groupId,
    required String from,
    required String to,
    required int amount,
    String? requestId,
  });

  /// Anota varios pagos de una vez: todos o ninguno. Devuelve lo anotado para
  /// poder deshacerlo.
  Future<List<Settlement>> settleAll({
    required String groupId,
    required List<Transfer> transfers,
    String? requestId,
  });

  /// Borra pagos anotados: vuelve a deberse lo que cubrían.
  Future<void> deleteSettlements(Set<String> ids);

  /// Deshace [deleteSettlements]: los pagos vuelven iguales y con su fecha.
  Future<void> restoreSettlements(Set<String> ids);

  Future<void> deleteGroup(String id);
}

final groupsRepositoryProvider = Provider<GroupsRepository>((ref) {
  final repo = MockGroupsRepository(
    now: ref.watch(clockProvider),
    latency: ref.watch(mockLatencyProvider),
    demo: ref.watch(demoDataProvider),
  );
  ref.onDispose(repo.dispose);
  return repo;
});

final groupsProvider = StreamProvider<List<SharedGroup>>(
  (ref) => ref.watch(groupsRepositoryProvider).watchGroups(),
);

final sharedExpensesProvider = StreamProvider<List<SharedExpense>>(
  (ref) => ref.watch(groupsRepositoryProvider).watchExpenses(),
);

final settlementsProvider = StreamProvider<List<Settlement>>(
  (ref) => ref.watch(groupsRepositoryProvider).watchSettlements(),
);

class MockGroupsRepository implements GroupsRepository {
  MockGroupsRepository({
    required this.now,
    required this.latency,
    bool demo = true,
  }) : _groups = MemoryList(
         initial: demo ? _seedGroups(now()) : const [],
         latency: latency,
       ),
       _expenses = _Undoable(
         MemoryList(
           initial: demo ? _seedExpenses(now()) : const [],
           latency: latency,
         ),
         (e) => e.id,
       ),
       _settlements = _Undoable(
         MemoryList(initial: [], latency: latency),
         (s) => s.id,
       );

  final DateTime Function() now;
  final Duration latency;
  final MemoryList<SharedGroup> _groups;
  final _Undoable<SharedExpense> _expenses;
  final _Undoable<Settlement> _settlements;
  final _requests = _Requests();
  int _seq = 0;

  @override
  Stream<List<SharedGroup>> watchGroups() => _groups.watch();

  @override
  Stream<List<SharedExpense>> watchExpenses() => _expenses.watch();

  @override
  Stream<List<Settlement>> watchSettlements() => _settlements.watch();

  @override
  Future<SharedGroup> createGroup({
    required String name,
    required GroupKind kind,
    required List<String> otherMembers,
    String? requestId,
  }) async {
    await _groups.roundTrip();
    return _requests.once<SharedGroup>(requestId, () {
      final id = 'g-new-${_seq++}';
      final group = SharedGroup(
        id: id,
        name: name.trim(),
        kind: kind,
        members: _people(otherMembers, id),
        createdAt: dateOnly(now()),
      );
      _groups.prepend(group);
      return group;
    });
  }

  Future<void> _changeGroup(
    String id,
    SharedGroup Function(SharedGroup) change,
  ) async {
    await _groups.roundTrip();
    _groups.update((g) => g.id == id, change);
  }

  @override
  Future<void> addMember({required String groupId, required String name}) =>
      _changeGroup(groupId, (g) {
        if (g.memberNamed(name) != null) return g;
        return g.withMember(
          g.formerNamed(name) ??
              Person(id: '$groupId-p${_seq++}', name: name.trim()),
        );
      });

  @override
  Future<void> removeMember({
    required String groupId,
    required String personId,
  }) => _changeGroup(groupId, (g) => g.withoutMember(personId));

  @override
  Future<void> restoreMember({
    required String groupId,
    required String personId,
  }) => _changeGroup(groupId, (g) {
    final person = g.member(personId);
    return person == null ? g : g.withMember(person);
  });

  @override
  Future<SharedExpense> addExpense({
    required String groupId,
    required String title,
    required int amount,
    required String paidBy,
    required List<String> participants,
    Map<String, int>? shares,
    String? requestId,
  }) async {
    final split = shares ?? splitEvenly(amount, participants);
    if (split.values.fold(0, (sum, v) => sum + v) != amount) {
      throw ArgumentError.value(shares, 'shares', 'No suma $amount');
    }
    await _expenses.roundTrip();
    return _requests.once<SharedExpense>(requestId, () {
      final e = SharedExpense(
        id: 'e-new-${_seq++}',
        groupId: groupId,
        title: title.trim(),
        amount: amount,
        paidBy: paidBy,
        shares: split,
        date: dateOnly(now()),
      );
      _expenses.prepend(e);
      return e;
    });
  }

  @override
  Future<void> deleteExpense(String id) => _expenses.remove({id});

  @override
  Future<void> restoreExpense(String id) => _expenses.restore({id});

  @override
  Future<void> settle({
    required String groupId,
    required String from,
    required String to,
    required int amount,
    String? requestId,
  }) => settleAll(
    groupId: groupId,
    transfers: [Transfer(from: from, to: to, amount: amount)],
    requestId: requestId,
  );

  @override
  Future<List<Settlement>> settleAll({
    required String groupId,
    required List<Transfer> transfers,
    String? requestId,
  }) async {
    await _settlements.roundTrip();
    return _requests.once<List<Settlement>>(requestId, () {
      final today = dateOnly(now());
      return [
        for (final t in transfers)
          Settlement(
            id: 's-new-${_seq++}',
            groupId: groupId,
            from: t.from,
            to: t.to,
            amount: t.amount,
            date: today,
          ),
      ]..forEach(_settlements.prepend);
    });
  }

  @override
  Future<void> deleteSettlements(Set<String> ids) => _settlements.remove(ids);

  @override
  Future<void> restoreSettlements(Set<String> ids) => _settlements.restore(ids);

  @override
  Future<void> deleteGroup(String id) async {
    await _groups.roundTrip();
    _groups.removeWhere((g) => g.id == id);
    _expenses.removeWhere((e) => e.groupId == id);
    _settlements.removeWhere((s) => s.groupId == id);
  }

  void dispose() {
    _groups.dispose();
    _expenses.dispose();
    _settlements.dispose();
  }

  static List<SharedGroup> _seedGroups(DateTime now) {
    final today = dateOnly(now);
    return [
      SharedGroup(
        id: 'g-casa',
        name: 'Casa',
        kind: GroupKind.home,
        members: const [
          _me,
          Person(id: 'casa-laura', name: 'Laura'),
        ],
        createdAt: today.subtract(const Duration(days: 120)),
      ),
      SharedGroup(
        id: 'g-viaje',
        name: 'Viaje a Cartagena',
        kind: GroupKind.trip,
        members: const [
          _me,
          Person(id: 'viaje-laura', name: 'Laura'),
          Person(id: 'viaje-andres', name: 'Andrés'),
        ],
        createdAt: today.subtract(const Duration(days: 20)),
      ),
    ];
  }

  static List<SharedExpense> _seedExpenses(DateTime now) {
    final today = dateOnly(now);
    DateTime d(int ago) => today.subtract(Duration(days: ago));
    return [
      SharedExpense.equal(
        id: 'e-3',
        groupId: 'g-viaje',
        title: 'Cena de despedida',
        amount: 210000,
        paidBy: meId,
        participants: const [meId, 'viaje-laura', 'viaje-andres'],
        date: d(2),
      ),
      SharedExpense.equal(
        id: 'e-2',
        groupId: 'g-viaje',
        title: 'Hotel',
        amount: 900000,
        paidBy: 'viaje-laura',
        participants: const [meId, 'viaje-laura', 'viaje-andres'],
        date: d(6),
      ),
      SharedExpense.equal(
        id: 'e-1',
        groupId: 'g-casa',
        title: 'Mercado de la semana',
        amount: 240000,
        paidBy: meId,
        participants: const [meId, 'casa-laura'],
        date: d(3),
      ),
      SharedExpense.equal(
        id: 'e-0',
        groupId: 'g-casa',
        title: 'Servicios (agua y luz)',
        amount: 180000,
        paidBy: 'casa-laura',
        participants: const [meId, 'casa-laura'],
        date: d(8),
      ),
    ];
  }
}

/// Lista en memoria donde eliminar se puede deshacer: lo eliminado se esconde,
/// y al restaurarlo vuelve igual y en su lugar.
class _Undoable<T> {
  _Undoable(this._list, this._idOf);

  final MemoryList<T> _list;
  final String Function(T) _idOf;
  final Set<String> _hidden = {};

  Stream<List<T>> watch() => _list.watch().map(
    (all) => [
      for (final item in all)
        if (!_hidden.contains(_idOf(item))) item,
    ],
  );

  Future<void> roundTrip() => _list.roundTrip();

  void prepend(T item) => _list.prepend(item);

  void update(bool Function(T) test, T Function(T) change) =>
      _list.update(test, change);

  void removeWhere(bool Function(T) test) => _list.removeWhere(test);

  Future<void> remove(Set<String> ids) async {
    await _list.roundTrip();
    _hidden.addAll(ids);
    _announce();
  }

  Future<void> restore(Set<String> ids) async {
    await _list.roundTrip();
    _hidden.removeAll(ids);
    _announce();
  }

  /// Vuelve a emitir la lista, ya sin lo escondido.
  void _announce() => _list.update((_) => false, (item) => item);

  void dispose() => _list.dispose();
}

// ---------------------------------------------------------------------------
// Deudas entre personas
// ---------------------------------------------------------------------------

/// Deudas con otras personas, fuera de los grupos.
///
/// Con `requestId`, repetir la misma solicitud devuelve lo que ya se anotó en
/// vez de anotarlo otra vez.
abstract interface class DebtsRepository {
  Stream<List<PersonDebt>> watch();

  /// [date] es desde cuándo se debe; por defecto, hoy.
  Future<PersonDebt> add({
    required String person,
    required int amount,
    required DebtDirection direction,
    required String concept,
    DateTime? date,
    String? requestId,
  });

  /// Anota varias deudas de una vez: todas o ninguna, nada queda a medias.
  Future<List<PersonDebt>> addAll(List<DebtDraft> drafts, {String? requestId});

  /// La deja pagada (hoy, o el día [on]). Si ya lo estaba, no cambia nada.
  Future<void> markSettled(String id, {DateTime? on});

  /// Deshace [markSettled]: la deuda vuelve a estar pendiente.
  Future<void> reopen(String id);
  Future<void> delete(String id);

  /// Deshace [delete]: la deuda vuelve igual y con su fecha.
  Future<void> restore(String id);
}

final debtsRepositoryProvider = Provider<DebtsRepository>((ref) {
  final repo = MockDebtsRepository(
    now: ref.watch(clockProvider),
    latency: ref.watch(mockLatencyProvider),
    demo: ref.watch(demoDataProvider),
  );
  ref.onDispose(repo.dispose);
  return repo;
});

final personDebtsProvider = StreamProvider<List<PersonDebt>>(
  (ref) => ref.watch(debtsRepositoryProvider).watch(),
);

class MockDebtsRepository implements DebtsRepository {
  MockDebtsRepository({
    required this.now,
    required this.latency,
    bool demo = true,
  }) : _store = _Undoable(
         MemoryList(initial: demo ? _seed(now()) : const [], latency: latency),
         (d) => d.id,
       );

  final DateTime Function() now;
  final Duration latency;
  final _Undoable<PersonDebt> _store;
  final _requests = _Requests();
  int _seq = 0;

  @override
  Stream<List<PersonDebt>> watch() => _store.watch();

  @override
  Future<PersonDebt> add({
    required String person,
    required int amount,
    required DebtDirection direction,
    required String concept,
    DateTime? date,
    String? requestId,
  }) async {
    final added = await addAll([
      DebtDraft(
        person: person,
        amount: amount,
        direction: direction,
        concept: concept,
        date: date,
      ),
    ], requestId: requestId);
    return added.single;
  }

  @override
  Future<List<PersonDebt>> addAll(
    List<DebtDraft> drafts, {
    String? requestId,
  }) async {
    // Una sola ida y vuelta: o llega todo o no se anota nada.
    await _store.roundTrip();
    return _requests.once<List<PersonDebt>>(requestId, () {
      final debts = [
        for (final d in drafts)
          PersonDebt(
            id: 'd-new-${_seq++}',
            person: d.person.trim(),
            amount: d.amount,
            direction: d.direction,
            concept: d.concept.trim(),
            date: dateOnly(d.date ?? now()),
          ),
      ];
      debts.reversed.forEach(_store.prepend);
      return debts;
    });
  }

  @override
  Future<void> markSettled(String id, {DateTime? on}) async {
    await _store.roundTrip();
    final t = dateOnly(on ?? now());
    _store.update((d) => d.id == id && !d.settled, (d) => d.settle(t));
  }

  @override
  Future<void> reopen(String id) async {
    await _store.roundTrip();
    _store.update((d) => d.id == id, (d) => d.reopen());
  }

  @override
  Future<void> delete(String id) => _store.remove({id});

  @override
  Future<void> restore(String id) => _store.restore({id});

  void dispose() => _store.dispose();

  static List<PersonDebt> _seed(DateTime now) {
    final today = dateOnly(now);
    DateTime d(int ago) => today.subtract(Duration(days: ago));
    return [
      PersonDebt(
        id: 'd-2',
        person: 'Andrés',
        amount: 45000,
        direction: DebtDirection.theyOweMe,
        concept: 'Almuerzo del viernes',
        date: d(4),
      ),
      PersonDebt(
        id: 'd-1',
        person: 'Laura',
        amount: 30000,
        direction: DebtDirection.iOwe,
        concept: 'Entradas al cine',
        date: d(9),
      ),
      PersonDebt(
        id: 'd-0',
        person: 'Juan Pérez',
        amount: 150000,
        direction: DebtDirection.theyOweMe,
        concept: 'Préstamo',
        date: d(40),
        settledOn: d(12),
      ),
    ];
  }
}

// ---------------------------------------------------------------------------
// Metas compartidas
// ---------------------------------------------------------------------------

/// Metas que se ahorran entre varias personas.
///
/// Con `requestId`, repetir la misma solicitud no crea otra meta ni anota la
/// plata dos veces.
abstract interface class SharedGoalsRepository {
  Stream<List<SharedGoal>> watch();

  Future<SharedGoal> create({
    required String name,
    required int target,
    required List<String> otherMembers,
    String? requestId,
  });

  Future<void> contribute(
    String goalId,
    String personId,
    int amount, {
    String? requestId,
  });

  /// Deshace [contribute]: quita de la meta lo que se separó con ese
  /// [requestId]. Repetirlo no quita nada más, y ese número ya no vuelve a
  /// servir para separar: un intento que llegue tarde tampoco cuenta.
  Future<void> undoContribution(String goalId, {required String requestId});
  Future<void> delete(String id);
}

final sharedGoalsRepositoryProvider = Provider<SharedGoalsRepository>((ref) {
  final repo = MockSharedGoalsRepository(
    now: ref.watch(clockProvider),
    latency: ref.watch(mockLatencyProvider),
    demo: ref.watch(demoDataProvider),
  );
  ref.onDispose(repo.dispose);
  return repo;
});

final sharedGoalsProvider = StreamProvider<List<SharedGoal>>(
  (ref) => ref.watch(sharedGoalsRepositoryProvider).watch(),
);

class MockSharedGoalsRepository implements SharedGoalsRepository {
  MockSharedGoalsRepository({
    required this.now,
    required this.latency,
    bool demo = true,
  }) : _store = MemoryList(
         initial: demo ? _seed(now()) : const [],
         latency: latency,
       );

  final DateTime Function() now;
  final Duration latency;
  final MemoryList<SharedGoal> _store;
  final _requests = _Requests();
  int _seq = 0;

  @override
  Stream<List<SharedGoal>> watch() => _store.watch();

  @override
  Future<SharedGoal> create({
    required String name,
    required int target,
    required List<String> otherMembers,
    String? requestId,
  }) async {
    await _store.roundTrip();
    return _requests.once<SharedGoal>(requestId, () {
      final id = 'sg-new-${_seq++}';
      final goal = SharedGoal(
        id: id,
        name: name.trim(),
        target: target,
        members: _people(otherMembers, id),
        contributions: const [],
      );
      _store.prepend(goal);
      return goal;
    });
  }

  @override
  Future<void> contribute(
    String goalId,
    String personId,
    int amount, {
    String? requestId,
  }) async {
    await _store.roundTrip();
    _requests.once(requestId, () {
      final c = SharedContribution(
        personId: personId,
        amount: amount,
        date: dateOnly(now()),
      );
      _store.update((g) => g.id == goalId, (g) => g.withContribution(c));
      return c;
    });
  }

  @override
  Future<void> undoContribution(
    String goalId, {
    required String requestId,
  }) async {
    await _store.roundTrip();
    // Si nunca llegó, el número queda usado con algo que no está en la meta.
    final undone = _requests.once(
      requestId,
      () => SharedContribution(personId: '', amount: 0, date: now()),
    );
    _store.update((g) => g.id == goalId, (g) => g.withoutContribution(undone));
  }

  @override
  Future<void> delete(String id) async {
    await _store.roundTrip();
    _store.removeWhere((g) => g.id == id);
  }

  void dispose() => _store.dispose();

  static List<SharedGoal> _seed(DateTime now) {
    final today = dateOnly(now);
    return [
      SharedGoal(
        id: 'sg-sai',
        name: 'Viaje a San Andrés',
        target: 6000000,
        members: const [
          _me,
          Person(id: 'sg-sai-laura', name: 'Laura'),
        ],
        deadline: DateTime(today.year + 1, 3),
        contributions: [
          SharedContribution(
            personId: meId,
            amount: 1200000,
            date: today.subtract(const Duration(days: 10)),
          ),
          SharedContribution(
            personId: 'sg-sai-laura',
            amount: 900000,
            date: today.subtract(const Duration(days: 6)),
          ),
        ],
      ),
    ];
  }
}

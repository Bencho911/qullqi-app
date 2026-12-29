import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/features/sharing/data/sharing_overview.dart';
import 'package:inti/features/sharing/data/sharing_repositories.dart';
import 'package:inti/features/sharing/domain/sharing.dart';

void main() {
  final now = DateTime(2026, 10, 24, 14, 45);

  group('Grupos', () {
    late MockGroupsRepository repo;
    setUp(() {
      repo = MockGroupsRepository(now: () => now, latency: Duration.zero);
    });
    tearDown(() => repo.dispose());

    test('un gasto eliminado vuelve igual y en su lugar', () async {
      final before = await repo.watchExpenses().first;
      await repo.deleteExpense('e-2');
      expect(
        (await repo.watchExpenses().first).map((e) => e.id),
        isNot(contains('e-2')),
      );
      await repo.restoreExpense('e-2');
      expect(await repo.watchExpenses().first, before);
    });

    test('un reparto que no suma el total no se guarda', () async {
      await expectLater(
        repo.addExpense(
          groupId: 'g-casa',
          title: 'Gas',
          amount: 60000,
          paidBy: meId,
          participants: const [meId, 'casa-laura'],
          shares: const {meId: 20000, 'casa-laura': 30000},
        ),
        throwsArgumentError,
      );
      expect(await repo.watchExpenses().first, hasLength(4));
    });

    test('varios pagos se anotan juntos y se pueden borrar juntos', () async {
      final done = await repo.settleAll(
        groupId: 'g-viaje',
        transfers: const [
          Transfer(from: 'viaje-andres', to: 'viaje-laura', amount: 370000),
          Transfer(from: meId, to: 'viaje-laura', amount: 160000),
        ],
      );
      expect(await repo.watchSettlements().first, hasLength(2));
      final ids = {for (final s in done) s.id};
      await repo.deleteSettlements(ids);
      expect(await repo.watchSettlements().first, isEmpty);
      // Al deshacerlo vuelven los mismos, no unos nuevos con fecha de hoy.
      await repo.restoreSettlements(ids);
      expect(await repo.watchSettlements().first, unorderedEquals(done));
    });

    test('sacar a alguien y deshacerlo no lo repite', () async {
      Future<SharedGroup> trip() async =>
          (await repo.watchGroups().first).firstWhere((g) => g.id == 'g-viaje');
      await repo.removeMember(groupId: 'g-viaje', personId: 'viaje-andres');
      expect((await trip()).members, hasLength(2));
      expect((await trip()).former.single.name, 'Andrés');
      await repo.restoreMember(groupId: 'g-viaje', personId: 'viaje-andres');
      expect((await trip()).members, hasLength(3));
      expect((await trip()).former, isEmpty);
      await repo.addMember(groupId: 'g-viaje', name: ' Sara ');
      expect((await trip()).members.last.name, 'Sara');
    });

    test('agregar a quien ya estuvo devuelve a la misma persona', () async {
      Future<SharedGroup> trip() async =>
          (await repo.watchGroups().first).firstWhere((g) => g.id == 'g-viaje');
      for (final name in ['Andrés', 'andres', ' ANDRÉS ']) {
        await repo.removeMember(groupId: 'g-viaje', personId: 'viaje-andres');
        await repo.addMember(groupId: 'g-viaje', name: name);
        // El mismo id: sus gastos y lo que falta por pagar siguen siendo suyos.
        expect((await trip()).members.last.id, 'viaje-andres', reason: name);
        expect((await trip()).members.last.name, 'Andrés');
        expect((await trip()).members, hasLength(3));
        expect((await trip()).former, isEmpty);
      }
      final a = GroupAccount.of(
        await trip(),
        await repo.watchExpenses().first,
        const [],
      );
      expect(a.balances, hasLength(3));
      expect(a.balances['viaje-andres'], -370000);
    });

    test('nadie queda dos veces en un grupo', () async {
      Future<SharedGroup> home() async =>
          (await repo.watchGroups().first).firstWhere((g) => g.id == 'g-casa');
      await repo.addMember(groupId: 'g-casa', name: 'LAURA');
      expect((await home()).members, hasLength(2));
      // Volver a pedir lo mismo, porque la respuesta se perdió.
      await repo.addMember(groupId: 'g-casa', name: 'Sara');
      await repo.addMember(groupId: 'g-casa', name: 'Sara');
      expect((await home()).members, hasLength(3));
      await repo.removeMember(groupId: 'g-casa', personId: 'casa-laura');
      await repo.restoreMember(groupId: 'g-casa', personId: 'casa-laura');
      await repo.restoreMember(groupId: 'g-casa', personId: 'casa-laura');
      expect((await home()).members.map((m) => m.label), [
        'Tú',
        'Sara',
        'Laura',
      ]);
    });

    test('repetir una solicitud devuelve lo que ya quedó', () async {
      Future<SharedGroup> create(String? id) => repo.createGroup(
        name: 'Oficina',
        kind: GroupKind.event,
        otherMembers: const ['Marta'],
        requestId: id,
      );
      final group = await create('a');
      expect(await create('a'), same(group));
      expect(await repo.watchGroups().first, hasLength(3));
      expect((await create('b')).id, isNot(group.id));

      Future<SharedExpense> spend(String? id) => repo.addExpense(
        groupId: group.id,
        title: 'Taxi',
        amount: 20000,
        paidBy: meId,
        participants: [for (final m in group.members) m.id],
        requestId: id,
      );
      final expense = await spend('c');
      expect(await spend('c'), same(expense));
      expect(await repo.watchExpenses().first, hasLength(5));
      // Sin número, cada una es otra: dos taxis iguales existen.
      await spend(null);
      await spend(null);
      expect(await repo.watchExpenses().first, hasLength(7));

      Future<void> pay(String id) => repo.settle(
        groupId: group.id,
        from: group.members.last.id,
        to: meId,
        amount: 10000,
        requestId: id,
      );
      await pay('d');
      await pay('d');
      expect(await repo.watchSettlements().first, hasLength(1));
      await pay('e');
      expect(await repo.watchSettlements().first, hasLength(2));
    });
  });

  group('Deudas', () {
    late MockDebtsRepository repo;
    setUp(() {
      repo = MockDebtsRepository(now: () => now, latency: Duration.zero);
    });
    tearDown(() => repo.dispose());

    test('varias se anotan en el orden en que se escribieron', () async {
      final added = await repo.addAll([
        for (final person in ['Ana', 'Beto', 'Caro'])
          DebtDraft(
            person: person,
            amount: 82500,
            direction: DebtDirection.theyOweMe,
          ),
      ]);
      expect(added.map((d) => d.person), ['Ana', 'Beto', 'Caro']);
      final all = await repo.watch().first;
      expect(all.take(3), added);
      expect(all, hasLength(6));
    });

    test('repetir una solicitud no las anota otra vez', () async {
      Future<List<PersonDebt>> add(String id) => repo.addAll(const [
        DebtDraft(
          person: 'Ana',
          amount: 10000,
          direction: DebtDirection.theyOweMe,
        ),
        DebtDraft(
          person: 'Beto',
          amount: 10000,
          direction: DebtDirection.theyOweMe,
        ),
      ], requestId: id);
      final added = await add('a');
      expect(await add('a'), same(added));
      expect(await repo.watch().first, hasLength(5));
      await add('b');
      expect(await repo.watch().first, hasLength(7));
    });

    test('se puede decir desde cuándo', () async {
      final d = await repo.add(
        person: 'Mamá',
        amount: 80000,
        direction: DebtDirection.iOwe,
        concept: '',
        date: DateTime(2026, 10, 3, 18),
      );
      expect(d.date, DateTime(2026, 10, 3));
    });

    test('pagada conserva el día en que se pagó', () async {
      Future<DateTime?> settledOn(String id) async =>
          (await repo.watch().first).firstWhere((d) => d.id == id).settledOn;
      final first = await settledOn('d-0');
      expect(first, DateTime(2026, 10, 12));
      // Decirlo otra vez no la pasa a hoy.
      await repo.markSettled('d-0');
      expect(await settledOn('d-0'), first);
      // Se había marcado como pendiente por error: vuelve con su día.
      await repo.reopen('d-0');
      await repo.markSettled('d-0', on: first);
      expect(await settledOn('d-0'), first);
      await repo.markSettled('d-2');
      expect(await settledOn('d-2'), DateTime(2026, 10, 24));
    });

    test('marcarla como pagada y eliminarla se pueden deshacer', () async {
      final before = await repo.watch().first;
      await repo.markSettled('d-2');
      expect((await repo.watch().first).first.settled, isTrue);
      await repo.reopen('d-2');
      expect((await repo.watch().first).first.settled, isFalse);
      await repo.delete('d-2');
      expect(await repo.watch().first, hasLength(2));
      await repo.restore('d-2');
      expect(
        (await repo.watch().first).map((d) => d.id),
        before.map((d) => d.id),
      );
    });
  });

  test(
    'repetir una solicitud no repite una meta ni lo que se separa',
    () async {
      final repo = MockSharedGoalsRepository(
        now: () => now,
        latency: Duration.zero,
      );
      addTearDown(repo.dispose);
      Future<SharedGoal> create(String id) => repo.create(
        name: 'Regalo',
        target: 300000,
        otherMembers: const ['Laura'],
        requestId: id,
      );
      final goal = await create('a');
      expect((await create('a')).id, goal.id);
      expect(await repo.watch().first, hasLength(2));
      await repo.contribute(goal.id, meId, 50000, requestId: 'b');
      await repo.contribute(goal.id, meId, 50000, requestId: 'b');
      expect((await repo.watch().first).first.saved, 50000);
      await repo.contribute(goal.id, meId, 50000, requestId: 'c');
      expect((await repo.watch().first).first.saved, 100000);
    },
  );

  test('deshacer lo que se separó quita eso, y una sola vez', () async {
    final repo = MockSharedGoalsRepository(
      now: () => now,
      latency: Duration.zero,
    );
    addTearDown(repo.dispose);
    Future<SharedGoal> goal() async => (await repo.watch().first).single;
    final before = await goal();
    // Dos iguales, del mismo día: se quita la que se anotó por error.
    await repo.contribute('sg-sai', meId, 50000, requestId: 'a');
    final first = (await goal()).contributions.first;
    await repo.contribute('sg-sai', meId, 50000, requestId: 'b');
    expect((await goal()).saved, before.saved + 100000);
    await repo.undoContribution('sg-sai', requestId: 'b');
    // La respuesta se perdió y se pide otra vez.
    await repo.undoContribution('sg-sai', requestId: 'b');
    expect((await goal()).contributions, [first, ...before.contributions]);
    // Ni un intento que llegue tarde: con ese número ya no se separa.
    await repo.contribute('sg-sai', meId, 50000, requestId: 'b');
    expect((await goal()).saved, before.saved + 50000);
    await repo.undoContribution('sg-sai', requestId: 'a');
    expect((await goal()).contributions, before.contributions);
    expect((await goal()).deadline, before.deadline);
    // Y al revés: se deshizo antes de que llegara.
    await repo.undoContribution('sg-sai', requestId: 'c');
    await repo.contribute('sg-sai', meId, 50000, requestId: 'c');
    expect((await goal()).saved, before.saved);
  });

  group('Con quiénes has compartido algo', () {
    test('cada persona sale una vez, y de último quien salió', () async {
      final container = ProviderContainer(
        overrides: [
          groupsProvider.overrideWith(
            (_) => Stream.value([
              SharedGroup(
                id: 'g',
                name: 'Casa',
                kind: GroupKind.home,
                members: const [
                  Person(id: meId, name: 'Tú'),
                  Person(id: '1', name: 'Inés'),
                ],
                former: const [
                  Person(id: '2', name: 'Raúl'),
                  Person(id: '3', name: 'ines'),
                ],
                createdAt: now,
              ),
            ]),
          ),
          personDebtsProvider.overrideWith(
            (_) => Stream.value([
              PersonDebt(
                id: 'd',
                person: 'Andres',
                amount: 1000,
                direction: DebtDirection.iOwe,
                concept: '',
                date: now,
              ),
            ]),
          ),
          sharedGoalsProvider.overrideWith(
            (_) => Stream.value(const [
              SharedGoal(
                id: 'm',
                name: 'Viaje',
                target: 1000,
                members: [
                  Person(id: meId, name: 'Tú'),
                  Person(id: '4', name: 'Andrés'),
                ],
                contributions: [],
              ),
            ]),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.listen(knownPeopleProvider, (_, _) {});
      await container.read(groupsProvider.future);
      await container.read(personDebtsProvider.future);
      await container.read(sharedGoalsProvider.future);
      expect(container.read(knownPeopleProvider), ['Inés', 'Andres', 'Raúl']);
    });
  });

  group('Todo lo que tienes con otras personas', () {
    PersonDebt debt(String person, int amount, DebtDirection side) =>
        PersonDebt(
          id: '$person$amount',
          person: person,
          amount: amount,
          direction: side,
          concept: '',
          date: now,
        );

    test('suma grupos y deudas, y ordena de mayor a menor', () async {
      final groups = MockGroupsRepository(
        now: () => now,
        latency: Duration.zero,
      );
      final expenses = await groups.watchExpenses().first;
      final debts = await MockDebtsRepository(
        now: () => now,
        latency: Duration.zero,
      ).watch().first;
      final o = SharingOverview.of([
        for (final g in await groups.watchGroups().first)
          GroupAccount.of(g, expenses, const []),
      ], debts);
      expect(o.totals.owedToMe, 75000);
      expect(o.totals.iOwe, 190000);
      expect(o.open.map((a) => (a.name, a.net)), [
        ('Viaje a Cartagena', -160000),
        ('Andrés', 45000),
        ('Casa', 30000),
        ('Laura', -30000),
      ]);
    });

    test('varias deudas con la misma persona son una sola cuenta', () {
      final o = SharingOverview.of(const [], [
        debt('Ángela', 50000, DebtDirection.theyOweMe),
        debt('angela', 20000, DebtDirection.iOwe),
        debt('Beto', 10000, DebtDirection.theyOweMe),
        debt('Beto', 10000, DebtDirection.iOwe),
      ]);
      // Con Beto están a mano: no hay nada que cobrar ni que pagar.
      expect(o.open.map((a) => (a.name, a.net)), [('Ángela', 30000)]);
      expect(o.open.single.debts, hasLength(2));
    });

    test('si falla una fuente no hay cifra a medias', () async {
      final container = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          sharedExpensesProvider.overrideWith(
            (ref) => Stream.error(Exception('sin conexión')),
          ),
        ],
      );
      addTearDown(container.dispose);
      final sub = container.listen(sharingOverviewProvider, (_, _) {});
      // Con el equipo cargado puede tardar: espera la falla, no un rato fijo.
      for (var i = 0; i < 200 && !sub.read().hasError; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(sub.read().hasError, isTrue);
      expect(sub.read().hasValue, isFalse);
    });
  });
}

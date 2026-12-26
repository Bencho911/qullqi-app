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
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(sub.read().hasError, isTrue);
      expect(sub.read().hasValue, isFalse);
    });
  });
}

import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_colors.dart';
import 'package:inti/features/sharing/data/sharing_overview.dart';
import 'package:inti/features/sharing/data/sharing_repositories.dart';
import 'package:inti/features/sharing/domain/sharing.dart';
import 'package:inti/features/sharing/domain/wording.dart';
import 'package:inti/features/sharing/presentation/widgets/person_avatar.dart';

const _me = Person(id: meId, name: 'Tú');
const _laura = Person(id: 'l', name: 'Laura');
const _andres = Person(id: 'a', name: 'Andrés');

void main() {
  final now = DateTime(2026, 10, 24, 14, 45);

  group('Reparto de un gasto', () {
    test('en partes iguales, lo que sobra va a los primeros', () {
      final e = SharedExpense.equal(
        id: 'e',
        groupId: 'g',
        title: 'Cena',
        amount: 100000,
        paidBy: 'a',
        participants: const ['a', 'b', 'c'],
        date: now,
      );
      expect(e.shares, {'a': 33334, 'b': 33333, 'c': 33333});
      expect(e.shares.values.fold(0, (s, v) => s + v), 100000);
    });

    test('entre dos, sin sobrantes', () {
      final e = SharedExpense.equal(
        id: 'e',
        groupId: 'g',
        title: 'Mercado',
        amount: 240000,
        paidBy: 'a',
        participants: const ['a', 'b'],
        date: now,
      );
      expect(e.shares, {'a': 120000, 'b': 120000});
    });

    test('con un valor propio, lo demás se reparte entre el resto', () {
      final s = ExpenseSplit.of(
        amount: 100000,
        people: const ['a', 'b', 'c'],
        fixed: const {'b': 50001},
      );
      expect(s.shares, {'a': 25000, 'b': 50001, 'c': 24999});
      expect(s.exact, isTrue);
    });

    test('si todos tienen valor propio, dice cuánto falta o cuánto sobra', () {
      ExpenseSplit split(int b) => ExpenseSplit.of(
        amount: 100000,
        people: const ['a', 'b'],
        fixed: {'a': 60000, 'b': b},
      );
      expect(split(30000).left, 10000);
      expect(split(45000).left, -5000);
      expect(split(40000).exact, isTrue);
    });

    test('pasarse del total se nota aunque queden personas sin valor', () {
      final s = ExpenseSplit.of(
        amount: 50000,
        people: const ['a', 'b'],
        fixed: const {'a': 70000},
      );
      expect(s.left, -20000);
      expect(s.shares, {'a': 70000, 'b': 0});
    });

    test('siempre suma el total exacto, con cualquier monto y personas', () {
      final random = math.Random(7);
      for (var i = 0; i < 500; i++) {
        final amount = 1 + random.nextInt(99999999);
        final people = [for (var p = 0; p <= random.nextInt(12); p++) 'p$p'];
        final fixed = people.length > 1
            ? {'p0': random.nextInt(amount)}
            : const <String, int>{};
        final s = ExpenseSplit.of(amount: amount, people: people, fixed: fixed);
        expect(s.exact, isTrue);
        expect(s.shares.values.fold(0, (sum, v) => sum + v), amount);
      }
    });

    test('sin nadie no hay reparto', () {
      final s = ExpenseSplit.of(amount: 1000, people: const []);
      expect(s.shares, isEmpty);
      expect(s.exact, isFalse);
    });
  });

  group('Saldos del grupo', () {
    late List<SharedGroup> groups;
    late List<SharedExpense> expenses;
    setUp(() async {
      final repo = MockGroupsRepository(now: () => now, latency: Duration.zero);
      groups = await repo.watchGroups().first;
      expenses = await repo.watchExpenses().first;
    });

    SharedGroup g(String id) => groups.firstWhere((x) => x.id == id);

    test('la casa: Laura te debe lo que cuadra', () {
      final b = balancesOf(g('g-casa'), expenses, const []);
      expect(b[meId], 30000);
      expect(b['casa-laura'], -30000);
    });

    test('el viaje: todos suman cero', () {
      final b = balancesOf(g('g-viaje'), expenses, const []);
      expect(b[meId], -160000);
      expect(b['viaje-laura'], 530000);
      expect(b['viaje-andres'], -370000);
      expect(b.values.fold(0, (s, v) => s + v), 0);
    });

    test('los pagos mínimos para quedar a mano', () {
      final t = simplifyDebts(balancesOf(g('g-viaje'), expenses, const []));
      expect(t, const [
        Transfer(from: 'viaje-andres', to: 'viaje-laura', amount: 370000),
        Transfer(from: meId, to: 'viaje-laura', amount: 160000),
      ]);
    });

    test('un pago ya hecho baja lo que se debe', () {
      final paid = Settlement(
        id: 's',
        groupId: 'g-viaje',
        from: meId,
        to: 'viaje-laura',
        amount: 160000,
        date: now,
      );
      final b = balancesOf(g('g-viaje'), expenses, [paid]);
      expect(b[meId], 0);
      expect(b['viaje-laura'], 370000);
      expect(simplifyDebts(b), hasLength(1));
    });

    test('un grupo a mano no tiene pagos', () {
      expect(simplifyDebts({'a': 0, 'b': 0}), isEmpty);
    });

    test('quien sale del grupo sigue debiendo lo mismo', () {
      final without = g('g-viaje').withoutMember('viaje-andres');
      expect(without.members, hasLength(2));
      expect(without.member('viaje-andres')?.name, 'Andrés');
      final a = GroupAccount.of(without, expenses, const []);
      expect(a.balances['viaje-andres'], -370000);
      expect(a.transfers.first.from, 'viaje-andres');
      // Y puede volver sin quedar repetido.
      final back = without.withMember(without.member('viaje-andres')!);
      expect(back.members, hasLength(3));
      expect(back.former, isEmpty);
    });
  });

  group('Dividir una cuenta', () {
    test('con propina', () {
      final s = BillSplit.of(bill: 300000, people: 4, tipPercent: 10);
      expect(s.tip, 30000);
      expect(s.total, 330000);
      expect(s.perPerson, 82500);
    });

    test('lo que no cuadra se sube al peso siguiente', () {
      final s = BillSplit.of(bill: 100000, people: 3);
      expect(s.perPerson, 33334);
      expect(s.perPerson * 3, greaterThanOrEqualTo(100000));
    });

    test('con menos de una persona, paga uno solo', () {
      expect(BillSplit.of(bill: 50000, people: 0).perPerson, 50000);
    });

    test('el mensaje para el grupo dice el total y cuánto pone cada uno', () {
      expect(
        splitMessage(
          BillSplit.of(bill: 300000, people: 4, tipPercent: 10),
          tipPercent: 10,
        ),
        r'La cuenta fue de $300.000 y con propina del 10 % queda en $330.000. '
        r'Entre 4, cada persona pone $82.500.',
      );
      expect(
        splitMessage(BillSplit.of(bill: 90000, people: 3), tipPercent: 0),
        r'La cuenta fue de $90.000. Entre 3, cada persona pone $30.000.',
      );
    });
  });

  group('Deudas y metas (cálculos)', () {
    test('totales de deudas abiertas', () async {
      final debts = await MockDebtsRepository(
        now: () => now,
        latency: Duration.zero,
      ).watch().first;
      final t = DebtTotals.of(debts);
      // Andrés te debe 45.000; tú le debes 30.000 a Laura; lo ya pagado no
      // cuenta.
      expect(t.owedToMe, 45000);
      expect(t.iOwe, 30000);
      expect(t.net, 15000);
    });

    test('una meta compartida', () async {
      final goals = await MockSharedGoalsRepository(
        now: () => now,
        latency: Duration.zero,
      ).watch().first;
      final g = goals.single;
      expect(g.saved, 2100000);
      expect(g.missing, 3900000);
      expect(g.ratio, closeTo(0.35, 1e-9));
      expect(g.byMember[meId], 1200000);
      expect(g.byMember['sg-sai-laura'], 900000);
      expect(g.fairShare, 3000000);
      expect(g.done, isFalse);
    });
  });

  group('Cómo se habla de las personas', () {
    test('"tú" cambia el verbo y la preposición', () {
      expect(paidByLine(_me), 'Pagaste tú');
      expect(paidByLine(_laura), 'Pagó Laura');
      expect(shareLine(_me), 'Te toca a ti');
      expect(shareLine(_laura), 'Le toca a Laura');
      expect(putLine(_me, 5000), r'Separaste $5.000');
      expect(putLine(_laura, 5000), r'Anotamos $5.000 de Laura');
      expect(owesLine(_laura, _me, 45000), r'Laura te debe $45.000');
      expect(owesLine(_me, _laura, 45000), r'Le debes $45.000 a Laura');
      expect(
        owesLine(_andres, _laura, 45000),
        r'Andrés le debe $45.000 a Laura',
      );
      expect(paidBackLine(_laura, _me, 100), r'Laura te pagó $100');
      expect(paidBackLine(_me, _laura), 'Le pagaste a Laura');
      expect(paidBackLine(_andres, _laura), 'Andrés le pagó a Laura');
    });

    test('ninguna frase dice "Tú" como si fuera un nombre', () {
      final lines = [
        for (final from in [_me, _laura])
          for (final to in [_me, _laura])
            if (from.id != to.id) ...[
              owesLine(from, to, 1000),
              paidBackLine(from, to, 1000),
            ],
        paidByLine(_me),
        shareLine(_me),
        putLine(_me, 1000),
        balanceLineOf(_me, -1000),
      ];
      for (final line in lines) {
        expect(line, isNot(contains('Tú')));
      }
    });

    test('los nombres van en orden y tú de último', () {
      expect(namesOf(const [_me, _laura]), 'Laura y\u00A0tú');
      expect(namesOf(const [_me, _laura, _andres]), 'Laura, Andrés y\u00A0tú');
      expect(joinNames(const ['Laura', 'Inés']), 'Laura e\u00A0Inés');
      expect(joinNames(const ['Laura', 'Hilda']), 'Laura e\u00A0Hilda');
      expect(joinNames(const ['Ana']), 'Ana');
      final many = [
        _me,
        for (var i = 1; i <= 6; i++) Person(id: '$i', name: 'P$i'),
      ];
      expect(namesOf(many), 'P1, P2, P3 y 4 más');
    });

    test('de una lista larga se nombran los primeros', () {
      expect(someOf(const ['Casa']), 'Casa');
      expect(someOf(const ['Casa', 'Viaje']), 'Casa y\u00A0Viaje');
      expect(someOf(const ['A', 'B', 'C']), 'A, B y\u00A0C');
      expect(someOf(const ['A', 'B', 'C', 'D', 'E']), 'A, B y 3 más');
    });

    test('un grupo con poco espacio no queda en su artículo', () {
      expect(shortGroupName('Viaje a Cartagena'), 'Viaje');
      expect(shortGroupName('La oficina'), 'Oficina');
      expect(shortGroupName('los de la U'), 'U');
      expect(shortGroupName('Mi casa'), 'Casa');
      expect(shortGroupName('La'), 'La');
    });

    test('los montos se pueden decir en voz alta', () {
      expect(
        balanceSentence(_laura, -30000, pesos: Cop.spoken),
        'Laura: debe 30.000 pesos',
      );
      expect(myBalanceLine(0), 'Estás a mano');
    });

    test('la fecha lleva el año solo si es de otro', () {
      expect(dayOf(DateTime(2026, 10, 24), now), 'hoy');
      expect(onDay(DateTime(2026, 10, 23), now), 'ayer');
      expect(onDay(DateTime(2026, 10, 15), now), 'el 15 de octubre');
      expect(dayOf(DateTime(2025, 10, 15), now), '15 de octubre de 2025');
    });

    test('el recordatorio es amable y dice de qué es', () {
      final debt = PersonDebt(
        id: 'd',
        person: 'Andrés',
        amount: 45000,
        direction: DebtDirection.theyOweMe,
        concept: 'Almuerzo del viernes',
        date: now,
      );
      expect(
        debtReminder(debt),
        r'Hola, Andrés. Te recuerdo los $45.000 (Almuerzo del viernes). Me '
        'los puedes pasar cuando te quede fácil. ¡Gracias!',
      );
    });
  });

  group('Quién es quién', () {
    test('un nombre es el mismo sin tildes, mayúsculas ni espacios', () {
      expect(sameName('Andrés', 'andres'), isTrue);
      expect(sameName('Juan  Pérez ', 'juan perez'), isTrue);
      expect(sameName('Laura', 'Laura Gómez'), isFalse);
      expect(sameName('Ana', 'Anabel'), isFalse);
    });

    test('nadie se agrega a sí mismo', () {
      for (final me in ['Tú', 'tu', 'Yo', ' yo ']) {
        expect(isMyself(me), isTrue, reason: me);
      }
      expect(isMyself('Yolanda'), isFalse);
      expect(isMyself(''), isFalse);
    });

    test('quien ya está en un grupo no entra dos veces', () {
      final group = SharedGroup(
        id: 'g',
        name: 'Casa',
        kind: GroupKind.home,
        members: const [_me, _laura],
        former: const [_andres],
        createdAt: now,
      );
      expect(group.withMember(_laura).members, hasLength(2));
      expect(group.memberNamed('LAURA')?.id, _laura.id);
      expect(group.memberNamed('andres'), isNull);
      expect(group.formerNamed('andres')?.id, _andres.id);
      final back = group.withMember(_andres);
      expect(back.members, hasLength(3));
      expect(back.former, isEmpty);
      expect(back.withMember(_andres).members, hasLength(3));
    });
  });

  group('El color de una persona', () {
    const names = [
      'Laura', 'Andrés', 'Juan Pérez', 'Ana', 'Beto', 'Sara', 'Inés', //
      'María Fernanda', '李雷', '🦊', '  ',
    ];

    test('nunca es verde ni rojo: esos ya significan algo', () {
      for (final name in names) {
        expect(personHue(name), isNot(anyOf(Hue.green, Hue.red)));
      }
    });

    test('es el mismo aunque cambien las mayúsculas o los espacios', () {
      expect(personHue('laura '), personHue('Laura'));
      expect(personHue('andres'), personHue('Andrés'));
      expect(personHue('Laura'), isNot(personHue('Andrés')));
    });

    test('las iniciales aguantan cualquier nombre', () {
      expect(initialsOf('Juan Pérez'), 'JP');
      expect(initialsOf('laura'), 'L');
      expect(initialsOf('🦊'), '🦊');
      expect(initialsOf('  '), '');
    });
  });
}

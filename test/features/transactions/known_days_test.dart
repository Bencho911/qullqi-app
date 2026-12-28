import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/home/domain/forecast.dart';
import 'package:inti/features/home/domain/money_summary.dart';
import 'package:inti/features/planning/domain/plans.dart';
import 'package:inti/features/reports/domain/summaries.dart';
import 'package:inti/features/transactions/domain/known_days.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

/// "Hoy": sábado 24 de octubre de 2026.
final _now = DateTime(2026, 10, 24, 14, 45);

Transaction _spent(
  DateTime date, {
  int amount = 45000,
  bool statement = false,
  String account = 'nequi',
  TransactionSource source = TransactionSource.manual,
}) => Transaction(
  id: '$account-${date.toIso8601String()}-$statement-$amount',
  title: 'Mercado',
  amount: amount,
  kind: TransactionKind.expense,
  accountId: account,
  categoryId: Categories.groceries.id,
  ownership: Ownership.personal,
  date: date,
  source: statement ? TransactionSource.imported : source,
);

/// Un gasto cada día, del día [from] al [to] de un mes.
List<Transaction> _daily(
  int month,
  int from,
  int to, {
  bool statement = false,
}) => [
  for (var d = from; d <= to; d++)
    _spent(DateTime(2026, month, d, 10), statement: statement),
];

KnownDays _known(List<Transaction> all, [DateTime? now]) =>
    KnownDays.of(all, now ?? _now);

/// Lo mismo, traído por el banco de [account].
List<Transaction> _bank(
  int month,
  int from,
  int to, {
  String account = 'nequi',
}) => [
  for (var d = from; d <= to; d++)
    _spent(
      DateTime(2026, month, d, 10),
      account: account,
      source: TransactionSource.synced,
    ),
];

/// Una cuenta de banco; con [stopped], el permiso venció ese día.
Account _account(String id, {DateTime? stopped}) => Account(
  id: id,
  institution: id,
  kind: AccountKind.savings,
  last4: '',
  ownership: Ownership.personal,
  balance: 500000,
  status: stopped == null
      ? ConnectionStatus.connected
      : ConnectionStatus.needsReconnect,
  lastSync: stopped ?? _now,
);

void main() {
  final (sep1, sep30) = (DateTime(2026, 9), DateTime(2026, 9, 30));
  final (oct1, oct31) = (DateTime(2026, 10), DateTime(2026, 10, 31));

  group('De qué días sabe Inti', () {
    test('sin movimientos, de ninguno', () {
      final known = _known(const []);
      expect(known.has(_now), isFalse);
      expect(known.countIn(oct1, _now), 0);
      expect(known.covers(oct1, _now), isFalse);
    });

    test(
      'desde el primero que se anota, aunque después haya días sin gastos',
      () {
        final known = _known([
          _spent(DateTime(2026, 10, 10)),
          _spent(DateTime(2026, 10, 14)),
        ]);
        expect(known.has(DateTime(2026, 10, 9)), isFalse);
        expect(known.has(DateTime(2026, 10, 12)), isTrue);
        expect(known.countIn(oct1, _now), 15);
      },
    );

    test(
      'un gasto viejo que se anotó suelto no cuenta los días que siguieron',
      () {
        // Hoy anotó el café y, de paso, el arriendo que pagó el 1.
        final known = _known([_spent(oct1), _spent(_now)]);
        expect(known.has(DateTime(2026, 10, 12)), isFalse);
        expect(known.countIn(oct1, _now), 1);
      },
    );

    test('quien siempre mueve poco no es alguien que apenas empieza', () {
      final known = _known([
        for (final m in [7, 8, 9, 10]) _spent(DateTime(2026, m, 5)),
      ]);
      expect(known.has(DateTime(2026, 7, 20)), isTrue);
      expect(known.covers(sep1, sep30), isTrue);
    });

    test('quien vuelve después de dos meses empieza otra vez', () {
      final known = _known([
        ..._daily(7, 1, 31),
        ..._daily(10, 20, 24),
        // Una fecha mal puesta no lo cambia.
        _spent(DateTime(2027, 10, 24)),
      ]);
      expect(known.has(DateTime(2026, 9, 15)), isFalse);
      expect(known.countIn(oct1, _now), 5);
      // Un pago al mes no es una ausencia.
      final monthly = _known([
        for (var m = 1; m <= 10; m++) _spent(DateTime(2026, m, 5)),
      ]);
      expect(monthly.has(DateTime(2026, 3)), isTrue);
    });

    test('quien dejó de anotar un mes empieza otra vez al volver', () {
      final known = _known([
        ..._daily(8, 1, 31),
        ..._daily(9, 1, 17),
        ..._daily(10, 18, 24),
        // Una fecha mal puesta no lo cambia.
        _spent(DateTime(2027, 10, 24)),
      ]);
      expect(known.countIn(oct1, _now), 7);
      expect(known.has(DateTime(2026, 9, 17)), isTrue);
      expect(known.has(DateTime(2026, 9, 18)), isFalse);
      // Lo que anotó antes de irse se sigue sabiendo.
      expect(known.covers(DateTime(2026, 8), DateTime(2026, 8, 31)), isTrue);
      expect(known.covers(sep1, sep30), isFalse);
    });

    test('de un banco con el permiso vencido, hasta que se actualizó', () {
      final all = [..._bank(9, 1, 30), ..._bank(10, 1, 8)];
      final expired = KnownDays.of(
        all,
        _now,
        accounts: [_account('nequi', stopped: DateTime(2026, 10, 10, 6))],
      );
      expect(expired.has(DateTime(2026, 10, 10)), isTrue);
      expect(expired.has(DateTime(2026, 10, 11)), isFalse);
      expect(expired.covers(sep1, sep30), isTrue);
      expect(expired.covers(oct1, _now), isFalse);
      // Conectado, dos semanas sin nada es que no gastó.
      final live = KnownDays.of(all, _now, accounts: [_account('nequi')]);
      expect(live.covers(oct1, _now), isTrue);
      // Si se quitó, hasta su último movimiento.
      final gone = KnownDays.of(all, _now, accounts: const []);
      expect(gone.has(DateTime(2026, 10, 8)), isTrue);
      expect(gone.has(DateTime(2026, 10, 9)), isFalse);
      // Quien siguió a mano no pierde lo que anotó.
      final byHand = KnownDays.of(
        [...all, ..._daily(10, 15, 24)],
        _now,
        accounts: const [],
      );
      expect(byHand.countIn(oct1, _now), 8 + 10);
    });

    test('un banco que dejó de actualizarse no lo tapa otro que sí', () {
      final accounts = [
        _account('nequi', stopped: DateTime(2026, 10, 10, 6)),
        _account('bbva'),
      ];
      final all = [
        ..._bank(9, 1, 30),
        ..._bank(10, 1, 8),
        _spent(sep1, account: 'bbva', source: TransactionSource.synced),
      ];
      final known = KnownDays.of(all, _now, accounts: accounts);
      expect(known.covers(oct1, _now), isTrue);
      expect(known.lost('nequi', oct1, _now), isTrue);
      expect(known.lost('nequi', sep1, sep30), isFalse);
      // Un día de cada siete se deja pasar.
      expect(known.lost('nequi', oct1, DateTime(2026, 10, 11)), isFalse);
      expect(known.lost('bbva', oct1, _now), isFalse);
      // Lo que se siguió anotando a mano en ella también cuenta; un gasto
      // suelto no dice qué pasó el resto del mes.
      KnownDays noting(List<Transaction> byHand) =>
          KnownDays.of([...all, ...byHand], _now, accounts: accounts);
      expect(noting(_daily(10, 11, 23)).lost('nequi', oct1, _now), isFalse);
      expect(
        noting([_spent(DateTime(2026, 10, 23))]).lost('nequi', oct1, _now),
        isTrue,
      );
    });

    test('quien anota poco no se ha ido', () {
      bool all(List<int> days) => _known([
        for (final m in [6, 7, 8, 9])
          for (final d in days) _spent(DateTime(2026, m, d)),
      ]).covers(DateTime(2026, 6, days.first), sep30);
      expect(all([5]), isTrue);
      expect(all([1, 2, 3, 4, 5]), isTrue);
      expect(all([1, 15]), isTrue);
      // Con el banco conectado llega todo: ahí un hueco es que no gastó.
      final synced = _known([
        for (final d in [1, 2, 3, 28])
          _spent(DateTime(2026, 9, d), source: TransactionSource.synced),
      ]);
      expect(synced.covers(sep1, sep30), isTrue);
    });

    test('un extracto cubre su mes, aunque el primero sea del 5', () {
      final known = _known([
        for (final d in [5, 15, 25])
          _spent(DateTime(2026, 9, d), statement: true),
      ]);
      expect(known.covers(sep1, sep30), isTrue);
      expect(known.has(DateTime(2026, 8, 31)), isFalse);
      // De ahí a hoy no se sabe nada.
      expect(known.countIn(oct1, _now), 0);
    });

    test('uno de "los últimos 30 días" no trae el mes pasado completo', () {
      final known = _known([
        ..._daily(9, 25, 30, statement: true),
        ..._daily(10, 1, 20, statement: true),
      ]);
      expect(known.covers(sep1, sep30), isFalse);
      // Del mes en curso, hasta su último movimiento.
      expect(known.has(DateTime(2026, 10, 20)), isTrue);
      expect(known.has(DateTime(2026, 10, 21)), isFalse);
    });

    test('dos extractos de meses separados no llenan los de en medio', () {
      final known = _known([
        ..._daily(6, 1, 30, statement: true),
        ..._daily(9, 1, 30, statement: true),
      ]);
      expect(known.has(DateTime(2026, 7, 15)), isFalse);
      expect(known.has(DateTime(2026, 8, 15)), isFalse);
    });

    test('para comparar puede faltar, como mucho, un día de cada siete', () {
      bool month(int day) =>
          KnownDays.since(DateTime(2026, 9, day)).covers(sep1, sep30);
      expect((month(5), month(6)), (true, false));
      bool week(int day) =>
          KnownDays.since(DateTime(2026, 9, day))
              .covers(sep1, DateTime(2026, 9, 7));
      expect((week(2), week(3)), (true, false));
    });
  });

  group('Lo que se dice con esos días', () {
    MonthForecast forecast(List<Transaction> all) => MonthForecast.compute(
      summary: const MoneySummary(
        liquid: 300000,
        committed: 0,
        netWorth: 300000,
        payments: [],
      ),
      transactions: all,
      fixedKeys: const {},
      known: _known(all),
      now: _now,
    );

    test('el extracto del mes pasado no abarata el día típico', () {
      final alone = forecast(_daily(10, 15, 24));
      final imported = forecast([
        ..._daily(9, 1, 30, statement: true),
        ..._daily(10, 15, 24),
      ]);
      expect(alone.typicalDaily, 45000);
      expect(imported.typicalDaily, 45000);
      expect(imported.runsShort, isTrue);
    });

    test('ni un mes sin anotar', () {
      final f = forecast([
        ..._daily(8, 1, 31),
        ..._daily(9, 1, 17),
        ..._daily(10, 18, 24),
      ]);
      expect((f.typicalDaily, f.runsShort), (45000, true));
      // Al volver, antes de anotar algo, tampoco es que no gaste nada.
      expect(forecast(_daily(8, 1, 31)).typicalDaily, isNull);
      // Dos semanas sin anotar: vale lo de los días que sí anotó.
      expect(forecast(_daily(10, 1, 9)).typicalDaily, 45000);
    });

    test('ni lo inventa el primer día', () {
      final f = forecast([
        for (final d in [5, 15, 24])
          _spent(DateTime(2026, 9, d), statement: true),
        _spent(_now),
      ]);
      // Del 25 de septiembre a hoy conoce siete días, y se gastó solo hoy.
      expect(f.typicalDaily, 45000 ~/ 7);
      // El arriendo del 1, anotado hoy, no se reparte entre 24 días.
      final old = forecast([_spent(oct1, amount: 900000), _spent(_now)]);
      expect((old.typicalDaily, old.runsShort), (null, false));
    });

    test('un mes visto a medias no sirve para comparar el siguiente', () {
      final now = DateTime(2026, 11, 23, 9);
      final all = [..._daily(10, 24, 31), ..._daily(11, 1, 23)];
      final s = monthSummary(all, now, now, Scope.all);
      expect(s.previousExpense, 8 * 45000);
      expect(s.comparable, isFalse);
      expect(comparisonText(s), isNull);
      // Lo que se comparte tampoco compara.
      expect(summaryText(s), isNot(contains('más que')));
      expect(s.changes, isEmpty);
      // En diciembre ya conoce noviembre completo.
      final december = DateTime(2026, 12, 3, 9);
      final later = monthSummary(
        [...all, ..._daily(11, 24, 30), ..._daily(12, 1, 3)],
        december,
        december,
        Scope.all,
      );
      expect(later.comparable, isTrue);
      expect(comparisonText(later), startsWith('Llevas'));
    });

    test('ni se compara si es el mes que se mira el que se vio a medias', () {
      PeriodSummary november(List<Transaction> all, DateTime now) =>
          monthSummary(all, DateTime(2026, 11), now, Scope.all);
      void tells(PeriodSummary s, {required bool compares}) {
        expect((s.seen, s.comparable), (compares, compares));
        expect(comparisonText(s), compares ? isNotNull : isNull);
        expect(s.changes, compares ? isNotEmpty : isEmpty);
        expect(
          summaryText(s),
          compares ? contains('menos que') : isNot(contains('menos que')),
        );
        const partly = 'Solo incluye una parte de noviembre.';
        expect(
          summaryText(s),
          compares ? isNot(contains(partly)) : contains(partly),
        );
      }

      final (nov30, dec2) = (DateTime(2026, 11, 30, 19), DateTime(2026, 12, 2));
      // Llegó el 10 de noviembre con el extracto de octubre: gasta lo mismo, y
      // parecía que había gastado $450.000 menos.
      final late = [
        ..._daily(10, 1, 31, statement: true),
        ..._daily(11, 10, 30),
      ];
      tells(november(late, nov30), compares: false);
      tells(november(late, dec2), compares: false);
      // Dejó de anotar del 6 al 21, o no ha vuelto.
      final paused = [
        ..._daily(9, 1, 30),
        ..._daily(10, 1, 31),
        ..._daily(11, 1, 5),
      ];
      tells(
        november([...paused, ..._daily(11, 22, 30)], dec2),
        compares: false,
      );
      tells(november(paused, DateTime(2026, 11, 24)), compares: false);
      // Con el mes completo sí: gastó un día menos.
      tells(
        november([..._daily(10, 1, 31), ..._daily(11, 1, 30)], dec2),
        compares: true,
      );
    });

    test('ni con un banco que dejó de actualizarse', () {
      final dec2 = DateTime(2026, 12, 2);
      final all = [
        ..._bank(10, 1, 31),
        ..._bank(11, 1, 10),
        for (final m in [10, 11, 12])
          _spent(
            DateTime(2026, m, 1, 8),
            account: 'bbva',
            amount: 20000,
            source: TransactionSource.synced,
          ),
      ];
      PeriodSummary november(DateTime? stopped) => monthSummary(
        all,
        DateTime(2026, 11),
        dec2,
        Scope.all,
        known: KnownDays.of(
          all,
          dec2,
          accounts: [
            _account('nequi', stopped: stopped),
            _account('bbva'),
          ],
        ),
      );
      // A Nequi se le venció el permiso el 10: el resto de lo que gastó en
      // noviembre no está, aunque BBVA siga al día.
      final expired = november(DateTime(2026, 11, 10, 20));
      expect((expired.seen, expired.comparable), (false, false));
      expect(comparisonText(expired), isNull);
      expect(summaryText(expired), isNot(contains('menos que')));
      expect(expired.changes, isEmpty);
      expect(comparisonText(november(null)), startsWith('Gastaste'));
    });

    test('ni dos meses a los que les falta el mismo banco', () {
      final jan2 = DateTime(2027, 1, 2);
      // A Nequi se le venció el permiso en octubre y no se ha reconectado.
      final all = [
        ..._bank(10, 1, 20),
        for (final m in [10, 11, 12])
          for (var d = 1; d <= 28; d += 3)
            _spent(
              DateTime(2026, m, d, 8),
              account: 'bbva',
              amount: 1000 * m * d,
              source: TransactionSource.synced,
            ),
      ];
      final known = KnownDays.of(
        all,
        jan2,
        accounts: [
          _account('nequi', stopped: DateTime(2026, 10, 20, 20)),
          _account('bbva'),
        ],
      );
      final december = monthSummary(
        all,
        DateTime(2026, 12),
        jan2,
        Scope.all,
        known: known,
      );
      expect(december.seen, isFalse);
      expect(comparisonText(december), isNull);
      // Tampoco dicen cuánto se suele gastar.
      final habit = SpendingHabit.of(
        'mercado',
        Ownership.personal,
        all,
        jan2,
        known: known,
      );
      expect((habit.typical, habit.lastMonth), (null, 0));
    });

    test('ni con una cuenta que empezó a verse a mitad del otro mes', () {
      final nov30 = DateTime(2026, 11, 30, 19);
      // El segundo banco se conectó el 20 de octubre.
      final all = [
        for (var d = 1; d <= 31; d++)
          _spent(
            DateTime(2026, 10, d),
            account: 'bbva',
            source: TransactionSource.synced,
          ),
        for (var d = 1; d <= 30; d++)
          _spent(
            DateTime(2026, 11, d),
            account: 'bbva',
            source: TransactionSource.synced,
          ),
        for (var d = 20; d <= 31; d++) _spent(DateTime(2026, 10, d, 9)),
        for (var d = 1; d <= 30; d++) _spent(DateTime(2026, 11, d, 9)),
      ];
      PeriodSummary of(List<Transaction> list) => monthSummary(
        list,
        nov30,
        nov30,
        Scope.all,
        known: KnownDays.of(
          list,
          nov30,
          accounts: [_account('nequi'), _account('bbva')],
        ),
      );
      expect((of(all).seen, of(all).comparable), (true, false));
      // Un café en efectivo no quita la comparación.
      final coffee = [
        for (final t in all)
          if (t.accountId == 'bbva') t,
        _spent(DateTime(2026, 11, 29), amount: 6000, account: 'efectivo'),
      ];
      expect(of(coffee).comparable, isTrue);
    });

    test('la primera semana tampoco', () {
      final s = lastSevenDays(_daily(10, 15, 24), _now, Scope.all);
      expect(s.previousExpense, 3 * 45000);
      expect(comparisonText(s), isNull);
      expect(summaryText(s), isNot(contains('más que')));
      final full = lastSevenDays(_daily(10, 11, 24), _now, Scope.all);
      expect(comparisonText(full), isNotNull);
    });

    test('ni para sugerir un tope', () {
      final now = DateTime(2026, 11, 23, 9);
      final half = SpendingHabit.of('mercado', Ownership.personal, [
        ..._daily(10, 24, 31),
        ..._daily(11, 1, 23),
      ], now);
      expect(half.lastMonth, 0);
      // El de lo que lleva este mes, no el de ocho días de octubre.
      expect(half.suggestedLimit, 1040000);
      // Si no vio octubre pero sí septiembre, no dice "el mes pasado".
      final gap = SpendingHabit.of('mercado', Ownership.personal, [
        ..._daily(9, 1, 30, statement: true),
        ..._daily(11, 1, 23),
      ], now);
      expect(gap.lastMonth, 0);
    });
  });

  test('octubre completo se conoce al terminar', () {
    final known = _known(_daily(10, 1, 31), DateTime(2026, 11, 2));
    expect(known.covers(oct1, oct31), isTrue);
  });
}

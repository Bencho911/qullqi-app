import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderContainer;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/accounts/data/account_owner.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/transactions/data/ledger.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

import '../../helpers/actions.dart';
import '../../helpers/money_flows.dart';
import '../../helpers/pump.dart';

/// Movimientos que cuentan los envíos y pueden fallar al cambiarlos.
class _Movements extends MockTransactionsRepository {
  _Movements() : super(now: () => testNow, latency: Duration.zero);

  bool fail = false;
  final List<int> sent = [];

  @override
  Future<void> updateAll(List<Transaction> changed) async {
    sent.add(changed.length);
    if (fail) throw Exception('sin respuesta');
    return await super.updateAll(changed);
  }
}

/// Guarda de quién es la cuenta, pero la respuesta no llega.
class _LostReply extends MockAccountsRepository {
  _LostReply() : super(now: () => testNow, latency: Duration.zero);

  @override
  Future<void> setOwnership(String accountId, Ownership ownership) async {
    await super.setOwnership(accountId, ownership);
    throw Exception('se perdió la respuesta');
  }
}

List<Transaction> _of(ProviderContainer c, String account) => c
    .read(transactionsProvider)
    .requireValue
    .where((t) => t.accountId == account)
    .toList();

Set<Ownership> _owners(ProviderContainer c, String account) => {
  for (final t in _of(c, account)) t.ownership,
};

void main() {
  group('Cambiar de dueño una cuenta', () {
    /// Abre Nequi y la pasa a Negocio, hasta la pregunta.
    Future<ProviderContainer> ask(
      WidgetTester tester, {
      _Movements? movements,
    }) async {
      final container = await openAt(
        tester,
        Routes.account('nequi'),
        overrides: [
          transactionsRepositoryProvider.overrideWith(
            (_) => movements ?? _Movements(),
          ),
        ],
      );
      await tapText(tester, 'Es personal');
      await tapText(tester, 'Negocio');
      return container;
    }

    testWidgets('pregunta si también pasan sus movimientos', (tester) async {
      final container = await ask(tester);
      expect(find.text('¿Pasamos también sus 11 movimientos?'), findsOneWidget);
      expect(
        find.text(
          'Nequi tiene 11 movimientos personales. Si se quedan ahí, el '
          'negocio muestra esta plata, pero no de dónde salió.',
        ),
        findsOneWidget,
      );
      // Todavía no se cambia nada: falta la respuesta.
      expect(accountOf(container, 'nequi').ownership, Ownership.personal);
      await closeSheet(tester);
      expect(accountOf(container, 'nequi').ownership, Ownership.personal);
      expect(_owners(container, 'nequi'), {Ownership.personal});
    });

    testWidgets('pasan todos en una sola operación y con un solo Deshacer', (
      tester,
    ) async {
      final movements = _Movements();
      final container = await ask(tester, movements: movements);
      await tapText(tester, 'Sí, los 11');
      expect(
        find.text('Nequi y sus 11 movimientos ahora son del negocio'),
        findsOneWidget,
      );
      expect(accountOf(container, 'nequi').ownership, Ownership.business);
      expect(_of(container, 'nequi'), hasLength(11));
      expect(_owners(container, 'nequi'), {Ownership.business});
      expect(movements.sent, [11]);
      // Lo de las demás cuentas no se toca.
      expect(_owners(container, 'bancolombia'), {Ownership.personal});

      await tapText(tester, 'Deshacer');
      expect(accountOf(container, 'nequi').ownership, Ownership.personal);
      expect(_owners(container, 'nequi'), {Ownership.personal});
      expect(movements.sent, [11, 11]);
      expect(
        find.text('Nequi y sus movimientos vuelven a ser personales'),
        findsOneWidget,
      );
    });

    testWidgets('o solo los nuevos: los de antes se quedan donde estaban', (
      tester,
    ) async {
      final movements = _Movements();
      final container = await ask(tester, movements: movements);
      await tapText(tester, 'Solo los nuevos');
      expect(
        find.text('Nequi ahora es del negocio. Lo de antes sigue en Personal'),
        findsOneWidget,
      );
      expect(accountOf(container, 'nequi').ownership, Ownership.business);
      expect(_owners(container, 'nequi'), {Ownership.personal});
      expect(movements.sent, isEmpty);
    });

    testWidgets('si los movimientos no pasan, la cuenta tampoco', (
      tester,
    ) async {
      final container = await ask(tester, movements: _Movements()..fail = true);
      await tapText(tester, 'Sí, los 11');
      expect(
        find.text('No pudimos cambiarla. Sigue como estaba.'),
        findsOneWidget,
      );
      expect(accountOf(container, 'nequi').ownership, Ownership.personal);
      expect(_owners(container, 'nequi'), {Ownership.personal});
    });

    test('si solo se pierde la respuesta, pasan los dos', () async {
      final accounts = _LostReply();
      final movements = _Movements();
      final owner = LocalAccountOwner(
        accounts: accounts,
        ledger: LocalLedger(
          transactions: movements,
          accounts: accounts,
          now: () => testNow,
        ),
      );
      final ids = {
        for (final t in await movements.watch().first)
          if (t.accountId == 'nequi') t.id,
      };
      await owner.change(
        'nequi',
        from: Ownership.personal,
        to: Ownership.business,
        movements: ids,
      );
      final nequi = (await accounts.watch().first).firstWhere(
        (a) => a.id == 'nequi',
      );
      expect(nequi.ownership, Ownership.business);
      expect(
        {
          for (final t in await movements.watch().first)
            if (ids.contains(t.id)) t.ownership,
        },
        {Ownership.business},
      );
    });

    testWidgets('Deshacer sirve después de salir de la cuenta', (tester) async {
      final container = await ask(tester);
      await tapText(tester, 'Sí, los 11');
      await goBack(tester);
      await tapText(tester, 'Deshacer');
      expect(tester.takeException(), isNull);
      expect(accountOf(container, 'nequi').ownership, Ownership.personal);
      expect(_owners(container, 'nequi'), {Ownership.personal});
    });

    testWidgets('sin movimientos no pregunta nada', (tester) async {
      final accounts = MockAccountsRepository(
        now: () => testNow,
        latency: Duration.zero,
      );
      unawaited(
        accounts.addManual(
          name: 'Alcancía',
          kind: AccountKind.cash,
          balance: 50000,
          ownership: Ownership.personal,
        ),
      );
      final container = await openAt(
        tester,
        Routes.account('manual-0'),
        overrides: [accountsRepositoryProvider.overrideWith((_) => accounts)],
      );
      await tapText(tester, 'Es personal');
      await tapText(tester, 'Negocio');
      expect(find.text('Alcancía ahora es del negocio'), findsOneWidget);
      expect(accountOf(container, 'manual-0').ownership, Ownership.business);
    });
  });

  group('La operación', () {
    late MockAccountsRepository accounts;
    late _Movements transactions;
    late AccountOwner owner;

    setUp(() {
      accounts = MockAccountsRepository(
        now: () => testNow,
        latency: Duration.zero,
      );
      transactions = _Movements();
      owner = LocalAccountOwner(
        accounts: accounts,
        ledger: LocalLedger(
          transactions: transactions,
          accounts: accounts,
          now: () => testNow,
        ),
      );
    });

    Future<Account> nequi() async =>
        (await accounts.watch().first).firstWhere((a) => a.id == 'nequi');

    test('no cuenta los que la persona ya había pasado aparte', () async {
      final all = await transactions.watch().first;
      final moved = all.firstWhere((t) => t.accountId == 'nequi');
      await transactions.update(moved.copyWith(ownership: Ownership.business));
      final mine = movementsWith(
        await nequi(),
        await transactions.watch().first,
      );
      expect(mine, hasLength(10));
      expect(mine.map((t) => t.id), isNot(contains(moved.id)));
    });

    test('deshacer no pierde lo que se cambió entre medio', () async {
      final ids = {
        for (final t in movementsWith(
          await nequi(),
          await transactions.watch().first,
        ))
          t.id,
      };
      await owner.change(
        'nequi',
        from: Ownership.personal,
        to: Ownership.business,
        movements: ids,
      );
      Future<Transaction> t1() async => (await transactions.watch().first)
          .firstWhere((t) => t.id == ids.first);
      await transactions.update((await t1()).copyWith(note: 'Para la casa'));
      await owner.change(
        'nequi',
        from: Ownership.business,
        to: Ownership.personal,
        movements: ids,
      );
      expect((await t1()).note, 'Para la casa');
      expect((await t1()).ownership, Ownership.personal);
      expect((await nequi()).ownership, Ownership.personal);
    });
  });
}

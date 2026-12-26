import 'dart:async';
import 'dart:convert';

import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/sharing/data/sharing_repositories.dart';
import 'package:inti/features/sharing/domain/sharing.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

import '../../helpers/actions.dart';
import '../../helpers/money_flows.dart';
import '../../helpers/pump.dart';

/// Lo que llega de [source], y enseguida una actualización que falla.
Stream<T> _stale<T>(Stream<T> source) {
  final out = StreamController<T>();
  out.onCancel = source.listen((value) {
    out
      ..add(value)
      ..addError(Exception('sin respuesta'));
  }).cancel;
  return out.stream;
}

class _StaleAccounts extends MockAccountsRepository {
  _StaleAccounts() : super(now: () => testNow, latency: Duration.zero);

  int asked = 0;

  @override
  Stream<List<Account>> watch() {
    asked++;
    return _stale(super.watch());
  }
}

class _StaleMovements extends MockTransactionsRepository {
  _StaleMovements() : super(now: () => testNow, latency: Duration.zero);

  @override
  Stream<List<Transaction>> watch() => _stale(super.watch());
}

class _Fixed implements AccountsRepository {
  const _Fixed(this.items);

  final List<Account> items;

  @override
  Stream<List<Account>> watch() => Stream.value(items);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Debts implements DebtsRepository {
  const _Debts(this.stream);

  final Stream<List<PersonDebt>> Function() stream;

  @override
  Stream<List<PersonDebt>> watch() => stream();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Account _card({
  int statement = 1000000,
  int minimum = 100000,
  int? asked,
  DateTime? due,
  bool withDate = true,
}) => Account(
  id: 'v',
  institution: 'Bancolombia',
  nickname: 'Visa',
  kind: AccountKind.creditCard,
  last4: '4521',
  ownership: Ownership.personal,
  balance: 1200000,
  statementBalance: statement,
  minimumPayment: minimum,
  askedMinimum: asked,
  interestRate: 0.27,
  paymentDue: withDate ? due ?? DateTime(2026, 10, 27) : null,
  status: ConnectionStatus.connected,
  lastSync: testNow,
);

void main() {
  Override accountsFrom(AccountsRepository repo) =>
      accountsRepositoryProvider.overrideWith((_) => repo);

  group('Cuando lo último no se pudo actualizar', () {
    for (final (name, route, figure) in [
      ('la cuenta', Routes.account('nequi'), r'$850.000'),
      ('la tarjeta', Routes.account('visa'), r'$1.320.000'),
      ('el patrimonio', Routes.netWorth, r'$22.623.800'),
      ('el plan', Routes.debtPlan, r'$1.770.000'),
    ]) {
      testWidgets('$name lo dice y conserva lo que se veía', (tester) async {
        final repo = _StaleAccounts();
        await openAt(tester, route, overrides: [accountsFrom(repo)]);
        expect(find.text('No pudimos actualizar tus cuentas'), findsOneWidget);
        expect(find.text('Ves lo último que guardamos.'), findsOneWidget);
        expect(find.text(figure), findsWidgets);
        final before = repo.asked;
        await tapText(tester, 'Reintentar');
        expect(repo.asked, greaterThan(before));
      });
    }

    testWidgets('si son los movimientos, dice que son ellos', (tester) async {
      await openAt(
        tester,
        Routes.account('nequi'),
        overrides: [
          transactionsRepositoryProvider.overrideWith((_) => _StaleMovements()),
        ],
      );
      expect(
        find.text('No pudimos actualizar tus movimientos'),
        findsOneWidget,
      );
      // Los que ya se veían siguen ahí.
      expect(find.text('Rappi pedido'), findsWidgets);
    });

    testWidgets('la revisión de un traslado también, antes de confirmar', (
      tester,
    ) async {
      await openAt(
        tester,
        Routes.moveMoney,
        overrides: [accountsFrom(_StaleAccounts())],
      );
      await typeAmount(tester, '300000');
      await tapText(tester, 'Revisar');
      expect(find.text('No pudimos actualizar tus cuentas'), findsOneWidget);
    });
  });

  group('Con otras personas', () {
    Future<void> open(
      WidgetTester tester,
      Stream<List<PersonDebt>> Function() debts,
    ) async {
      final container = await pumpApp(
        tester,
        size: const Size(390, 1900),
        overrides: [debtsRepositoryProvider.overrideWith((_) => _Debts(debts))],
      );
      container.read(routerProvider).go(Routes.accounts);
      await tester.pumpAndSettle();
    }

    testWidgets('si no se pudo saber, no parece que no hay deudas', (
      tester,
    ) async {
      await open(tester, () => Stream.error(Exception('sin respuesta')));
      expect(
        find.text('No pudimos cargar cómo van las cuentas'),
        findsOneWidget,
      );
      expect(find.text('La casa, un viaje, un préstamo'), findsNothing);
    });

    testWidgets('mientras carga, dice que está cargando', (tester) async {
      await open(tester, () => const Stream.empty());
      expect(find.text('Cargando cómo van las cuentas…'), findsOneWidget);
    });
  });

  testWidgets('con el negocio oculto no ofrece ir a verlo', (tester) async {
    final container = await pumpApp(
      tester,
      overrides: [
        accountsFrom(
          _Fixed([
            Account(
              id: 'a',
              institution: 'Daviplata',
              kind: AccountKind.wallet,
              last4: '3320',
              ownership: Ownership.business,
              balance: 500000,
              status: ConnectionStatus.connected,
              lastSync: testNow,
            ),
          ]),
        ),
      ],
      prefs: {
        'session_user': jsonEncode(
          testUser.copyWith(hasBusiness: false).toJson(),
        ),
      },
    );
    container.read(routerProvider).go(Routes.accounts);
    await tester.pumpAndSettle();
    // "Ver Negocio" no haría nada: esa vista ya no existe para la persona.
    expect(find.text('Ver Negocio'), findsNothing);
    expect(find.text('Reúne tu plata aquí'), findsOneWidget);
  });

  testWidgets('al pasar de Todo a Negocio, el lector dice la cifra nueva', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final container = await pumpApp(tester);
    container.read(routerProvider).go(Routes.accounts);
    await tester.pumpAndSettle();
    List<String> spoken() {
      final out = <String>[];
      void visit(SemanticsNode n) {
        final d = n.getSemanticsData();
        if (d.flagsCollection.isLiveRegion && !n.isMergedIntoParent) {
          out.add(d.label);
        }
        n.visitChildren((c) {
          visit(c);
          return true;
        });
      }

      visit(
        tester
            .binding
            .renderViews
            .first
            .owner!
            .semanticsOwner!
            .rootSemanticsNode!,
      );
      return out;
    }

    // Al abrir no hace falta: el lector ya dice la pantalla.
    expect(spoken(), isEmpty);
    await tapText(tester, 'Negocio');
    expect(spoken(), [startsWith('Patrimonio: 8.870.000 pesos.')]);
    // Sigue siendo un solo botón que lleva a su historia.
    tester.semantics.tap(
      find.semantics.byLabel(RegExp('^Patrimonio: 8.870.000 pesos')),
    );
    await tester.pumpAndSettle();
    expect(container.read(routerProvider).state.uri.path, Routes.netWorth);
    handle.dispose();
  });

  group('El próximo pago de una tarjeta', () {
    Future<void> open(WidgetTester tester, Account card) => openAt(
      tester,
      Routes.account('v'),
      overrides: [
        accountsFrom(_Fixed([card])),
      ],
    );

    testWidgets('con el mínimo cubierto dice qué falta y para qué', (
      tester,
    ) async {
      await open(tester, _card(minimum: 0, asked: 100000));
      expect(find.text('Ya cubriste el mínimo'), findsOneWidget);
      expect(find.textContaining(r'Paga los $1.000.000 que faltan'), findsOne);
      expect(find.text('Pago mínimo'), findsNothing);
      // El costo de pagar solo el mínimo se calcula con el de cada mes, no con
      // el cero de este.
      expect(find.textContaining('Pagar solo el mínimo te cuesta'), findsOne);
      expect(find.textContaining('no terminas de pagarla'), findsNothing);
    });

    testWidgets('y si ya pasó la fecha, no promete que no hay intereses', (
      tester,
    ) async {
      await open(
        tester,
        _card(minimum: 0, asked: 100000, due: DateTime(2026, 10, 20)),
      );
      expect(find.text('Ya cubriste el mínimo'), findsOneWidget);
      expect(
        find.text(
          r'Faltan $1.000.000, y ya cobran intereses: el plazo para no '
          'pagarlos era el 20 de octubre.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Venció hace'), findsNothing);
    });

    testWidgets('con una parte pagada dice cuánto falta para el mínimo', (
      tester,
    ) async {
      await open(tester, _card(minimum: 40000, asked: 100000));
      expect(find.text('Falta para el mínimo'), findsOneWidget);
      expect(find.text(r'$40.000'), findsOneWidget);
      expect(find.text('Pago mínimo'), findsNothing);
    });

    testWidgets('sin saber la fecha no dice que no hay nada que pagar', (
      tester,
    ) async {
      await open(tester, _card(withDate: false));
      expect(find.textContaining('ya no tienes que pagar'), findsNothing);
      expect(find.text(r'$1.000.000'), findsOneWidget);
    });

    testWidgets('en la lista deja de pedir el pago', (tester) async {
      final container = await pumpApp(
        tester,
        overrides: [
          accountsFrom(_Fixed([_card(minimum: 0, asked: 100000)])),
        ],
      );
      container.read(routerProvider).go(Routes.accounts);
      await tester.pumpAndSettle();
      expect(find.text('Ya cubriste el mínimo'), findsOneWidget);
      expect(find.text('Vence en 3 días'), findsNothing);
    });
  });
}

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/anomalies/data/anomalies_provider.dart';
import 'package:inti/features/business/domain/bill.dart';
import 'package:inti/features/business/domain/business.dart';
import 'package:inti/features/commitments/data/commitments_repository.dart';
import 'package:inti/features/commitments/domain/commitment.dart';
import 'package:inti/features/commitments/domain/open_commitments.dart';
import 'package:inti/features/home/domain/forecast.dart';
import 'package:inti/features/home/domain/money_summary.dart';
import 'package:inti/features/notifications/data/notices.dart';
import 'package:inti/features/recurring/data/recurring_provider.dart';
import 'package:inti/features/recurring/domain/recurring.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/known_days.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

import '../../helpers/actions.dart';
import '../../helpers/pump.dart';

const _tall = Size(390, 1700);

/// Movimientos fijos, una falla o una carga que no termina.
class _FakeTransactions implements TransactionsRepository {
  _FakeTransactions(this.items, {this.loading = false});

  List<Transaction>? items;
  final bool loading;

  @override
  Stream<List<Transaction>> watch() => loading
      ? Stream.fromFuture(Completer<List<Transaction>>().future)
      : items == null
      ? Stream.error(Exception('falla'))
      : Stream.value(items!);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> openRoute(
  WidgetTester tester,
  String route, {
  ThemeMode mode = ThemeMode.light,
  double textScale = 1,
  Map<String, Object> prefs = const {},
  List<Override> overrides = const [],
}) async {
  final container = await pumpApp(
    tester,
    mode: mode,
    textScale: textScale,
    size: _tall,
    prefs: prefs,
    overrides: overrides,
  );
  unawaited(container.read(routerProvider).push<void>(route));
  await tester.pumpAndSettle();
}

Transaction spend(
  String id,
  String title,
  int amount,
  DateTime date, {
  Ownership ownership = Ownership.personal,
  TransactionKind kind = TransactionKind.expense,
}) => Transaction(
  id: id,
  title: title,
  amount: amount,
  kind: kind,
  accountId: 'nequi',
  categoryId: Categories.subscriptions.id,
  ownership: ownership,
  date: date,
);

void main() {
  final now = DateTime(2026, 10, 24, 14, 45);

  group('Nombre de un cobro', () {
    test('sin meses, números ni tildes', () {
      expect(recurringKey('Arriendo septiembre'), 'arriendo');
      expect(recurringKey('Arriendo AGOSTO'), 'arriendo');
      expect(recurringKey('Éxito Chapinero #3'), 'exito chapinero');
      // "mayo" dentro de otra palabra no se toca.
      expect(recurringKey('Mayorista Norte'), 'mayorista norte');
    });
  });

  group('Detección', () {
    test('en los datos de prueba: Netflix y Spotify', () async {
      final txs = await MockTransactionsRepository(
        now: () => now,
        latency: Duration.zero,
      ).watch().first;
      final found = detectRecurring(txs, now);
      expect(found.map((c) => c.key), ['spotify', 'netflix']);

      final netflix = found.firstWhere((c) => c.key == 'netflix');
      expect(netflix.amount, 38900);
      expect(netflix.previousAmount, 34900);
      expect(netflix.change, 4000);
      expect(netflix.priceUp, isTrue);
      expect(netflix.nextDate, DateTime(2026, 11, 20));
      expect(netflix.history, hasLength(3));

      final spotify = found.firstWhere((c) => c.key == 'spotify');
      expect(spotify.priceUp, isFalse);
      expect(spotify.nextDate, DateTime(2026, 10, 28));
      expect(monthlyTotal(found), 55800);
    });

    test('un solo cobro no es recurrente', () {
      expect(
        detectRecurring([spend('a', 'Gym', 90000, DateTime(2026, 10, 3))], now),
        isEmpty,
      );
    });

    test('dos cobros el mismo día son un duplicado, no un recurrente', () {
      final d = DateTime(2026, 10, 20, 9);
      expect(
        detectRecurring([
          spend('a', 'Rappi', 32000, d),
          spend('b', 'Rappi', 32000, d.add(const Duration(hours: 1))),
        ], now),
        isEmpty,
      );
    });

    test('cada semana tampoco es mensual', () {
      expect(
        detectRecurring([
          for (var i = 0; i < 4; i++)
            spend('w$i', 'Lavandería', 20000, DateTime(2026, 10, 3 + 7 * i)),
        ], now),
        isEmpty,
      );
    });

    test('si dejó de cobrarse hace más de 45 días, ya no aparece', () {
      expect(
        detectRecurring([
          spend('a', 'Gym', 90000, DateTime(2026, 7, 5)),
          spend('b', 'Gym', 90000, DateTime(2026, 8, 5)),
        ], now),
        isEmpty,
      );
    });

    test('una pausa no lo descarta: se cuenta desde que volvió', () {
      List<Transaction> netflix(List<int> months) => [
        for (final m in months)
          Transaction(
            id: 'n$m',
            title: 'Netflix',
            amount: 38900,
            kind: TransactionKind.expense,
            accountId: 'visa',
            categoryId: Categories.subscriptions.id,
            ownership: Ownership.personal,
            date: DateTime(2026, m, 20),
          ),
      ];
      // Faltó el de agosto.
      final found = detectRecurring(netflix([3, 4, 5, 6, 7, 9, 10]), now);
      expect(found.single.nextDate, DateTime(2026, 11, 20));
      expect(found.single.history, hasLength(7));
      // Recién volvió: con uno solo todavía no se sabe.
      expect(detectRecurring(netflix([3, 4, 5, 6, 7, 10]), now), isEmpty);
    });

    test('un ingreso o un traslado no cuentan', () {
      expect(
        detectRecurring([
          for (final k in [TransactionKind.income, TransactionKind.transfer])
            for (final m in [9, 10])
              spend('$k$m', 'Nómina', 2000000, DateTime(2026, m, 25), kind: k),
        ], now),
        isEmpty,
      );
    });

    test('el 31 pasa al último día del mes siguiente', () {
      final found = detectRecurring([
        spend('a', 'Seguro', 50000, DateTime(2026, 12, 31)),
        spend('b', 'Seguro', 50000, DateTime(2027, 1, 31)),
      ], DateTime(2027, 2, 3));
      expect(found.single.nextDate, DateTime(2027, 2, 28));
    });

    test('el mismo nombre en personal y en negocio son cobros distintos', () {
      final found = detectRecurring([
        spend('a', 'Google', 10000, DateTime(2026, 9, 10)),
        spend('b', 'Google', 10000, DateTime(2026, 10, 10)),
        spend(
          'c',
          'Google',
          25000,
          DateTime(2026, 9, 12),
          ownership: Ownership.business,
        ),
        spend(
          'd',
          'Google',
          25000,
          DateTime(2026, 10, 12),
          ownership: Ownership.business,
        ),
      ], now);
      expect(found, hasLength(2));
      expect(found.map((c) => c.amount).toSet(), {10000, 25000});
    });
  });

  group('Cómo va tu mes', () {
    test('con los datos de prueba', () async {
      final txs = await MockTransactionsRepository(
        now: () => now,
        latency: Duration.zero,
      ).watch().first;
      final accounts = await MockAccountsRepository(
        now: () => now,
        latency: Duration.zero,
      ).watch().first;
      final commitments = await MockCommitmentsRepository(
        now: () => now,
        latency: Duration.zero,
      ).watch().first;
      final summary = MoneySummary.compute(
        accounts: accounts,
        commitments: commitments,
        scope: Scope.all,
        now: now,
      );
      final fixed = {
        for (final c in detectRecurring(txs, now)) c.key,
        for (final c in commitments) recurringKey(c.title),
      };
      final f = MonthForecast.compute(
        summary: summary,
        transactions: txs,
        fixedKeys: fixed,
        known: KnownDays.since(txs.last.date),
        now: now,
      );
      expect(f.daysLeft, 8);
      // Visa 1.320.000 + internet 89.000 + Claro 89.000 vencen este mes; el
      // arriendo vence el 1 de noviembre.
      expect(f.dueThisMonth, 1498000);
      expect(f.free, 7800000 - 1498000);
      // Por día reparte lo disponible, que ya descuenta también lo de
      // noviembre: gastándolo todos los días alcanza para todo.
      expect(f.perDay, summary.available ~/ 8);
      expect(f.perDay * 8, lessThanOrEqualTo(summary.available));
      expect(f.hasPerDay, isTrue);
      // Éxito + Starbucks + Figma + Terpel + Farmatodo + 2 Rappi + cuota de
      // manejo en 30 días; Netflix, Spotify y el arriendo van aparte.
      expect(f.typicalDaily, 473000 ~/ 30);
      expect(f.projectedEnd, f.free - 473000 ~/ 30 * 7);
      expect(f.runsShort, isFalse);
    });

    test('lo que se paga una vez y ya se restaba aparte no es del día a '
        'día', () {
      final iva = ivaCommitment(
        IvaEstimate.forPeriod(const [], const [], ivaPeriod(now)),
      );
      final gas = Commitment(
        id: 'gas',
        title: 'Gas natural',
        amount: 90000,
        due: now,
        ownership: Ownership.personal,
        kind: CommitmentKind.bill,
      );
      const summary = MoneySummary(
        liquid: 1000000,
        committed: 0,
        netWorth: 1000000,
        payments: [],
      );
      MonthForecast after(List<Transaction> paid) => MonthForecast.compute(
        summary: summary,
        transactions: [spend('mercado', 'Mercado', 300000, now), ...paid],
        fixedKeys: const {},
        known: KnownDays.since(DateTime(2026, 7, 3)),
        now: now,
      );
      expect(after(const []).typicalDaily, 10000);
      for (final id in [
        billPaymentId('papeleria'),
        paymentMovementId(gas),
        paymentMovementId(iva),
      ]) {
        final f = after([spend(id, 'Un pago grande', 9000000, now)]);
        expect(f.typicalDaily, 10000, reason: id);
        expect(f.runsShort, isFalse, reason: id);
      }
    });

    test('si el ritmo supera lo que hay, avisa que se queda corto', () {
      const summary = MoneySummary(
        liquid: 100000,
        committed: 0,
        netWorth: 100000,
        payments: [],
      );
      final f = MonthForecast.compute(
        summary: summary,
        transactions: [spend('a', 'Fiesta', 600000, now)],
        fixedKeys: const {},
        known: KnownDays.since(DateTime(2026, 7, 3)),
        now: now,
      );
      expect(f.typicalDaily, 20000);
      expect(f.projectedEnd, 100000 - 20000 * 7);
      expect(f.runsShort, isTrue);
    });

    test('quien apenas empieza no tiene un día típico inventado', () {
      MonthForecast since(DateTime day) => MonthForecast.compute(
        summary: const MoneySummary(
          liquid: 100000,
          committed: 0,
          netWorth: 100000,
          payments: [],
        ),
        transactions: [
          spend('a', 'Mercado', 70000, now),
          spend('b', 'Tienda', 70000, day),
        ],
        fixedKeys: const {},
        known: KnownDays.since(day),
        now: now,
      );
      // Lleva seis días: todavía no se sabe, y no se dice que se queda corto.
      final fresh = since(DateTime(2026, 10, 19));
      expect((fresh.typicalDaily, fresh.projectedEnd), (null, null));
      expect(fresh.runsShort, isFalse);
      expect(fresh.perDay, 100000 ~/ 8);
      // Lleva diez: se reparte entre diez, no entre treinta.
      final ten = since(DateTime(2026, 10, 15));
      expect(ten.typicalDaily, 14000);
      expect(ten.projectedEnd, 100000 - 14000 * 7);
    });

    test('sin plata libre, la cifra diaria es cero', () {
      final f = MonthForecast.compute(
        summary: const MoneySummary(
          liquid: 0,
          committed: 0,
          netWorth: 0,
          payments: [],
        ),
        transactions: const [],
        fixedKeys: const {},
        known: KnownDays.since(DateTime(2026, 7, 3)),
        now: now,
      );
      expect(f.perDay, 0);
      expect(f.hasPerDay, isFalse);
      expect(f.projectedEnd, 0);
    });

    test(
      'si falta para lo que vence después del mes, tampoco hay "por día"',
      () {
        // Lo de octubre alcanza, pero el arriendo del 1 de noviembre no.
        final f = MonthForecast.compute(
          summary: const MoneySummary(
            liquid: 1000000,
            committed: 1200000,
            netWorth: 1000000,
            payments: [],
          ),
          transactions: const [],
          fixedKeys: const {},
          known: KnownDays.since(DateTime(2026, 7, 3)),
          now: now,
        );
        expect(f.free, 1000000);
        expect(f.perDay, 0);
        expect(f.hasPerDay, isFalse);
      },
    );
  });

  group('Pantallas', () {
    testWidgets('cuánto suman, cuáles subieron y cuándo llega cada uno', (
      tester,
    ) async {
      await openRoute(tester, Routes.recurring);
      expect(find.text('Te cobran cada mes'), findsOneWidget);
      expect(semanticsLabel('55.800 pesos'), findsOneWidget);
      expect(find.text('Subieron de precio  1'), findsOneWidget);
      expect(find.text(r'Subió $4.000'), findsOneWidget);
      expect(find.text('Se cobra el 28 de octubre'), findsOneWidget);
      // El que subió va primero, aunque se cobre después.
      expect(
        tester.getTopLeft(find.text('Netflix')).dy,
        lessThan(tester.getTopLeft(find.text('Spotify')).dy),
      );
      // Todavía no se restan del disponible, y se dice.
      expect(find.textContaining('Todavía no los restamos'), findsOneWidget);
    });

    testWidgets('tocar un cobro muestra su historial', (tester) async {
      final handle = tester.ensureSemantics();
      await openRoute(tester, Routes.recurring);
      await tapText(tester, 'Netflix');
      expect(find.text(r'$34.900'), findsNWidgets(2));
      expect(find.textContaining('date de baja en Netflix'), findsOneWidget);
      await tapText(tester, 'Ver el último movimiento');
      expect(find.text('Netflix'), findsWidgets);
      expect(find.text('Te cobran cada mes'), findsNothing);
      handle.dispose();
    });

    testWidgets('si no es un cobro fijo, se dice: sale del total y se puede '
        'deshacer', (tester) async {
      await openRoute(tester, Routes.recurring);
      final container = ProviderScope.containerOf(
        tester.element(find.text('Te cobran cada mes')),
      );
      await tapText(tester, 'Netflix');
      await tapText(tester, 'No es un cobro fijo');
      expect(
        find.text('Ya no contamos Netflix como cobro fijo'),
        findsOneWidget,
      );
      // Pasó al final, por si se equivocó.
      expect(find.text('Dijiste que no son fijos'), findsOneWidget);
      expect(find.text('Netflix'), findsOneWidget);
      // Quedan los $16.900 de Spotify.
      expect(semanticsLabel('16.900 pesos'), findsOneWidget);
      // Es la misma lista de los avisos y los recordatorios.
      expect(
        container.read(recurringProvider).requireValue.map((c) => c.title),
        ['Spotify'],
      );
      await tapText(tester, 'Deshacer');
      expect(find.text('Dijiste que no son fijos'), findsNothing);
      expect(find.text('Netflix'), findsOneWidget);
      expect(semanticsLabel('55.800 pesos'), findsOneWidget);

      // También cuando ya se fue el aviso, y aunque no quede ninguno.
      for (final name in ['Netflix', 'Spotify']) {
        await tapText(tester, name);
        await tapText(tester, 'No es un cobro fijo');
      }
      expect(find.text('Te cobran cada mes'), findsNothing);
      await tapText(tester, 'Netflix');
      expect(
        find.text('Netflix vuelve a tus cobros que se repiten'),
        findsOneWidget,
      );
      expect(semanticsLabel('38.900 pesos'), findsWidgets);
    });

    testWidgets('el Inicio dice cómo va el mes, con su plazo', (tester) async {
      await pumpApp(tester, size: _tall);
      expect(find.text('Cómo va octubre'), findsOneWidget);
      expect(find.text('Por día hasta el 31 de octubre'), findsOneWidget);
      expect(find.text('Quedaría en tus cuentas el 31'), findsOneWidget);
    });

    testWidgets('desde Planes se llega a los cobros que se repiten', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpApp(tester, size: _tall);
      await tester.tap(find.bySemanticsLabel(RegExp('^Planes, pestaña')));
      await tester.pumpAndSettle();
      expect(find.text(r'$55.800'), findsOneWidget);
      await tapText(tester, 'Cobros que se repiten');
      expect(find.text('Te cobran cada mes'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('nada en Negocio ofrece ver los personales', (tester) async {
      await openRoute(tester, Routes.recurring, prefs: {'scope': 'business'});
      expect(find.text('Nada se repite en Negocio'), findsOneWidget);
      await tapText(tester, 'Ver Personal');
      expect(find.text('Netflix'), findsOneWidget);
    });

    testWidgets('quien no tiene negocio no ve un botón que no hace nada', (
      tester,
    ) async {
      final seed = MockTransactionsRepository(
        now: () => testNow,
        latency: Duration.zero,
      );
      await openRoute(
        tester,
        Routes.recurring,
        prefs: {
          'session_user': jsonEncode(
            testUser.copyWith(hasBusiness: false).toJson(),
          ),
        },
        overrides: [
          transactionsProvider.overrideWith(
            (ref) => seed.watch().map(
              (all) => [
                for (final t in all) t.copyWith(ownership: Ownership.business),
              ],
            ),
          ),
        ],
      );
      expect(find.text('Aún no vemos cobros que se repitan'), findsOneWidget);
      expect(find.text('Ver Negocio'), findsNothing);
      expect(find.text('Ver tus movimientos'), findsOneWidget);
    });

    testWidgets('sin cobros que se repitan se explica qué hacer', (
      tester,
    ) async {
      await openRoute(
        tester,
        Routes.recurring,
        overrides: [
          transactionsRepositoryProvider.overrideWithValue(
            _FakeTransactions([spend('a', 'Gimnasio', 90000, testNow)]),
          ),
        ],
      );
      expect(find.text('Aún no vemos cobros que se repitan'), findsOneWidget);
      expect(find.text('Ver tus movimientos'), findsOneWidget);
    });

    testWidgets('mientras carga no dice que no hay cobros', (tester) async {
      final handle = tester.ensureSemantics();
      await openRoute(
        tester,
        Routes.recurring,
        overrides: [
          transactionsRepositoryProvider.overrideWithValue(
            _FakeTransactions(null, loading: true),
          ),
        ],
      );
      expect(find.bySemanticsLabel('Cargando tus cobros'), findsOneWidget);
      expect(find.textContaining('Aún no vemos'), findsNothing);
      handle.dispose();
    });

    testWidgets('si fallan los movimientos, error con reintento', (
      tester,
    ) async {
      final repo = _FakeTransactions(null);
      await openRoute(
        tester,
        Routes.recurring,
        overrides: [transactionsRepositoryProvider.overrideWithValue(repo)],
      );
      expect(find.text('No pudimos cargar tus cobros'), findsOneWidget);
      repo.items = const [];
      await tapText(tester, 'Reintentar');
      expect(find.text('Aún no vemos cobros que se repitan'), findsOneWidget);
    });

    testWidgets('si falla una actualización, no borra lo que se leía y lo '
        'dice', (tester) async {
      var works = true;
      final seed = MockTransactionsRepository(
        now: () => testNow,
        latency: Duration.zero,
      );
      final container = await pumpApp(
        tester,
        size: _tall,
        overrides: [
          transactionsProvider.overrideWith(
            (ref) => works ? seed.watch() : Stream.error(Exception('falla')),
          ),
        ],
      );
      unawaited(container.read(routerProvider).push<void>(Routes.recurring));
      await tester.pumpAndSettle();
      works = false;
      container.invalidate(transactionsProvider);
      await tester.pumpAndSettle();
      expect(semanticsLabel('55.800 pesos'), findsOneWidget);
      expect(find.text('Netflix'), findsOneWidget);
      expect(
        find.text('No pudimos actualizar tus movimientos'),
        findsOneWidget,
      );
      // Los cobros raros tampoco se pierden.
      expect(container.read(anomaliesProvider).value, isNotEmpty);
    });

    testWidgets('sin los pagos fijos no da un total que cuente dos veces', (
      tester,
    ) async {
      await openRoute(
        tester,
        Routes.recurring,
        overrides: [
          commitmentsProvider.overrideWith(
            (ref) => Stream.error(Exception('falla')),
          ),
        ],
      );
      expect(find.text('No pudimos cargar tus cobros'), findsOneWidget);
      expect(find.byType(Figure), findsNothing);
    });
  });

  group('Avisos', () {
    testWidgets('una suscripción que sube de precio avisa', (tester) async {
      final container = await pumpApp(tester);
      final titles = container
          .read(noticesProvider)
          .requireValue
          .map((n) => n.title);
      expect(titles, contains('Netflix subió de precio'));
    });
  });

  group('Accesibilidad', () {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('cobros que se repiten (${mode.name})', (tester) async {
        final handle = tester.ensureSemantics();
        await openRoute(tester, Routes.recurring, mode: mode);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/recurring_${mode.name}.png'),
        );
        await expectAccessible(tester);
        handle.dispose();
      });
    }

    testWidgets('texto al 200 % no se rompe', (tester) async {
      await openRoute(tester, Routes.recurring, textScale: 2);
      expect(tester.takeException(), isNull);
    });
  });
}

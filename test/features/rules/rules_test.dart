import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderContainer;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/storage/prefs.dart';
import 'package:inti/features/anomalies/domain/anomalies.dart';
import 'package:inti/features/notifications/data/notices.dart';
import 'package:inti/features/rules/data/rules_provider.dart';
import 'package:inti/features/rules/domain/category_rule.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

import '../../helpers/actions.dart';
import '../../helpers/pump.dart';

const _tall = Size(390, 1700);

/// Movimientos que fallan, no llegan o responden, y guarda los cambios.
class _FakeTransactions implements TransactionsRepository {
  _FakeTransactions(this.stream, {this.onUpdate});

  Stream<List<Transaction>> Function() stream;
  final Future<void> Function(Transaction t)? onUpdate;

  @override
  Stream<List<Transaction>> watch() => stream();

  @override
  Future<void> update(Transaction transaction) async =>
      await onUpdate?.call(transaction);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _rappi = {
  'category_rules': ['{"keyword":"Rappi","categoryId":"salidas"}'],
};

Future<ProviderContainer> openRoute(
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
  return container;
}

Transaction expense(
  String id,
  String title,
  int amount,
  DateTime date, {
  String account = 'nequi',
  String category = 'otros',
}) => Transaction(
  id: id,
  title: title,
  amount: amount,
  kind: TransactionKind.expense,
  accountId: account,
  categoryId: category,
  ownership: Ownership.personal,
  date: date,
);

void main() {
  final now = DateTime(2026, 10, 24, 14, 45);

  group('Reglas', () {
    test('coincide sin importar mayúsculas ni tildes', () {
      const r = CategoryRule(keyword: 'exito', categoryId: 'mercado');
      expect(r.matches('Éxito Chapinero'), isTrue);
      expect(r.matches('ÉXITO'), isTrue);
      expect(r.matches('Carulla'), isFalse);
      expect(
        const CategoryRule(keyword: ' ', categoryId: 'x').matches('a'),
        isFalse,
      );
    });

    test('gana la palabra más específica', () {
      const rules = [
        CategoryRule(keyword: 'Uber', categoryId: 'transporte'),
        CategoryRule(keyword: 'Uber Eats', categoryId: 'salidas'),
      ];
      expect(ruleFor('Uber Eats Colombia', rules)?.categoryId, 'salidas');
      expect(ruleFor('Uber viaje', rules)?.categoryId, 'transporte');
      expect(ruleFor('Rappi', rules), isNull);
    });

    test('a qué movimientos cambia: no a traslados ni a los ya iguales', () {
      const rule = CategoryRule(keyword: 'rappi', categoryId: 'salidas');
      final txs = [
        expense('a', 'Rappi pedido', 30000, now),
        expense('b', 'Rappi pedido', 30000, now, category: 'salidas'),
        Transaction(
          id: 'c',
          title: 'Rappi',
          amount: 1,
          kind: TransactionKind.transfer,
          accountId: 'nequi',
          categoryId: 'traslado',
          ownership: Ownership.personal,
          date: now,
        ),
      ];
      expect(affectedBy(rule, txs).map((t) => t.id), ['a']);
    });

    test('comercios sin clasificar que se repiten', () {
      final txs = [
        expense('a', 'Rappi pedido', 30000, now),
        expense('b', 'RAPPI PEDIDO', 30000, now),
        expense('c', 'Peluquería', 30000, now),
        expense('d', 'Éxito', 30000, now, category: 'mercado'),
        expense('e', 'Éxito', 30000, now, category: 'mercado'),
      ];
      expect(unsortedMerchants(txs, const []).map((m) => m.count), [2]);
      expect(
        unsortedMerchants(txs, const [
          CategoryRule(keyword: 'rappi', categoryId: 'salidas'),
        ]),
        isEmpty,
      );
    });

    testWidgets('la misma palabra reemplaza a la regla anterior', (
      tester,
    ) async {
      final container = await pumpApp(tester);
      final rules = container.read(categoryRulesProvider.notifier);
      await rules.add(keyword: 'Rappi', categoryId: 'salidas');
      await rules.add(keyword: 'rappi', categoryId: 'mercado');
      final all = container.read(categoryRulesProvider);
      expect(all, hasLength(1));
      expect(all.single.categoryId, 'mercado');
      await rules.remove(all.single.id);
      expect(container.read(categoryRulesProvider), isEmpty);
    });

    testWidgets('las reglas se guardan en el teléfono', (tester) async {
      final container = await pumpApp(tester);
      await container
          .read(categoryRulesProvider.notifier)
          .add(keyword: 'Rappi', categoryId: 'salidas');
      final saved = container
          .read(sharedPreferencesProvider)
          .getStringList('category_rules');
      expect(saved, ['{"keyword":"Rappi","categoryId":"salidas"}']);
    });

    testWidgets('una regla dañada no rompe las demás', (tester) async {
      final c = await pumpApp(
        tester,
        prefs: {
          'category_rules': [
            'no es json',
            '{"keyword":"Uber","categoryId":"transporte"}',
          ],
        },
      );
      expect(c.read(categoryRulesProvider).map((r) => r.keyword), ['Uber']);
    });
  });

  group('Pantallas de reglas', () {
    testWidgets('sin reglas se explica y ofrece crear una', (tester) async {
      await openRoute(tester, Routes.rules);
      expect(find.text('Enséñale a clasificar'), findsOneWidget);
      await tapText(tester, 'Crear regla');
      expect(find.text('Regla nueva'), findsWidgets);
    });

    testWidgets('sugiere los comercios que siguen sin clasificar', (
      tester,
    ) async {
      await openRoute(tester, Routes.rules);
      expect(find.text('Siguen en Otros'), findsOneWidget);
      await tapText(tester, 'Rappi pedido');
      // El editor llega con el comercio puesto y sin categoría elegida.
      expect(find.text('Regla nueva'), findsWidgets);
      expect(find.text('Rappi pedido'), findsOneWidget);
      await tapText(tester, 'Crear regla');
      expect(find.text('Elige una categoría.'), findsOneWidget);
    });

    testWidgets('crear una regla, aplicarla a lo anterior y deshacer', (
      tester,
    ) async {
      final container = await openRoute(tester, Routes.newRule);
      await tapText(tester, 'Crear regla');
      expect(
        find.text('Escribe al menos 2 letras del comercio.'),
        findsOneWidget,
      );
      await writeIn(tester, 'Los movimientos de', 'Rappi');
      await tapText(tester, 'Cafés y salidas');
      // Los dos pedidos de Rappi pasan de "Otros" a "Cafés y salidas".
      expect(
        find.text('Cambia 2 movimientos de Rappi pedido.'),
        findsOneWidget,
      );
      await tapText(tester, 'Crear regla');
      expect(
        find.text('Creamos la regla y clasificamos 2 movimientos'),
        findsOneWidget,
      );
      Iterable<String> categories() => container
          .read(transactionsProvider)
          .requireValue
          .where((t) => t.title == 'Rappi pedido')
          .map((t) => t.categoryId);
      expect(categories(), everyElement('salidas'));

      await tapText(tester, 'Deshacer');
      expect(categories(), everyElement('otros'));
      expect(container.read(categoryRulesProvider), isEmpty);
    });

    testWidgets('no aplicar a lo anterior deja los movimientos como están', (
      tester,
    ) async {
      final container = await openRoute(tester, Routes.newRule);
      await writeIn(tester, 'Los movimientos de', 'Rappi');
      await tapText(tester, 'Cafés y salidas');
      await tapText(tester, 'Cambiar también los que ya tienes');
      await tapText(tester, 'Crear regla');
      expect(find.text('Creamos la regla de Rappi'), findsOneWidget);
      final txs = container.read(transactionsProvider).requireValue;
      expect(
        txs
            .where((t) => t.title == 'Rappi pedido')
            .every((t) => t.categoryId == 'otros'),
        isTrue,
      );
    });

    testWidgets('la lista dice qué hace cada una y cuántos cubre', (
      tester,
    ) async {
      await openRoute(tester, Routes.rules, prefs: _rappi);
      expect(
        find.text('Los movimientos de Rappi van a Cafés y salidas'),
        findsOneWidget,
      );
      expect(find.text('Cubre 2 movimientos'), findsOneWidget);
    });

    testWidgets('mientras cuenta no dice que cubre cero', (tester) async {
      final repo = _FakeTransactions(
        () => Stream<List<Transaction>>.fromFuture(
          Completer<List<Transaction>>().future,
        ),
      );
      await openRoute(
        tester,
        Routes.rules,
        prefs: _rappi,
        overrides: [transactionsRepositoryProvider.overrideWithValue(repo)],
      );
      expect(find.text('Contando movimientos…'), findsOneWidget);
      expect(find.textContaining('Aún no cubre'), findsNothing);
    });

    testWidgets('si no pudo contar, lo dice y deja reintentar', (tester) async {
      final repo = _FakeTransactions(() => Stream.error(Exception('falla')));
      await openRoute(
        tester,
        Routes.rules,
        prefs: _rappi,
        overrides: [transactionsRepositoryProvider.overrideWithValue(repo)],
      );
      expect(find.text('No pudimos contar tus movimientos'), findsOneWidget);
      repo.stream = () => Stream.value([expense('a', 'Rappi', 1000, testNow)]);
      await tapText(tester, 'Reintentar');
      expect(find.text('Cubre 1 movimiento'), findsOneWidget);
    });

    testWidgets('cambiar el comercio no deja la regla vieja', (tester) async {
      final container = await openRoute(tester, Routes.rules, prefs: _rappi);
      await tapText(tester, 'Los movimientos de Rappi van a Cafés y salidas');
      expect(find.text('Cambiar regla'), findsWidgets);
      await writeIn(tester, 'Los movimientos de', 'Rappi pedido');
      await tapText(tester, 'Guardar regla');
      expect(container.read(categoryRulesProvider).map((r) => r.keyword), [
        'Rappi pedido',
      ]);
    });

    testWidgets('eliminar se puede deshacer', (tester) async {
      final container = await openRoute(tester, Routes.rules, prefs: _rappi);
      await tapText(tester, 'Los movimientos de Rappi van a Cafés y salidas');
      await tapNamed(tester, 'Eliminar regla');
      expect(find.text('Eliminamos la regla de Rappi'), findsOneWidget);
      expect(container.read(categoryRulesProvider), isEmpty);
      await tapText(tester, 'Deshacer');
      expect(container.read(categoryRulesProvider), hasLength(1));
    });

    testWidgets('si falla a mitad de camino, avisa y se puede seguir', (
      tester,
    ) async {
      var fail = true;
      final changed = <String>[];
      final repo = _FakeTransactions(
        () => Stream.value([
          expense('a', 'Rappi 1', 1000, testNow),
          expense('b', 'Rappi 2', 1000, testNow),
        ]),
        onUpdate: (t) async {
          if (t.id == 'b' && fail) throw Exception('falla');
          changed.add(t.id);
        },
      );
      await openRoute(
        tester,
        Routes.newRuleFor(keyword: 'Rappi', categoryId: 'salidas'),
        overrides: [transactionsRepositoryProvider.overrideWithValue(repo)],
      );
      await tapText(tester, 'Crear regla');
      expect(find.textContaining('No pudimos terminar'), findsOneWidget);
      fail = false;
      await tapText(tester, 'Crear regla');
      expect(changed, containsAll(['a', 'b']));
      expect(find.text('Regla nueva'), findsNothing);
    });
  });

  group('Cobros raros', () {
    test('en los datos de prueba', () async {
      final txs = await MockTransactionsRepository(
        now: () => now,
        latency: Duration.zero,
      ).watch().first;
      final found = detectAnomalies(txs, now);
      final byKind = {for (final a in found) a.kind: a};
      expect(byKind.keys, {
        AnomalyKind.duplicate,
        AnomalyKind.unusual,
        AnomalyKind.bankFee,
      });
      expect(byKind[AnomalyKind.duplicate]!.transaction.id, 't20');
      expect(byKind[AnomalyKind.unusual]!.transaction.id, 't1');
      expect(byKind[AnomalyKind.unusual]!.reference, 35000);
      expect(byKind[AnomalyKind.bankFee]!.transaction.id, 't21');
      // Netflix subió de precio, pero eso no es un cobro raro.
      expect(found.any((a) => a.transaction.title == 'Netflix'), isFalse);
    });

    test('dos cobros iguales en cuentas distintas no son duplicado', () {
      final d = DateTime(2026, 10, 23, 10);
      expect(
        detectAnomalies([
          expense('a', 'Uber', 20000, d),
          expense(
            'b',
            'Uber',
            20000,
            d.add(const Duration(hours: 1)),
            account: 'visa',
          ),
        ], now),
        isEmpty,
      );
    });

    test('con menos de 3 compras previas no hay "lo normal"', () {
      expect(
        detectAnomalies([
          expense('a', 'Mercado', 30000, DateTime(2026, 9)),
          expense('b', 'Mercado', 30000, DateTime(2026, 9, 15)),
          expense('c', 'Mercado', 200000, DateTime(2026, 10, 23)),
        ], now),
        isEmpty,
      );
    });

    test('un cobro alto pero poco más que lo normal no es raro', () {
      expect(
        detectAnomalies([
          for (var i = 0; i < 3; i++)
            expense('p$i', 'Droguería', 10000, DateTime(2026, 8 + i, 5)),
          // 2 veces lo normal, pero solo $10.000 de diferencia.
          expense('n', 'Droguería', 20000, DateTime(2026, 10, 23)),
        ], now),
        isEmpty,
      );
    });

    test('un cobro viejo ya no avisa', () {
      expect(
        detectAnomalies([
          for (var i = 0; i < 3; i++)
            expense('p$i', 'Taller', 100000, DateTime(2026, 5 + i, 5)),
          expense('n', 'Taller', 500000, DateTime(2026, 10)),
        ], now),
        isEmpty,
      );
    });
  });

  group('Avisos y detalle', () {
    testWidgets('los cobros raros llegan a los avisos', (tester) async {
      final container = await pumpApp(tester);
      final titles = container
          .read(noticesProvider)
          .requireValue
          .map((n) => n.title);
      expect(titles, contains('Posible cobro duplicado: Rappi pedido'));
      expect(titles, contains('Cobro más alto de lo normal: Éxito Chapinero'));
      expect(titles, contains('Cobro del banco: Cuota de manejo tarjeta'));
    });

    testWidgets('el detalle avisa cuando el cobro es raro', (tester) async {
      await openRoute(tester, Routes.transaction('t20'));
      expect(find.text('Puede estar cobrado dos veces'), findsOneWidget);
    });

    testWidgets('un cobro normal no muestra aviso', (tester) async {
      await openRoute(tester, Routes.transaction('t4'));
      expect(find.text('Puede estar cobrado dos veces'), findsNothing);
      expect(find.text('Más alto de lo normal'), findsNothing);
    });
  });

  group('Accesibilidad', () {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('reglas (${mode.name})', (tester) async {
        final handle = tester.ensureSemantics();
        await openRoute(
          tester,
          Routes.rules,
          mode: mode,
          prefs: {
            'category_rules': [
              '{"keyword":"Rappi","categoryId":"salidas"}',
              '{"keyword":"Uber","categoryId":"transporte"}',
            ],
          },
        );
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/rules_${mode.name}.png'),
        );
        await expectAccessible(tester);
        handle.dispose();
      });

      testWidgets('crear regla (${mode.name})', (tester) async {
        final handle = tester.ensureSemantics();
        await openRoute(
          tester,
          Routes.newRuleFor(keyword: 'Rappi pedido', categoryId: 'salidas'),
          mode: mode,
        );
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/rule_editor_${mode.name}.png'),
        );
        await expectAccessible(tester);
        handle.dispose();
      });
    }

    for (final route in [Routes.rules, Routes.newRule]) {
      testWidgets('texto al 200 % no se rompe: $route', (tester) async {
        await openRoute(tester, route, textScale: 2);
        expect(tester.takeException(), isNull);
      });
    }
  });
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderContainer;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/storage/prefs.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/anomalies/domain/anomalies.dart';
import 'package:inti/features/notifications/data/notices.dart';
import 'package:inti/features/rules/data/rules_provider.dart';
import 'package:inti/features/rules/domain/category_rule.dart';
import 'package:inti/features/transactions/data/ledger.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

import '../../helpers/actions.dart';
import '../../helpers/pump.dart';

const _tall = Size(390, 1700);

/// Movimientos que fallan, no llegan o responden, y guarda los cambios.
class _FakeTransactions implements LocalTransactions {
  _FakeTransactions(this.stream, {this.onUpdateAll});

  Stream<List<Transaction>> Function() stream;
  final Future<void> Function(List<Transaction> changed)? onUpdateAll;

  @override
  Stream<List<Transaction>> watch() => stream();

  @override
  Future<void> updateAll(List<Transaction> changed) async =>
      await onUpdateAll?.call(changed);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// El repositorio de prueba, que cuenta cuántas veces se le habla.
class _CountingTransactions extends MockTransactionsRepository {
  _CountingTransactions() : super(now: () => testNow, latency: Duration.zero);

  final sent = <int>[];

  @override
  Future<void> update(Transaction transaction) async {
    sent.add(1);
    await super.update(transaction);
  }

  @override
  Future<void> updateAll(List<Transaction> changed) async {
    sent.add(changed.length);
    await super.updateAll(changed);
  }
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
      final book = RuleBook(const [
        CategoryRule(keyword: 'exito', categoryId: 'mercado'),
        // Una sin palabra no puede nombrarlos a todos.
        CategoryRule(keyword: ' ', categoryId: 'salud'),
      ]);
      expect(book.ruleFor('Éxito Chapinero')?.categoryId, 'mercado');
      expect(book.ruleFor('ÉXITO')?.categoryId, 'mercado');
      expect(book.ruleFor('Carulla'), isNull);
    });

    test('gana la palabra más específica', () {
      const rules = [
        CategoryRule(keyword: 'Uber', categoryId: 'transporte'),
        CategoryRule(keyword: 'Uber Eats', categoryId: 'salidas'),
      ];
      for (final order in [rules, rules.reversed.toList()]) {
        final book = RuleBook(order);
        expect(book.ruleFor('Uber Eats Colombia')?.categoryId, 'salidas');
        expect(book.ruleFor('Uber viaje')?.categoryId, 'transporte');
        expect(book.ruleFor('Rappi'), isNull);
      }
    });

    test('si empatan, gana la más nueva', () {
      const a = CategoryRule(keyword: 'casa', categoryId: 'hogar');
      const b = CategoryRule(keyword: 'cafe', categoryId: 'salidas');
      expect(RuleBook(const [a, b]).ruleFor('Casa Café'), same(b));
      expect(RuleBook(const [b, a]).ruleFor('Casa Café'), same(a));
    });

    test('una regla general no pisa lo de otra más específica', () {
      const specific = CategoryRule(
        keyword: 'Rappi pedido',
        categoryId: 'salidas',
      );
      const general = CategoryRule(keyword: 'rappi', categoryId: 'mercado');
      final merchants = Merchants([
        expense('a', 'Rappi pedido', 30000, now, category: 'salidas'),
        expense('b', 'RAPPI PEDIDO', 30000, now, category: 'salidas'),
        expense('c', 'Rappi Turbo', 30000, now),
      ]);
      final rules = withRule(const [specific], general);
      final change = changeOf(general, merchants, rules: rules);
      expect(change.affected.map((t) => t.id), ['c']);
      expect(change.ruledByOther, ['Rappi pedido']);
      // Y cada movimiento cuenta en una sola: la que lo clasifica.
      final reach = reachOf(rules, merchants);
      expect(reach[specific.id]!.inPlace, 2);
      expect(
        (reach[general.id]!.inPlace, reach[general.id]!.elsewhere),
        (0, 1),
      );
      // Al quitar la específica, la general sí los nombra.
      final alone = changeOf(general, merchants, rules: const [general]);
      expect(alone.affected.map((t) => t.id), ['a', 'b', 'c']);
    });

    test('cambiar la palabra de una regla la reemplaza', () {
      const old = CategoryRule(keyword: 'Rappi', categoryId: 'salidas');
      const next = CategoryRule(keyword: 'Rappi pedido', categoryId: 'salidas');
      const other = CategoryRule(keyword: 'Uber', categoryId: 'transporte');
      expect(withRule(const [old, other], next, instead: old), [other, next]);
      expect(withRule(const [old, other], next), [old, other, next]);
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
        // Aún no se sabe si es un gasto.
        expense('d', 'Rappi', 30000, now).copyWith(needsReview: true),
      ];
      final change = changeOf(rule, Merchants(txs), rules: const [rule]);
      expect(change.affected.map((t) => t.id), ['a']);
      expect(change.ruledByOther, isEmpty);
    });

    test('comercios sin clasificar que se repiten', () {
      final txs = [
        expense('a', 'Rappi pedido', 30000, now),
        expense('b', 'RAPPI PEDIDO', 30000, now),
        expense('c', 'Peluquería', 30000, now),
        expense('d', 'Éxito', 30000, now, category: 'mercado'),
        expense('e', 'Éxito', 30000, now, category: 'mercado'),
      ];
      final merchants = Merchants(txs);
      expect(unsortedMerchants(merchants, const []).map((m) => m.count), [2]);
      expect(
        unsortedMerchants(merchants, const [
          CategoryRule(keyword: 'rappi', categoryId: 'salidas'),
        ]),
        isEmpty,
      );
    });

    test('una categoría que no conocemos es Otros, no Mercado', () {
      expect(Categories.byId('xx'), Categories.other);
      expect(Categories.byId('mercado'), Categories.groceries);
      expect(Categories.canPick('xx'), isFalse);
      expect(Categories.canPick(null), isFalse);
      // Los traslados se marcan aparte.
      expect(Categories.canPick('traslado'), isFalse);
      expect(Categories.canPick('mercado'), isTrue);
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
      // El cielo empieza arriba, como en las demás pantallas vacías.
      expect(tester.widget<AppPage>(find.byType(AppPage).last).sky, isTrue);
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

    testWidgets('deshacer una no devuelve otra que se eliminó después', (
      tester,
    ) async {
      final container = await openRoute(tester, Routes.rules);
      final rules = container.read(categoryRulesProvider.notifier);
      List<String> words() => [
        for (final r in container.read(categoryRulesProvider)) r.keyword,
      ];
      for (final word in ['Rappi', 'Uber', 'Netflix']) {
        await rules.add(keyword: word, categoryId: 'salidas');
      }
      final before = container.read(categoryRulesProvider);
      await rules.remove('uber');
      final after = container.read(categoryRulesProvider);
      await rules.remove('netflix');
      await rules.undo(before: before, after: after);
      expect(words(), ['Rappi', 'Uber']);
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
      // Se creó sin cambiar los que ya había: no los cubre.
      expect(
        find.text('Aplica a 2 que ya tienes, sin cambiarlos'),
        findsOneWidget,
      );
      await tapText(tester, 'Los movimientos de Rappi van a Cafés y salidas');
      await tapText(tester, 'Guardar regla');
      expect(
        find.text('Cambiamos la regla y clasificamos 2 movimientos'),
        findsOneWidget,
      );
      expect(find.text('Cubre 2 movimientos'), findsOneWidget);
    });

    testWidgets('una general no cambia lo que ya clasifica otra, y lo dice', (
      tester,
    ) async {
      final container = await openRoute(
        tester,
        Routes.rules,
        prefs: {
          'category_rules': [
            '{"keyword":"Rappi pedido","categoryId":"salidas"}',
          ],
        },
      );
      await tapText(tester, 'Crear regla');
      await writeIn(tester, 'Los movimientos de', 'rappi');
      await tapText(tester, 'Mercado');
      expect(
        find.text('Rappi pedido tiene su propia regla y sigue igual.'),
        findsOneWidget,
      );
      await tapText(tester, 'Crear regla');
      expect(find.text('Creamos la regla de rappi'), findsOneWidget);
      expect(
        container
            .read(transactionsProvider)
            .requireValue
            .where((t) => t.title == 'Rappi pedido')
            .map((t) => t.categoryId),
        everyElement('otros'),
      );
      // Los dos pedidos cuentan en la suya, no en las dos.
      expect(find.text('Aún no cubre ninguno'), findsOneWidget);
      expect(
        find.text('Aplica a 2 que ya tienes, sin cambiarlos'),
        findsOneWidget,
      );
    });

    testWidgets('aplicar y deshacer son un solo envío, y no pisan lo que se '
        'cambió después', (tester) async {
      final repo = _CountingTransactions();
      final container = await openRoute(
        tester,
        Routes.newRuleFor(keyword: 'Rappi', categoryId: 'salidas'),
        overrides: [transactionsRepositoryProvider.overrideWithValue(repo)],
      );
      var changes = 0;
      container.listen(transactionsProvider, (_, _) => changes++);
      await tapText(tester, 'Crear regla');
      expect(repo.sent, [2]);
      expect(changes, 1);
      // Mientras tanto, uno se mueve a mano y al otro se le pone una nota.
      final [first, second, ...] = container
          .read(transactionsProvider)
          .requireValue
          .where((t) => t.title == 'Rappi pedido')
          .toList();
      unawaited(
        container.read(localLedgerProvider).transactions.updateAll([
          first.copyWith(categoryId: 'mercado'),
          second.copyWith(note: 'Cena'),
        ]),
      );
      await tester.pumpAndSettle();
      await tapText(tester, 'Deshacer');
      expect(repo.sent, [2, 2, 1]);
      Transaction now(String id) => container
          .read(transactionsProvider)
          .requireValue
          .firstWhere((t) => t.id == id);
      expect(now(first.id).categoryId, 'mercado');
      expect(
        (now(second.id).categoryId, now(second.id).note),
        ('otros', 'Cena'),
      );
      expect(
        find.text('Tus reglas y tus movimientos quedaron como estaban'),
        findsOneWidget,
      );
    });

    testWidgets('los conteos no se rehacen si no cambió nada', (tester) async {
      final container = await openRoute(tester, Routes.rules, prefs: _rappi);
      final before = container.read(ruleReachProvider).requireValue;
      await tapText(tester, 'Crear regla');
      await writeIn(tester, 'Los movimientos de', 'Uber');
      expect(container.read(ruleReachProvider).requireValue, same(before));
      await closeTask(tester);
      await tapText(tester, 'Descartar regla');
      expect(container.read(ruleReachProvider).requireValue, same(before));
      expect(find.textContaining('Aplica a 2'), findsOneWidget);
    });

    testWidgets('un enlace con una categoría que no existe deja elegirla', (
      tester,
    ) async {
      await openRoute(
        tester,
        Routes.newRuleFor(keyword: 'Rappi', categoryId: 'xx'),
      );
      await tapText(tester, 'Crear regla');
      expect(find.text('Elige una categoría.'), findsOneWidget);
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
      repo.stream = () => Stream.value([
        expense('a', 'Rappi', 1000, testNow, category: 'salidas'),
        expense('b', 'Rappi', 1000, testNow),
      ]);
      await tapText(tester, 'Reintentar');
      expect(
        find.text('Cubre 1 movimiento. Otro sigue donde estaba'),
        findsOneWidget,
      );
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

    testWidgets('si falla, no queda la regla a medias y se puede reintentar', (
      tester,
    ) async {
      var fail = true;
      final changed = <String>[];
      final repo = _FakeTransactions(
        () => Stream.value([
          expense('a', 'Rappi 1', 1000, testNow),
          expense('b', 'Rappi 2', 1000, testNow),
        ]),
        onUpdateAll: (all) async {
          if (fail) throw Exception('falla');
          changed.addAll(all.map((t) => t.id));
        },
      );
      final container = await openRoute(
        tester,
        Routes.newRuleFor(keyword: 'Rappi', categoryId: 'salidas'),
        overrides: [transactionsRepositoryProvider.overrideWithValue(repo)],
      );
      await tapText(tester, 'Crear regla');
      expect(
        find.textContaining('No pudimos guardar la regla'),
        findsOneWidget,
      );
      expect(container.read(categoryRulesProvider), isEmpty);
      fail = false;
      await tapText(tester, 'Crear regla');
      expect(changed, ['a', 'b']);
      expect(container.read(categoryRulesProvider), hasLength(1));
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

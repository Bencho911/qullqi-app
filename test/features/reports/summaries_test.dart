import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderContainer;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/share/share_service.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/reports/domain/summaries.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:inti/features/transactions/presentation/transaction_tile.dart';

import '../../helpers/actions.dart';
import '../../helpers/pump.dart';

const _tall = Size(390, 1800);

Future<ProviderContainer> open(
  WidgetTester tester, {
  ThemeMode mode = ThemeMode.light,
  double textScale = 1,
  Map<String, Object> prefs = const {},
  List<Override> overrides = const [],
  String route = Routes.summaries,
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

/// Movimientos fijos, o una falla.
class _FakeTransactions implements TransactionsRepository {
  _FakeTransactions(this.items);

  List<Transaction>? items;

  @override
  Stream<List<Transaction>> watch() =>
      items == null ? Stream.error(Exception('falla')) : Stream.value(items!);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Hoja de compartir que guarda lo que recibió.
class _FakeShare implements ShareService {
  String? shared;

  @override
  Future<bool> text(String text, {String? subject, Rect? origin}) async {
    shared = text;
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final now = DateTime(2026, 10, 24, 14, 45);

  group('Cálculos', () {
    late List<Transaction> txs;
    setUpAll(() async {
      txs = await MockTransactionsRepository(
        now: () => now,
        latency: Duration.zero,
      ).watch().first;
    });

    test('últimos 7 días', () {
      final s = lastSevenDays(txs, now, Scope.all);
      expect(s.start, DateTime(2026, 10, 18));
      expect(s.end, DateTime(2026, 10, 24));
      expect(s.income, 5571000);
      expect(s.expense, 511900);
      expect(s.saved, 5059100);
      // En los 7 días anteriores no hubo movimientos.
      expect(s.previousExpense, 0);
      expect(s.count, 13);
      expect(s.byCategory.first.$1.id, 'software');
      expect(s.byCategory.first.$2, 142000);
      expect(s.biggest.map((t) => t.title), [
        'Figma y Notion',
        'Éxito Chapinero',
        'Terpel Calle 100',
      ]);
      expect(s.range, '18 al 24 de octubre');
      expect(comparisonText(s), isNull);
    });

    test('septiembre se compara con agosto', () {
      final s = monthSummary(txs, DateTime(2026, 9), now, Scope.all);
      expect(s.title, 'Septiembre');
      expect(s.range, '1 al 30 de septiembre');
      // Arriendo + Netflix + Spotify + Éxito.
      expect(s.expense, 1286800);
      expect(s.income, 2500000);
      expect(s.previousExpense, 86800);
      expect(s.expenseChange, 1200000);
      expect(comparisonText(s), r'Gastaste $1.200.000 más que en agosto.');
    });

    test('el mes en curso llega hasta hoy y lo dice al comparar', () {
      final s = monthSummary(txs, now, now, Scope.all);
      expect(s.title, 'Octubre');
      expect(s.ongoing, isTrue);
      expect(s.range, '1 al 24 de octubre');
      expect(s.income, 5571000);
      expect(s.expense, 511900);
      expect(s.previousExpense, 1286800);
      expect(s.expenseChange, -774900);
      expect(
        comparisonText(s),
        r'Llevas $774.900 menos que en todo septiembre.',
      );
      // A mitad de mes, gastar menos en algo todavía no es un cambio.
      expect(s.changes.every((c) => c.difference > 0), isTrue);
      final groceries = s.changes.firstWhere((c) => c.category.id == 'mercado');
      expect(groceries.difference, 50400);
    });

    test('el primer día del mes no dice "1 al 1"', () {
      final first = DateTime(2026, 11, 1, 9);
      expect(
        monthSummary(txs, first, first, Scope.all).range,
        '1 de noviembre',
      );
    });

    test('un mes cerrado cuenta también lo que bajó', () {
      final december = DateTime(2026, 11, 30, 12);
      final s = monthSummary(txs, DateTime(2026, 10), december, Scope.all);
      expect(s.ongoing, isFalse);
      expect(s.changes.first.category.id, 'hogar');
      expect(s.changes.first.difference, -1200000);
    });

    test('en la vista Personal no cuenta lo del negocio', () {
      final s = lastSevenDays(txs, now, Scope.personal);
      expect(s.income, 150000);
      expect(s.expense, 511900 - 142000);
    });

    test('los meses van del actual al primero con movimientos', () {
      expect(monthsWithHistory(txs, now), [
        DateTime(2026, 10),
        DateTime(2026, 9),
        DateTime(2026, 8),
        DateTime(2026, 7),
      ]);
      expect(monthsWithHistory(const [], now), [DateTime(2026, 10)]);
      expect(monthTitle(DateTime(2025, 12), now), 'Diciembre de 2025');
    });

    test('el texto para mandar', () {
      final text = summaryText(monthSummary(txs, now, now, Scope.all));
      expect(text, contains('Octubre, hasta hoy (1 al 24 de octubre)'));
      expect(text, contains(r'Entró: $5.571.000'));
      expect(text, contains(r'Quedó: $5.059.100'));
      expect(text, contains(r'- Software: $142.000'));
      expect(text, contains(r'Gastos: $774.900 menos que en todo septiembre.'));
      final week = summaryText(lastSevenDays(txs, now, Scope.all));
      expect(week, contains('Últimos 7 días (18 al 24 de octubre)'));
      expect(week, isNot(contains('anteriores')));
    });
  });

  group('Pantalla', () {
    testWidgets('abre en el mes actual', (tester) async {
      await open(tester);
      expect(find.text('Te va quedando'), findsOneWidget);
      expect(semanticsLabel('5.059.100 pesos'), findsOneWidget);
      expect(semanticsLabel('Entró 5.571.000 pesos'), findsOneWidget);
      expect(semanticsLabel('Salió 511.900 pesos'), findsOneWidget);
      expect(find.text(r'Ya llevas $50.400 más en Mercado'), findsOneWidget);
    });

    testWidgets('un enlace abre el mes que pide, si tiene movimientos', (
      tester,
    ) async {
      await open(tester, route: Routes.summariesOf(DateTime(2026, 9)));
      expect(find.text('Del 1 al 30 de septiembre.'), findsOneWidget);
      await open(tester, route: '/resumenes?mes=2019-01');
      expect(find.text('Del 1 al 24 de octubre.'), findsOneWidget);
      await open(tester, route: '/resumenes?mes=nada');
      expect(find.text('Del 1 al 24 de octubre.'), findsOneWidget);
    });

    testWidgets('otro mes y la semana, en un toque', (tester) async {
      await open(tester);
      await tapText(tester, 'Septiembre');
      expect(find.text('Te quedaste con'), findsOneWidget);
      expect(find.text('Del 1 al 30 de septiembre.'), findsOneWidget);
      expect(
        find.text(r'Gastaste $1.200.000 más que en agosto.'),
        findsOneWidget,
      );
      await tapText(tester, 'Últimos 7 días');
      expect(find.text('Del 18 al 24 de octubre.'), findsOneWidget);
    });

    testWidgets('tocar una categoría muestra sus gastos', (tester) async {
      final handle = tester.ensureSemantics();
      await open(tester);
      await tapNamed(tester, RegExp('^Otros, 88'));
      expect(
        find.text(r'$88.900 en 3 gastos, del 1 al 24 de octubre.'),
        findsOneWidget,
      );
      expect(find.byType(TransactionTile), findsNWidgets(3));
      // Los filtros de Movimientos no se tocan: se vuelve a donde estaba.
      await goBack(tester);
      expect(find.text('En qué se fue'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('un gasto que cambia de categoría deja de aparecer', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final container = await open(tester);
      await tapNamed(tester, RegExp('^Mercado, 85'));
      expect(find.byType(TransactionTile), findsOneWidget);
      final repo = container.read(transactionsRepositoryProvider);
      final all = container.read(transactionsProvider).requireValue;
      final expense = all.firstWhere(
        (t) => t.categoryId == 'mercado' && t.amount == 85400,
      );
      await tester.runAsync(
        () => repo.update(expense.copyWith(categoryId: 'hogar')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Sin gastos del 1 al 24 de octubre.'), findsOneWidget);
      expect(find.byType(TransactionTile), findsNothing);
      handle.dispose();
    });

    testWidgets('el mes elegido queda a la vista en la fila', (tester) async {
      await open(tester);
      await tapText(tester, 'Agosto');
      final chip = tester.getRect(find.widgetWithText(AppChip, 'Agosto'));
      expect(chip.left, greaterThanOrEqualTo(0));
      expect(chip.right, lessThanOrEqualTo(_tall.width));
    });

    testWidgets('compartir manda el texto del periodo que se ve', (
      tester,
    ) async {
      final share = _FakeShare();
      await open(
        tester,
        overrides: [shareServiceProvider.overrideWithValue(share)],
      );
      await tapText(tester, 'Septiembre');
      await tapText(tester, 'Compartir resumen');
      expect(share.shared, startsWith('Septiembre (1 al 30 de septiembre)'));
    });

    testWidgets('sin hoja de compartir, copia y avisa', (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      await open(tester);
      await tapText(tester, 'Compartir resumen');
      expect(copied, contains('Octubre, hasta hoy'));
      expect(
        find.text('Copiamos el resumen para que lo envíes'),
        findsOneWidget,
      );
    });

    testWidgets('dice de qué parte de la plata habla', (tester) async {
      await open(tester, prefs: {'scope': 'business'});
      expect(find.text('Negocio'), findsOneWidget);
      expect(semanticsLabel('Salió 142.000 pesos'), findsOneWidget);
    });

    testWidgets('un mes sin movimientos tiene salida', (tester) async {
      await open(tester, prefs: {'scope': 'business'});
      await tapText(tester, 'Agosto');
      expect(
        find.text('Agosto no tiene movimientos en Negocio'),
        findsOneWidget,
      );
      await tapText(tester, 'Ver este mes');
      expect(find.byType(Figure), findsOneWidget);
    });

    testWidgets('si falla, no muestra un cero y deja reintentar', (
      tester,
    ) async {
      final repo = _FakeTransactions(null);
      await open(
        tester,
        overrides: [transactionsRepositoryProvider.overrideWithValue(repo)],
      );
      expect(find.text('No pudimos cargar tu resumen'), findsOneWidget);
      expect(find.byType(Figure), findsNothing);
      repo.items = [
        Transaction(
          id: 'a',
          title: 'Nómina',
          amount: 2000000,
          kind: TransactionKind.income,
          accountId: 'nequi',
          categoryId: 'honorarios',
          ownership: Ownership.personal,
          date: now,
        ),
      ];
      await tapText(tester, 'Reintentar');
      expect(semanticsLabel('2.000.000 pesos'), findsOneWidget);
      expect(find.text('No hubo gastos.'), findsOneWidget);
    });

    testWidgets('gastar más de lo que entró se dice sin un signo menos', (
      tester,
    ) async {
      await open(tester, prefs: {'scope': 'personal'});
      // Este mes: entraron 150.000 y salieron 369.900.
      expect(find.text('Vas gastando más de lo que entra'), findsOneWidget);
      expect(semanticsLabel('219.900 pesos'), findsOneWidget);
    });
  });

  group('Capturas y accesibilidad', () {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('resumen (${mode.name})', (tester) async {
        final handle = tester.ensureSemantics();
        await open(tester, mode: mode);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/summary_${mode.name}.png'),
        );
        await expectAccessible(tester);
        handle.dispose();
      });
    }

    testWidgets('texto al 200 % no se rompe', (tester) async {
      await open(tester, textScale: 2);
      expect(tester.takeException(), isNull);
    });
  });
}

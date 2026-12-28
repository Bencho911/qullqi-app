import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/theme/app_colors.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/features/business/data/business_back_office.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/business/domain/bill.dart';
import 'package:inti/features/business/domain/business.dart';
import 'package:inti/features/business/presentation/widgets/totals.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

import '../../helpers/actions.dart';
import '../../helpers/audit.dart';
import '../../helpers/screens.dart';

/// Un negocio que mueve miles de millones, y un mes en que perdió plata.
void main() {
  Transaction movement(String id, int amount, TransactionKind kind) =>
      Transaction(
        id: id,
        title: 'Maquinaria',
        amount: amount,
        kind: kind,
        accountId: 'davivienda',
        categoryId: Categories.software.id,
        ownership: Ownership.business,
        date: DateTime(2026, 10, 20, 9),
      );

  /// Lo que salió y lo que entró en octubre.
  List<Override> world({required int spent, required int earned}) => [
    transactionsProvider.overrideWith(
      (_) => Stream.value([
        movement('salio', spent, TransactionKind.expense),
        movement('entro', earned, TransactionKind.income),
      ]),
    ),
    invoicesProvider.overrideWith(
      (_) => Stream.value([
        for (final (id, client, base) in [
          ('1', 'Café Origen S.A.S.', 4938137992),
          ('2', 'Estudio Alameda S.A.S.', 9876543210),
        ])
          Invoice(
            id: id,
            client: client,
            number: 'F-000$id',
            base: base,
            chargesIva: true,
            issued: DateTime(2026, 10, 10),
            due: DateTime(2026, 10, 20),
          ),
      ]),
    ),
    billsProvider.overrideWith(
      (_) => Stream.value([
        Bill(
          id: 'b',
          supplier: 'Papelería El Norte',
          concept: 'Insumos de oficina',
          amount: 3456789012,
          due: DateTime(2026, 10, 21),
          categoryId: Categories.other.id,
        ),
      ]),
    ),
  ];
  final loss = world(spent: 4938786537, earned: 76053);
  final gain = world(spent: 76053, earned: 4938786537);

  Future<void> open(
    WidgetTester tester,
    String route,
    List<Override> overrides, {
    Size size = const Size(390, 844),
    double textScale = 1,
    ThemeMode mode = ThemeMode.light,
    String? scope,
  }) => openScreen(
    tester,
    AppScreen('grande', route, scope: scope, overrides: overrides),
    size: size,
    textScale: textScale,
    mode: mode,
  );

  /// El color con que se ve la ganancia, o la pérdida, del mes.
  (Color?, AppColors) resultOf(WidgetTester tester) {
    const amount = 4938786537 - 76053;
    final f = find.byWidgetPredicate(
      (w) => w is RowAmount && w.value == amount,
      skipOffstage: false,
    );
    final text = find.descendant(
      of: f,
      matching: find.byType(Text),
      skipOffstage: false,
    );
    return (tester.widget<Text>(text).style!.color, tester.element(f).colors);
  }

  group('Un mes con pérdida', () {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('va en rojo y con su palabra en Tu negocio (${mode.name})', (
        tester,
      ) async {
        try {
          await open(tester, Routes.businessHub, loss, mode: mode);
          expect(find.text('Pérdida de octubre'), findsOneWidget);
          expect(find.text('Ganancia de octubre'), findsNothing);
          final (color, c) = resultOf(tester);
          expect(color, c.danger);
        } finally {
          resetPlatform();
        }
      });
    }

    testWidgets('y también en el Inicio del negocio', (tester) async {
      try {
        await open(
          tester,
          Routes.home,
          loss,
          size: const Size(390, 2600),
          scope: 'business',
        );
        expect(find.text('Pérdida de octubre'), findsOneWidget);
        final (color, c) = resultOf(tester);
        expect(color, c.danger);
      } finally {
        resetPlatform();
      }
    });

    testWidgets('una ganancia va en tinta', (tester) async {
      try {
        await open(tester, Routes.businessHub, gain);
        expect(find.text('Ganancia de octubre'), findsOneWidget);
        final (color, c) = resultOf(tester);
        expect(color, c.ink);
      } finally {
        resetPlatform();
      }
    });
  });

  group('Con miles de millones en 320 px nada se parte ni se corta', () {
    for (final (name, route) in [
      ('Tu negocio', Routes.businessHub),
      ('IVA estimado', Routes.iva),
      ('Impuestos', Routes.taxes),
    ]) {
      for (final scale in [1.0, 1.15, 2.0]) {
        testWidgets('$name con la letra al ${(scale * 100).round()} %', (
          tester,
        ) async {
          final handle = tester.ensureSemantics();
          try {
            await open(
              tester,
              route,
              loss,
              size: const Size(320, 640),
              textScale: scale,
            );
            expect(await auditScreen(tester), isEmpty);
          } finally {
            resetPlatform();
            handle.dispose();
          }
        });
      }
    }
  });

  for (final (name, route, field) in [
    ('factura', Routes.newInvoice, 'Valor antes de IVA'),
    ('cotización', Routes.newQuote, 'Valor'),
  ]) {
    testWidgets('tampoco el IVA en el total de una $name nueva', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      try {
        await open(
          tester,
          route,
          const [],
          size: const Size(320, 640),
          textScale: 1.15,
        );
        await writeIn(tester, field, '98765432101');
        expect(find.textContaining(r'$18.765.432.099 de IVA'), findsOneWidget);
        expect(await auditScreen(tester), isEmpty);
      } finally {
        resetPlatform();
        handle.dispose();
      }
    });
  }

  testWidgets('si cabe, el monto sigue al lado', (tester) async {
    try {
      await open(tester, Routes.businessHub, loss);
      final title = tester.getRect(find.text('Pérdida de octubre'));
      final amount = tester.getRect(find.text(r'$4.938.710.484'));
      expect(amount.left, greaterThan(title.right));
    } finally {
      resetPlatform();
    }
  });
}

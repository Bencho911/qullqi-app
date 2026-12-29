import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/sharing/data/sharing_repositories.dart';
import 'package:inti/features/transactions/data/ledger.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

import '../helpers/pump.dart';

/// Lo que pasa si la persona toca otra cosa mientras se guarda lo anterior: con
/// la demora de la app y con una red más lenta.
void main() {
  Future<void> wait(WidgetTester tester, int ms) async {
    for (var i = 0; i < ms; i += 50) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<ProviderContainer> start(
    WidgetTester tester, {
    int latency = 700,
    DateTime? today,
  }) async {
    final c = await pumpApp(
      tester,
      latency: Duration(milliseconds: latency),
      clock: () => today ?? testNow,
      settle: false,
    );
    c.listen(transactionsProvider, (_, _) {});
    await wait(tester, latency * 2 + 500);
    return c;
  }

  /// Abre [route] y espera a que cargue lo suyo.
  Future<void> open(
    WidgetTester tester,
    ProviderContainer c,
    String route, {
    int latency = 700,
  }) {
    unawaited(c.read(routerProvider).push<void>(route));
    return wait(tester, latency + 800);
  }

  Future<void> tapOn(WidgetTester tester, Finder f, {int after = 50}) async {
    await tester.ensureVisible(f.last);
    await tester.pump();
    await tester.tap(f.hitTestable().last);
    await wait(tester, after);
  }

  int balance(ProviderContainer c, String id) => c
      .read(accountsProvider)
      .requireValue
      .firstWhere((a) => a.id == id)
      .balance;

  group('Dos cambios seguidos a un movimiento', () {
    const box = 'manual-0';
    final marks = find.text('Fue un traslado entre tus cuentas');
    final denies = find.text('No fue un traslado');
    final saves = find.text('Guardar nota');

    Transaction? movement(ProviderContainer c) => c
        .read(transactionsProvider)
        .requireValue
        .where((t) => t.id == 'x')
        .firstOrNull;

    /// Un movimiento que nombra una cuenta que se lleva a mano.
    Future<ProviderContainer> page(
      WidgetTester tester,
      TransactionKind kind, {
      TransactionSource source = TransactionSource.synced,
      String note = '',
    }) async {
      final c = await start(tester);
      unawaited(
        c
            .read(accountsRepositoryProvider)
            .addManual(
              name: 'Caja',
              kind: AccountKind.cash,
              balance: 500000,
              ownership: Ownership.personal,
            ),
      );
      unawaited(
        c
            .read(localLedgerProvider)
            .transactions
            .add(
              Transaction(
                id: 'x',
                title: 'Movimiento Caja',
                amount: 100000,
                kind: kind,
                accountId: 'bancolombia',
                categoryId: Categories.groceries.id,
                ownership: Ownership.personal,
                date: testNow,
                source: source,
              ),
            ),
      );
      await wait(tester, 2000);
      await open(tester, c, Routes.transaction('x'));
      if (note.isNotEmpty) {
        await tester.enterText(find.byType(TextField).last, note);
        await tester.pump();
      }
      return c;
    }

    for (final kind in [TransactionKind.income, TransactionKind.expense]) {
      final what = kind.label.toLowerCase();
      for (final gap in [150, 450, 850, 1000, 2000]) {
        testWidgets('$what: a los $gap ms, no era un traslado', (tester) async {
          final c = await page(tester, kind);
          await tapOn(tester, marks, after: gap);
          await tapOn(tester, denies);
          await wait(tester, 9000);
          final t = movement(c)!;
          // La categoría que tenía tampoco se pierde.
          expect((t.kind, t.categoryId), (kind, Categories.groceries.id));
          expect(balance(c, box), 500000);
          // Lo último que se lee es lo último que se respondió.
          expect(find.text('Cuenta como $what'), findsOneWidget);
        });
      }

      testWidgets('$what: fue un traslado y enseguida la nota', (tester) async {
        final c = await page(tester, kind, note: 'Para la semana');
        await tapOn(tester, marks, after: 600);
        await tapOn(tester, saves);
        await wait(tester, 9000);
        final t = movement(c)!;
        expect((t.isTransfer, t.note), (true, 'Para la semana'));
        expect(balance(c, box), 500000 - t.signedAmount);
      });

      testWidgets('$what: fue un traslado y enseguida lo elimina', (
        tester,
      ) async {
        final c = await page(tester, kind, source: TransactionSource.imported);
        await tapOn(tester, marks, after: 600);
        await tapOn(tester, find.text('Eliminar movimiento'));
        await wait(tester, 9000);
        expect(movement(c), isNull);
        expect(balance(c, box), 500000);
      });
    }

    testWidgets('guardar la nota y enseguida Negocio', (tester) async {
      final c = await page(
        tester,
        TransactionKind.expense,
        note: 'Con un cliente',
      );
      await tapOn(tester, saves, after: 100);
      await tapOn(tester, find.text('Negocio'));
      await wait(tester, 5000);
      final t = movement(c)!;
      expect((t.note, t.ownership), ('Con un cliente', Ownership.business));
    });
  });

  testWidgets('el IVA se paga una vez aunque se repita', (tester) async {
    final c = await start(
      tester,
      latency: 5000,
      today: DateTime(2026, 11, 10, 9),
    );
    await open(tester, c, Routes.iva, latency: 5000);
    final before = balance(c, 'bancolombia');
    Future<void> pay() async {
      await tapOn(tester, find.text('Ya lo pagué'), after: 300);
      await tapOn(tester, find.textContaining('Bancolombia'), after: 300);
    }

    await pay();
    expect(find.text('Anotando…'), findsOneWidget);
    // Sale, vuelve a entrar y lo repite.
    c.read(routerProvider).pop();
    await wait(tester, 200);
    unawaited(c.read(routerProvider).push<void>(Routes.iva));
    await wait(tester, 300);
    await pay();
    await wait(tester, 30000);
    final paid = c
        .read(transactionsProvider)
        .requireValue
        .where((t) => t.id.startsWith('pago-iva'));
    expect(balance(c, 'bancolombia'), before - paid.single.amount);
  });

  group('Al quitar algo, lo que se abrió encima se queda', () {
    final options = find.byTooltip('Opciones de Viaje a Cartagena');
    final goal = find.byTooltip('Eliminar meta');
    final sure = find.byWidgetPredicate(
      (w) => w is AppButton && w.label.startsWith(RegExp('Quitar|Eliminar')),
    );
    for (final (route, taps, gone) in [
      (
        Routes.account('nequi'),
        [find.text('Quitar Nequi'), sure],
        'Esta cuenta ya no está en Inti',
      ),
      (
        Routes.investment('fondo-tyba'),
        [find.text('Quitar Fondo de inversión colectiva'), sure],
        'Esta inversión ya no está en Inti',
      ),
      (Routes.sharedGoal('sg-sai'), [goal, sure], 'Esta meta ya no existe'),
      (Routes.goal('g-computador'), [goal, sure], 'Esta meta ya no existe'),
      (
        Routes.budget('b-mercado'),
        [find.byTooltip('Eliminar presupuesto')],
        'Este presupuesto ya no existe',
      ),
      (
        Routes.group('g-viaje'),
        [options, find.text('Eliminar grupo'), sure],
        'Este grupo ya no existe',
      ),
    ]) {
      testWidgets(route, (tester) async {
        final c = await start(tester, latency: 6000);
        await open(tester, c, route, latency: 6000);
        for (final f in taps) {
          await tapOn(tester, f, after: 800);
        }
        await open(tester, c, Routes.newGoal, latency: 0);
        await tester.enterText(find.byType(TextField).first, 'Bicicleta');
        await wait(tester, 9000);
        expect(find.text('Bicicleta'), findsWidgets);
        c.read(routerProvider).pop();
        await wait(tester, 800);
        expect(find.text(gone), findsOneWidget);
      });
    }
  });

  group('En un grupo, un pago se anota una vez', () {
    final debt = find.textContaining('Laura te debe');

    testWidgets('mientras se guarda, la deuda no se toca', (tester) async {
      final c = await start(tester, latency: 4000);
      await open(tester, c, Routes.group('g-casa'), latency: 4000);
      await tapOn(tester, debt, after: 300);
      await tapOn(tester, find.text('Ya me pagó'), after: 300);
      await tester.tap(debt.last, warnIfMissed: false);
      await wait(tester, 300);
      expect(find.text('Ya me pagó'), findsNothing);
      await wait(tester, 6000);
      expect(c.read(settlementsProvider).requireValue, hasLength(1));
    });

    testWidgets('mientras se deshace algo, tampoco se toca', (tester) async {
      final c = await start(tester, latency: 4000);
      await open(tester, c, Routes.group('g-casa'), latency: 4000);
      await tapOn(tester, find.text('Mercado de la semana'), after: 300);
      await tapOn(tester, find.text('Eliminar gasto'), after: 3000);
      // Sin el mercado, tú le debes a Laura; al devolverlo, ella te debe a ti.
      final other = find.textContaining('Le debes');
      expect(other, findsOneWidget);
      await tapOn(tester, find.text('Deshacer'), after: 300);
      await tester.tap(other, warnIfMissed: false);
      await wait(tester, 300);
      expect(find.text('Ya le pagué'), findsNothing);
      await wait(tester, 3000);
      expect(debt, findsOneWidget);
      expect(c.read(settlementsProvider).requireValue, isEmpty);
    });

    testWidgets('aunque salga y vuelva', (tester) async {
      final c = await start(tester, latency: 6000);
      final id = Routes.group('g-casa');
      await open(tester, c, id, latency: 6000);
      await tapOn(tester, debt, after: 200);
      await tapOn(tester, find.text('Ya me pagó'), after: 200);
      c.read(routerProvider).pop();
      await wait(tester, 200);
      unawaited(c.read(routerProvider).push<void>(id));
      await wait(tester, 200);
      // Sigue guardándose: ni la fila ni «Quedar a mano» responden.
      for (final f in [debt, find.text('Quedar a mano')]) {
        await tester.tap(f.last, warnIfMissed: false);
        await wait(tester, 300);
        expect(find.text('Ya me pagó'), findsNothing);
      }
      await wait(tester, 9000);
      expect(c.read(settlementsProvider).requireValue, hasLength(1));
      // Cómo quedó se dice desde donde esté.
      expect(find.text('Quedaron a mano en Casa'), findsOneWidget);
    });
  });
}

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/business/data/business_back_office.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/home/domain/home_data.dart';
import 'package:inti/features/transactions/data/ledger.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

import '../helpers/pump.dart';

/// El tiempo pasa cuadro por cuadro, como en el teléfono.
Future<void> _frames(WidgetTester tester, int ms) async {
  for (var t = 0; t < ms; t += 16) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

/// Dos toques seguidos de una persona: el segundo cae [gap] milisegundos
/// después, unos píxeles al lado.
Future<void> _twice(WidgetTester tester, Offset at, int gap) async {
  for (final (spot, wait) in [(at, gap), (at + const Offset(3, -2), 900)]) {
    final finger = await tester.startGesture(spot);
    await _frames(tester, 64);
    await finger.up();
    await _frames(tester, wait - 64);
  }
}

/// El segundo toque de un doble toque es para lo mismo que el primero. Al abrir
/// una hoja no puede elegir lo que quedó debajo del dedo ni cerrarla; al elegir
/// en ella, no puede tocar la pantalla de atrás.
void main() {
  group('Al elegir, el segundo toque no llega a lo que queda atrás', () {
    for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
      /// Un gasto de $85.400 a medio escribir.
      Future<ProviderContainer> expense(WidgetTester tester) async {
        final container = await pumpApp(
          tester,
          animations: true,
          settle: false,
          size: platform == TargetPlatform.iOS ? phone : const Size(360, 800),
        );
        await _frames(tester, 1500);
        unawaited(container.read(routerProvider).push<void>(Routes.addExpense));
        await _frames(tester, 1200);
        for (final d in ['8', '5', '4', '0', '0']) {
          await tester.tap(find.text(d).last);
          await _frames(tester, 64);
        }
        expect(find.text(r'$85.400'), findsWidgets);
        return container;
      }

      testWidgets('la tarjeta en ${platform.name}: el monto no cambia', (
        tester,
      ) async {
        debugDefaultTargetPlatformOverride = platform;
        try {
          for (final gap in [80, 128, 200, 304]) {
            await expense(tester);
            await tester.tap(find.text('Pagaste con'));
            await _frames(tester, 1200);
            await _twice(
              tester,
              tester.getCenter(find.textContaining('Tarjeta Visa').last),
              gap,
            );
            expect(
              find.text(r'$85.400'),
              findsWidgets,
              reason: 'con $gap ms entre toques',
            );
            expect(find.textContaining('Tarjeta Visa'), findsWidgets);
            await tester.pumpWidget(const SizedBox.shrink());
            await _frames(tester, 500);
          }
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });

      testWidgets('la categoría en ${platform.name}: no se guarda solo', (
        tester,
      ) async {
        debugDefaultTargetPlatformOverride = platform;
        try {
          for (final gap in [80, 128, 200, 304]) {
            final container = await expense(tester);
            int saved() =>
                container.read(transactionsProvider).requireValue.length;
            final before = saved();
            await Scrollable.ensureVisible(
              tester.element(find.text('Más')),
              alignment: 0.5,
            );
            await _frames(tester, 200);
            await tester.tap(find.text('Más'));
            await _frames(tester, 1200);
            await _twice(
              tester,
              tester.getCenter(find.text('Otros').last),
              gap,
            );
            expect(saved(), before, reason: 'con $gap ms entre toques');
            await tester.pumpWidget(const SizedBox.shrink());
            await _frames(tester, 500);
          }
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });
    }
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('al eliminar en ${platform.name} no se abre otro movimiento', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = platform;
      try {
        for (final gap in [80, 128, 200, 304]) {
          final container = await pumpApp(
            tester,
            animations: true,
            settle: false,
          );
          await _frames(tester, 1500);
          final router = container.read(routerProvider)
            ..go(Routes.transactions);
          final note = await tester.runAsync(
            () => container
                .read(ledgerProvider)
                .record(
                  kind: TransactionKind.expense,
                  amount: 12000,
                  accountId: 'nequi',
                  categoryId: Categories.groceries.id,
                  ownership: Ownership.personal,
                ),
          );
          await _frames(tester, 600);
          unawaited(router.push<void>(Routes.transaction(note!.id)));
          await _frames(tester, 1200);
          final delete = find.text('Eliminar movimiento');
          await Scrollable.ensureVisible(
            tester.element(delete),
            alignment: 0.4,
          );
          await _frames(tester, 200);
          await _twice(tester, tester.getCenter(delete), gap);
          await _frames(tester, 600);
          expect(
            router.state.uri.path,
            Routes.transactions,
            reason: 'con $gap ms entre toques',
          );
          expect(find.textContaining('Eliminamos'), findsOneWidget);
          await tester.pumpWidget(const SizedBox.shrink());
          await _frames(tester, 500);
        }
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  testWidgets('la hoja que abrió un botón de arriba se queda abierta', (
    tester,
  ) async {
    for (final gap in [80, 128, 200, 304]) {
      await pumpApp(tester, animations: true, settle: false);
      await _frames(tester, 1500);
      final info = find.bySemanticsLabel('Cómo lo calculamos');
      await _twice(tester, tester.getCenter(info.first), gap);
      expect(
        find.text('Cómo calculamos tu disponible'),
        findsOneWidget,
        reason: 'con $gap ms entre toques',
      );
      // Pasado ese momento, tocar afuera la cierra como siempre.
      await tester.tapAt(const Offset(195, 90));
      await _frames(tester, 900);
      expect(find.text('Cómo calculamos tu disponible'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    // Sin movimiento, la hoja aparece de una: también tiene que esperar.
    for (final animations in [true, false]) {
      final how = animations ? '' : ', con movimiento reducido';
      Future<ProviderContainer> open(WidgetTester tester, String route) async {
        final container = await pumpApp(
          tester,
          animations: animations,
          settle: false,
          sheetArrival: animations ? null : const Duration(milliseconds: 400),
        );
        await _frames(tester, 1500);
        unawaited(container.read(routerProvider).push<void>(route));
        await _frames(tester, 1200);
        return container;
      }

      testWidgets('cobrar una factura en ${platform.name}$how', (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        try {
          for (final gap in [80, 128, 200, 304]) {
            final container = await open(tester, Routes.invoice('f-42'));
            bool paid() =>
                container
                    .read(invoicesProvider)
                    .requireValue
                    .firstWhere((i) => i.id == 'f-42')
                    .paidOn !=
                null;
            await _twice(
              tester,
              tester.getCenter(find.text('Ya me pagaron')),
              gap,
            );
            expect(paid(), isFalse, reason: 'con $gap ms entre toques');
            expect(find.text('¿A qué cuenta entró la plata?'), findsOneWidget);
            // Pasado ese momento, la lista responde como siempre.
            await tester.tap(find.text('Nequi'));
            await _frames(tester, 900);
            expect(paid(), isTrue);
            expect(find.text(r'Entraron $1.785.000 a Nequi'), findsOneWidget);
            await tester.pumpWidget(const SizedBox.shrink());
          }
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });

      testWidgets('pagarle a un proveedor en ${platform.name}$how', (
        tester,
      ) async {
        debugDefaultTargetPlatformOverride = platform;
        try {
          for (final gap in [128, 200, 304]) {
            final container = await open(tester, Routes.bills);
            final before = container
                .read(homeDataProvider)
                .requireValue
                .summary
                .available;
            await tester.tap(find.textContaining('Papelería El Norte:'));
            await _frames(tester, 1200);
            await _twice(
              tester,
              tester.getCenter(find.text('Ya le pagué')),
              gap,
            );
            expect(
              container
                  .read(billsProvider)
                  .requireValue
                  .firstWhere((b) => b.id == 'b-2')
                  .paidOn,
              isNull,
              reason: 'con $gap ms entre toques',
            );
            expect(
              container.read(homeDataProvider).requireValue.summary.available,
              before,
            );
            await tester.pumpWidget(const SizedBox.shrink());
          }
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });
    }
  }
}

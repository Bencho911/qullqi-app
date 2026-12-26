import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/features/business/data/business_back_office.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/home/domain/home_data.dart';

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

/// El segundo toque de un doble toque es para el botón que abrió la hoja: no
/// puede elegir la cuenta que quedó debajo del dedo, ni cerrarla.
void main() {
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

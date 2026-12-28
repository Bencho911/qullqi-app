import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/widgets/widgets.dart';

import '../../helpers/actions.dart';
import '../../helpers/pump.dart';

/// Una pantalla que elimina algo. Devolverlo falla las primeras [failures]
/// veces.
Future<List<String>> _pump(WidgetTester tester, {required int failures}) async {
  final log = <String>[];
  await pumpScreen(
    tester,
    Scaffold(
      body: Builder(
        builder: (context) => Column(
          children: [
            TextButton(
              onPressed: () => showUndo(
                context,
                'Eliminamos la factura F-0042',
                undo: () async {
                  log.add('devolver');
                  if (log.length <= failures) throw Exception('sin internet');
                },
                undone: 'Devolvimos la factura F-0042',
                failed: 'No pudimos devolverla. Intenta de nuevo.',
              ),
              child: const Text('Eliminar'),
            ),
            TextButton(
              onPressed: () => unawaited(
                showAppSheet<void>(
                  context,
                  title: 'Otra cosa',
                  builder: (_) => const Text('Contenido'),
                ),
              ),
              child: const Text('Abrir'),
            ),
          ],
        ),
      ),
    ),
  );
  return log;
}

void main() {
  testWidgets('si deshacer falla, se puede volver a intentar', (tester) async {
    final log = await _pump(tester, failures: 2);
    await tapText(tester, 'Eliminar');
    for (var i = 1; i <= 2; i++) {
      await tapText(tester, 'Deshacer');
      expect(log, hasLength(i));
      expect(
        find.text('No pudimos devolverla. Intenta de nuevo.'),
        findsOneWidget,
      );
    }
    await tapText(tester, 'Deshacer');
    expect(log, hasLength(3));
    expect(find.text('Devolvimos la factura F-0042'), findsOneWidget);
    expect(find.text('Deshacer'), findsNothing);
  });

  testWidgets('también con una hoja encima, donde el aviso no se vería', (
    tester,
  ) async {
    final log = await _pump(tester, failures: 1);
    await tapText(tester, 'Eliminar');
    // Toca "Deshacer" y abre una hoja antes de que el banco responda.
    final undo = tester.widget<TextButton>(
      find.widgetWithText(TextButton, 'Deshacer'),
    );
    await tapText(tester, 'Abrir');
    undo.onPressed!();
    await tester.pumpAndSettle();
    final retry = find.descendant(
      of: find.byType(InlineNotice),
      matching: find.text('Deshacer'),
    );
    expect(retry.hitTestable(), findsOneWidget);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(log, hasLength(2));
    expect(find.byType(InlineNotice), findsNothing);
  });

  testWidgets('tocar en otra parte de la hoja quita la falla', (tester) async {
    await _pump(tester, failures: 1);
    await tapText(tester, 'Eliminar');
    final undo = tester.widget<TextButton>(
      find.widgetWithText(TextButton, 'Deshacer'),
    );
    await tapText(tester, 'Abrir');
    undo.onPressed!();
    await tester.pumpAndSettle();
    expect(find.byType(InlineNotice), findsOneWidget);
    await tester.tap(find.text('Contenido'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.byType(InlineNotice), findsNothing);
  });
}

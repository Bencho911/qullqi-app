import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Acciones de una persona, sin depender de qué widget dibuja cada control:
/// así un cambio de diseño no obliga a reescribir las pruebas.

/// Toca lo que dice [text]. Si está fuera de la vista, desplaza hasta verlo.
Future<void> tapText(WidgetTester tester, String text, {int? index}) async {
  final all = find.text(text);
  final f = index == null ? all.first : all.at(index);
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

/// Toca el control con ese nombre para el lector de pantalla o su ayuda.
Future<void> tapNamed(WidgetTester tester, Pattern name) async {
  final tip = find.byTooltip(name);
  final f = tip.evaluate().isNotEmpty
      ? tip.first
      : find.bySemanticsLabel(name).first;
  await tester.tap(f);
  await tester.pumpAndSettle();
}

/// Flecha de volver.
Future<void> goBack(WidgetTester tester) async {
  await tester.tap(find.byType(BackButton).last);
  await tester.pumpAndSettle();
}

/// La X de una pantalla que se abrió como tarea.
Future<void> closeTask(WidgetTester tester) async {
  await tester.tap(find.byType(CloseButton).last);
  await tester.pumpAndSettle();
}

/// La X de una hoja.
Future<void> closeSheet(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Cerrar').last);
  await tester.pumpAndSettle();
}

/// Escribe [text] en el campo con esa etiqueta.
Future<void> writeIn(WidgetTester tester, String label, String text) async {
  final f = find.ancestor(
    of: find.text(label),
    matching: find.byWidgetPredicate(
      (w) =>
          w.runtimeType.toString() == 'AppField' ||
          w.runtimeType.toString() == 'MoneyField',
    ),
  );
  final field = f.evaluate().isEmpty
      ? find.widgetWithText(TextField, label)
      : find.descendant(of: f.first, matching: find.byType(TextField));
  await tester.ensureVisible(field.first);
  await tester.enterText(field.first, text);
  await tester.pumpAndSettle();
}

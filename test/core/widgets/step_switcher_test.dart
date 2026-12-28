import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/step_switcher.dart';

/// Una tarea de dos pasos, cada uno con un campo.
Future<Future<void> Function(String step)> _pumpSteps(
  WidgetTester tester,
) async {
  final step = ValueNotifier('datos');
  addTearDown(step.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: ValueListenableBuilder(
        valueListenable: step,
        builder: (_, value, _) => StepSwitcher(
          step: value,
          child: Scaffold(
            key: ValueKey('pantalla de $value'),
            body: const TextField(),
          ),
        ),
      ),
    ),
  );
  Future<void> go(String next) async {
    step.value = next;
    // Mucho menos de lo que dura el fundido.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
  }

  return go;
}

Finder _screen(String step) => find.byKey(ValueKey('pantalla de $step'));

void main() {
  testWidgets('ida, vuelta e ida antes de que termine el fundido', (
    tester,
  ) async {
    final go = await _pumpSteps(tester);
    await go('revisar');
    await tester.enterText(
      find.descendant(of: _screen('revisar'), matching: find.byType(TextField)),
      'Para el arriendo',
    );
    await go('datos');
    await go('revisar');
    expect(tester.takeException(), isNull);
    // Lo escrito sigue ahí, y cada paso está una sola vez.
    expect(
      find.descendant(
        of: _screen('revisar'),
        matching: find.text('Para el arriendo'),
      ),
      findsOneWidget,
    );
    expect(_screen('datos'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(_screen('datos'), findsNothing);
    expect(find.text('Para el arriendo').hitTestable(), findsOneWidget);
  });

  testWidgets('aguanta cualquier cantidad de cambios seguidos', (tester) async {
    final go = await _pumpSteps(tester);
    for (final next in ['revisar', 'datos', 'listo', 'datos', 'revisar']) {
      for (var i = 0; i < 4; i++) {
        await go(i.isEven ? next : 'datos');
        expect(tester.takeException(), isNull, reason: '$next, $i');
      }
    }
    await go('listo');
    await tester.pump(AppMotion.standard);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    expect(_screen('listo').hitTestable(), findsOneWidget);
  });
}

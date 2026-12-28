import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/theme/theme_mode.dart';
import 'package:inti/core/widgets/widgets.dart';

import '../../helpers/actions.dart';
import '../../helpers/pump.dart';

/// Una pantalla con un campo y un botón que elimina algo.
Future<List<String>> _pump(
  WidgetTester tester, {
  String action = 'Deshacer',
  Size size = phone,
}) async {
  final done = <String>[];
  await pumpScreen(
    tester,
    Scaffold(
      body: Column(
        children: [
          const TextField(),
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showToast(
                context,
                'Eliminamos la factura F-0042',
                actionLabel: action,
                onAction: () => done.add(action),
              ),
              child: const Text('Eliminar'),
            ),
          ),
        ],
      ),
    ),
    size: size,
  );
  return done;
}

/// Elimina sin tocar la pantalla: llega al botón con el tabulador.
Future<void> _deleteWithKeyboard(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.tab);
  await tester.sendKeyEvent(LogicalKeyboardKey.tab);
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  await tester.pumpAndSettle();
  expect(find.text('Eliminamos la factura F-0042'), findsOneWidget);
}

Future<void> _press(
  WidgetTester tester,
  LogicalKeyboardKey hold, [
  LogicalKeyboardKey key = LogicalKeyboardKey.keyZ,
]) async {
  await tester.sendKeyDownEvent(hold);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(hold);
  await tester.pumpAndSettle();
}

/// Avisa mientras se dibuja, como una pantalla que un enlace cierra.
class _TellsWhileBuilding extends StatelessWidget {
  const _TellsWhileBuilding();

  @override
  Widget build(BuildContext context) {
    showToast(context, r'Separaste $1.900.000 para Cartagena');
    return const SizedBox.shrink();
  }
}

void main() {
  testWidgets('si se avisa mientras se arma una pantalla, sale después', (
    tester,
  ) async {
    await pumpScreen(tester, const Scaffold(body: _TellsWhileBuilding()));
    expect(tester.takeException(), isNull);
    expect(find.text(r'Separaste $1.900.000 para Cartagena'), findsOneWidget);
  });

  group('Si llega con una hoja al frente', () {
    late BuildContext page;

    Future<void> openSheet(WidgetTester tester) async {
      await pumpScreen(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) {
              page = context;
              return TextButton(
                onPressed: () => unawaited(
                  showAppSheet<void>(
                    context,
                    title: 'Elige una cuenta',
                    builder: (_) => const Text('Nequi'),
                  ),
                ),
                child: const Text('Abrir'),
              );
            },
          ),
        ),
      );
      await tapText(tester, 'Abrir');
    }

    testWidgets('espera a que se cierre, con su «Deshacer»', (tester) async {
      await openSheet(tester);
      var undone = 0;
      showToast(
        page,
        'Eliminamos el gasto',
        actionLabel: 'Deshacer',
        onAction: () => undone++,
      );
      // Detrás de la hoja se le acabaría el tiempo sin que nadie lo viera.
      await tester.pump(const Duration(seconds: 20));
      await tester.pumpAndSettle();
      expect(find.text('Eliminamos el gasto'), findsNothing);
      await closeSheet(tester);
      expect(find.text('Eliminamos el gasto'), findsOneWidget);
      await tapText(tester, 'Deshacer');
      expect(undone, 1);
    });

    testWidgets('si esa hoja abre otra, también la espera', (tester) async {
      late BuildContext page;
      await pumpScreen(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) {
              page = context;
              return TextButton(
                onPressed: () async {
                  for (final title in ['¿De quién es?', '¿Con todo?']) {
                    await showAppSheet<void>(
                      context,
                      title: title,
                      builder: (_) => const Text('Nequi'),
                    );
                  }
                },
                child: const Text('Abrir'),
              );
            },
          ),
        ),
      );
      await tapText(tester, 'Abrir');
      showToast(page, 'Eliminamos el gasto', actionLabel: 'Deshacer');
      await closeSheet(tester);
      expect(find.text('¿Con todo?'), findsOneWidget);
      await tester.pump(const Duration(seconds: 20));
      await tester.pumpAndSettle();
      await closeSheet(tester);
      expect(find.text('Eliminamos el gasto'), findsOneWidget);
    });

    testWidgets('no sale si después se empezó otra cosa', (tester) async {
      await openSheet(tester);
      showToast(page, 'Eliminamos el gasto', actionLabel: 'Deshacer');
      clearToast(page);
      await closeSheet(tester);
      expect(find.text('Eliminamos el gasto'), findsNothing);
    });
  });

  testWidgets('con teclado, «Deshacer» espera lo mismo que con lector', (
    tester,
  ) async {
    await _pump(tester);
    await tapText(tester, 'Eliminar');
    await tester.pump(const Duration(seconds: 11));
    await tester.pumpAndSettle();
    expect(find.text('Deshacer'), findsNothing);

    await _deleteWithKeyboard(tester);
    await tester.pump(const Duration(seconds: 28));
    await tester.pumpAndSettle();
    expect(find.text('Deshacer'), findsOneWidget);
    // Y quien ya lo leyó lo puede quitar.
    expect(find.byIcon(Icons.close), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Deshacer'), findsNothing);
  });

  for (final (name, hold) in [
    ('Ctrl + Z', LogicalKeyboardKey.controlLeft),
    ('Cmd + Z', LogicalKeyboardKey.metaLeft),
  ]) {
    testWidgets('$name deshace sin recorrer la pantalla, una sola vez', (
      tester,
    ) async {
      final done = await _pump(tester);
      await _deleteWithKeyboard(tester);
      await _press(tester, hold);
      expect(done, ['Deshacer']);
      expect(find.text('Deshacer'), findsNothing);
      await _press(tester, hold);
      expect(done, ['Deshacer']);
    });
  }

  testWidgets('si se cambia de día a noche, el aviso se sigue leyendo', (
    tester,
  ) async {
    final container = await pumpApp(tester);
    showToast(
      tester.element(find.byType(AppPage).first),
      'Eliminamos la factura F-0042',
      actionLabel: 'Deshacer',
      onAction: () {},
    );
    await tester.pumpAndSettle();
    double contrast(String text) {
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: find.byType(SnackBar), matching: find.text(text)),
      );
      final back = tester
          .widget<Material>(
            find
                .descendant(
                  of: find.byType(SnackBar),
                  matching: find.byType(Material),
                )
                .first,
          )
          .color!;
      final (a, b) = (
        paragraph.text.style!.color!.computeLuminance(),
        back.computeLuminance(),
      );
      return (math.max(a, b) + 0.05) / (math.min(a, b) + 0.05);
    }

    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      unawaited(container.read(themeModeProvider.notifier).select(mode));
      await tester.pumpAndSettle();
      expect(
        contrast('Eliminamos la factura F-0042'),
        greaterThan(4.5),
        reason: mode.name,
      );
      expect(contrast('Deshacer'), greaterThan(4.5), reason: mode.name);
    }
  });

  testWidgets('en un campo, Ctrl + Z deshace lo escrito', (tester) async {
    final done = await _pump(tester);
    await tester.enterText(find.byType(TextField), 'Papelería');
    await tester.pump(const Duration(seconds: 1));
    await tapText(tester, 'Eliminar');
    await tester.enterText(find.byType(TextField), 'Papelería El Norte');
    await tester.pump(const Duration(seconds: 1));
    await _press(tester, LogicalKeyboardKey.controlLeft);
    expect(find.text('Papelería El Norte'), findsNothing);
    expect(done, isEmpty);
  });

  testWidgets('lo que no es deshacer no responde a Ctrl + Z', (tester) async {
    final done = await _pump(tester, action: 'Ver factura');
    await _deleteWithKeyboard(tester);
    await _press(tester, LogicalKeyboardKey.controlLeft);
    expect(done, isEmpty);
    expect(find.text('Ver factura'), findsOneWidget);
  });

  testWidgets('en una tableta con teclado, el aviso dice con qué se deshace', (
    tester,
  ) async {
    await _pump(tester, size: const Size(834, 1194));
    await tapText(tester, 'Eliminar');
    expect(find.text('Ctrl+Z'), findsNothing);
    await tester.pump(const Duration(seconds: 11));
    await tester.pumpAndSettle();
    await _deleteWithKeyboard(tester);
    expect(find.text('Ctrl+Z'), findsOneWidget);
  });
}

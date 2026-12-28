import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/widgets/widgets.dart';

import '../../helpers/pump.dart';

/// El calendario de Android es del sistema: aquí se cuida que se lea completo.
void main() {
  for (final (size, letter, shown) in [
    (phone, 1.0, 'septiembre de 2026'),
    (const Size(320, 640), 1.0, 'sep 2026'),
    (phone, 2.0, 'sep 2026'),
    (phone, 1.3, 'sep 2026'),
  ]) {
    testWidgets('el mes y el año caben en ${size.width.round()} con letra '
        'x$letter', (tester) async {
      await pumpScreen(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => unawaited(
                pickDate(
                  context,
                  title: '¿Cuándo?',
                  initial: DateTime(2026, 9, 15),
                  first: DateTime(2020),
                  last: DateTime(2030),
                ),
              ),
              child: const Text('Otra fecha'),
            ),
          ),
        ),
        size: size,
        textScale: letter,
      );
      await tester.tap(find.text('Otra fecha'));
      await tester.pumpAndSettle();
      final month = find.text(shown);
      expect(month, findsOneWidget);
      expect(
        tester.renderObject<RenderParagraph>(month).didExceedMaxLines,
        isFalse,
      );
    });
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/features/sharing/domain/sharing.dart';
import 'package:inti/features/sharing/presentation/widgets/people_terrain.dart';
import 'package:inti/features/sharing/presentation/widgets/person_avatar.dart';

import '../../helpers/pump.dart';

Standing _someone(String name, int level) =>
    Standing(id: name, name: name, level: level, avatar: PersonAvatar(name));

Standing _me(int level) => Standing(id: meId, name: 'Tú', level: level);

Future<void> _pump(
  WidgetTester tester,
  List<Standing> people, {
  double width = 390,
  bool showAmounts = true,
  double textScale = 1,
}) => pumpScreen(
  tester,
  Scaffold(
    body: Align(
      alignment: Alignment.topLeft,
      child: PeopleTerrain(people: people, showAmounts: showAmounts),
    ),
  ),
  size: Size(width, 600),
  textScale: textScale,
);

/// Dónde cae cada quien: de izquierda a derecha, por su nombre.
Rect _nameOf(WidgetTester tester, String name) =>
    tester.getRect(find.text(name));

void main() {
  final line = find.text('A mano');

  group('El nombre de la línea', () {
    // Con quien más se le debe, arriba y a la izquierda.
    final hub = [
      _me(-115000),
      _someone('Viaje', 160000),
      _someone('Laura', 30000),
      _someone('Casa', -30000),
      _someone('Andrés', -45000),
    ];

    testWidgets('queda en la punta, por fuera de las personas', (tester) async {
      await _pump(tester, hub, showAmounts: false);
      final label = tester.getRect(line);
      // Antes caía dentro de la primera columna y se leía "Viaje: a mano",
      // justo con quien más se debe.
      for (final p in ['Viaje', 'Laura', 'Casa', 'Andrés', 'Tú']) {
        expect(_nameOf(tester, p).right, lessThan(label.left), reason: p);
      }
      for (final e in find.byType(PersonAvatar).evaluate()) {
        final avatar = tester.getRect(find.byWidget(e.widget));
        expect(avatar.overlaps(label), isFalse);
      }
      expect(label.right, moreOrLessEquals(390 - 20, epsilon: 0.5));
    });

    testWidgets('entre dos no toca a quien está más abajo', (tester) async {
      await _pump(tester, [_me(30000), _someone('Laura', -30000)]);
      final label = tester.getRect(line);
      final laura = tester.getRect(find.byType(PersonAvatar));
      expect(laura.overlaps(label.inflate(4)), isFalse);
      expect(laura.right, lessThan(label.left));
      // Hay sitio de sobra: las dos columnas siguen iguales.
      expect(_nameOf(tester, 'Tú').center.dx, moreOrLessEquals(97.5));
      expect(_nameOf(tester, 'Laura').center.dx, moreOrLessEquals(292.5));
    });

    testWidgets('si nadie debe nada no hace falta', (tester) async {
      await _pump(tester, [_me(0), _someone('Laura', 0)]);
      expect(line, findsNothing);
    });

    testWidgets('cede el sitio a los nombres en un teléfono angosto', (
      tester,
    ) async {
      await _pump(tester, hub, width: 320, showAmounts: false);
      expect(line, findsNothing);
      expect(find.text('Andrés'), findsOneWidget);
    });

    testWidgets('no se escribe sobre la tierra', (tester) async {
      await _pump(tester, [_me(30000), _someone('Laura', -30000)]);
      expect(line, findsOneWidget);
      // Laura pagó algo y ahora le deben a ella. Cada quien se queda en su
      // sitio, así que la punta quedó por encima de la línea.
      await _pump(tester, [_me(-20000), _someone('Laura', 20000)]);
      expect(line, findsNothing);
    });

    testWidgets('al quedar a mano el terreno se aplana y se va', (
      tester,
    ) async {
      Future<void> pump(List<Standing> people) => tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: PeopleTerrain(people: people),
            ),
          ),
        ),
      );
      await pump([_me(30000), _someone('Laura', -30000)]);
      final before = tester.getRect(find.byType(PersonAvatar));
      expect(line, findsOneWidget);

      await pump([_me(0), _someone('Laura', 0)]);
      await tester.pump(const Duration(milliseconds: 40));
      final fade = tester.widget<Opacity>(
        find.ancestor(of: line, matching: find.byType(Opacity)),
      );
      expect(fade.opacity, inExclusiveRange(0, 1));
      // Laura sube hasta la línea sin moverse de su sitio.
      final middle = tester.getRect(find.byType(PersonAvatar));
      expect(middle.top, lessThan(before.top));
      expect(middle.center.dx, moreOrLessEquals(before.center.dx));

      await tester.pumpAndSettle();
      expect(line, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('con letra grande el dibujo va sin textos', (tester) async {
      await _pump(tester, hub, textScale: 2);
      expect(find.byType(Text), findsNWidgets(4));
      expect(line, findsNothing);
    });
  });

  testWidgets('un nombre largo se ajusta, no se corta', (tester) async {
    await _pump(tester, [
      _me(-100000),
      _someone('Maximiliano', 60000),
      _someone('Guillermina', 25000),
      _someone('Andrés', 10000),
      _someone('Inés', 5000),
    ], showAmounts: false);
    for (final name in ['Maximiliano', 'Guillermina']) {
      expect(find.text(name), findsOneWidget);
      final text = tester.widget<Text>(find.text(name));
      expect(text.overflow, isNull);
      expect(_nameOf(tester, name).width, lessThan(390 / 5));
    }
  });

  testWidgets('los montos se ven aunque el teléfono sea angosto', (
    tester,
  ) async {
    await _pump(tester, [
      _me(-160000),
      _someone('Laura', 530000),
      _someone('Andrés', -370000),
    ], width: 320);
    expect(find.text(r'+$530.000'), findsOneWidget);
    expect(find.text(r'−$160.000'), findsOneWidget);
    expect(find.text(r'−$370.000'), findsOneWidget);
  });
}

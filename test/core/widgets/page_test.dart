import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/widgets/widgets.dart';

import '../../helpers/pump.dart';

/// El color dibujado en [at].
Future<Color> _pixel(WidgetTester tester, Offset at) async {
  final view = tester.binding.renderViews.first;
  final image = await (view.debugLayer! as OffsetLayer).toImage(
    view.paintBounds,
  );
  // El formato por defecto ya es el crudo: cuatro bytes por punto.
  final bytes = await tester.runAsync(image.toByteData);
  final ratio = tester.view.devicePixelRatio;
  final i =
      ((at.dy * ratio).floor() * image.width + (at.dx * ratio).floor()) * 4;
  image.dispose();
  return Color.fromARGB(
    255,
    bytes!.getUint8(i),
    bytes.getUint8(i + 1),
    bytes.getUint8(i + 2),
  );
}

void main() {
  testWidgets('con poco contenido, debajo no se asoma el cielo', (
    tester,
  ) async {
    const size = Size(834, 1194);
    await pumpScreen(
      tester,
      const AppPage.sky(
        title: 'Cuenta',
        header: SizedBox(height: 120),
        children: [Text('Una sola línea')],
      ),
      size: size,
    );
    final c = tester.element(find.text('Una sola línea')).colors;
    expect(await _pixel(tester, const Offset(10, 100)), c.sky);
    // El fondo es cielo hasta la mitad de la pantalla: ahí se asomaba.
    expect(await _pixel(tester, Offset(10, size.height / 2 - 20)), c.page);
    expect(await _pixel(tester, Offset(10, size.height - 10)), c.page);
  });
}

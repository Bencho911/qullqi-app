import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';

import '../../helpers/pump.dart';

/// Formulario mínimo con un campo que cambia su mensaje al escribir.
class _Form extends StatefulWidget {
  const _Form();

  @override
  State<_Form> createState() => _FormState();
}

class _FormState extends State<_Form> {
  int? _value;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: ListView(
      children: [
        MoneyField(
          label: '¿Cuánto hay hoy?',
          prefix: 'USD',
          help: _value == null ? 'Puedes dejarlo en cero.' : null,
          error: _value == 13 ? 'Ese no.' : null,
          onChanged: (v) => setState(() => _value = v),
        ),
      ],
    ),
  );
}

void main() {
  testWidgets('el signo de la moneda se ve con el campo vacío', (tester) async {
    await pumpScreen(tester, const _Form());
    expect(find.text('USD ').hitTestable(), findsOneWidget);
  });

  testWidgets('enfocar y escribir plata no rompe lo que oye el lector', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpScreen(tester, const _Form());
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '1250000');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('1.250.000'), findsOneWidget);
    // Pregunta y campo son un solo nodo.
    expect(find.bySemanticsLabel(RegExp('¿Cuánto hay hoy')), findsOneWidget);
    handle.dispose();
  });

  testWidgets('el mensaje cambia sin fallar con movimiento reducido', (
    tester,
  ) async {
    await pumpScreen(tester, const _Form());
    await tester.enterText(find.byType(TextField), '13');
    await tester.pumpAndSettle();
    expect(find.text('Ese no.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();
    expect(find.text('Puedes dejarlo en cero.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empieza con los centavos que ya tenía', (tester) async {
    String shown() =>
        tester.widget<EditableText>(find.byType(EditableText)).controller.text;
    Future<void> open(num initial, {required bool cents}) => pumpScreen(
      tester,
      Scaffold(
        body: MoneyField(
          key: UniqueKey(),
          label: '¿Cuánto hay hoy?',
          initial: initial,
          onChanged: (_) {},
          onExact: cents ? (_) {} : null,
        ),
      ),
    );

    await open(1300.5, cents: true);
    expect(shown(), '1.300,50');
    await open(1300, cents: true);
    expect(shown(), '1.300');
    await open(100, cents: false);
    expect(shown(), '100');
    // En pesos no hay dónde escribirlos.
    await open(1300.5, cents: false);
    expect(shown(), '1.300');
    await open(0, cents: true);
    expect(shown(), isEmpty);
  });

  testWidgets('un título nunca parte una palabra', (tester) async {
    const title = 'Conectar Bancolombia';
    await pumpScreen(
      tester,
      const Scaffold(
        body: SizedBox(
          width: 280,
          child: TitleText(title, style: AppTypography.title),
        ),
      ),
      size: const Size(320, 640),
      textScale: 2,
    );
    final text = tester.widget<Text>(find.text(title));
    final painter = TextPainter(
      text: TextSpan(text: title, style: text.style),
      textDirection: TextDirection.ltr,
      textScaler: const TextScaler.linear(2),
    )..layout(maxWidth: 280);
    expect(painter.computeLineMetrics(), hasLength(2));
    expect(painter.minIntrinsicWidth, lessThanOrEqualTo(280));
    painter.dispose();
  });
}

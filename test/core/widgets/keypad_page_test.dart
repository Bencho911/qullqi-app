import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/widgets/widgets.dart';

import '../../helpers/pump.dart';

class _Expense extends StatefulWidget {
  const _Expense();

  @override
  State<_Expense> createState() => _ExpenseState();
}

class _ExpenseState extends State<_Expense> {
  String _digits = '';

  @override
  Widget build(BuildContext context) => KeypadPage(
    title: 'Gasto',
    amount: AmountDisplay(label: '¿Cuánto gastaste?', digits: _digits),
    belowAmount: BanknoteBar(onAdd: (_) {}),
    fields: [for (var i = 0; i < 4; i++) AppField(label: 'Dato $i')],
    keypad: AmountKeypad(
      digits: _digits,
      onChanged: (d) => setState(() => _digits = d),
    ),
    action: AppButton(
      label: 'Guardar gasto',
      onPressed: () => showToast(context, 'Guardamos el gasto'),
    ),
  );
}

void main() {
  // Los teléfonos donde antes no se veían las teclas.
  for (final (name, size, scale) in [
    ('un teléfono normal', const Size(390, 844), 1.0),
    ('360 × 640', const Size(360, 640), 1.0),
    ('iPhone SE', const Size(375, 667), 1.0),
    ('horizontal', const Size(844, 390), 1.0),
    ('texto al 130 %', const Size(360, 740), 1.3),
    ('tableta', const Size(834, 1194), 1.0),
  ]) {
    testWidgets('en $name se escribe el monto y se guarda sin desplazar', (
      tester,
    ) async {
      tester.view
        ..padding = const FakeViewPadding(top: 48, bottom: 48)
        ..viewPadding = const FakeViewPadding(top: 48, bottom: 48);
      await pumpScreen(tester, const _Expense(), size: size, textScale: scale);
      for (final k in ['7', '8', '9', '4', '1', '0', '000']) {
        final key = find.descendant(
          of: find.byType(NumberPad),
          matching: find.text(k),
        );
        expect(key.hitTestable(), findsOneWidget, reason: 'tecla $k');
      }
      await tester.tap(
        find.descendant(of: find.byType(NumberPad), matching: find.text('8')),
      );
      await tester.pump();
      expect(find.text(r'$8').hitTestable(), findsOneWidget);
      expect(find.text('Guardar gasto').hitTestable(), findsOneWidget);
    });
  }

  testWidgets('en 320 px con texto al 200 % se llega a todo', (tester) async {
    await pumpScreen(
      tester,
      KeypadPage(
        title: 'Separar plata',
        // Con esta pregunta el cielo no deja sitio: se desliza con los datos.
        amount: const AmountDisplay(
          label: '¿Cuánto separas para Viaje de fin de año a San Andrés?',
          digits: '',
          note: r'Faltan $3.900.000 para completarla.',
        ),
        fields: [for (var i = 0; i < 4; i++) AppField(label: 'Dato $i')],
        keypad: AmountKeypad(digits: '', onChanged: (_) {}),
        action: AppButton(label: 'Separar plata', onPressed: () {}),
      ),
      size: const Size(320, 640),
      textScale: 2,
    );
    await tester.scrollUntilVisible(
      find.text('Dato 3'),
      80,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Dato 3').hitTestable(), findsOneWidget);
    for (final k in ['1', '0', '000']) {
      final key = find.descendant(
        of: find.byType(NumberPad),
        matching: find.text(k),
      );
      expect(key.hitTestable(), findsOneWidget, reason: 'tecla $k');
      // El número se ajusta a su tecla en vez de cortarse.
      final number = find.ancestor(of: key, matching: find.byType(FittedBox));
      expect(
        tester.getSize(number.first).height,
        lessThanOrEqualTo(NumberPad.keyHeight(tester.element(key))),
      );
    }
  });

  testWidgets('el aviso breve nunca tapa el botón', (tester) async {
    await pumpScreen(tester, const _Expense());
    await tester.tap(find.text('Guardar gasto'));
    await tester.pumpAndSettle();
    expect(find.text('Guardamos el gasto'), findsOneWidget);
    expect(find.text('Guardar gasto').hitTestable(), findsOneWidget);
    expect(
      tester.getBottomLeft(find.byType(SnackBar)).dy,
      lessThanOrEqualTo(tester.getTopLeft(find.byType(AppButton)).dy),
    );
  });
}

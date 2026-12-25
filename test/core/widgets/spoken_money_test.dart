import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/widgets/widgets.dart';

import '../../helpers/pump.dart';

/// Los montos dentro de una frase se oyen en pesos, no con el signo.
void main() {
  Finder heard(String text) =>
      find.bySemanticsLabel(RegExp(RegExp.escape(text)));

  testWidgets('en una fila, un chip y la ayuda de un campo', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpScreen(
      tester,
      Scaffold(
        body: ListView(
          children: [
            RowTile(
              title: 'Con otras personas',
              subtitle: r'Te deben $75.000 y debes $190.000',
              onTap: () {},
            ),
            AppChip(label: r'$50.000', onTap: () {}),
            MoneyField(
              label: '¿Cuánto hay hoy?',
              help: r'Son $1.025.000, al cambio de hoy.',
              onChanged: (_) {},
            ),
          ],
        ),
      ),
    );
    expect(heard('Te deben 75.000 pesos y debes 190.000 pesos'), findsOne);
    expect(heard('50.000 pesos'), findsOne);
    expect(heard('Son 1.025.000 pesos, al cambio de hoy.'), findsOne);
    expect(find.bySemanticsLabel(RegExp(r'\$\d')), findsNothing);
    handle.dispose();
  });

  testWidgets('al confirmar algo que no se puede deshacer', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpScreen(
      tester,
      Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => unawaited(
              confirmDestructive(
                context,
                title: '¿Eliminar Efectivo?',
                message: r'Se borra su saldo de $850.000.',
                confirmLabel: 'Eliminar Efectivo',
              ),
            ),
            child: const Text('Abrir'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    expect(heard('Se borra su saldo de 850.000 pesos.'), findsOne);
    handle.dispose();
  });
}

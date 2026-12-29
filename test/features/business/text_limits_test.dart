import 'package:flutter/material.dart' show EditableText;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/routes.dart';

import '../../helpers/actions.dart';
import 'support.dart';

/// Con más letras que las que recibe el servidor, guardar fallaría sin decir
/// por qué: el campo no las deja escribir.
void main() {
  const client = '¿Quién es el cliente?';
  for (final (what, route, label, most) in [
    ('el cliente', Routes.newInvoice, client, 120),
    ('lo que se le cobra', Routes.newInvoice, '¿Qué le cobras?', 200),
    ('el proveedor', Routes.newBill, '¿A quién le debes?', 120),
    ('lo que se le compró', Routes.newBill, '¿Qué le compraste?', 200),
    (
      'lo que se cobra cada mes',
      Routes.newInvoiceTemplate,
      '¿Qué le cobras cada mes?',
      200,
    ),
    ('un enlace de pago', Routes.newPaymentLink, '¿Qué te van a pagar?', 200),
    (
      'un renglón de una cotización',
      Routes.newQuote,
      'Producto o servicio',
      200,
    ),
  ]) {
    testWidgets('$what: hasta $most letras', (tester) async {
      await openRoute(tester, route);
      await writeIn(tester, label, 'a' * 300);
      final written = [
        for (final e in tester.widgetList<EditableText>(
          find.byType(EditableText),
        ))
          e.controller.text.length,
      ];
      expect(written, contains(most));
      expect(find.text('$most de $most'), findsOneWidget);
    });
  }
}

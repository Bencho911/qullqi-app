import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/business/presentation/widgets/term_meter.dart';
import 'package:inti/features/business/presentation/widgets/totals.dart';

import '../../helpers/actions.dart';
import '../../helpers/pump.dart';
import 'support.dart';

/// Lo que se oye dice lo mismo que lo que se ve, y con sentido.
void main() {
  String spoken(WidgetTester tester, Type widget) =>
      tester.getSemantics(find.byType(widget)).label;

  group('Un plazo se oye en días, no en porcentajes', () {
    Future<void> pumpTerm(
      WidgetTester tester, {
      required DateTime from,
      required DateTime to,
      bool reference = false,
    }) => pumpScreen(
      tester,
      Scaffold(
        body: Column(
          children: [
            TermMeter(
              from: from,
              to: to,
              now: testNow,
              reference: reference,
              semanticLabel: 'Plazo para pagar',
            ),
          ],
        ),
      ),
    );

    for (final (from, to, phrase) in [
      (18, 28, 'del 18 al 28 de octubre. Faltan 4 días'),
      (18, 25, 'del 18 al 25 de octubre. Falta 1 día'),
      (18, 24, 'del 18 al 24 de octubre. Termina hoy'),
      (24, 24, 'el 24 de octubre. Termina hoy'),
      (18, 23, 'del 18 al 23 de octubre. Se pasó hace 1 día'),
      (3, 20, 'del 3 al 20 de octubre. Se pasó hace 4 días'),
    ]) {
      testWidgets(phrase, (tester) async {
        final handle = tester.ensureSemantics();
        await pumpTerm(
          tester,
          from: DateTime(2026, 10, from),
          to: DateTime(2026, 10, to),
        );
        expect(spoken(tester, TermMeter), 'Plazo para pagar: $phrase');
        expect(find.bySemanticsLabel(RegExp('%')), findsNothing);
        handle.dispose();
      });
    }

    testWidgets('en la factura, con sus fechas', (tester) async {
      final handle = tester.ensureSemantics();
      await openRoute(tester, Routes.invoice('f-41'));
      expect(
        spoken(tester, TermMeter),
        'Plazo para que te pague: del 3 al 20 de octubre. Se pasó hace 4 días',
      );
      handle.dispose();
    });

    testWidgets('solo lo que de verdad se venció va en rojo', (tester) async {
      PaceMeter meter() => tester.widget(find.byType(PaceMeter));
      final from = DateTime(2026, 10);
      final to = DateTime(2026, 10, 12);
      await pumpTerm(tester, from: from, to: to);
      expect(meter().value, greaterThan(1));
      // Con una fecha de referencia no se sabe: la barra llega a la línea.
      await pumpTerm(tester, from: from, to: to, reference: true);
      expect(meter().value, 1);
      expect(meter().today, greaterThan(1));
    });
  });

  group('El plazo del IVA', () {
    for (final (day, phrase) in [
      (
        DateTime(2026, 10, 24),
        'Bimestre: del 1 de septiembre al 31 de octubre. '
            'Faltan 7 días',
      ),
      (
        DateTime(2026, 11, 5),
        'Plazo para pagar: del 1 al 12 de noviembre. '
            'Faltan 7 días',
      ),
      (
        DateTime(2026, 11, 20),
        'Plazo para pagar: del 1 al 12 de noviembre. '
            'Se pasó hace 8 días',
      ),
    ]) {
      testWidgets('el ${day.day} del ${day.month}, el sol va en ese día', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        await openRoute(tester, Routes.iva, clock: () => day);
        expect(spoken(tester, TermMeter), phrase);
        final meter = tester.widget<PaceMeter>(find.byType(PaceMeter));
        final passed = phrase.contains('Se pasó');
        expect(meter.today > 1, passed);
        expect(meter.value, lessThanOrEqualTo(1));
        if (passed) {
          expect(
            find.textContaining('La fecha de referencia fue el 12'),
            findsOneWidget,
          );
        }
        handle.dispose();
      });
    }
  });

  group('El total de un documento en cero dice qué falta', () {
    for (final (name, route, label, field) in [
      ('factura', Routes.newInvoice, 'Te van a deber', 'Valor antes de IVA'),
      ('cotización', Routes.newQuote, 'Total', 'Valor'),
      (
        'factura mensual',
        Routes.newInvoiceTemplate,
        'Cada mes',
        'Valor antes de IVA',
      ),
    ]) {
      testWidgets(name, (tester) async {
        final handle = tester.ensureSemantics();
        await openRoute(tester, route);
        expect(spoken(tester, TotalNote), '$label: falta escribir el valor');
        await writeIn(tester, field, '1000000');
        expect(
          spoken(tester, TotalNote),
          '$label: 1.190.000 pesos, con 190.000 pesos de IVA',
        );
        handle.dispose();
      });
    }
  });
}

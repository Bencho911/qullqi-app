import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/widgets/widgets.dart';

import '../../helpers/pump.dart';

/// Lo que el lector diría solo, sin que nadie toque: las regiones vivas.
List<String> _announced(WidgetTester tester) {
  final out = <String>[];
  void walk(SemanticsNode n) {
    final d = n.getSemanticsData();
    if (d.flagsCollection.isLiveRegion) out.add(d.label);
    n.visitChildren((c) {
      walk(c);
      return true;
    });
  }

  final views = tester.binding.renderViews;
  walk(views.first.owner!.semanticsOwner!.rootSemanticsNode!);
  return out;
}

class _Month extends StatefulWidget {
  const _Month();

  @override
  State<_Month> createState() => _MonthState();
}

class _MonthState extends State<_Month> {
  bool _september = false;

  @override
  Widget build(BuildContext context) => AppPage.sky(
    title: 'Movimientos',
    header: Figure(
      // Es otra cifra: el encabezado se arma de nuevo.
      key: ValueKey(_september),
      label: _september ? 'Gastaste en septiembre' : 'Gastaste en octubre',
      value: _september ? 1286800 : 511900,
    ),
    children: [
      AppButton(
        label: 'Ver septiembre',
        onPressed: () => setState(() => _september = true),
      ),
    ],
  );
}

class _Steps extends StatefulWidget {
  const _Steps();

  @override
  State<_Steps> createState() => _StepsState();
}

class _StepsState extends State<_Steps> {
  int _step = 1;

  @override
  Widget build(BuildContext context) => StepSwitcher(
    step: _step,
    child: AppPage(
      title: _step == 1 ? 'Elige tu banco' : 'Permiso para Bancolombia',
      children: [
        AppButton(label: 'Seguir', onPressed: () => setState(() => _step = 2)),
      ],
    ),
  );
}

void main() {
  testWidgets('al cambiar de mes, la cifra se dice sola', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpScreen(tester, const _Month());
    expect(_announced(tester), isEmpty);
    await tester.tap(find.text('Ver septiembre'));
    await tester.pumpAndSettle();
    expect(_announced(tester), ['Gastaste en septiembre: 1.286.800 pesos']);
    handle.dispose();
  });

  testWidgets('un paso nuevo dice su título', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpScreen(tester, const _Steps());
    expect(_announced(tester), isEmpty);
    await tester.tap(find.text('Seguir'));
    await tester.pumpAndSettle();
    expect(_announced(tester), ['Permiso para Bancolombia']);
    handle.dispose();
  });

  testWidgets('cuando falta plata, se nota sin leer', (tester) async {
    await pumpScreen(
      tester,
      const Scaffold(
        body: Figure(label: 'Te faltan', value: 120000, short: true),
      ),
    );
    final context = tester.element(find.byType(Figure));
    final danger = Theme.of(context).colorScheme.error;
    expect(find.byIcon(AppIcons.warning), findsOneWidget);
    expect(tester.widget<Text>(find.text('Te faltan')).style!.color, danger);
    // El nombre ya dice que falta: un signo menos sería decirlo dos veces.
    final amount = tester.widget<Text>(find.text(r'$120.000'));
    expect(amount.style!.color, danger);
  });

  testWidgets('la pregunta de un grupo de opciones se oye una vez', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpScreen(
      tester,
      Scaffold(
        body: Column(
          children: [
            const FieldLabel('¿Qué es?'),
            Segmented<int>(
              label: '¿Qué es?',
              options: const [Choice(0, 'Hogar'), Choice(1, 'Viaje')],
              selected: 0,
              onSelected: (_) {},
            ),
          ],
        ),
      ),
    );
    expect(find.bySemanticsLabel('¿Qué es?'), findsOneWidget);
    final chosen = tester.getSemantics(find.text('Hogar')).getSemanticsData();
    expect(chosen.flagsCollection.isSelected, Tristate.isTrue);
    handle.dispose();
  });

  testWidgets('una parte que no cargó lo dice en su sitio', (tester) async {
    var asked = 0;
    await pumpScreen(
      tester,
      Scaffold(
        body: SectionError(what: 'tus deudas', onRetry: () => asked++),
      ),
    );
    expect(find.text('No pudimos cargar tus deudas'), findsOneWidget);
    await tester.tap(find.text('Reintentar'));
    expect(asked, 1);
  });
}

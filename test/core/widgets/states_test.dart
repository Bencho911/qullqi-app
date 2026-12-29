import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/widgets/widgets.dart';

import '../../helpers/actions.dart';
import '../../helpers/pump.dart';

/// Una fuente que responde solo desde el intento [on], y cuántas veces se le
/// pidió.
class _Source {
  _Source(this.value, {this.on = 1});

  final String value;
  final int on;
  int asked = 0;

  late final StreamProvider<String> provider = StreamProvider(
    (ref) => ++asked < on ? const Stream.empty() : Stream.value(value),
  );
}

/// Una pantalla que no dice cómo volver a pedir lo suyo.
class _Page extends ConsumerWidget {
  const _Page({required this.name, required this.rate});

  final _Source name;
  final _Source rate;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    body: Column(
      children: [
        Text(ref.watch(name.provider).value ?? ''),
        if (ref.watch(rate.provider).value case final rate?)
          Text('El dólar está a $rate')
        else
          const LoadingRows(what: 'el dólar de hoy'),
      ],
    ),
  );
}

void main() {
  const slow = 'Está tardando más de lo normal. Puede ser tu internet.';

  testWidgets('una carga lenta deja reintentar aunque la pantalla no diga '
      'cómo', (tester) async {
    final name = _Source('Camilo');
    final rate = _Source('4.150', on: 2);
    await pumpScreen(tester, _Page(name: name, rate: rate));
    expect(find.text(slow), findsNothing);
    expect(find.text('Reintentar'), findsNothing);
    await tester.pump(slowAfter);
    await tester.pumpAndSettle();
    expect(find.text(slow), findsOneWidget);
    await tapText(tester, 'Reintentar');
    expect(find.text('El dólar está a 4.150'), findsOneWidget);
    // Lo que ya había llegado no se vuelve a pedir.
    expect(rate.asked, 2);
    expect(name.asked, 1);
  });

  testWidgets('al reintentar el botón lo muestra, y vuelve si sigue sin '
      'llegar', (tester) async {
    final handle = tester.ensureSemantics();
    final rate = _Source('4.150', on: 3);
    await pumpScreen(tester, _Page(name: _Source('Camilo'), rate: rate));
    await tester.pump(slowAfter);
    await tester.pumpAndSettle();
    await tapText(tester, 'Reintentar');
    expect(rate.asked, 2);
    expect(find.text('Reintentar'), findsNothing);
    expect(
      tester.getSemantics(find.text('Cargando…')),
      isSemantics(isLiveRegion: true, label: 'Cargando…'),
    );
    await tester.pump(slowAfter);
    await tester.pumpAndSettle();
    expect(find.text(slow), findsOneWidget);
    await tapText(tester, 'Reintentar');
    expect(find.text('El dólar está a 4.150'), findsOneWidget);
    handle.dispose();
  });
}

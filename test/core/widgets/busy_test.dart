import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/widgets/widgets.dart';

import '../../helpers/pump.dart';

class _Pay extends StatefulWidget {
  const _Pay(this.pay, {super.key});

  final Future<void> Function() pay;

  @override
  State<_Pay> createState() => _PayState();
}

class _PayState extends State<_Pay> with BusyAction {
  bool done = false;

  Future<void> _pay() async {
    final ok = await runBusy(
      widget.pay,
      failed: 'No pudimos registrar el pago. Intenta de nuevo.',
    );
    if (mounted) setState(() => done = ok);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Column(
      children: [
        const SizedBox(height: 80),
        AppButton(
          label: 'Ya le pagué',
          loading: busy,
          loadingLabel: 'Guardando…',
          onPressed: _pay,
        ),
        if (done) const Text('Listo'),
      ],
    ),
  );
}

void main() {
  testWidgets('dos toques seguidos hacen la acción una sola vez', (
    tester,
  ) async {
    var times = 0;
    final bank = Completer<void>();
    await pumpScreen(
      tester,
      _Pay(() {
        times++;
        return bank.future;
      }),
    );
    // Sin dibujar entre los dos toques: el caso que duplicaba facturas.
    await tester.tap(find.text('Ya le pagué'));
    await tester.tap(find.text('Ya le pagué'), warnIfMissed: false);
    await tester.pump();
    expect(find.text('Guardando…'), findsOneWidget);
    await tester.tap(find.text('Guardando…'), warnIfMissed: false);
    bank.complete();
    await tester.pumpAndSettle();
    expect(times, 1);
    expect(find.text('Listo'), findsOneWidget);
  });

  testWidgets('si falla lo dice y deja intentar otra vez', (tester) async {
    var times = 0;
    await pumpScreen(
      tester,
      _Pay(() async {
        times++;
        if (times == 1) throw Exception('red');
      }),
    );
    await tester.tap(find.text('Ya le pagué'));
    await tester.pumpAndSettle();
    expect(
      find.text('No pudimos registrar el pago. Intenta de nuevo.'),
      findsOneWidget,
    );
    expect(find.text('Listo'), findsNothing);
    await tester.tap(find.text('Ya le pagué'));
    await tester.pumpAndSettle();
    expect(find.text('Listo'), findsOneWidget);
    // Ya salió bien: la falla de antes no se queda a la vista.
    expect(
      find.text('No pudimos registrar el pago. Intenta de nuevo.'),
      findsNothing,
    );
  });

  testWidgets('lo que ya se decidió espera su turno', (tester) async {
    final page = GlobalKey<_PayState>();
    final done = <String>[];
    final first = Completer<void>();
    await pumpScreen(tester, _Pay(key: page, () async {}));
    Future<bool> run(String what, {Exception? fails, bool inTurn = false}) =>
        page.currentState!.runBusy(
          () async {
            if (what == 'primera') await first.future;
            if (fails != null) throw fails;
            done.add(what);
          },
          failed: 'Falló la $what',
          inTurn: inTurn,
        );
    final asked = [
      run('primera', fails: Exception('red')),
      run('segunda', inTurn: true),
      run('tercera', inTurn: true),
      run('repetida'),
    ];
    // Ya no está en la pantalla, y lo que pidió igual se hace.
    await tester.pumpWidget(const SizedBox());
    first.complete();
    await tester.pumpAndSettle();
    expect(await Future.wait(asked), [false, true, true, false]);
    expect(done, ['segunda', 'tercera']);
  });

  testWidgets('al empezar otra cosa se retira el aviso de la anterior', (
    tester,
  ) async {
    // Quien borra algo y toca ese "Deshacer" cree que lo devuelve.
    final slow = Completer<void>();
    await pumpScreen(tester, _Pay(() => slow.future));
    showToast(
      tester.element(find.text('Ya le pagué')),
      'Eliminamos la factura',
      actionLabel: 'Deshacer',
      onAction: () {},
    );
    await tester.pumpAndSettle();
    expect(find.text('Deshacer'), findsOneWidget);
    await tester.tap(find.text('Ya le pagué'));
    await tester.pumpAndSettle();
    expect(find.text('Deshacer'), findsNothing);
    slow.complete();
    await tester.pumpAndSettle();
  });
}

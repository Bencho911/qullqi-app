import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/widgets/widgets.dart';

import '../../helpers/pump.dart';

class _Pay extends StatefulWidget {
  const _Pay(this.pay);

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
  });
}

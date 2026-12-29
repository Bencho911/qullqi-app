import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/widgets/widgets.dart';

import '../../helpers/actions.dart';
import '../../helpers/pump.dart';

/// Una pantalla con una hoja. Las dos fallan con el contexto de la pantalla,
/// como pasa cuando la acción sigue aunque la hoja se cierre.
class _Screen extends StatelessWidget {
  const _Screen();

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Builder(
      builder: (page) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppButton(
              label: 'Fallar aquí',
              onPressed: () =>
                  showToast(page, 'No quedó', kind: ToastKind.failed),
            ),
            AppButton(
              label: 'Abrir',
              onPressed: () => unawaited(
                showAppSheet<void>(
                  page,
                  title: 'Arriendo',
                  builder: (_) => AppButton(
                    label: 'Fallar',
                    onPressed: () =>
                        showToast(page, 'No quedó', kind: ToastKind.failed),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('con una hoja abierta, la falla se dice en la hoja', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpScreen(tester, const _Screen());
    await tapText(tester, 'Abrir');
    expect(find.text('No quedó'), findsNothing);
    await tapText(tester, 'Fallar');
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text('No quedó').hitTestable(), findsOneWidget);
    SemanticsNode said() => tester.getSemantics(find.text('No quedó'));
    expect(said(), isSemantics(isLiveRegion: true, label: 'No quedó'));
    // Si vuelve a fallar igual, el lector lo repite: es un nodo nuevo.
    final first = said().id;
    await tapText(tester, 'Fallar');
    expect(find.text('No quedó').hitTestable(), findsOneWidget);
    expect(said().id, isNot(first));
    // Al volver a tocar se quita, y no tapa lo que se va a corregir.
    await tapText(tester, 'Arriendo');
    expect(find.text('No quedó'), findsNothing);
    handle.dispose();
  });

  testWidgets('sin hoja, o ya cerrada, sale abajo como siempre', (
    tester,
  ) async {
    await pumpScreen(tester, const _Screen());
    await tapText(tester, 'Abrir');
    await closeSheet(tester);
    await tapText(tester, 'Fallar aquí');
    expect(find.widgetWithText(SnackBar, 'No quedó'), findsOneWidget);
  });
}

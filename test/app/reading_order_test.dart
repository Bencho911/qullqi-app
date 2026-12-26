import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/widgets/widgets.dart';

import '../helpers/pump.dart';

/// Las pantallas que arman su lista por partes.
const List<String> _lists = [
  Routes.payments,
  Routes.accounts,
  Routes.goals,
  Routes.investments,
  Routes.notifications,
  Routes.invoices,
  Routes.bills,
];

Future<void> _open(WidgetTester tester, String route, Size size) async {
  final container = await pumpApp(tester, size: size);
  final router = container.read(routerProvider);
  if (Routes.isTab(route)) {
    router.go(route);
  } else {
    unawaited(router.push<void>(route));
  }
  await tester.pumpAndSettle();
}

String _said(SemanticsNode n) {
  final d = n.getSemanticsData();
  return [d.label, d.value, d.tooltip].firstWhere((s) => s.isNotEmpty);
}

/// Lo que oye quien desliza de un control al siguiente con el lector. Al llegar
/// a algo que no se ve, el teléfono lo trae a la vista.
Future<List<String>> _swipeThrough(WidgetTester tester) async {
  final heard = <String>[];
  final seen = <int>{};
  List<SemanticsNode> order() =>
      tester.semantics.simulatedAccessibilityTraversal().toList();
  SemanticsNode? now = order().first;
  while (now != null && seen.add(now.id)) {
    heard.add(_said(now));
    if (now.getSemanticsData().flagsCollection.isHidden) {
      now.owner!.performAction(now.id, SemanticsAction.showOnScreen);
      await tester.pumpAndSettle();
    }
    final nodes = order();
    final at = nodes.indexWhere((n) => n.id == now!.id);
    now = at < 0 || at + 1 >= nodes.length ? null : nodes[at + 1];
  }
  return heard;
}

void main() {
  for (final route in _lists) {
    testWidgets('el lector no se salta nada en $route', (tester) async {
      final handle = tester.ensureSemantics();
      // Con todo a la vista se sabe qué hay y en qué orden.
      await _open(tester, route, const Size(375, 6000));
      final all = await _swipeThrough(tester);
      await _open(tester, route, const Size(375, 667));
      expect(await _swipeThrough(tester), all);
      handle.dispose();
    });

    testWidgets('el tabulador llega a todas las filas en $route', (
      tester,
    ) async {
      Future<Set<String>> focused(Size size) async {
        await _open(tester, route, size);
        final reached = <String>{};
        for (var i = 0; i < 40; i++) {
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pumpAndSettle();
          final row = FocusManager.instance.primaryFocus?.context
              ?.findAncestorWidgetOfExactType<RowTile>();
          if (row != null) reached.add(row.title);
        }
        return reached;
      }

      final all = await focused(const Size(844, 6000));
      expect(await focused(const Size(844, 390)), all);
    });
  }
}

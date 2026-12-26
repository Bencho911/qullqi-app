import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/routes.dart';

import '../../helpers/actions.dart';
import '../../helpers/pump.dart';
import 'helpers.dart';

/// Una captura: a dónde ir, en qué alto y qué hacer antes de mirarla.
typedef _Shot = ({
  String route,
  double height,
  Future<void> Function(WidgetTester tester)? act,
});

final _shots = <String, _Shot>{
  'hub': (route: Routes.sharingHub, height: 1240, act: null),
  'groups': (route: Routes.groups, height: 844, act: null),
  'group_detail': (route: Routes.group('g-viaje'), height: 1000, act: null),
  'group_even': (
    route: Routes.group('g-casa'),
    height: 844,
    act: (tester) async {
      await tapText(tester, 'Quedar a mano');
      await tapText(tester, 'Ya me pagó');
    },
  ),
  'group_settle': (
    route: Routes.group('g-casa'),
    height: 844,
    act: (tester) => tapText(tester, 'Quedar a mano'),
  ),
  'add_expense': (
    route: Routes.addSharedExpense('g-viaje'),
    height: 844,
    act: (tester) => typeAmount(tester, 100000),
  ),
  'new_group': (route: Routes.newGroup, height: 844, act: null),
  'split_bill': (
    route: Routes.splitBill,
    height: 844,
    act: (tester) async {
      await typeAmount(tester, 300000);
      await tapText(tester, '10 %');
      await tapNamed(tester, 'Una persona más');
    },
  ),
  'debts': (route: Routes.personDebts, height: 844, act: null),
  'new_debt': (route: Routes.newDebt, height: 844, act: null),
  'shared_goals': (route: Routes.sharedGoals, height: 844, act: null),
  'shared_goal_detail': (
    route: Routes.sharedGoal('sg-sai'),
    height: 1040,
    act: null,
  ),
  'shared_goal_done': (
    route: Routes.sharedGoal('sg-sai'),
    height: 844,
    act: (tester) async {
      await tapText(tester, 'Separar plata');
      await tapText(tester, 'Todo lo que falta');
      await tapText(tester, r'Separar $3.900.000');
    },
  ),
  'new_shared_goal': (route: Routes.newSharedGoal, height: 844, act: null),
};

void main() {
  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    for (final MapEntry(key: name, value: shot) in _shots.entries) {
      testWidgets('$name (${mode.name})', (tester) async {
        final handle = tester.ensureSemantics();
        await openRoute(
          tester,
          shot.route,
          mode: mode,
          size: Size(390, shot.height),
        );
        await shot.act?.call(tester);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/${name}_${mode.name}.png'),
        );
        await expectAccessible(tester);
        handle.dispose();
      });
    }
  }

  for (final MapEntry(key: name, value: shot) in _shots.entries) {
    testWidgets('$name: texto al 200 % no se rompe', (tester) async {
      await openRoute(tester, shot.route, textScale: 2);
      expect(tester.takeException(), isNull);
    });
  }
}

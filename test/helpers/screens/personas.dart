import 'package:flutter/widgets.dart' show EditableText, Scrollable;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/sharing/data/sharing_repositories.dart';
import 'package:inti/features/sharing/domain/sharing.dart';

import 'app_screen.dart';

/// Grupos, deudas y metas con otras personas.
final List<AppScreen> peopleScreens = [
  const AppScreen('62-compartir', Routes.sharingHub),
  AppScreen('62b-compartir-vacio', Routes.sharingHub, overrides: _nothingYet),
  AppScreen('62c-compartir-a-mano', Routes.sharingHub, overrides: _allEven),
  const AppScreen('63-grupos', Routes.groups),
  AppScreen('63b-grupos-vacio', Routes.groups, overrides: _nothingYet),
  AppScreen('63c-grupos-a-mano', Routes.groups, overrides: _allEven),
  AppScreen('64-grupo', Routes.group('g-casa')),
  AppScreen(
    '64b-grupo-pago',
    Routes.group('g-casa'),
    act: (t) => _open(t, find.text(r'Laura te debe $30.000')),
  ),
  AppScreen(
    '64c-grupo-varios-pagos',
    Routes.group('g-viaje'),
    act: (t) => _open(t, find.text('Quedar a mano')),
  ),
  AppScreen(
    '64d-grupo-gasto-anotado',
    Routes.group('g-viaje'),
    act: (t) => _open(t, find.text('Hotel')),
  ),
  AppScreen('64e-grupo-opciones', Routes.group('g-viaje'), act: _options),
  AppScreen('64f-grupo-personas', Routes.group('g-viaje'), act: _people),
  AppScreen(
    '64g-grupo-agregar-persona',
    Routes.group('g-casa'),
    act: (t) async {
      await _people(t);
      await tapOn(t, find.text('Agregar a alguien'));
    },
  ),
  AppScreen(
    '64h-grupo-sacar-persona',
    Routes.group('g-viaje'),
    act: (t) async {
      await _people(t);
      await tapOn(t, find.byTooltip('Sacar a Andrés'));
    },
  ),
  AppScreen(
    '64i-grupo-eliminar',
    Routes.group('g-viaje'),
    act: (t) async {
      await _options(t);
      await tapOn(t, find.text('Eliminar grupo'));
    },
  ),
  AppScreen('64j-grupo-a-mano', Routes.group('g-casa'), overrides: _allEven),
  AppScreen(
    '64k-grupo-pago-anotado',
    Routes.group('g-casa'),
    overrides: _allEven,
    act: (t) => _open(t, find.text('Laura te pagó')),
  ),
  AppScreen('64l-grupo-no-existe', Routes.group('otro')),
  AppScreen(
    '64m-grupo-nuevo-sin-gastos',
    Routes.group('g-casa'),
    overrides: [_expensesAre(const [])],
  ),
  AppScreen(
    '64n-grupo-alguien-vuelve',
    Routes.group('g-casa'),
    overrides: [_lauraLeft],
    act: (t) async {
      await _people(t);
      await tapOn(t, find.text('Agregar a alguien'));
      await t.enterText(find.byType(EditableText).last, 'laura');
      await t.pumpAndSettle();
    },
  ),
  const AppScreen('65-grupo-nuevo', Routes.newGroup),
  AppScreen(
    '65b-grupo-nuevo-personas',
    Routes.newGroup,
    act: (t) => tapOn(t, find.text('Laura')),
  ),
  AppScreen('66-grupo-gasto', Routes.addSharedExpense('g-casa')),
  AppScreen(
    '66b-grupo-gasto-reparto',
    Routes.addSharedExpense('g-viaje'),
    act: (t) => _type(t, 100000),
  ),
  AppScreen(
    '66c-grupo-gasto-que-fue',
    Routes.addSharedExpense('g-casa'),
    act: (t) => _open(t, find.text('Escribe o elige')),
  ),
  AppScreen(
    '66d-grupo-gasto-parte',
    Routes.addSharedExpense('g-viaje'),
    act: (t) async {
      await _type(t, 100000);
      await _openShare(t, r'$33.333');
    },
  ),
  AppScreen('66e-grupo-gasto-sin-grupo', Routes.addSharedExpense('otro')),
  AppScreen(
    '66f-grupo-gasto-lo-que-falta',
    Routes.addSharedExpense('g-casa'),
    act: (t) => tapOn(t, find.widgetWithText(AppButton, 'Agregar gasto')),
  ),
  const AppScreen('67-dividir', Routes.splitBill),
  AppScreen(
    '67b-dividir-cuenta',
    Routes.splitBill,
    act: (t) => _type(t, 185300),
  ),
  AppScreen(
    '67c-dividir-quienes',
    Routes.splitBill,
    act: (t) async {
      await _type(t, 185300);
      await tapOn(t, find.text('Anotar quién me debe'));
      await tapOn(t, find.text('Laura'));
    },
  ),
  const AppScreen('68-deudas', Routes.personDebts),
  AppScreen(
    '68b-deuda-opciones',
    Routes.personDebts,
    act: (t) => _open(t, find.text('Andrés')),
  ),
  AppScreen(
    '68c-deuda-pagada',
    Routes.personDebts,
    act: (t) => _open(t, find.text('Juan Pérez')),
  ),
  AppScreen('68d-deudas-vacio', Routes.personDebts, overrides: _nothingYet),
  AppScreen('68e-deudas-a-mano', Routes.personDebts, overrides: _allEven),
  const AppScreen('69-deuda-nueva', Routes.newDebt),
  AppScreen(
    '69b-deuda-quien',
    Routes.newDebt,
    act: (t) => _open(t, find.text('Escribe o elige')),
  ),
  AppScreen(
    '69c-deuda-motivo',
    Routes.newDebt,
    act: (t) => _open(t, find.text('Opcional')),
  ),
  AppScreen(
    '69d-deuda-lo-que-falta',
    Routes.newDebt,
    act: (t) => tapOn(t, find.text('Anotar deuda')),
  ),
  const AppScreen('70-metas-compartidas', Routes.sharedGoals),
  AppScreen(
    '70b-metas-compartidas-vacio',
    Routes.sharedGoals,
    overrides: _nothingYet,
  ),
  AppScreen('71-meta-compartida', Routes.sharedGoal('sg-sai')),
  AppScreen(
    '71b-meta-compartida-separar',
    Routes.sharedGoal('sg-sai'),
    act: _putAside,
  ),
  AppScreen(
    '71c-meta-compartida-eliminar',
    Routes.sharedGoal('sg-sai'),
    act: (t) => tapOn(t, find.byTooltip('Eliminar meta')),
  ),
  AppScreen(
    '71d-meta-compartida-completa',
    Routes.sharedGoal('sg-sai'),
    act: (t) async {
      await _putAside(t);
      await _open(t, find.text('Todo lo que falta'));
      await tapOn(t, find.text(r'Separar $3.900.000'));
    },
  ),
  AppScreen('71e-meta-compartida-no-existe', Routes.sharedGoal('otra')),
  AppScreen(
    '71f-meta-compartida-deshacer',
    Routes.sharedGoal('sg-sai'),
    act: (t) async {
      await _putAside(t);
      await _type(t, 1000000);
      await tapOn(t, find.text(r'Separar $1.000.000'));
      expect(find.text('Deshacer'), findsOneWidget);
    },
  ),
  const AppScreen('72-meta-compartida-nueva', Routes.newSharedGoal),
];

/// Desplaza hasta que la lista arme [f].
Future<void> _reach(WidgetTester t, Finder f) async {
  for (var i = 0; i < 40 && f.evaluate().isEmpty; i++) {
    await t.drag(find.byType(Scrollable).first, const Offset(0, -200));
    await t.pumpAndSettle();
  }
}

/// Lleva [f] a la vista, aunque la lista todavía no lo haya armado, y lo toca.
Future<void> _open(WidgetTester t, Finder f) async {
  await _reach(t, f);
  await tapOn(t, f);
}

/// Abre lo que le toca a alguien. Toca el comienzo de la cápsula: en un iPhone
/// acostado, la barra de desplazamiento de `KeypadPage` le tapa el centro.
Future<void> _openShare(WidgetTester t, String amount) async {
  await _reach(t, find.text(amount));
  final chip = find.widgetWithText(AppChip, amount).first;
  await t.ensureVisible(chip);
  await t.pumpAndSettle();
  await t.tap(chip);
  await t.pumpAndSettle();
  expect(find.text('Usar este valor'), findsOneWidget);
}

Future<void> _options(WidgetTester t) =>
    tapOn(t, find.byTooltip(RegExp('^Opciones de')));

Future<void> _people(WidgetTester t) async {
  await _options(t);
  await tapOn(t, find.text('Personas del grupo'));
}

Future<void> _putAside(WidgetTester t) => tapOn(t, find.text('Separar plata'));

/// Escribe un monto con el teclado de Inti.
Future<void> _type(WidgetTester t, int amount) async {
  for (final key in '$amount'.split('')) {
    await tapOn(
      t,
      find.descendant(of: find.byType(AmountKeypad), matching: find.text(key)),
    );
  }
}

Override _expensesAre(List<SharedExpense> expenses) =>
    sharedExpensesProvider.overrideWith((_) => Stream.value(expenses));

/// Laura ya salió de la casa, y sigue debiendo.
final Override _lauraLeft = groupsProvider.overrideWith(
  (_) => Stream.value([
    SharedGroup(
      id: 'g-casa',
      name: 'Casa',
      kind: GroupKind.home,
      members: const [Person(id: meId, name: 'Tú')],
      former: const [Person(id: 'casa-laura', name: 'Laura')],
      createdAt: DateTime(2026, 6, 26),
    ),
  ]),
);

/// Aún no comparte nada con nadie.
final List<Override> _nothingYet = [
  groupsProvider.overrideWith((_) => Stream.value(const [])),
  _expensesAre(const []),
  personDebtsProvider.overrideWith((_) => Stream.value(const [])),
  sharedGoalsProvider.overrideWith((_) => Stream.value(const [])),
];

/// Nadie le debe a nadie: lo que había pendiente ya se pagó.
final List<Override> _allEven = [
  settlementsProvider.overrideWith(
    (_) => Stream.value([
      for (final (i, (group, from, to, amount)) in const [
        ('g-casa', 'casa-laura', meId, 30000),
        ('g-viaje', 'viaje-andres', 'viaje-laura', 370000),
        ('g-viaje', meId, 'viaje-laura', 160000),
      ].indexed)
        Settlement(
          id: 'pago-$i',
          groupId: group,
          from: from,
          to: to,
          amount: amount,
          date: DateTime(2026, 10, 23),
        ),
    ]),
  ),
  personDebtsProvider.overrideWith(
    (_) => Stream.value([
      PersonDebt(
        id: 'pagada',
        person: 'Juan Pérez',
        amount: 150000,
        direction: DebtDirection.theyOweMe,
        concept: 'Préstamo',
        date: DateTime(2026, 9, 14),
        settledOn: DateTime(2026, 10, 12),
      ),
    ]),
  ),
];

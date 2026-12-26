import 'package:inti/app/routes.dart';

import 'app_screen.dart';

/// Grupos, deudas y metas con otras personas.
final List<AppScreen> peopleScreens = [
  const AppScreen('62-compartir', Routes.sharingHub),
  const AppScreen('63-grupos', Routes.groups),
  AppScreen('64-grupo', Routes.group('g-casa')),
  const AppScreen('65-grupo-nuevo', Routes.newGroup),
  AppScreen('66-grupo-gasto', Routes.addSharedExpense('g-casa')),
  const AppScreen('67-dividir', Routes.splitBill),
  const AppScreen('68-deudas', Routes.personDebts),
  const AppScreen('69-deuda-nueva', Routes.newDebt),
  const AppScreen('70-metas-compartidas', Routes.sharedGoals),
  AppScreen('71-meta-compartida', Routes.sharedGoal('sg-sai')),
  const AppScreen('72-meta-compartida-nueva', Routes.newSharedGoal),
];

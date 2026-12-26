import 'package:inti/app/routes.dart';

import 'app_screen.dart';

/// Cuentas, tarjetas, mover plata, inversiones y patrimonio.
final List<AppScreen> accountScreens = [
  const AppScreen('18-cuentas', Routes.accounts),
  AppScreen(
    '19-cuentas-vacio',
    Routes.accounts,
    overrides: [accountsAre(() => Stream.value(const []))],
  ),
  const AppScreen('23-mover-plata', Routes.moveMoney),
  AppScreen('30-cuenta', Routes.account('bancolombia')),
  AppScreen('31-cuenta-reconectar', Routes.account('davivienda')),
  AppScreen('32-tarjeta', Routes.account('visa')),
  const AppScreen('33-conectar', Routes.connectAccount),
  const AppScreen('34-cuenta-manual', Routes.manualAccount),
  const AppScreen('50-patrimonio', Routes.netWorth),
  const AppScreen('51-plan-deudas', Routes.debtPlan),
  const AppScreen('55-inversiones', Routes.investments),
  AppScreen('56-inversion', Routes.investment('cdt-bancolombia')),
  AppScreen('57-inversion-valor', Routes.updateInvestment('fondo-tyba')),
  const AppScreen('58-inversion-nueva', Routes.addInvestment),
  const AppScreen('59-inversion-conectar', Routes.connectInvestment),
  const AppScreen('60-simulador', Routes.simulator),
];

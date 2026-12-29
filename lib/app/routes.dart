import 'package:inti/core/widgets/busy.dart';

/// Rutas de la app en un solo lugar.
abstract final class Routes {
  // Pestañas (cada una conserva su propio historial).
  static const String home = homeLocation;
  static const transactions = '/movimientos';
  static const planning = '/planes';
  static const accounts = '/cuentas';

  static const Set<String> tabs = {home, transactions, planning, accounts};

  /// Si [route] es una pestaña (aunque traiga parámetros): se abre con `go`;
  /// lo demás se apila encima.
  static bool isTab(String route) => tabs.contains(Uri.parse(route).path);

  /// Los pagos que vienen, en Planes.
  static const payments = '$planning?seccion=pagos';
  static const budgets = '$planning?seccion=presupuestos';
  static const goals = '$planning?seccion=metas';

  // Acceso (sin sesión).
  static const welcome = '/bienvenida';
  static const signUp = '/registro';
  static const signUpPhone = '/registro/celular';
  static const signUpCode = '/registro/codigo';
  static const createPin = '/registro/pin';
  static const signIn = '/ingresar';
  static const resetPassword = '/recuperar';

  /// Rutas que se ven sin sesión.
  static const Set<String> public = {
    welcome,
    signUp,
    signUpPhone,
    signUpCode,
    createPin,
    signIn,
    resetPassword,
  };

  // Pantallas que se abren encima de las pestañas.
  static const profile = '/perfil';
  static const editProfile = '/perfil/datos';
  static const changePin = '/perfil/pin';
  static const devices = '/perfil/dispositivos';
  static const notificationSettings = '/perfil/avisos';
  static const notifications = '/notificaciones';
  static const addExpense = '/agregar/gasto';
  static const addIncome = '/agregar/ingreso';

  /// Registrar un ingreso con la cuenta ya elegida.
  static String addIncomeTo(String accountId) => '$addIncome?cuenta=$accountId';
  static const moveMoney = '/mover-plata';
  static const scanReceipt = '/escanear';
  static const connectAccount = '/conectar-cuenta';
  static const reviewTransfers = '/traslados-por-revisar';
  static const manualAccount = '/cuenta-manual';

  /// Importar un extracto, opcionalmente a una cuenta ya elegida.
  static const importStatement = '/importar-extracto';
  static String importStatementTo(String accountId) =>
      '$importStatement?cuenta=$accountId';

  // Negocio.
  static const invoices = '/cobros';
  static const newInvoice = '/cobro-nuevo';
  static const invoicePattern = '/cobro/:id';
  static String invoice(String id) => '/cobro/$id';
  static const iva = '/iva';

  /// El IVA de un bimestre: `/iva?bimestre=2026-9`.
  static String ivaOf(String period) => '$iva?bimestre=$period';

  // Planes.
  static const budgetPattern = '/presupuesto/:id';
  static String budget(String id) => '/presupuesto/$id';
  static const budgetEditor = '/presupuesto-editor';
  static String editBudget(String id) => '$budgetEditor?id=$id';
  static const goalPattern = '/meta/:id';
  static String goal(String id) => '/meta/$id';
  static const newGoal = '/meta-nueva';
  static const contributePattern = '/meta/:id/aportar';
  static String contribute(String id) => '/meta/$id/aportar';

  /// Cobros que se repiten cada mes.
  static const recurring = '/recurrentes';

  /// Reglas de categorías y su editor (con un comercio y una categoría de
  /// partida opcionales).
  static const rules = '/reglas';
  static const newRule = '/regla-nueva';
  static String newRuleFor({
    required String keyword,
    required String categoryId,
  }) =>
      '$newRule?comercio=${Uri.encodeQueryComponent(keyword)}'
      '&categoria=$categoryId';

  /// Enlace de un atajo (widgets, Siri y la app Atajos): `inti:///atajo/<id>`.
  static const shortcutPattern = '/atajo/:id';

  /// Resumen semanal y cierre mensual.
  static const summaries = '/resumenes';

  /// El resumen de un mes: `/resumenes?mes=2026-09`.
  static String summariesOf(DateTime month) =>
      '$summaries?mes=${month.year}-${'${month.month}'.padLeft(2, '0')}';

  /// Los gastos de una categoría entre dos días, ambos incluidos.
  static const categoryExpensesPattern = '/resumenes/categoria/:id';
  static String categoryExpenses(String id, DateTime from, DateTime to) =>
      '/resumenes/categoria/$id?desde=${_day(from)}&hasta=${_day(to)}';

  /// "2026-10-24".
  static String _day(DateTime d) => d.toIso8601String().substring(0, 10);

  /// Qué guardamos, copia y borrado de los datos.
  static const myData = '/mis-datos';

  // Compartir con otras personas.
  static const sharingHub = '/compartir';
  static const groups = '/grupos';
  static const newGroup = '/grupo-nuevo';
  static const groupPattern = '/grupo/:id';
  static String group(String id) => '/grupo/$id';
  static const addSharedExpensePattern = '/grupo/:id/gasto';
  static String addSharedExpense(String groupId) => '/grupo/$groupId/gasto';
  static const splitBill = '/dividir-cuenta';
  static const personDebts = '/deudas-personas';
  static const newDebt = '/deuda-nueva';
  static const sharedGoals = '/metas-compartidas';
  static const newSharedGoal = '/meta-compartida-nueva';
  static const sharedGoalPattern = '/meta-compartida/:id';
  static String sharedGoal(String id) => '/meta-compartida/$id';

  // Herramientas del negocio.
  static const businessHub = '/negocio';
  static const quotes = '/cotizaciones';
  static const newQuote = '/cotizacion-nueva';
  static const quotePattern = '/cotizacion/:id';
  static String quote(String id) => '/cotizacion/$id';
  static const invoiceTemplates = '/facturas-recurrentes';
  static const newInvoiceTemplate = '/factura-recurrente-nueva';
  static const paymentLinks = '/enlaces-de-pago';
  static const reconcile = '/conciliar';
  static const bills = '/cuentas-por-pagar';
  static const newBill = '/cuenta-por-pagar-nueva';
  static const accountant = '/contador';
  static const newPaymentLink = '/enlace-de-pago-nuevo';

  /// Crear un enlace de pago para una factura.
  static String newPaymentLinkFor(String invoiceId) =>
      '$newPaymentLink?factura=$invoiceId';

  /// Calendario tributario, 4x1000 y resumen para la renta.
  static const taxes = '/impuestos';

  /// Historial de patrimonio y plan para pagar las tarjetas.
  static const netWorth = '/patrimonio';
  static const debtPlan = '/plan-de-deudas';

  // Inversiones.
  static const investments = '/inversiones';
  static const investmentPattern = '/inversion/:id';
  static String investment(String id) => '/inversion/$id';
  static const updateInvestmentPattern = '/inversion/:id/valor';
  static String updateInvestment(String id) => '/inversion/$id/valor';
  static const addInvestment = '/inversion-nueva';
  static const connectInvestment = '/conectar-inversion';

  /// Simulador de crecimiento. Puede abrirse con valores de partida:
  /// una meta (`meta`), o lo que ya tienes (`inicial`) y su tasa (`tasa`).
  static const simulator = '/simulador';
  static String simulatorForGoal(String goalId) => '$simulator?meta=$goalId';
  static String simulatorFrom({required int initial, double? rate}) =>
      '$simulator?inicial=$initial${rate == null ? '' : '&tasa=$rate'}';

  /// Detalle de una cuenta o tarjeta (encima de las pestañas).
  static const accountPattern = '/cuenta/:id';
  static String account(String id) => '/cuenta/$id';

  /// Los movimientos de una sola cuenta, sin tocar los filtros de la pestaña.
  static const accountTransactionsPattern = '/cuenta/:id/movimientos';
  static String accountTransactions(String id) => '/cuenta/$id/movimientos';

  /// Reconectar una cuenta cuyo permiso venció.
  static String reconnect(String accountId) =>
      '$connectAccount?reconectar=$accountId';

  /// Detalle de un movimiento. Se abre encima de las pestañas para que
  /// "atrás" vuelva a donde estabas (Inicio o Movimientos).
  static const transactionPattern = '/movimiento/:id';
  static String transaction(String id) => '/movimiento/$id';

  /// Galería del sistema de diseño (solo en modo desarrollo).
  static const gallery = '/dev/galeria';
}

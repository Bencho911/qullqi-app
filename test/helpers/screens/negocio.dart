import 'package:inti/app/routes.dart';

import 'app_screen.dart';

/// El negocio: facturas, cotizaciones, proveedores e impuestos.
final List<AppScreen> businessScreens = [
  const AppScreen('49-impuestos', Routes.taxes),
  const AppScreen('75-negocio', Routes.businessHub),
  const AppScreen('76-cobros', Routes.invoices),
  AppScreen('77-cobro', Routes.invoice('f-42')),
  const AppScreen('78-cobro-nuevo', Routes.newInvoice),
  const AppScreen('79-iva', Routes.iva),
  const AppScreen('80-cotizaciones', Routes.quotes),
  AppScreen('81-cotizacion', Routes.quote('q-3')),
  const AppScreen('82-cotizacion-nueva', Routes.newQuote),
  const AppScreen('83-facturas-recurrentes', Routes.invoiceTemplates),
  const AppScreen('84-factura-recurrente-nueva', Routes.newInvoiceTemplate),
  const AppScreen('85-enlaces', Routes.paymentLinks),
  const AppScreen('86-enlace-nuevo', Routes.newPaymentLink),
  const AppScreen('87-conciliar', Routes.reconcile),
  const AppScreen('88-por-pagar', Routes.bills),
  const AppScreen('89-por-pagar-nueva', Routes.newBill),
  const AppScreen('90-contador', Routes.accountant),
];

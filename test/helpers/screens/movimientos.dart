import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/features/statements/data/statement_repository.dart';
import 'package:inti/features/statements/domain/statement.dart';

import '../actions.dart';
import 'app_screen.dart';

/// Movimientos, registrar, importar, reglas y resúmenes.
final List<AppScreen> transactionScreens = [
  const AppScreen('16-movimientos', Routes.transactions),
  const AppScreen('21-gasto', Routes.addExpense),
  const AppScreen('22-ingreso', Routes.addIncome),
  const AppScreen('24-escanear', Routes.scanReceipt),
  const AppScreen('25-importar-extracto', Routes.importStatement),
  AppScreen(
    '25b-importar-clave',
    Routes.importStatementTo('nequi'),
    overrides: [_picks('extracto_octubre.pdf', '%PDF-1.7 /Encrypt 3 0 R')],
    act: (t) async {
      await tapOn(t, find.text('Elegir archivo'));
      await writeIn(t, 'Clave del PDF', '12');
      await tapOn(t, find.text('Abrir extracto'));
    },
  ),
  AppScreen(
    '25c-importar-revisar',
    Routes.importStatementTo('nequi'),
    overrides: [_picks('nequi.csv', _statement)],
    act: (t) => tapOn(t, find.text('Elegir archivo')),
  ),
  AppScreen(
    '25d-importar-lado',
    Routes.importStatementTo('nequi'),
    overrides: [_picks('nequi.csv', _unsigned)],
    act: (t) async {
      await tapOn(t, find.text('Elegir archivo'));
      await tapOn(t, find.text('Importar 2'));
    },
  ),
  AppScreen(
    '25e-importar-tarjeta',
    Routes.importStatementTo('visa'),
    overrides: [_picks('visa.csv', _card)],
    act: (t) => tapOn(t, find.text('Elegir archivo')),
  ),
  AppScreen(
    '25f-importar-columnas',
    Routes.importStatementTo('nequi'),
    overrides: [_picks('nequi.csv', _statement)],
    act: (t) async {
      await tapOn(t, find.text('Elegir archivo'));
      await tapOn(t, find.text('Elegir columnas'));
    },
  ),
  AppScreen(
    '25g-importar-columna',
    Routes.importStatementTo('nequi'),
    overrides: [_picks('nequi.csv', _statement)],
    act: (t) async {
      await tapOn(t, find.text('Elegir archivo'));
      await tapOn(t, find.text('Elegir columnas'));
      await tapOn(t, find.text('Valor'));
    },
  ),
  AppScreen(
    '25h-importar-listo',
    Routes.importStatementTo('nequi'),
    overrides: [_picks('nequi.csv', _statement)],
    act: (t) async {
      await tapOn(t, find.text('Elegir archivo'));
      await tapOn(t, find.textContaining(RegExp(r'^Importar \d')));
    },
  ),
  AppScreen(
    '25i-importar-falla',
    Routes.importStatementTo('nequi'),
    overrides: [_picks('foto.jpg', 'x')],
    act: (t) => tapOn(t, find.text('Elegir archivo')),
  ),
  AppScreen(
    '30b-cuenta-movimientos',
    Routes.accountTransactions('bancolombia'),
  ),
  AppScreen('35-movimiento', Routes.transaction('t1')),
  AppScreen('36-movimiento-traslado', Routes.transaction('t7')),
  const AppScreen('37-traslados', Routes.reviewTransfers),
  AppScreen(
    '38-filtros',
    Routes.transactions,
    act: (t) => tapOn(t, find.text('Filtros')),
  ),
  const AppScreen('46-reglas', Routes.rules),
  const AppScreen('47-regla-nueva', Routes.newRule),
  const AppScreen('48-resumenes', Routes.summaries),
  AppScreen(
    '48b-resumen-categoria',
    Routes.categoryExpenses(
      'otros',
      DateTime(2026, 10),
      DateTime(2026, 10, 24),
    ),
  ),
];

/// Un extracto con un repetido, un traslado y un renglón ilegible.
const String _statement = '''
Fecha;Descripción;Valor
24/10/2026;COMPRA EN EXITO CHAPINERO;-85.400
23/10/2026;PAGO TARJETA VISA;-200.000
22/10/2026;UBER   TRIP;-18.900,00
21/10/2026;COMPRA ILEGIBLE;??
20/10/2026;ABONO NOMINA FUNDACION PARA EL DESARROLLO;3.200.000
''';

/// Sin signos: no se sabe si son gastos.
const String _unsigned = '''
Fecha;Descripción;Valor
24/10/2025;PANADERIA LA ESPIGA;8.000
23/10/2025;TOSTAO CALLE 72;7.500
''';

/// Una tarjeta: las compras vienen en positivo.
const String _card = '''
Fecha;Descripción;Valor original;Cuotas
24/10/2026;PANADERIA LA ESPIGA;8.000;1
23/10/2026;ELECTRODOMESTICOS DEL NORTE;1.249.900;12
12/10/2026;ABONO SUCURSAL VIRTUAL;-1.320.000;0
''';

Override _picks(String name, String text) =>
    statementPickerProvider.overrideWithValue(
      _FixedPicker(
        StatementFile(name: name, bytes: Uint8List.fromList(utf8.encode(text))),
      ),
    );

/// El selector del teléfono, con el archivo ya elegido.
class _FixedPicker implements StatementPicker {
  const _FixedPicker(this.file);

  final StatementFile file;

  @override
  Future<StatementFile?> pick() async => file;
}

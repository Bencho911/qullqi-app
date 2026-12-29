import 'dart:async';

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/money/currency.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/business/data/business_ledger.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/business/domain/business.dart';
import 'package:inti/features/business/domain/reconcile.dart';
import 'package:inti/features/reports/domain/summaries.dart';
import 'package:inti/features/statements/data/statement_repository.dart';
import 'package:inti/features/statements/domain/statement.dart';
import 'package:inti/features/statements/domain/statement_table.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/period_flow.dart';
import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:inti/features/transactions/domain/transaction_filter.dart';
import 'package:inti/features/transactions/presentation/transactions_controller.dart';

import '../../helpers/actions.dart';
import '../../helpers/pump.dart';

/// Extracto de Nequi como lo exporta el banco: unas líneas de datos antes
/// del encabezado, `;` como separador y un renglón de saldo al final.
const nequiCsv = '''
Extracto de movimientos;;
Cuenta de ahorros Nequi;;
Fecha;Descripción;Valor
24/10/2026;COMPRA EN EXITO CHAPINERO;-85.400
23/10/2026;PAGO TARJETA VISA;-200.000
22/10/2026;UBER   TRIP;-18.900,00
20/10/2026;ABONO NOMINA;3.200.000
;SALDO FINAL;4.000.000
''';

StatementFile file(String name, String text) =>
    StatementFile(name: name, bytes: Uint8List.fromList(utf8.encode(text)));

class FakePicker implements StatementPicker {
  FakePicker(this.next);

  final StatementFile? next;

  @override
  Future<StatementFile?> pick() async => next;
}

/// Un lector que responde lo que diga la prueba.
class FakeReader implements StatementReader {
  FakeReader(this.answer);

  final Future<StatementReading> Function(String? password) answer;
  final List<String?> passwords = [];

  @override
  Future<StatementReading> read(StatementFile file, {String? password}) {
    passwords.add(password);
    return answer(password);
  }
}

List<StatementLine> linesOf(String text) =>
    readStatementText(text, now: testNow).lines;

/// Abre la importación con un archivo ya elegido y, si se da, la cuenta.
Future<ProviderContainer> openImport(
  WidgetTester tester,
  StatementFile? picked, {
  String? account,
  ThemeMode mode = ThemeMode.light,
  Size size = phone,
  double textScale = 1,
  TransactionsRepository? transactions,
  StatementReader? reader,
  Map<String, Object> prefs = const {},
}) async {
  final container = await pumpApp(
    tester,
    mode: mode,
    size: size,
    textScale: textScale,
    prefs: prefs,
    overrides: [
      statementPickerProvider.overrideWithValue(FakePicker(picked)),
      if (reader != null) statementReaderProvider.overrideWithValue(reader),
      if (transactions != null)
        transactionsRepositoryProvider.overrideWithValue(transactions),
    ],
  );
  unawaited(
    container
        .read(routerProvider)
        .push<void>(
          account == null
              ? Routes.importStatement
              : Routes.importStatementTo(account),
        ),
  );
  await tester.pumpAndSettle();
  return container;
}

class _Picks implements StatementPicker {
  _Picks(this.files);

  final List<StatementFile?> files;

  @override
  Future<StatementFile?> pick() async => files.removeAt(0);
}

final reader = DefaultStatementReader(
  now: () => testNow,
  server: MockServerStatementReader(now: () => testNow, latency: Duration.zero),
);

/// Movimientos que la prueba hace fallar o esperar.
class FakeTransactions extends MockTransactionsRepository {
  FakeTransactions({this.loadFailures = 0, this.saveFailures = 0})
    : super(now: () => testNow, latency: Duration.zero);

  int loadFailures;
  int saveFailures;

  /// Mientras no se complete, guardar espera.
  Completer<void>? gate;

  @override
  Stream<List<Transaction>> watch() {
    if (loadFailures > 0) {
      loadFailures--;
      return Stream.error(Exception('sin respuesta'));
    }
    return super.watch();
  }

  @override
  Future<void> addAll(
    List<Transaction> transactions, {
    void Function(int done)? onProgress,
  }) async {
    if (saveFailures > 0) {
      saveFailures--;
      throw Exception('sin respuesta');
    }
    if (gate != null) {
      onProgress?.call(1);
      await gate!.future;
    }
    await super.addAll(transactions, onProgress: onProgress);
  }
}

/// Un extracto largo, como el de un año.
final String fourHundred = [
  'Fecha;Descripción;Valor',
  for (var i = 0; i < 400; i++)
    '${'${i % 28 + 1}'.padLeft(2, '0')}/0${i % 9 + 1}/2026;Compra $i;-${1000 + i}',
].join('\n');

List<Transaction> importedOf(ProviderContainer c) => c
    .read(transactionsProvider)
    .requireValue
    .where((t) => t.source == TransactionSource.imported)
    .toList();

int importedIn(ProviderContainer c) => importedOf(c).length;

Account nequiOf(ProviderContainer c) =>
    c.read(accountsProvider).requireValue.firstWhere((a) => a.id == 'nequi');

void main() {
  // Los formatos de cada banco van en `statement_formats_test.dart`.
  group('Lectura', () {
    test('CSV con líneas previas y renglón de saldo', () {
      final lines = linesOf(nequiCsv);
      expect(lines, hasLength(4));
      expect(lines.first.description, 'Compra en Exito Chapinero');
      expect(lines[2].description, 'Uber Trip');
      expect(lines[2].amount, -18900);
      expect(lines.last.amount, 3200000);
    });

    test('CSV con columnas de débito y crédito, en Latin-1', () async {
      const text =
          'fecha,concepto,débito,crédito\n'
          '2026-10-01,"Droguería, Cruz Verde","42.700",\n'
          '2026-10-02,Transferencia recibida,,"150.000"\n';
      final reading = await reader.read(
        StatementFile(
          name: 'extracto.csv',
          bytes: Uint8List.fromList(latin1.encode(text)),
        ),
      );
      expect(reading.lines.map((l) => l.amount), [-42700, 150000]);
      expect(reading.lines.first.description, 'Droguería, Cruz Verde');
    });

    test('en una tarjeta, lo que entra es un pago y se pregunta', () {
      StatementLine l(int a) => StatementLine(
        date: DateTime(2026),
        description: 'Abono sucursal virtual',
        amount: a,
      );
      expect(looksLikeTransfer(l(1320000), card: true), isTrue);
      expect(looksLikeTransfer(l(1320000)), isFalse);
      expect(looksLikeTransfer(l(-5000), card: true), isFalse);
    });

    test('categoría sugerida y traslados', () {
      StatementLine l(String d, int a) =>
          StatementLine(date: DateTime(2026), description: d, amount: a);
      expect(guessCategory(l('Compra en Exito Chapinero', -1)), 'mercado');
      expect(guessCategory(l('Uber Trip', -1)), 'transporte');
      expect(guessCategory(l('Netflix.com', -1)), 'suscripciones');
      expect(guessCategory(l('Abono nómina', 1)), 'entre-personas');
      expect(guessCategory(l('Ferretería', -1)), 'otros');
      expect(looksLikeTransfer(l('Pago tarjeta Visa', -1)), isTrue);
      expect(looksLikeTransfer(l('Uber Trip', -1)), isFalse);
    });

    test('lo que ya estaba no se trae dos veces', () {
      final existing = [
        Transaction(
          id: 'a',
          title: 'Éxito',
          amount: 85400,
          kind: TransactionKind.expense,
          accountId: 'nequi',
          categoryId: 'mercado',
          ownership: Ownership.personal,
          date: DateTime(2026, 10, 24, 14, 32),
        ),
      ];
      final lines = [
        ...linesOf(nequiCsv),
        // La misma compra dos veces el mismo día: solo una ya estaba.
        StatementLine(
          date: DateTime(2026, 10, 24),
          description: 'Compra en Exito Chapinero',
          amount: -85400,
        ),
      ];
      final matched = matchStatement(lines, existing, 'nequi');
      expect(matched.where((m) => m.duplicate), hasLength(1));
      // En otra cuenta no es duplicado.
      final other = matchStatement(lines, existing, 'bancolombia');
      expect(other.where((m) => m.duplicate), isEmpty);
    });

    test('un traslado que ya se sabe que llegó aquí tampoco se repite', () {
      final moved = Transaction(
        id: 't',
        title: 'De Bancolombia a Nequi',
        amount: 300000,
        kind: TransactionKind.transfer,
        accountId: 'bancolombia',
        counterpartId: 'nequi',
        categoryId: 'traslado',
        ownership: Ownership.personal,
        date: DateTime(2026, 10, 22, 9, 14),
      );
      final line = StatementLine(
        date: DateTime(2026, 10, 22),
        description: 'Recibiste de Bancolombia',
        amount: 300000,
      );
      expect(matchStatement([line], [moved], 'nequi').single.match?.id, 't');
      // Lo contrario sería otro movimiento.
      expect(
        matchStatement([line.opposite], [moved], 'nequi').single.duplicate,
        isFalse,
      );
    });

    test('lo del mismo día queda en el orden del extracto', () {
      final lines = [
        for (var i = 0; i < 80; i++)
          StatementLine(
            date: DateTime(2026, 10, 24),
            description: 'Compra $i',
            amount: -1000,
          ),
      ];
      expect(matchStatement(lines, const [], 'nequi').map((c) => c.index), [
        for (var i = 0; i < 80; i++) i,
      ]);
    });

    test('uno pesado se lee por aparte y da lo mismo', () async {
      final reading = await reader.read(
        file(
          'largo.csv',
          [
            'Fecha;Descripción;Valor',
            for (var i = 0; i < 4000; i++)
              [
                '${'${i % 28 + 1}'.padLeft(2, '0')}/09/2026',
                'COMPRA NUMERO $i '.padRight(70, 'X'),
                '-${1000 + i}',
              ].join(';'),
          ].join('\n'),
        ),
      );
      expect(reading.lines, hasLength(4000));
      expect(reading.lines.last.amount, -4999);
    });

    test('lo que dice por dentro manda sobre el nombre', () {
      expect(file('extracto.csv', '%PDF-1.7').format, StatementFormat.pdf);
      expect(file('extracto.csv', 'PK..').format, StatementFormat.excel);
      expect(file('extracto.pdf', 'Fecha;Valor').format, StatementFormat.pdf);
      expect(file('foto.jpg', '%PDF-1.7').format, isNull);
    });

    test('formatos, tamaños y PDF con clave', () async {
      Future<StatementProblem?> problemOf(
        StatementFile f, {
        String? password,
      }) async {
        try {
          await reader.read(f, password: password);
          return null;
        } on StatementException catch (e) {
          return e.problem;
        }
      }

      expect(
        await problemOf(file('foto.jpg', 'x')),
        StatementProblem.unsupported,
      );
      expect(
        await problemOf(
          StatementFile(
            name: 'enorme.csv',
            bytes: Uint8List(maxStatementBytes + 1),
          ),
        ),
        StatementProblem.tooLarge,
      );
      final locked = file('extracto.pdf', '%PDF-1.7 /Encrypt 3 0 R');
      expect(await problemOf(locked), StatementProblem.protected);
      expect(
        await problemOf(locked, password: '1'),
        StatementProblem.wrongPassword,
      );
      expect(await problemOf(locked, password: '1020304050'), isNull);
      expect(await problemOf(file('extracto.xlsx', 'PK')), isNull);
    });
  });

  group('Importar', () {
    testWidgets('elige la cuenta, revisa y trae solo lo nuevo', (tester) async {
      await openImport(tester, file('nequi_octubre.csv', nequiCsv));
      // Sin cuenta no sigue.
      await tapText(tester, 'Elegir archivo');
      expect(
        find.text('Elige a qué cuenta pertenece el extracto.'),
        findsOneWidget,
      );
      await tapText(tester, '¿De qué cuenta es?');
      await tapText(tester, 'Nequi');
      await tapText(tester, 'Elegir archivo');
      expect(find.text('Encontramos 4 movimientos'), findsWidgets);
      expect(
        find.textContaining('Uno ya estaba en Inti y viene sin marcar'),
        findsOneWidget,
      );
      expect(find.text('Importar 3'), findsOneWidget);
      // Quitar uno.
      await tapText(tester, 'Uber Trip');
      await tapText(tester, 'Importar 2');
      // Cuántos trajimos y cuántos no, y por qué.
      expect(find.text('Trajimos 2 movimientos'), findsOneWidget);
      expect(
        find.textContaining(
          'Ya cuentan en tus resúmenes, menos uno por revisar.',
        ),
        findsOneWidget,
      );
      expect(find.text('Saltamos, ya estaban'), findsOneWidget);
      expect(find.text('Saltamos, los quitaste'), findsOneWidget);
      expect(find.text('Uno parece un traslado'), findsOneWidget);
      await tapText(tester, 'Ver movimientos');
      // Quedan a la vista solo los de esa cuenta.
      expect(find.text('Gastaste con Nequi en octubre'), findsOneWidget);
      await scrollIntoView(tester, find.text('Abono Nomina'));
      expect(find.text('Uber Trip'), findsNothing);
    });

    testWidgets('un repetido dice con cuál, y se puede traer si es otro', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await openImport(tester, file('nequi.csv', nequiCsv), account: 'nequi');
      await tapText(tester, 'Elegir archivo');
      expect(find.text('Ya lo tienes: Éxito Chapinero'), findsOneWidget);
      final row = find.bySemanticsLabel(RegExp('^Compra en Exito Chapinero'));
      expect(tester.getSemantics(row), isSemantics(isChecked: false));
      await tapText(tester, 'Compra en Exito Chapinero');
      expect(tester.getSemantics(row), isSemantics(isChecked: true));
      expect(find.text('Importar 4'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('si no se sabe qué ya está, no deja importar', (tester) async {
      final repo = FakeTransactions(loadFailures: 2);
      await openImport(
        tester,
        file('nequi.csv', nequiCsv),
        account: 'nequi',
        transactions: repo,
      );
      await tapText(tester, 'Elegir archivo');
      expect(
        find.text('No pudimos ver qué movimientos ya tienes'),
        findsOneWidget,
      );
      expect(find.textContaining('Importar 4'), findsNothing);
      // Reintenta con el mismo archivo, y ahora sí sabe cuál está repetido.
      await tapText(tester, 'Reintentar');
      expect(find.text('Importar 3'), findsOneWidget);
    });

    testWidgets('400 renglones: solo los que se ven, y marcar uno no toca '
        'los demás', (tester) async {
      await openImport(
        tester,
        file('nequi.csv', fourHundred),
        account: 'nequi',
      );
      await tapText(tester, 'Elegir archivo');
      // El botón está a la vista sin bajar 400 renglones.
      expect(find.text('Importar 400'), findsOneWidget);
      expect(find.byType(CheckMark).evaluate().length, lessThan(30));
      var rows = 0;
      debugOnRebuildDirtyWidget = (e, _) {
        if (e.widget is CheckMark) rows++;
      };
      try {
        await tester.tap(find.byType(CheckMark).first, warnIfMissed: false);
        await tester.pumpAndSettle();
      } finally {
        debugOnRebuildDirtyWidget = null;
      }
      expect(find.text('Importar 399'), findsOneWidget);
      expect(rows, 1);
    });

    testWidgets('quitar todos y volver a marcar los nuevos', (tester) async {
      await openImport(tester, file('nequi.csv', nequiCsv), account: 'nequi');
      await tapText(tester, 'Elegir archivo');
      await tapText(tester, 'Quitar todos');
      expect(find.text('0 por traer'), findsOneWidget);
      await tapText(tester, 'Importar');
      expect(
        find.text('Marca al menos un movimiento para importar.'),
        findsOneWidget,
      );
      await tapText(tester, 'Marcar los nuevos');
      expect(find.text('Importar 3'), findsOneWidget);
    });

    testWidgets('dice cómo va y no deja salir a medias', (tester) async {
      final repo = FakeTransactions()..gate = Completer<void>();
      final container = await openImport(
        tester,
        file('nequi.csv', nequiCsv),
        account: 'nequi',
        transactions: repo,
      );
      await tapText(tester, 'Elegir archivo');
      await tester.tap(find.text('Importar 3'));
      await tester.pump();
      expect(find.text('Importando 1 de 3…'), findsOneWidget);
      await tester.tap(find.byType(CloseButton));
      await tester.pump();
      expect(find.text('Importando 1 de 3…'), findsOneWidget);
      repo.gate!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Trajimos 3 movimientos'), findsOneWidget);
      expect(importedIn(container), 3);
    });

    testWidgets('si falla no queda ninguno, y repetir no los duplica', (
      tester,
    ) async {
      final container = await openImport(
        tester,
        file('nequi.csv', nequiCsv),
        account: 'nequi',
        transactions: FakeTransactions(saveFailures: 1),
      );
      await tapText(tester, 'Elegir archivo');
      await tapText(tester, 'Importar 3');
      expect(find.textContaining('No quedó ninguno'), findsOneWidget);
      expect(importedIn(container), 0);
      await tapText(tester, 'Importar 3');
      expect(importedIn(container), 3);
    });

    testWidgets('lo importado no cambia el saldo y se puede eliminar', (
      tester,
    ) async {
      final container = await pumpApp(tester);
      final before = nequiOf(container);
      // Las demoras simuladas avanzan con el reloj de la prueba.
      final saving = container.read(statementImporterProvider).import(before, [
        StatementLine(
          date: DateTime(2026, 9, 3),
          description: 'Ferretería',
          amount: -50000,
        ),
      ]);
      await tester.pumpAndSettle();
      await saving;
      final imported = container
          .read(transactionsProvider)
          .requireValue
          .firstWhere((t) => t.title == 'Ferretería');
      expect(imported.source, TransactionSource.imported);
      expect(imported.canDelete, isTrue);
      expect(imported.categoryId, 'otros');
      expect(nequiOf(container).balance, before.balance);

      unawaited(
        container
            .read(routerProvider)
            .push<void>(Routes.transaction(imported.id)),
      );
      await tester.pumpAndSettle();
      // Un extracto solo trae el día: no se inventa la hora.
      expect(find.text('Jueves, 3 de septiembre'), findsOneWidget);
      await tapText(tester, 'Eliminar movimiento');
      expect(find.text('Eliminamos Ferretería'), findsOneWidget);
      expect(importedIn(container), 0);
      await tapText(tester, 'Deshacer');
      expect(importedIn(container), 1);
      expect(nequiOf(container).balance, before.balance);
    });

    testWidgets('un formato que no leemos se explica', (tester) async {
      await openImport(tester, file('recibo.jpg', 'x'), account: 'nequi');
      await tapText(tester, 'Elegir archivo');
      expect(
        find.text('Ese archivo no es un extracto que podamos leer'),
        findsOneWidget,
      );
      // Y antes de fallar, ya decía cuál sirve.
      expect(find.text('Qué archivo sirve'), findsOneWidget);
    });

    testWidgets('desde una cuenta llega con la cuenta elegida', (tester) async {
      final container = await pumpApp(tester);
      final adding = container
          .read(accountsRepositoryProvider)
          .addManual(
            name: 'Cooperativa',
            kind: AccountKind.savings,
            balance: 200000,
            ownership: Ownership.personal,
          );
      await tester.pumpAndSettle();
      final account = await adding;
      unawaited(
        container
            .read(routerProvider)
            .push<void>(Routes.importStatementTo(account.id)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Cooperativa'), findsOneWidget);
      expect(find.text('Elige una cuenta'), findsNothing);
    });

    testWidgets('al cerrar en la revisión pregunta', (tester) async {
      await openImport(tester, file('nequi.csv', nequiCsv), account: 'nequi');
      await tapText(tester, 'Elegir archivo');
      await closeTask(tester);
      expect(find.text('¿Dejar la importación?'), findsOneWidget);
    });
  });

  /// Un archivo que se leyó mal no puede dañar las cuentas de nadie.
  group('Si algo se leyó mal', () {
    testWidgets('dice cuánto suma, y cambiar los signos lo voltea', (
      tester,
    ) async {
      final container = await openImport(
        tester,
        file('nequi.csv', nequiCsv),
        account: 'nequi',
      );
      await tapText(tester, 'Elegir archivo');
      expect(
        find.text(r'Salieron $218.900 y entraron $3.200.000.'),
        findsOneWidget,
      );
      // Uno que se quitó sigue quitado.
      await tapText(tester, 'Uber Trip');
      await tapText(tester, 'Cambiar signos');
      expect(
        find.text(r'Salieron $3.200.000 y entraron $285.400.'),
        findsOneWidget,
      );
      expect(find.text('Importar 3'), findsOneWidget);
      // Y otro toque lo deja como venía.
      await tapText(tester, 'Cambiar signos');
      expect(
        find.text(r'Salieron $200.000 y entraron $3.200.000.'),
        findsOneWidget,
      );
      await tapText(tester, 'Importar 2');
      expect(
        importedOf(container).map((t) => (t.title, t.signedAmount)).toSet(),
        {('Pago Tarjeta Visa', -200000), ('Abono Nomina', 3200000)},
      );
    });

    testWidgets('todo sin signo: pregunta si son gastos antes de traer nada', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final container = await openImport(
        tester,
        file(
          'mov.csv',
          'Fecha;Descripción;Valor\n'
              '20/10/2026;PANADERIA;8.000\n21/10/2026;TOSTAO;7.000',
        ),
        account: 'nequi',
      );
      await tapText(tester, 'Elegir archivo');
      expect(find.text('¿Son gastos o ingresos?'), findsOneWidget);
      expect(find.text(r'Suman $15.000.'), findsOneWidget);
      // Mientras no se sepa, ninguno se muestra como ingreso.
      expect(find.text(r'+$8.000'), findsNothing);
      expect(
        find.bySemanticsLabel(RegExp(r'^Panaderia\. 8\.000 pesos')),
        findsOneWidget,
      );
      await tapText(tester, 'Importar 2');
      expect(
        find.text('Dinos si son gastos o ingresos para traerlos.'),
        findsOneWidget,
      );
      expect(importedIn(container), 0);
      await tapText(tester, 'Gastos');
      expect(find.text(r'Salieron $15.000.'), findsOneWidget);
      await tapText(tester, 'Importar 2');
      expect(
        importedOf(container).map((t) => t.kind),
        everyElement(TransactionKind.expense),
      );
      handle.dispose();
    });

    testWidgets('si el archivo ya lo dice, la respuesta viene puesta', (
      tester,
    ) async {
      final container = await openImport(
        tester,
        file('mov.csv', 'Fecha;Descripción;Valor\n20/10/2026;PANADERIA;-8.000'),
        account: 'nequi',
      );
      await tapText(tester, 'Elegir archivo');
      expect(find.text(r'Salieron $8.000.'), findsOneWidget);
      // Y se puede corregir.
      await tapText(tester, 'Ingresos');
      expect(find.text(r'Entraron $8.000.'), findsOneWidget);
      await tapText(tester, 'Importar 1');
      expect(importedOf(container).single.kind, TransactionKind.income);
    });

    testWidgets('en una tarjeta las compras son gastos y el pago se revisa', (
      tester,
    ) async {
      final container = await openImport(
        tester,
        file(
          'visa.csv',
          'Fecha;Descripción;Valor original;Cuotas\n'
              '20/10/2026;PANADERIA;8.000;1\n'
              '21/10/2026;TOSTAO;7.000;1\n'
              '12/10/2026;ABONO SUCURSAL VIRTUAL;-1.320.000;0',
        ),
        account: 'visa',
      );
      await tapText(tester, 'Elegir archivo');
      expect(find.text('Leímos las compras como gastos'), findsOneWidget);
      expect(
        find.text(r'Salieron $15.000 y entraron $1.320.000.'),
        findsOneWidget,
      );
      await tapText(tester, 'Importar 3');
      final all = importedOf(container);
      expect(all.where((t) => t.isExpense).map((t) => t.amount).toSet(), {
        8000,
        7000,
      });
      // El pago de la tarjeta no es un ingreso: espera la respuesta.
      expect(all.where((t) => t.isIncome), isEmpty);
      expect(all.singleWhere((t) => t.needsReview).amount, 1320000);
    });

    testWidgets('elegir otra columna, con los primeros a la vista', (
      tester,
    ) async {
      final container = await openImport(
        tester,
        file(
          'mov.csv',
          'Fecha;Descripción;Valor;Propina\n'
              '20/10/2026;PANADERIA;-8.000;-500\n'
              '21/10/2026;NOMINA;90.000;0',
        ),
        account: 'nequi',
        size: const Size(390, 1400),
      );
      await tapText(tester, 'Elegir archivo');
      await tapText(tester, 'Elegir columnas');
      expect(find.text('Así quedan los primeros'), findsOneWidget);
      expect(find.text(r'−$8.000'), findsOneWidget);
      await tapText(tester, 'Valor');
      await tapText(tester, 'Propina');
      expect(find.text(r'−$500'), findsWidgets);
      expect(find.text(r'−$8.000'), findsNothing);
      // Volver la deja como estaba.
      await goBack(tester);
      expect(find.text(r'Salieron $8.000 y entraron $90.000.'), findsOneWidget);
      await tapText(tester, 'Elegir columnas');
      await tapText(tester, 'Valor');
      await tapText(tester, 'Propina');
      await tapText(tester, 'Usar estas columnas');
      expect(find.text(r'Salieron $500.'), findsOneWidget);
      await tapText(tester, 'Importar 1');
      expect(importedOf(container).single.amount, 500);
    });

    testWidgets('si no se sabe qué trae cada columna, se pregunta primero', (
      tester,
    ) async {
      final container = await openImport(
        tester,
        file(
          'mov.csv',
          '20/10/2026;PANADERIA;8.000;12.000\n'
              '21/10/2026;TOSTAO;7.000;41.000',
        ),
        account: 'nequi',
        size: const Size(390, 1400),
      );
      await tapText(tester, 'Elegir archivo');
      expect(
        find.text('No supimos qué trae cada una. Dinos dónde va cada dato.'),
        findsOneWidget,
      );
      expect(find.text('Encontramos 2 movimientos'), findsNothing);
      // Las columnas se reconocen por lo que traen.
      await tapText(tester, 'Valor');
      await tapText(tester, 'Columna 4');
      await tapText(tester, 'Usar estas columnas');
      expect(find.text(r'Suman $53.000.'), findsOneWidget);
      await tapText(tester, 'Gastos');
      await tapText(tester, 'Importar 2');
      expect(importedOf(container).map((t) => t.amount).toSet(), {
        12000,
        41000,
      });
    });

    testWidgets('sin fecha elegida no sigue, y dice qué falta', (tester) async {
      await openImport(
        tester,
        file(
          'raro.csv',
          'Cuando;Que;Cuanto\nVence 24/10/2026;24/10/2026;X\nY;9.000;Z',
        ),
        account: 'nequi',
        reader: FakeReader((_) async {
          final r = readStatementText(
            'Fecha;Que;Valor\n24/10/2026;EXITO;-9.000',
            now: testNow,
          );
          return r.table!.read(const StatementColumns());
        }),
      );
      await tapText(tester, 'Elegir archivo');
      expect(
        find.text('Elige la fecha y el valor para verlos.'),
        findsOneWidget,
      );
      await tapText(tester, 'Usar estas columnas');
      expect(find.text('Elige la columna para seguir.'), findsNWidgets(2));
    });

    testWidgets('sin año, lo que no se entendió y otros años se dicen', (
      tester,
    ) async {
      await openImport(
        tester,
        file(
          'mov.csv',
          'Fecha;Descripción;Valor\n'
              '20/10;PANADERIA;-8.000\n21/10;NOMINA;90.000\n'
              '22/10;ILEGIBLE;??\n',
        ),
        account: 'nequi',
      );
      await tapText(tester, 'Elegir archivo');
      expect(find.text('El archivo no dice el año'), findsOneWidget);
      expect(find.text('Un renglón no se entendió'), findsOneWidget);
      // Y dice cuál, para poder buscarlo.
      expect(find.textContaining('«22/10, ILEGIBLE, ??»'), findsOneWidget);
    });

    testWidgets('las fechas de otros años llevan su año', (tester) async {
      final container = await openImport(
        tester,
        file(
          'viejo.csv',
          'Fecha;Descripción;Valor\n'
              '24/10/2024;PANADERIA;-8.000\n24/10/2025;NOMINA;90.000',
        ),
        account: 'nequi',
      );
      await tapText(tester, 'Elegir archivo');
      expect(
        find.text(
          'De Nequi, del 24 de octubre de 2024 al 24 de octubre de 2025. '
          'Ninguno estaba en Inti.',
        ),
        findsOneWidget,
      );
      expect(find.text('24 de octubre de 2024'), findsOneWidget);
      expect(find.text('24 de octubre de 2025'), findsOneWidget);
      await tapText(tester, 'Importar 2');
      await tapText(tester, 'Ver movimientos');
      // Son de dos meses: se ve todo el historial de la cuenta.
      expect(find.textContaining('de 2024'), findsWidgets);
      expect(importedIn(container), 2);
    });

    testWidgets('deshacer la importación la quita entera y deja corregir', (
      tester,
    ) async {
      final container = await openImport(
        tester,
        file('nequi.csv', nequiCsv),
        account: 'nequi',
      );
      final before = container.read(transactionsProvider).requireValue.length;
      await tapText(tester, 'Elegir archivo');
      await tapText(tester, 'Uber Trip');
      await tapText(tester, 'Importar 2');
      expect(importedIn(container), 2);
      await tapText(tester, 'Deshacer la importación');
      expect(
        container.read(transactionsProvider).requireValue,
        hasLength(before),
      );
      expect(
        find.text('Quitamos los 2 movimientos que habías traído'),
        findsOneWidget,
      );
      // Vuelve a la revisión con todo como estaba, y nada figura repetido.
      expect(find.text('Importar 2'), findsOneWidget);
      expect(
        find.textContaining('Uno ya estaba en Inti y viene sin marcar'),
        findsOneWidget,
      );
      // Traerlos otra vez y volver a deshacer también funciona.
      await tapText(tester, 'Importar 2');
      expect(importedIn(container), 2);
      await tapText(tester, 'Deshacer la importación');
      expect(importedIn(container), 0);
    });

    testWidgets('deshacerla deja pendiente la factura que pagó', (
      tester,
    ) async {
      final container = await openImport(
        tester,
        file(
          'davivienda.csv',
          'Fecha;Descripción;Valor\n'
              '22/10/2026;Consignación Estudio Alameda;1.785.000\n'
              '21/10/2026;Compra papelería;-12.345',
        ),
        account: 'davivienda',
      );
      await tapText(tester, 'Elegir archivo');
      await tapText(tester, 'Importar 2');
      Invoice invoice() => container
          .read(invoicesProvider)
          .requireValue
          .firstWhere((i) => i.id == 'f-42');
      expect(invoice().paidOn, isNull);
      // Con la importación abierta, se confirma que ese depósito la pagó.
      final deposit = container
          .read(transactionsProvider)
          .requireValue
          .firstWhere((t) => t.amount == 1785000);
      final paid = container
          .read(businessLedgerProvider)
          .confirm(
            ReconcileSuggestion(
              invoice: invoice(),
              deposit: deposit,
              confidence: MatchConfidence.values.first,
            ),
          );
      await tester.pumpAndSettle();
      await paid;
      expect(invoice().paidOn, isNotNull);

      await tapText(tester, 'Deshacer la importación');
      expect(importedIn(container), 0);
      expect(invoice().paidOn, isNull);
      expect(
        find.textContaining('La factura F-0042 vuelve a quedar pendiente'),
        findsOneWidget,
      );
    });

    testWidgets('deshacer también devuelve lo que un traslado movió', (
      tester,
    ) async {
      final container = await openImport(
        tester,
        file(
          'mov.csv',
          'Fecha;Descripción;Valor\n20/10/2026;TRASLADO A EFECTIVO;-50.000',
        ),
        account: 'nequi',
      );
      unawaited(
        container
            .read(accountsRepositoryProvider)
            .addManual(
              name: 'Efectivo',
              kind: AccountKind.cash,
              balance: 20000,
              ownership: Ownership.personal,
            ),
      );
      await tester.pumpAndSettle();
      int cash() => container
          .read(accountsProvider)
          .requireValue
          .firstWhere((a) => a.kind == AccountKind.cash)
          .balance;
      await tapText(tester, 'Elegir archivo');
      await tapText(tester, 'Importar 1');
      expect(
        find.textContaining(
          'No cuentan en tus resúmenes hasta que los revises.',
        ),
        findsOneWidget,
      );
      await tapText(tester, 'Uno parece un traslado');
      while (find.text('Sí, es un traslado').evaluate().isNotEmpty) {
        await tapText(tester, 'Sí, es un traslado');
      }
      expect(cash(), 70000);
      await tapText(tester, 'Listo');
      await tapText(tester, 'Deshacer la importación');
      expect(cash(), 20000);
      expect(importedIn(container), 0);
    });
  });

  group('PDF con clave', () {
    final locked = file('octubre.pdf', '%PDF-1.7 /Encrypt 3 0 R');

    testWidgets('se escribe ahí mismo, y si no es, lo dice en el campo', (
      tester,
    ) async {
      await openImport(tester, locked, account: 'nequi');
      await tapText(tester, 'Elegir archivo');
      expect(
        find.text('Tu PDF tiene clave. Escríbela para abrirlo.'),
        findsOneWidget,
      );
      await tapText(tester, 'Abrir extracto');
      expect(find.text('Escribe la clave para abrirlo.'), findsOneWidget);
      await writeIn(tester, 'Clave del PDF', '12');
      await tapText(tester, 'Abrir extracto');
      expect(
        find.text(
          'Esa clave no abre el PDF. Suele ser tu cédula, sin puntos ni '
          'espacios.',
        ),
        findsOneWidget,
      );
      // Al corregirla el error se va.
      await writeIn(tester, 'Clave del PDF', '1020304050');
      expect(find.textContaining('Esa clave no abre'), findsNothing);
      await tapText(tester, 'Abrir extracto');
      expect(find.text('Encontramos 6 movimientos'), findsWidgets);
      // De un PDF no hay columnas que elegir.
      expect(find.text('Cambiar signos'), findsOneWidget);
      expect(find.text('Elegir columnas'), findsNothing);
    });

    testWidgets('la clave va tapada, no se guarda y no pasa a otro archivo', (
      tester,
    ) async {
      final reader = FakeReader(
        (p) async => p == null
            ? throw const StatementException(StatementProblem.protected)
            : StatementReading([
                StatementLine(
                  date: DateTime(2026, 10),
                  description: 'Uber',
                  amount: -9000,
                ),
              ]),
      );
      final container = await openImport(
        tester,
        locked,
        account: 'nequi',
        reader: reader,
      );
      await tapText(tester, 'Elegir archivo');
      TextField field() => tester.widget(find.byType(TextField));
      expect(field().obscureText, isTrue);
      await tapNamed(tester, 'Mostrar la clave');
      expect(field().obscureText, isFalse);
      await writeIn(tester, 'Clave del PDF', ' 1020304050 ');
      await tapText(tester, 'Abrir extracto');
      expect(reader.passwords, [null, '1020304050']);
      expect(importedIn(container), 0);
      await tapText(tester, 'Elegir otro archivo');
      await tapText(tester, 'Elegir archivo');
      expect(field().controller!.text, isEmpty);
    });

    testWidgets('cerrar el selector no se lleva el archivo con clave', (
      tester,
    ) async {
      final picker = _Picks([locked, null]);
      final container = await pumpApp(
        tester,
        overrides: [statementPickerProvider.overrideWithValue(picker)],
      );
      unawaited(
        container
            .read(routerProvider)
            .push<void>(Routes.importStatementTo('nequi')),
      );
      await tester.pumpAndSettle();
      await tapText(tester, 'Elegir archivo');
      await tapText(tester, 'Elegir otro archivo');
      expect(find.text('Abrir extracto'), findsOneWidget);
    });
  });

  group('Mientras se lee', () {
    testWidgets('si tarda de más se puede dejar, y lo tardío ya no cuenta', (
      tester,
    ) async {
      final answer = Completer<StatementReading>();
      await openImport(
        tester,
        file('octubre.pdf', '%PDF-1.7'),
        account: 'nequi',
        reader: FakeReader((_) => answer.future),
      );
      await tester.tap(find.text('Elegir archivo'));
      await tester.pump();
      expect(find.text('Leyendo tu extracto'), findsOneWidget);
      await tester.pump(slowAfter + const Duration(seconds: 1));
      await tester.tap(find.text('Dejar de esperar'));
      await tester.pumpAndSettle();
      expect(find.text('Elegir archivo'), findsOneWidget);
      answer.complete(
        StatementReading([
          StatementLine(
            date: DateTime(2026, 10),
            description: 'Uber',
            amount: -9000,
          ),
        ]),
      );
      await tester.pumpAndSettle();
      expect(find.text('Elegir archivo'), findsOneWidget);
      await tester.pump(busyLimit);
      expect(find.text('Elegir archivo'), findsOneWidget);
    });

    testWidgets('si no responde nunca, suelta y deja reintentar', (
      tester,
    ) async {
      var times = 0;
      await openImport(
        tester,
        file('octubre.pdf', '%PDF-1.7'),
        account: 'nequi',
        reader: FakeReader(
          (_) => times++ == 0
              ? Completer<StatementReading>().future
              : Future.value(
                  StatementReading([
                    StatementLine(
                      date: DateTime(2026, 10),
                      description: 'Uber',
                      amount: -9000,
                    ),
                  ]),
                ),
        ),
      );
      await tester.tap(find.text('Elegir archivo'));
      await tester.pump();
      await tester.pump(busyLimit + const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('No pudimos leer el extracto'), findsOneWidget);
      await tapText(tester, 'Reintentar');
      expect(find.text('Importar 1'), findsOneWidget);
    });
  });

  group('A qué cuenta va', () {
    testWidgets('desde Personal, lo de una cuenta del negocio sí se ve', (
      tester,
    ) async {
      await openImport(
        tester,
        file('dav.csv', nequiCsv),
        account: 'davivienda',
        prefs: {'scope': 'personal'},
      );
      await tapText(tester, 'Elegir archivo');
      await tapText(tester, 'Importar 4');
      await tapText(tester, 'Ver movimientos');
      expect(find.text('Gastaste con Davivienda en octubre'), findsOneWidget);
      await scrollIntoView(tester, find.text('Uber Trip'));
      // Y al volver se puede deshacer.
      await goBack(tester);
      expect(find.text('Deshacer la importación'), findsOneWidget);
    });

    testWidgets('lo traído de otro mes abre en ese mes', (tester) async {
      await openImport(
        tester,
        file(
          'agosto.csv',
          'Fecha;Descripción;Valor\n03/08/2026;PANADERIA;-8.000',
        ),
        account: 'nequi',
      );
      await tapText(tester, 'Elegir archivo');
      await tapText(tester, 'Importar 1');
      await tapText(tester, 'Ver movimientos');
      expect(find.text('Gastaste con Nequi en agosto'), findsOneWidget);
      expect(find.text('Panaderia'), findsOneWidget);
    });

    testWidgets('con el negocio oculto no se ofrecen sus cuentas', (
      tester,
    ) async {
      await openImport(
        tester,
        file('nequi.csv', nequiCsv),
        prefs: {
          'session_user': jsonEncode({
            ...testUser.toJson(),
            'hasBusiness': false,
          }),
        },
      );
      await tapText(tester, '¿De qué cuenta es?');
      expect(find.text('Nequi'), findsOneWidget);
      expect(find.text('Davivienda'), findsNothing);
    });

    testWidgets('si las cuentas tardan, se pueden volver a pedir', (
      tester,
    ) async {
      var asked = 0;
      final container = await pumpApp(
        tester,
        overrides: [
          accountsProvider.overrideWith((_) {
            asked++;
            return Stream.fromFuture(Completer<List<Account>>().future);
          }),
        ],
      );
      unawaited(
        container.read(routerProvider).push<void>(Routes.importStatement),
      );
      await tester.pumpAndSettle();
      expect(find.text('Reintentar'), findsNothing);
      await tester.pump(slowAfter);
      final before = asked;
      await tapText(tester, 'Reintentar');
      expect(asked, before + 1);
    });

    testWidgets('en una cuenta en dólares, se lee en dólares y guarda pesos', (
      tester,
    ) async {
      final container = await openImport(
        tester,
        file(
          'wise.csv',
          'Date,Description,Amount\n'
              '2026-10-20,Figma,-20.50\n2026-10-21,Client,300.00',
        ),
        size: const Size(390, 1200),
      );
      unawaited(
        container
            .read(accountsRepositoryProvider)
            .addManual(
              name: 'Wise',
              kind: AccountKind.savings,
              balance: ExchangeRates.toCop(300, Currency.usd),
              ownership: Ownership.personal,
              currency: Currency.usd,
            ),
      );
      await tester.pumpAndSettle();
      await tapText(tester, '¿De qué cuenta es?');
      await tapText(tester, 'Wise');
      // El saldo, en la misma moneda en que viene el extracto.
      expect(find.text('Tienes USD 300'), findsOneWidget);
      await tapText(tester, 'Elegir archivo');
      expect(find.text('−USD 20,50'), findsOneWidget);
      expect(
        find.text('Salieron USD 20,50 y entraron USD 300.'),
        findsOneWidget,
      );
      await tapText(tester, 'Importar 2');
      expect(importedOf(container).map((t) => t.signedAmount).toSet(), {
        -84050,
        1230000,
      });
    });
  });

  group('Que las cifras cuadren', () {
    test('Movimientos y Resumen dan el mismo total con lo por revisar', () {
      final now = testNow;
      Transaction t(
        String id,
        int amount,
        TransactionKind kind, {
        bool review = false,
      }) => Transaction(
        id: id,
        title: id,
        amount: amount,
        kind: kind,
        accountId: 'nequi',
        categoryId: 'otros',
        ownership: Ownership.personal,
        date: DateTime(2026, 10, 10),
        needsReview: review,
        source: TransactionSource.imported,
      );
      final all = [
        t('Pago tarjeta', 900000, TransactionKind.expense, review: true),
        t('Traslado', 250000, TransactionKind.expense, review: true),
        t('Restaurante', 80000, TransactionKind.expense),
        t('Consignación', 400000, TransactionKind.income),
        t('Abono', 50000, TransactionKind.income, review: true),
      ];
      final flow = PeriodFlow.of(all, const TransactionFilter(), now);
      final month = monthSummary(all, now, now, Scope.all);
      expect(flow.totals.expense, 80000);
      expect(
        (flow.totals.expense, flow.totals.income),
        (month.expense, month.income),
      );
      expect(flow.totals.toReviewCount, 3);
    });

    testWidgets('después de importar, las dos pantallas dicen lo mismo', (
      tester,
    ) async {
      final container = await openImport(
        tester,
        file('nequi.csv', nequiCsv),
        account: 'nequi',
      );
      await tapText(tester, 'Elegir archivo');
      await tapText(tester, 'Importar 3');
      final view = container.read(transactionsViewProvider).requireValue;
      final month = monthSummary(
        container.read(transactionsProvider).requireValue,
        testNow,
        testNow,
        Scope.all,
      );
      expect(view.flow.totals.expense, month.expense);
      expect(view.flow.totals.income, month.income);
      // Los $511.900 de siempre más el Uber; el pago de la tarjeta, no.
      expect(month.expense, 511900 + 18900);
    });
  });

  group('Capturas y accesibilidad', () {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('importar (${mode.name})', (tester) async {
        final handle = tester.ensureSemantics();
        await openImport(
          tester,
          file('nequi.csv', nequiCsv),
          account: 'nequi',
          mode: mode,
        );
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/import_choose_${mode.name}.png'),
        );
        await expectAccessible(tester);
        await tapText(tester, 'Elegir archivo');
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/import_review_${mode.name}.png'),
        );
        await expectAccessible(tester);
        handle.dispose();
      });
    }

    testWidgets('al terminar', (tester) async {
      final handle = tester.ensureSemantics();
      await openImport(tester, file('nequi.csv', nequiCsv), account: 'nequi');
      await tapText(tester, 'Elegir archivo');
      await tapText(tester, 'Importar 3');
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/import_done.png'),
      );
      await expectAccessible(tester);
      handle.dispose();
    });

    testWidgets('importar con texto al 200 %', (tester) async {
      await openImport(
        tester,
        file('nequi.csv', nequiCsv),
        account: 'nequi',
        textScale: 2,
        size: const Size(390, 1600),
      );
      await tapText(tester, 'Elegir archivo');
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/import_review_text200.png'),
      );
    });
  });
}

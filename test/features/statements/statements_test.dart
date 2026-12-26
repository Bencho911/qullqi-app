import 'dart:async';

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/statements/data/statement_repository.dart';
import 'package:inti/features/statements/domain/statement.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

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

/// Abre la importación con un archivo ya elegido y, si se da, la cuenta.
Future<ProviderContainer> openImport(
  WidgetTester tester,
  StatementFile? picked, {
  String? account,
  ThemeMode mode = ThemeMode.light,
  Size size = phone,
  double textScale = 1,
  TransactionsRepository? transactions,
}) async {
  final container = await pumpApp(
    tester,
    mode: mode,
    size: size,
    textScale: textScale,
    overrides: [
      statementPickerProvider.overrideWithValue(FakePicker(picked)),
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

int importedIn(ProviderContainer c) => c
    .read(transactionsProvider)
    .requireValue
    .where((t) => t.source == TransactionSource.imported)
    .length;

Account nequiOf(ProviderContainer c) =>
    c.read(accountsProvider).requireValue.firstWhere((a) => a.id == 'nequi');

void main() {
  group('Lectura', () {
    test('montos en formato colombiano y de otros bancos', () {
      expect(parseStatementAmount('-85.400'), -85400);
      expect(parseStatementAmount(r'$ 1.234.567,89'), 1234568);
      expect(parseStatementAmount('1,234.50'), 1235);
      expect(parseStatementAmount('85400,5'), 85401);
      expect(parseStatementAmount('(3.500)'), -3500);
      expect(parseStatementAmount('3.500-'), -3500);
      expect(parseStatementAmount('1.234.567'), 1234567);
      expect(parseStatementAmount('SALDO'), isNull);
      expect(parseStatementAmount(''), isNull);
    });

    test('fechas', () {
      expect(parseStatementDate('24/10/2026'), DateTime(2026, 10, 24));
      expect(parseStatementDate('2026-10-24'), DateTime(2026, 10, 24));
      expect(parseStatementDate('24-10-26'), DateTime(2026, 10, 24));
      expect(parseStatementDate('20261024'), DateTime(2026, 10, 24));
      expect(parseStatementDate('24/10/2026 14:32'), DateTime(2026, 10, 24));
      expect(parseStatementDate('31/02/2026'), isNull);
      expect(parseStatementDate('Fecha'), isNull);
    });

    test('CSV con líneas previas y renglón de saldo', () {
      final lines = parseCsvStatement(nequiCsv);
      expect(lines, hasLength(4));
      expect(lines.first.description, 'Compra en Exito Chapinero');
      expect(lines[2].description, 'Uber Trip');
      expect(lines[2].amount, -18900);
      expect(lines.last.amount, 3200000);
    });

    test('CSV con columnas de débito y crédito, en Latin-1', () {
      const text =
          'fecha,concepto,débito,crédito\n'
          '2026-10-01,"Droguería, Cruz Verde","42.700",\n'
          '2026-10-02,Transferencia recibida,,"150.000"\n';
      final lines = parseCsvStatement(
        decodeStatementText(Uint8List.fromList(latin1.encode(text))),
      );
      expect(lines.map((l) => l.amount), [-42700, 150000]);
      expect(lines.first.description, 'Droguería, Cruz Verde');
    });

    test('un archivo sin movimientos se explica', () {
      expect(
        () => parseCsvStatement('Certificado bancario\nTitular;Camilo\n'),
        throwsA(
          isA<StatementException>().having(
            (e) => e.problem,
            'problem',
            StatementProblem.noMovements,
          ),
        ),
      );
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
        ...parseCsvStatement(nequiCsv),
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

    test('formatos, tamaños y PDF con clave', () async {
      final reader = DefaultStatementReader(
        server: MockServerStatementReader(
          now: () => testNow,
          latency: Duration.zero,
        ),
      );
      Future<StatementProblem?> problemOf(StatementFile f) async {
        try {
          await reader.read(f);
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
      expect(
        await problemOf(file('extracto.pdf', '%PDF-1.7 /Encrypt 3 0 R')),
        StatementProblem.protected,
      );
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
      // Cuántos entraron y cuántos no, y por qué.
      expect(find.text('Entraron 2 movimientos'), findsOneWidget);
      expect(find.text('Saltamos, ya estaban'), findsOneWidget);
      expect(find.text('Saltamos, los quitaste'), findsOneWidget);
      expect(find.text('Uno parece un traslado'), findsOneWidget);
      await tapText(tester, 'Ver movimientos');
      // Quedan a la vista solo los de esa cuenta.
      expect(find.text('Filtros 1'), findsOneWidget);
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
      await tapText(tester, 'Intentar de nuevo');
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
      expect(find.text('Entraron 3 movimientos'), findsOneWidget);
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

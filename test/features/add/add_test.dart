import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/add/data/receipt_reader.dart';
import 'package:inti/features/add/domain/add_prefill.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

import '../../helpers/actions.dart';
import '../../helpers/money_flows.dart';
import '../../helpers/pump.dart';

class FakeReader implements ReceiptReader {
  FakeReader(this.answers);

  /// Lo que pasa en cada intento.
  final List<Object?> answers;

  @override
  Future<AddPrefill?> read() async {
    final next = answers.removeAt(0);
    if (next is Exception) throw next;
    return next as AddPrefill?;
  }
}

/// Guarda cuando la prueba lo dice.
class SlowTransactions extends MockTransactionsRepository {
  SlowTransactions() : super(now: () => testNow, latency: Duration.zero);

  Completer<void> gate = Completer<void>();
  int adds = 0;

  @override
  Future<void> add(Transaction transaction) async {
    adds++;
    await gate.future;
    await super.add(transaction);
  }
}

void main() {
  group('Registrar', () {
    testWidgets('con monto y cuenta basta, y baja el disponible', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final container = await openAt(
        tester,
        Routes.addExpense,
        prefs: {'scope': 'personal'},
      );
      expect(find.text('¿Cuánto gastaste?'), findsOneWidget);
      await typeAmount(tester, '50000');
      expect(semanticsLabel('50.000 pesos'), findsOneWidget);
      await tapText(tester, 'Registrar gasto');
      expect(find.textContaining('Registramos el gasto'), findsOneWidget);
      // De vuelta en el Inicio, el disponible ya lo cuenta.
      expect(semanticsLabel('941.000 pesos'), findsOneWidget);
      final saved = manualOf(container).single;
      expect((saved.title, saved.categoryId), ('Gasto', 'otros'));
      expect(saved.date, testNow);
      handle.dispose();
    });

    testWidgets('deshacer quita el gasto y devuelve el saldo', (tester) async {
      final container = await openAt(tester, Routes.addExpense);
      final before = accountOf(container, 'bancolombia').balance;
      await typeAmount(tester, '50000');
      await tapText(tester, 'Registrar gasto');
      expect(accountOf(container, 'bancolombia').balance, before - 50000);
      await tapText(tester, 'Deshacer');
      expect(manualOf(container), isEmpty);
      expect(accountOf(container, 'bancolombia').balance, before);
    });

    testWidgets('dos gastos seguidos: nada tapa el botón', (tester) async {
      final container = await openAt(tester, Routes.addExpense);
      await typeAmount(tester, '10000');
      await tapText(tester, 'Registrar gasto');
      expect(find.textContaining('Registramos el gasto'), findsOneWidget);
      // Sin esperar a que se vaya el aviso.
      await push(tester, container, Routes.addExpense);
      expect(find.textContaining('Registramos el gasto'), findsNothing);
      await typeAmount(tester, '20000');
      // A la derecha del botón estaba "Deshacer": ahí se borraba el anterior.
      final button = tester.getRect(find.text('Registrar gasto'));
      await tester.tapAt(Offset(340, button.center.dy));
      await tester.pumpAndSettle();
      expect(manualOf(container).map((t) => t.amount).toSet(), {10000, 20000});
    });

    testWidgets('un doble toque guarda un solo gasto', (tester) async {
      final repo = SlowTransactions();
      final container = await openAt(
        tester,
        Routes.addExpense,
        overrides: [transactionsRepositoryProvider.overrideWithValue(repo)],
      );
      await typeAmount(tester, '50000');
      await tester.tap(find.text('Registrar gasto'));
      await tester.pump();
      expect(find.text('Guardando…'), findsOneWidget);
      await tester.tap(find.text('Guardando…'), warnIfMissed: false);
      await tester.pump();
      repo.gate.complete();
      await tester.pumpAndSettle();
      expect(repo.adds, 1);
      expect(manualOf(container), hasLength(1));
    });

    testWidgets('si no se guarda, lo escrito sigue ahí', (tester) async {
      final repo = SlowTransactions();
      await openAt(
        tester,
        Routes.addExpense,
        overrides: [transactionsRepositoryProvider.overrideWithValue(repo)],
      );
      await typeAmount(tester, '50000');
      await tester.tap(find.text('Registrar gasto'));
      repo.gate.completeError(Exception('sin respuesta'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('No pudimos guardar el gasto'),
        findsOneWidget,
      );
      expect(find.text(r'$50.000'), findsOneWidget);
      // El aviso sale encima del botón, no sobre él.
      final toast = tester.getRect(find.byType(SnackBar));
      final button = tester.getRect(find.text('Registrar gasto'));
      expect(toast.overlaps(button), isFalse);
    });

    testWidgets('sin monto pide escribirlo', (tester) async {
      await openAt(tester, Routes.addExpense);
      await tapText(tester, 'Registrar gasto');
      expect(find.text('Escribe cuánto fue.'), findsOneWidget);
    });

    testWidgets('al cerrar con algo escrito pide confirmar', (tester) async {
      await openAt(tester, Routes.addExpense);
      await typeAmount(tester, '1000');
      await closeTask(tester);
      expect(find.text('¿Descartar este gasto?'), findsOneWidget);
      await tapText(tester, 'Seguir editando');
      expect(find.text('¿Cuánto gastaste?'), findsOneWidget);
    });

    testWidgets('cuenta como escrito cualquier dato, no solo el monto', (
      tester,
    ) async {
      await openAt(tester, Routes.addExpense);
      await tapText(tester, 'Ayer');
      await closeTask(tester);
      expect(find.text('¿Descartar este gasto?'), findsOneWidget);
    });

    testWidgets('un gasto mayor que el saldo avisa sin impedir', (
      tester,
    ) async {
      final container = await openAt(tester, Routes.addExpense);
      await typeAmount(tester, '9000000');
      expect(find.textContaining('Puedes guardarlo igual'), findsOneWidget);
      await tapText(tester, 'Registrar gasto');
      expect(manualOf(container).single.amount, 9000000);
    });

    testWidgets('puede ser de ayer', (tester) async {
      final container = await openAt(tester, Routes.addExpense);
      await typeAmount(tester, '12000');
      await tapText(tester, 'Ayer');
      await tapText(tester, 'Registrar gasto');
      expect(manualOf(container).single.date, DateTime(2026, 10, 23));
    });

    testWidgets('o de otra fecha, con el calendario del sistema', (
      tester,
    ) async {
      final container = await openAt(tester, Routes.addExpense);
      await typeAmount(tester, '12000');
      await tapText(tester, 'Otra fecha');
      await tester.tap(find.text('14'));
      await tester.pumpAndSettle();
      await tapText(tester, 'Elegir fecha');
      expect(find.text('14 de octubre'), findsOneWidget);
      await tapText(tester, 'Registrar gasto');
      expect(manualOf(container).single.date, DateTime(2026, 10, 14));
    });

    testWidgets('el comercio sugiere la categoría y dice por qué', (
      tester,
    ) async {
      final container = await openAt(tester, Routes.addExpense);
      await typeAmount(tester, '38900');
      await tapText(tester, 'Comercio y nota');
      await writeIn(tester, 'Comercio o persona', 'Netflix');
      await tapText(tester, 'Usar estos datos');
      expect(
        find.text('La misma de la última vez. Puedes cambiarla.'),
        findsOneWidget,
      );
      await tapText(tester, 'Registrar gasto');
      final saved = manualOf(container).single;
      expect((saved.title, saved.categoryId), ('Netflix', 'suscripciones'));
    });

    testWidgets('un comercio reciente se elige a un toque', (tester) async {
      await openAt(tester, Routes.addExpense);
      await tapText(tester, 'Comercio y nota');
      await tapText(tester, 'Éxito Chapinero');
      expect(find.text('Éxito Chapinero'), findsOneWidget);
      expect(find.text('¿Dónde fue?'), findsNothing);
    });

    testWidgets('la categoría elegida a mano no la cambia el comercio', (
      tester,
    ) async {
      await openAt(tester, Routes.addExpense);
      await tapText(tester, 'Transporte');
      await tapText(tester, 'Comercio y nota');
      await tapText(tester, 'Éxito Chapinero');
      expect(find.textContaining('Puedes cambiarla'), findsNothing);
    });

    testWidgets('se cambia a ingreso arriba y no ofrece tarjetas', (
      tester,
    ) async {
      final container = await openAt(tester, Routes.addExpense);
      await tapText(tester, 'Ingreso');
      expect(find.text('¿Cuánto recibiste?'), findsOneWidget);
      await tapText(tester, 'Llegó a');
      expect(find.textContaining('Tarjeta Visa'), findsNothing);
      await tapText(tester, 'Nequi');
      await typeAmount(tester, '150000');
      await tapText(tester, 'Registrar ingreso');
      expect(find.textContaining('Registramos el ingreso'), findsOneWidget);
      expect(manualOf(container).single.kind, TransactionKind.income);
      expect(accountOf(container, 'nequi').balance, 1000000);
    });

    testWidgets('en efectivo se suma con billetes', (tester) async {
      final container = await openAt(tester, Routes.addExpense);
      expect(find.bySemanticsLabel('Sumar 50.000 pesos'), findsNothing);
      final adding = container
          .read(accountsRepositoryProvider)
          .addManual(
            name: 'Efectivo',
            kind: AccountKind.cash,
            balance: 200000,
            ownership: Ownership.personal,
          );
      await tester.pumpAndSettle();
      await adding;
      // Con efectivo, es de ahí de donde casi siempre se anota a mano.
      await tapNamed(tester, 'Sumar 50.000 pesos');
      await tapNamed(tester, 'Sumar 5.000 pesos');
      await tapText(tester, 'Registrar gasto');
      final saved = manualOf(container).single;
      expect((saved.amount, saved.title), (55000, 'Gasto en efectivo'));
    });

    testWidgets('sin cuentas, crea el efectivo en un toque y sigue', (
      tester,
    ) async {
      final accounts = MockAccountsRepository(
        now: () => testNow,
        latency: Duration.zero,
      );
      for (final a
          in await tester.runAsync(() => accounts.watch().first) ??
              const <Account>[]) {
        await tester.runAsync(() => accounts.remove(a.id));
      }
      await openAt(
        tester,
        Routes.addExpense,
        extra: const AddPrefill(amount: 25000),
        overrides: [accountsRepositoryProvider.overrideWithValue(accounts)],
      );
      expect(find.text('¿Dónde tienes la plata?'), findsOneWidget);
      await tapText(tester, 'Usar efectivo');
      // El monto que traía sigue ahí.
      expect(find.text(r'$25.000'), findsOneWidget);
      expect(find.text('Efectivo'), findsOneWidget);
    });
  });

  group('Escanear factura', () {
    testWidgets('dice para qué es la cámara y deja corregir lo leído', (
      tester,
    ) async {
      final container = await openAt(tester, Routes.scanReceipt);
      expect(
        find.textContaining('Usamos la cámara solo para leer la factura'),
        findsOneWidget,
      );
      await tapText(tester, 'Abrir la cámara');
      expect(find.text('Esto leímos de tu factura'), findsOneWidget);
      expect(find.text(r'$85.400'), findsOneWidget);
      expect(find.text('Éxito Calle 80'), findsOneWidget);
      expect(find.text('NIT 890.900.608-9'), findsOneWidget);
      await tapText(tester, 'Comercio y nota');
      await writeIn(tester, 'Comercio o persona', 'Éxito Unicentro');
      await tapText(tester, 'Usar estos datos');
      await tapText(tester, 'Registrar gasto');
      final saved = manualOf(container).single;
      expect(saved.title, 'Éxito Unicentro');
      expect(saved.note, 'NIT 890.900.608-9');
      expect(saved.categoryId, 'mercado');
    });

    testWidgets('si no se pudo leer, se intenta otra vez o se anota a mano', (
      tester,
    ) async {
      await openAt(
        tester,
        Routes.scanReceipt,
        overrides: [
          receiptReaderProvider.overrideWithValue(
            FakeReader([
              const ReceiptException(ReceiptProblem.unreadable),
              const AddPrefill(amount: 9000),
            ]),
          ),
        ],
      );
      await tapText(tester, 'Abrir la cámara');
      expect(find.text('No pudimos leer la factura'), findsOneWidget);
      expect(find.text('Registrar a mano'), findsOneWidget);
      await tapText(tester, 'Tomar otra foto');
      expect(find.text(r'$9.000'), findsOneWidget);
    });

    testWidgets('sin permiso de cámara hay salida', (tester) async {
      await openAt(
        tester,
        Routes.scanReceipt,
        overrides: [
          receiptReaderProvider.overrideWithValue(
            FakeReader([const ReceiptException(ReceiptProblem.cameraDenied)]),
          ),
        ],
      );
      await tapText(tester, 'Abrir la cámara');
      expect(find.text('Inti no puede usar la cámara'), findsOneWidget);
      await tapText(tester, 'Registrar a mano');
      expect(find.text('¿Cuánto gastaste?'), findsOneWidget);
    });

    testWidgets('cerrar la cámara sin foto deja todo como estaba', (
      tester,
    ) async {
      await openAt(
        tester,
        Routes.scanReceipt,
        overrides: [
          receiptReaderProvider.overrideWithValue(FakeReader([null])),
        ],
      );
      await tapText(tester, 'Abrir la cámara');
      expect(find.text('Abrir la cámara'), findsOneWidget);
    });
  });

  group('Capturas y accesibilidad', () {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('registrar gasto (${mode.name})', (tester) async {
        final handle = tester.ensureSemantics();
        await openAt(tester, Routes.addExpense, mode: mode);
        await typeAmount(tester, '85400');
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/add_expense_${mode.name}.png'),
        );
        await expectAccessible(tester);
        handle.dispose();
      });
    }

    testWidgets('registrar gasto en una pantalla pequeña', (tester) async {
      await openAt(tester, Routes.addExpense, size: const Size(320, 568));
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/add_expense_small.png'),
      );
    });

    testWidgets('registrar gasto con texto al 200 %', (tester) async {
      await openAt(
        tester,
        Routes.addExpense,
        textScale: 2,
        size: const Size(390, 1400),
      );
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/add_expense_text200.png'),
      );
    });

    testWidgets('escáner', (tester) async {
      final handle = tester.ensureSemantics();
      await openAt(tester, Routes.scanReceipt);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/scan.png'),
      );
      await expectAccessible(tester);
      handle.dispose();
    });
  });
}

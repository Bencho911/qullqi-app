import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/net/connection.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/add/data/receipt_reader.dart';
import 'package:inti/features/add/domain/add_prefill.dart';
import 'package:inti/features/move_money/data/money_mover.dart';
import 'package:inti/features/move_money/domain/move.dart';
import 'package:inti/features/move_money/domain/move_preset.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

import '../../helpers/actions.dart';
import '../../helpers/pump.dart';

/// El botón de la huella en Android.
const useSensor = 'Usar huella o rostro';

/// Toca teclas del teclado numérico propio.
Future<void> typeAmount(WidgetTester tester, String digits) async {
  for (final d in digits.split('')) {
    await tester.tap(find.bySemanticsLabel(d).last);
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

/// Escribe el PIN y espera a que se revise: el último punto alcanza a llenarse
/// antes de la respuesta.
Future<void> typePin(WidgetTester tester, String pin) async {
  await typeAmount(tester, pin);
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pumpAndSettle();
}

Future<ProviderContainer> openAt(
  WidgetTester tester,
  String route, {
  Object? extra,
  ThemeMode mode = ThemeMode.light,
  Size size = phone,
  double textScale = 1,
  List<Override> overrides = const [],
  Map<String, Object> prefs = const {},
}) async {
  final container = await pumpApp(
    tester,
    mode: mode,
    size: size,
    textScale: textScale,
    overrides: overrides,
    prefs: prefs,
  );
  await push(tester, container, route, extra: extra);
  return container;
}

Future<void> push(
  WidgetTester tester,
  ProviderContainer container,
  String route, {
  Object? extra,
}) async {
  unawaited(container.read(routerProvider).push<void>(route, extra: extra));
  await tester.pumpAndSettle();
}

Account accountOf(ProviderContainer c, String id) =>
    c.read(accountsProvider).requireValue.firstWhere((a) => a.id == id);

List<Transaction> manualOf(ProviderContainer c) => c
    .read(transactionsProvider)
    .requireValue
    .where((t) => t.source == TransactionSource.manual)
    .toList();

/// Un banco que responde lo que diga la prueba y anota cada orden.
class FakeBank implements MoneyMover {
  FakeBank(this.answer);

  Future<MoveResult> Function() answer;
  final List<String?> requests = [];

  @override
  Future<MoveResult> move({
    required Account from,
    required Account to,
    required int amount,
    String? requestId,
  }) {
    requests.add(requestId);
    return answer();
  }
}

class _Offline implements ConnectionMonitor {
  @override
  Stream<bool> watch() => Stream.value(false);
}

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

  group('Mover plata', () {
    Future<void> review(WidgetTester tester, String amount) async {
      await typeAmount(tester, amount);
      await tapText(tester, 'Revisar');
    }

    Future<void> confirm(WidgetTester tester, String button) async {
      await tapText(tester, button);
      expect(find.text('Confirma que eres tú'), findsOneWidget);
      await tapText(tester, useSensor);
    }

    MoveResult answer(MoveStatus status) =>
        MoveResult(status: status, reference: 'QL1', when: testNow);

    testWidgets('revisar, confirmar y ver el comprobante', (tester) async {
      final handle = tester.ensureSemantics();
      final container = await openAt(tester, Routes.moveMoney);
      await review(tester, '300000');
      expect(find.text('Vas a mover'), findsOneWidget);
      expect(
        find.bySemanticsLabel(
          RegExp('^Sale de Bancolombia.*Quedan 2.900.000 pesos'),
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(RegExp('^Llega a Nequi.*Quedan 1.150.000 pesos')),
        findsOneWidget,
      );
      // Nunca "sin costo": Inti no cobra, el banco puede.
      expect(find.text('Inti no cobra por mover plata'), findsOneWidget);
      expect(find.text('4x1000 de Bancolombia'), findsOneWidget);
      expect(find.text(r'Hasta $1.200'), findsOneWidget);
      expect(find.textContaining('Sin costo'), findsNothing);
      await confirm(tester, r'Mover $300.000');
      // Bancolombia es un banco tradicional: queda en camino.
      expect(find.text('Tu plata va en camino'), findsWidgets);
      expect(find.text('Comprobante'), findsOneWidget);
      expect(find.textContaining('te avisamos'), findsNothing);
      await tapText(tester, 'Listo');
      expect(find.text('Disponible para gastar'), findsOneWidget);
      expect(accountOf(container, 'nequi').balance, 1150000);
      handle.dispose();
    });

    testWidgets('desde una billetera llega al instante', (tester) async {
      await openAt(
        tester,
        Routes.moveMoney,
        extra: const MovePreset(fromId: 'nequi'),
      );
      await review(tester, '100000');
      expect(find.text('Llega al instante.'), findsOneWidget);
      await confirm(tester, r'Mover $100.000');
      expect(find.text('Plata movida'), findsWidgets);
    });

    testWidgets('no deja seguir si no alcanza, y dice cuánto hay', (
      tester,
    ) async {
      await openAt(tester, Routes.moveMoney);
      await review(tester, '90000000');
      expect(find.text('Vas a mover'), findsNothing);
      expect(
        find.text(
          r'En Bancolombia hay $3.200.000. Baja el monto o elige otra cuenta.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('sin monto pide escribirlo al intentar seguir', (tester) async {
      await openAt(tester, Routes.moveMoney);
      expect(find.text('Escribe cuánto vas a mover.'), findsNothing);
      await tapText(tester, 'Revisar');
      expect(find.text('Escribe cuánto vas a mover.'), findsOneWidget);
    });

    testWidgets('una cuenta sin permiso dice cómo arreglarlo', (tester) async {
      await openAt(
        tester,
        Routes.moveMoney,
        extra: const MovePreset(fromId: 'davivienda'),
      );
      expect(
        find.textContaining('Venció el permiso de Davivienda'),
        findsOneWidget,
      );
      expect(find.text('Reconectar Davivienda'), findsOneWidget);
    });

    testWidgets('mover todo pone el saldo, y otra tecla empieza de nuevo', (
      tester,
    ) async {
      await openAt(tester, Routes.moveMoney);
      await tapText(tester, 'Mover todo el saldo');
      expect(find.text(r'$3.200.000'), findsOneWidget);
      await typeAmount(tester, '50000');
      expect(find.text(r'$50.000'), findsOneWidget);
    });

    testWidgets('volver desde la revisión conserva lo elegido', (tester) async {
      await openAt(tester, Routes.moveMoney);
      await review(tester, '300000');
      await goBack(tester);
      expect(find.text('¿Cuánto vas a mover?'), findsOneWidget);
      expect(find.text(r'$300.000'), findsOneWidget);
    });

    testWidgets('al cerrar con un monto escrito pregunta', (tester) async {
      await openAt(tester, Routes.moveMoney);
      await typeAmount(tester, '300000');
      await closeTask(tester);
      expect(find.text('¿Dejar el traslado?'), findsOneWidget);
    });

    testWidgets('un PIN equivocado dice cuántos intentos quedan', (
      tester,
    ) async {
      await openAt(tester, Routes.moveMoney);
      await review(tester, '300000');
      await tapText(tester, r'Mover $300.000');
      await typePin(tester, '111111');
      expect(find.textContaining('Te quedan 2 intentos'), findsOneWidget);
      await typePin(tester, '123456');
      expect(find.text('Tu plata va en camino'), findsWidgets);
    });

    testWidgets('al agotar los intentos no se mueve nada', (tester) async {
      final container = await openAt(tester, Routes.moveMoney);
      await review(tester, '300000');
      await tapText(tester, r'Mover $300.000');
      for (var i = 0; i < 3; i++) {
        await typePin(tester, '000000');
      }
      expect(find.text('Confirma que eres tú'), findsNothing);
      expect(find.textContaining('No hicimos ningún cambio'), findsOneWidget);
      expect(find.text('Vas a mover'), findsOneWidget);
      expect(accountOf(container, 'bancolombia').balance, 3200000);
    });

    testWidgets('montos altos solo aceptan PIN', (tester) async {
      await openAt(tester, Routes.moveMoney);
      await review(tester, '2500000');
      await tapText(tester, r'Mover $2.500.000');
      expect(find.text(useSensor), findsNothing);
      expect(find.textContaining('monto alto, escribe tu PIN'), findsOneWidget);
    });

    testWidgets('si el banco rechaza, no salió plata y se puede reintentar', (
      tester,
    ) async {
      final bank = FakeBank(() async => answer(MoveStatus.rejected));
      await openAt(
        tester,
        Routes.moveMoney,
        overrides: [moneyMoverProvider.overrideWithValue(bank)],
      );
      await review(tester, '300000');
      await confirm(tester, r'Mover $300.000');
      expect(find.text('No se movió la plata'), findsWidgets);
      expect(find.textContaining('No salió plata'), findsOneWidget);
      await tapText(tester, 'Intentar de nuevo');
      bank.answer = () async => answer(MoveStatus.done);
      await confirm(tester, r'Mover $300.000');
      expect(find.text('Plata movida'), findsWidgets);
      // La misma orden: el banco no la puede ejecutar dos veces.
      expect(bank.requests, hasLength(2));
      expect(bank.requests.toSet(), hasLength(1));
      expect(bank.requests.first, isNotNull);
    });

    testWidgets('cambiar el monto es otra orden', (tester) async {
      final bank = FakeBank(() async => answer(MoveStatus.rejected));
      await openAt(
        tester,
        Routes.moveMoney,
        overrides: [moneyMoverProvider.overrideWithValue(bank)],
      );
      await review(tester, '300000');
      await confirm(tester, r'Mover $300.000');
      await tapText(tester, 'Intentar de nuevo');
      await tapText(tester, 'Cambiar algo');
      await typeAmount(tester, '0');
      await tapText(tester, 'Revisar');
      await tapText(tester, r'Mover $3.000.000');
      await typePin(tester, '123456');
      expect(bank.requests.toSet(), hasLength(2));
    });

    testWidgets('si se pierde la respuesta no ofrece repetir', (tester) async {
      final bank = FakeBank(() async => throw TimeoutException('perdida'));
      await openAt(
        tester,
        Routes.moveMoney,
        overrides: [moneyMoverProvider.overrideWithValue(bank)],
      );
      await review(tester, '300000');
      await confirm(tester, r'Mover $300.000');
      expect(find.text('No sabemos si se movió'), findsWidgets);
      expect(find.textContaining(r'había $3.200.000'), findsOneWidget);
      expect(find.text('Intentar de nuevo'), findsNothing);
      expect(find.text('Reintentar'), findsNothing);
      await tapText(tester, 'Ver Bancolombia');
      expect(find.text('No sabemos si se movió'), findsNothing);
      expect(find.text('Bancolombia'), findsWidgets);
    });

    testWidgets('si el banco no contesta, deja de esperar y lo dice', (
      tester,
    ) async {
      final bank = FakeBank(() => Completer<MoveResult>().future);
      await openAt(
        tester,
        Routes.moveMoney,
        overrides: [moneyMoverProvider.overrideWithValue(bank)],
      );
      await review(tester, '300000');
      await tapText(tester, r'Mover $300.000');
      for (final d in '123456'.split('')) {
        await tester.tap(find.bySemanticsLabel(d).last);
        await tester.pump();
      }
      await tester.pump(const Duration(seconds: 1));
      expect(find.text(r'Moviendo $300.000 a Nequi'), findsOneWidget);
      await tester.pump(moveTimeout);
      await tester.pumpAndSettle();
      expect(find.text('No sabemos si se movió'), findsWidgets);
    });

    testWidgets('sin internet no manda la orden', (tester) async {
      final bank = FakeBank(() async => answer(MoveStatus.done));
      await openAt(
        tester,
        Routes.moveMoney,
        overrides: [
          moneyMoverProvider.overrideWithValue(bank),
          connectionMonitorProvider.overrideWithValue(_Offline()),
        ],
      );
      await review(tester, '300000');
      await confirm(tester, r'Mover $300.000');
      expect(find.textContaining('No tienes internet'), findsOneWidget);
      expect(find.text('Intentar de nuevo'), findsOneWidget);
      expect(bank.requests, isEmpty);
    });

    testWidgets('no se puede cerrar ni volver mientras se mueve', (
      tester,
    ) async {
      final done = Completer<MoveResult>();
      final bank = FakeBank(() => done.future);
      await openAt(
        tester,
        Routes.moveMoney,
        overrides: [moneyMoverProvider.overrideWithValue(bank)],
      );
      await review(tester, '300000');
      await tapText(tester, r'Mover $300.000');
      for (final d in '123456'.split('')) {
        await tester.tap(find.bySemanticsLabel(d).last);
        await tester.pump();
      }
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(CloseButton), findsNothing);
      expect(find.byType(BackButton), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text(r'Moviendo $300.000 a Nequi'), findsOneWidget);
      done.complete(answer(MoveStatus.done));
      await tester.pumpAndSettle();
      expect(find.text('Plata movida'), findsWidgets);
      expect(bank.requests, hasLength(1));
    });

    testWidgets('sin cuentas lleva a conectar un banco', (tester) async {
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
        Routes.moveMoney,
        overrides: [accountsRepositoryProvider.overrideWithValue(accounts)],
      );
      expect(find.text('Conecta un banco para mover plata'), findsOneWidget);
    });
  });

  group('Pagar una tarjeta', () {
    const visa = MovePreset(toId: 'visa');

    testWidgets('dice pagar de principio a fin', (tester) async {
      final container = await openAt(tester, Routes.moveMoney, extra: visa);
      expect(find.text('Pagar tarjeta'), findsOneWidget);
      expect(find.text('¿Cuánto vas a pagar?'), findsOneWidget);
      // Empieza en el pago total: es lo que más se hace.
      expect(find.text(r'$1.320.000'), findsOneWidget);
      expect(find.text('Vence en 3 días.'), findsOneWidget);
      await tapText(tester, 'Revisar');
      expect(find.text('Vas a pagar'), findsOneWidget);
      expect(find.text('Quedas sin deuda'), findsOneWidget);
      await tapText(tester, r'Pagar $1.320.000');
      await tapText(tester, useSensor);
      expect(find.text('Tu pago va en camino'), findsWidgets);
      expect(find.textContaining('mover'), findsNothing);
      expect(accountOf(container, 'visa').debt, 0);
    });

    testWidgets('el mínimo y otro valor, a un toque', (tester) async {
      await openAt(tester, Routes.moveMoney, extra: visa);
      await tapNamed(tester, RegExp('^Pago mínimo'));
      expect(find.text(r'$180.000'), findsOneWidget);
      expect(find.textContaining('sigue cobrando intereses'), findsOneWidget);
      // Escribir empieza de nuevo: no le pega cifras al mínimo.
      await typeAmount(tester, '250000');
      expect(find.text(r'$250.000'), findsOneWidget);
      await tapNamed(tester, RegExp('^Pago total'));
      await tapText(tester, 'Otro valor');
      expect(find.text(r'$0'), findsOneWidget);
    });

    testWidgets('no deja pagar más de lo que se debe', (tester) async {
      await openAt(tester, Routes.moveMoney, extra: visa);
      await typeAmount(tester, '2000000');
      expect(
        find.text(r'Debes $1.320.000. No hace falta pagar más.'),
        findsOneWidget,
      );
    });

    testWidgets('elegir una tarjeta como destino cambia todo a pagar', (
      tester,
    ) async {
      await openAt(tester, Routes.moveMoney);
      await tapText(tester, 'Hacia');
      await tapText(tester, 'Tarjeta Mastercard ••\u00A08812');
      expect(find.text('¿Cuánto vas a pagar?'), findsOneWidget);
      expect(find.text(r'$450.000'), findsOneWidget);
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

      testWidgets('mover plata (${mode.name})', (tester) async {
        final handle = tester.ensureSemantics();
        await openAt(tester, Routes.moveMoney, mode: mode);
        await typeAmount(tester, '300000');
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/move_form_${mode.name}.png'),
        );
        await expectAccessible(tester);
        await tapText(tester, 'Revisar');
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/move_review_${mode.name}.png'),
        );
        await expectAccessible(tester);
        await tapText(tester, r'Mover $300.000');
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/move_confirm_${mode.name}.png'),
        );
        await expectAccessible(tester);
        await tapText(tester, useSensor);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/move_result_${mode.name}.png'),
        );
        await expectAccessible(tester);
        handle.dispose();
      });
    }

    testWidgets('pagar tarjeta y respuesta perdida', (tester) async {
      final handle = tester.ensureSemantics();
      final bank = FakeBank(() async => throw TimeoutException('perdida'));
      await openAt(
        tester,
        Routes.moveMoney,
        extra: const MovePreset(toId: 'visa'),
        overrides: [moneyMoverProvider.overrideWithValue(bank)],
      );
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/pay_card.png'),
      );
      await expectAccessible(tester);
      await tapText(tester, 'Revisar');
      await tapText(tester, r'Pagar $1.320.000');
      await tapText(tester, useSensor);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/move_unknown.png'),
      );
      await expectAccessible(tester);
      handle.dispose();
    });

    testWidgets('pantalla pequeña (320 × 568) sin desbordes', (tester) async {
      final container = await openAt(
        tester,
        Routes.addExpense,
        size: const Size(320, 568),
      );
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/add_expense_small.png'),
      );
      await closeTask(tester);
      await push(tester, container, Routes.moveMoney);
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/move_form_small.png'),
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

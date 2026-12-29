import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderContainer;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/money/currency.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/add/data/receipt_reader.dart';
import 'package:inti/features/add/domain/add_prefill.dart';
import 'package:inti/features/add/domain/typed_amount.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

import '../../helpers/actions.dart';
import '../../helpers/money_flows.dart';
import '../../helpers/pump.dart';
import '../../helpers/screens.dart';
import '../../helpers/screens/app_screen.dart' show accountsAre;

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

/// Guarda, pero la respuesta de la primera vez se pierde.
class LostReplyTransactions extends MockTransactionsRepository {
  LostReplyTransactions() : super(now: () => testNow, latency: Duration.zero);

  bool lost = true;

  @override
  Future<void> add(Transaction transaction) async {
    await super.add(transaction);
    if (!lost) return;
    lost = false;
    // Nunca contesta.
    await Completer<void>().future;
  }
}

/// Agrega una cuenta que se lleva a mano y espera a que se vea.
Future<Account> addAccount(
  WidgetTester tester,
  ProviderContainer container, {
  required String name,
  required int balance,
  AccountKind kind = AccountKind.savings,
  Currency currency = Currency.cop,
}) async {
  final adding = container
      .read(accountsRepositoryProvider)
      .addManual(
        name: name,
        kind: kind,
        balance: balance,
        ownership: Ownership.personal,
        currency: currency,
      );
  await tester.pumpAndSettle();
  return await adding;
}

void main() {
  group('El monto que se escribe', () {
    Account account(Currency c) => Account(
      id: c.name,
      institution: c.label,
      kind: AccountKind.savings,
      last4: '',
      ownership: Ownership.personal,
      balance: 1230000,
      status: ConnectionStatus.manual,
      lastSync: testNow,
      currency: c,
      rate: ExchangeRates.of(c),
    );
    final cop = account(Currency.cop);
    final usd = account(Currency.usd);

    test('en dólares son dólares, con sus centavos', () {
      const typed = TypedAmount.typed('20,5');
      expect(typed.digitsIn(usd), '20,5');
      expect(typed.inPesos(usd), 84050);
      // Es el mismo número en otra cuenta, sin centavos.
      expect(typed.digitsIn(cop), '20');
      expect(typed.inPesos(cop), 20);
    });

    test('lo que se sabía en pesos no se lee como dólares', () {
      const read = TypedAmount.pesos(85400);
      expect((read.digitsIn(cop), read.inPesos(cop)), ('85400', 85400));
      expect((read.digitsIn(usd), read.inPesos(usd)), ('20,83', 85400));
      expect(read.digitsIn(null), '85400');
    });

    test('sin nada escrito no vale nada', () {
      for (final a in [
        const TypedAmount.pesos(null),
        const TypedAmount.typed(''),
      ]) {
        expect((a.isEmpty, a.digitsIn(usd), a.inPesos(usd)), (true, '', 0));
      }
    });
  });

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
      // En la misma pantalla: el aviso breve taparía la última fila de teclas.
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('si las cuentas tardan, se pueden volver a pedir', (
      tester,
    ) async {
      var asked = 0;
      await openAt(
        tester,
        Routes.addExpense,
        overrides: [
          accountsProvider.overrideWith((_) {
            asked++;
            return Stream.fromFuture(Completer<List<Account>>().future);
          }),
        ],
      );
      expect(find.text('Reintentar'), findsNothing);
      await tester.pump(slowAfter);
      final before = asked;
      await tapText(tester, 'Reintentar');
      expect(asked, before + 1);
    });

    testWidgets('con la letra al 200 %, lo que hay en la cuenta no se parte', (
      tester,
    ) async {
      for (final (balance, text) in [
        (-350000, r'$350.000'),
        (-12350000, r'$12.350.000'),
      ]) {
        await openAt(
          tester,
          Routes.addExpense,
          size: const Size(320, 640),
          textScale: 2,
          overrides: [
            accountsAre(
              () => Stream.value([
                Account(
                  id: 'efectivo',
                  institution: 'Efectivo',
                  kind: AccountKind.cash,
                  last4: '',
                  ownership: Ownership.personal,
                  balance: balance,
                  status: ConnectionStatus.manual,
                  lastSync: testNow,
                ),
              ]),
            ),
          ],
        );
        final holds = find.textContaining(
          RegExp('^Tienes .*${RegExp.escape(text)}'),
          skipOffstage: false,
        );
        // La cifra entera en un renglón, y dentro de la pantalla.
        final figure = tester
            .renderObject<RenderParagraph>(
              find.descendant(
                of: holds,
                matching: find.byType(RichText, skipOffstage: false),
                skipOffstage: false,
              ),
            )
            .getBoxesForSelection(
              // Desde el signo menos.
              TextSelection(baseOffset: 7, extentOffset: 9 + text.length),
            );
        expect(figure.map((b) => b.top.round()).toSet(), hasLength(1));
        final seen = tester.getRect(holds);
        expect(seen.left, greaterThanOrEqualTo(0));
        expect(seen.right, lessThanOrEqualTo(320));
      }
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

    testWidgets('si se pierde la respuesta, volver a tocar no lo repite', (
      tester,
    ) async {
      final container = await openAt(
        tester,
        Routes.addExpense,
        overrides: [
          transactionsRepositoryProvider.overrideWithValue(
            LostReplyTransactions(),
          ),
        ],
      );
      await typeAmount(tester, '50000');
      await tester.tap(find.text('Registrar gasto'));
      await tester.pump(busyLimit + const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.textContaining('No sabemos si quedó'), findsOneWidget);
      expect(manualOf(container), hasLength(1));
      await tester.tap(find.text('Registrar gasto'));
      await tester.pump(busyLimit + const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(manualOf(container), hasLength(1));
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
      expect(find.text('Netflix'), findsOneWidget);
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

    for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
      testWidgets('como sea que se cierre la hoja, lo escrito queda '
          '(${platform.name})', (tester) async {
        final ways = <String, Future<void> Function()>{
          'arrastrando': () async {
            await tester.fling(
              find.text('¿Dónde fue?'),
              const Offset(0, 600),
              3000,
            );
            await tester.pumpAndSettle();
          },
          'tocando fuera': () async {
            await tester.tapAt(const Offset(195, 20));
            await tester.pumpAndSettle();
          },
          'con la X': () => closeSheet(tester),
          'con el atrás del teléfono': () async {
            await tester.binding.handlePopRoute();
            await tester.pumpAndSettle();
          },
        };
        for (final MapEntry(key: way, value: close) in ways.entries) {
          await openScreen(
            tester,
            const AppScreen('gasto', Routes.addExpense),
            platform: platform,
          );
          try {
            await tapText(tester, 'Comercio y nota');
            await writeIn(tester, 'Comercio o persona', 'Panadería La Espiga');
            await writeIn(tester, 'Nota (si quieres)', 'Onces');
            await close();
            expect(find.text('¿Dónde fue?'), findsNothing, reason: way);
            expect(
              find.text('Panadería La Espiga'),
              findsOneWidget,
              reason: way,
            );
            expect(find.text('Onces'), findsOneWidget, reason: way);
            // Y no preguntó nada.
            expect(
              find.textContaining('¿Descartar'),
              findsNothing,
              reason: way,
            );
          } finally {
            resetPlatform();
          }
        }
      });
    }

    testWidgets('abrir la hoja y cerrarla no cuenta como algo escrito', (
      tester,
    ) async {
      await openAt(tester, Routes.addExpense);
      await tapText(tester, 'Comercio y nota');
      await closeSheet(tester);
      await closeTask(tester);
      expect(find.text('¿Descartar este gasto?'), findsNothing);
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

    testWidgets('el lector oye cada pregunta una sola vez', (tester) async {
      final handle = tester.ensureSemantics();
      for (final scale in [1.0, 2.0]) {
        await openAt(
          tester,
          Routes.addExpense,
          textScale: scale,
          size: const Size(390, 1800),
        );
        for (final question in [
          'Categoría',
          '¿Cuándo fue?',
          '¿Es personal o del negocio?',
        ]) {
          expect(
            find.semantics.byLabel(question),
            findsOne,
            reason: '$question (letra x$scale)',
          );
        }
        // Y ningún nombre corto suelto ("Cuándo", "Es").
        expect(find.semantics.byLabel('Es'), findsNothing);
        expect(find.semantics.byLabel('Cuándo'), findsNothing);
      }
      handle.dispose();
    });

    testWidgets('en una cuenta en dólares se escribe en dólares, y resta '
        'dólares', (tester) async {
      final container = await openAt(tester, Routes.home);
      final wise = await addAccount(
        tester,
        container,
        name: 'Wise',
        balance: ExchangeRates.toCop(300, Currency.usd),
        currency: Currency.usd,
      );
      await push(
        tester,
        container,
        Routes.addExpense,
        extra: AddPrefill(accountId: wise.id),
      );
      expect(find.text(r'En dólares, a $4.100 cada uno.'), findsOneWidget);
      expect(find.text('Tienes USD 300'), findsOneWidget);
      // Con centavos en vez de "000".
      expect(find.text('000'), findsNothing);
      for (final k in ['2', '0', 'Coma', '5']) {
        await tester.tap(find.bySemanticsLabel(k).last);
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(find.text('USD 20,5'), findsOneWidget);
      expect(find.text(r'Son $84.050, a $4.100 cada uno.'), findsOneWidget);
      await tapText(tester, 'Registrar gasto');
      expect(find.text('Registramos el gasto en Wise'), findsOneWidget);
      expect(manualOf(container).single.amount, 84050);
      // USD 300 − USD 20,50.
      expect(accountOf(container, wise.id).balance, 1145950);
      await push(
        tester,
        container,
        Routes.addExpense,
        extra: AddPrefill(accountId: wise.id),
      );
      expect(find.text('Tienes USD 279,50'), findsOneWidget);
    });

    testWidgets('al pasar de dólares a pesos no se inventa plata', (
      tester,
    ) async {
      final container = await openAt(tester, Routes.home);
      final wise = await addAccount(
        tester,
        container,
        name: 'Wise',
        balance: 1230000,
        currency: Currency.usd,
      );
      await push(
        tester,
        container,
        Routes.addExpense,
        extra: AddPrefill(accountId: wise.id),
      );
      await typeAmount(tester, '20');
      await tapText(tester, 'Pagaste con');
      await tapText(tester, 'Nequi');
      expect(find.text(r'$20'), findsOneWidget);
      expect(find.textContaining('cada uno'), findsNothing);
      await tapText(tester, 'Registrar gasto');
      expect(manualOf(container).single.amount, 20);
    });

    testWidgets('los billetes son pesos: en dólares no salen', (tester) async {
      final container = await openAt(tester, Routes.home);
      final cash = await addAccount(
        tester,
        container,
        name: 'Dólares de viaje',
        kind: AccountKind.cash,
        balance: 410000,
        currency: Currency.usd,
      );
      await push(
        tester,
        container,
        Routes.addExpense,
        extra: AddPrefill(accountId: cash.id),
      );
      expect(find.byType(BanknoteBar), findsNothing);
    });

    testWidgets('con el negocio oculto no se ofrecen sus cuentas', (
      tester,
    ) async {
      final container = await openAt(
        tester,
        Routes.addExpense,
        prefs: {
          'session_user': jsonEncode({
            ...testUser.toJson(),
            'hasBusiness': false,
          }),
        },
      );
      await tapText(tester, 'Pagaste con');
      expect(find.text('Nequi'), findsOneWidget);
      expect(find.text('Davivienda'), findsNothing);
      expect(find.text('Daviplata'), findsNothing);
      await tapText(tester, 'Nequi');
      // Ni llega puesta desde otra pantalla.
      await closeTask(tester);
      await tapText(tester, 'Descartar gasto');
      await push(
        tester,
        container,
        Routes.addExpense,
        extra: const AddPrefill(accountId: 'davivienda'),
      );
      expect(find.text('Davivienda'), findsNothing);
    });

    testWidgets('venir con la cuenta puesta no es haber leído una factura', (
      tester,
    ) async {
      final container = await openAt(tester, Routes.home);
      final cash = await addAccount(
        tester,
        container,
        name: 'Efectivo',
        kind: AccountKind.cash,
        balance: 200000,
      );
      for (final route in [
        Routes.account(cash.id),
        Routes.accountTransactions(cash.id),
      ]) {
        await push(tester, container, route);
        await tapText(tester, 'Registrar gasto');
        expect(find.text('¿Cuánto gastaste?'), findsOneWidget, reason: route);
        expect(find.text('Esto leímos de tu factura'), findsNothing);
        expect(find.text('Efectivo'), findsOneWidget);
        await closeTask(tester);
        await goBack(tester);
      }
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

    testWidgets('si se cierra mientras lee, no abre nada', (tester) async {
      for (final back in [false, true]) {
        for (final ms in [600, 1000, 1200, 1350]) {
          final container = await pumpApp(
            tester,
            animations: true,
            latency: const Duration(milliseconds: 700),
          );
          final router = container.read(routerProvider);
          unawaited(router.push<void>(Routes.account('nequi')));
          await tester.pumpAndSettle();
          unawaited(router.push<void>(Routes.scanReceipt));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Abrir la cámara'));
          for (var t = 0; t < ms; t += 25) {
            await tester.pump(const Duration(milliseconds: 25));
          }
          if (back) {
            await tester.binding.handlePopRoute();
          } else {
            await tester.tap(find.byType(CloseButton).last);
          }
          for (var t = 0; t < 2500; t += 25) {
            await tester.pump(const Duration(milliseconds: 25));
          }
          final how = '${back ? 'atrás' : 'la X'} a los $ms ms';
          expect(router.state.uri.path, Routes.account('nequi'), reason: how);
          expect(find.text('¿Cuánto gastaste?'), findsNothing, reason: how);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(seconds: 40));
        }
      }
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
      final handle = tester.ensureSemantics();
      await tapText(tester, 'Abrir la cámara');
      expect(find.text('Inti no puede usar la cámara'), findsOneWidget);
      // El lector dice qué pasó antes de explicarlo.
      final said = [
        for (final n in tester.semantics.simulatedAccessibilityTraversal())
          n.getSemanticsData().label,
      ];
      expect(
        said.indexWhere((s) => s.startsWith('Para escanear')),
        greaterThan(said.indexOf('Inti no puede usar la cámara')),
      );
      handle.dispose();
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

  /// Un control a medias sobre el teclado parece dañado, y la pregunta que no
  /// se ve no se responde.
  group('Al abrir, nada queda cortado sobre el teclado', () {
    for (final (size, platform) in [
      (const Size(360, 800), TargetPlatform.android),
      (const Size(390, 844), TargetPlatform.android),
      (const Size(390, 844), TargetPlatform.iOS),
      (const Size(393, 852), TargetPlatform.iOS),
      (const Size(375, 812), TargetPlatform.iOS),
      (const Size(412, 915), TargetPlatform.android),
      (const Size(375, 667), TargetPlatform.iOS),
      (const Size(320, 640), TargetPlatform.android),
    ]) {
      final name = '${size.width.round()} × ${size.height.round()}';
      testWidgets('$name en ${platform.name}', (tester) async {
        final common = size.width >= 360 && size.height >= 800;
        for (final cash in [false, true]) {
          await openScreen(
            tester,
            AppScreen(
              'gasto',
              Routes.addExpense,
              overrides: [
                if (cash)
                  accountsAre(
                    () => Stream.value([
                      Account(
                        id: 'efectivo',
                        institution: 'Efectivo',
                        kind: AccountKind.cash,
                        last4: '',
                        ownership: Ownership.personal,
                        balance: 200000,
                        status: ConnectionStatus.manual,
                        lastSync: testNow,
                      ),
                    ]),
                  ),
              ],
            ),
            size: size,
            platform: platform,
          );
          try {
            final keypad = tester.getTopLeft(find.byType(NumberPad)).dy;
            for (final f in [find.byType(AppChip), find.byType(PickField)]) {
              for (final e in f.evaluate()) {
                final r = tester.getRect(find.byWidget(e.widget));
                // Entero, o lo bastante para leerlo: de los 48 de un chip, 4
                // son aire.
                expect(
                  r.top >= keypad || r.bottom <= keypad || keypad - r.top >= 44,
                  isTrue,
                  reason:
                      '${e.widget} va de ${r.top} a ${r.bottom} y el '
                      'teclado empieza en $keypad (efectivo: $cash)',
                );
              }
            }
            // En los teléfonos de siempre se ve hasta la última pregunta.
            if (common && !cash) {
              expect(
                tester.getRect(find.text('Negocio')).bottom,
                lessThan(keypad),
              );
            }
          } finally {
            resetPlatform();
          }
        }
      });
    }

    testWidgets('lo que bajó se ve al deslizar, y se puede tocar', (
      tester,
    ) async {
      final container = await openAt(
        tester,
        Routes.addExpense,
        size: const Size(320, 640),
      );
      await typeAmount(tester, '9000');
      await tapText(tester, 'Negocio');
      await tapText(tester, 'Ayer');
      await tapText(tester, 'Transporte');
      await tapText(tester, 'Registrar gasto');
      final saved = manualOf(container).single;
      expect(
        (saved.ownership, saved.categoryId, saved.date),
        (Ownership.business, 'transporte', DateTime(2026, 10, 23)),
      );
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

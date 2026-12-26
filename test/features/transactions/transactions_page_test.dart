import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/rules/data/rules_provider.dart';
import 'package:inti/features/transactions/data/ledger.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:inti/features/transactions/presentation/transactions_controller.dart';

import '../../helpers/actions.dart';
import '../../helpers/pump.dart';

Finder tab(String label) => find.bySemanticsLabel(RegExp('^$label, pestaña'));

/// Abre la pestaña Movimientos.
Future<ProviderContainer> openTransactions(
  WidgetTester tester, {
  ThemeMode mode = ThemeMode.light,
  double textScale = 1,
  Size size = phone,
  List<Override> overrides = const [],
  Map<String, Object> prefs = const {},
}) async {
  final container = await pumpApp(
    tester,
    mode: mode,
    textScale: textScale,
    size: size,
    overrides: overrides,
    prefs: prefs,
  );
  container.read(routerProvider).go(Routes.transactions);
  await tester.pumpAndSettle();
  return container;
}

Future<void> open(
  WidgetTester tester,
  ProviderContainer container,
  String route,
) async {
  unawaited(container.read(routerProvider).push<void>(route));
  await tester.pumpAndSettle();
}

Future<void> search(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await tester.pumpAndSettle();
}

/// Toca lo que ya está a la vista, sin desplazar la pantalla.
Future<void> tapSeen(WidgetTester tester, String text) async {
  await tester.tap(find.text(text).first);
  await tester.pumpAndSettle();
}

/// Toca "Ver 12 movimientos" en la hoja de filtros.
Future<void> applyFilters(WidgetTester tester) async {
  await tester.tap(find.textContaining(RegExp(r'^Ver \d+ movimiento')));
  await tester.pumpAndSettle();
}

Future<void> scrollTo(WidgetTester tester, Finder f) => tester
    .scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).first);

/// Movimientos con una respuesta que la prueba controla.
class FakeTransactions extends MockTransactionsRepository {
  FakeTransactions({this.items, this.failures = 0})
    : super(now: () => testNow, latency: Duration.zero);

  /// Reemplaza los de ejemplo.
  final List<Transaction>? items;

  /// Cuántas veces falla al cargar antes de responder.
  int failures;

  @override
  Stream<List<Transaction>> watch() {
    if (failures > 0) {
      failures--;
      return Stream.error(Exception('sin respuesta'));
    }
    return items == null ? super.watch() : Stream.value(items!);
  }
}

/// Guarda cuando la prueba lo dice, para ver qué pasa mientras tanto.
class SlowTransactions extends MockTransactionsRepository {
  SlowTransactions() : super(now: () => testNow, latency: Duration.zero);

  Completer<void> gate = Completer<void>();
  final List<Transaction> updates = [];

  @override
  Future<void> update(Transaction transaction) async {
    updates.add(transaction);
    await gate.future;
    await super.update(transaction);
  }
}

Override using(TransactionsRepository repo) =>
    transactionsRepositoryProvider.overrideWithValue(repo);

void main() {
  group('Lista', () {
    testWidgets('dice cuánto se fue en el mes, sin traslados, y lo agrupa', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await openTransactions(tester, size: const Size(390, 1600));
      expect(find.text('Gastaste en octubre'), findsOneWidget);
      expect(semanticsLabel('511.900 pesos'), findsOneWidget);
      expect(find.text(r'Hasta hoy entraron $5.571.000.'), findsOneWidget);
      // Cada día lleva su total.
      expect(semanticsLabel('Hoy. Gastaste 85.400 pesos'), findsOneWidget);
      expect(semanticsLabel('Ayer. Gastaste 299.500 pesos'), findsOneWidget);
      expect(find.text('Éxito Chapinero'), findsOneWidget);
      // El dibujo de los días se dice en una frase.
      expect(
        find.bySemanticsLabel(RegExp('^Gastaste en 5 días. El más alto fue')),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('explica qué cuenta y qué no', (tester) async {
      await openTransactions(tester);
      await tapNamed(tester, 'Cómo lo calculamos');
      expect(find.text('Tu plata en octubre'), findsOneWidget);
      expect(find.text(r'+$5.059.100'), findsOneWidget);
      expect(find.textContaining(r'No contamos los $420.000'), findsOneWidget);
    });

    testWidgets('va a los meses anteriores y vuelve', (tester) async {
      await openTransactions(tester, size: const Size(390, 1600));
      await tapNamed(tester, 'Ver septiembre');
      expect(find.text('Gastaste en septiembre'), findsOneWidget);
      expect(find.text('Arriendo septiembre'), findsOneWidget);
      expect(find.text('Éxito Chapinero'), findsOneWidget);
      // Los traslados de este mes no vienen al caso en septiembre.
      expect(find.textContaining('por revisar'), findsNothing);
      await tapNamed(tester, 'Ver octubre');
      expect(find.text('Gastaste en octubre'), findsOneWidget);
    });

    testWidgets('al final de la lista sigue el mes anterior', (tester) async {
      await openTransactions(tester);
      await scrollTo(tester, find.text('Ver septiembre'));
      await tapText(tester, 'Ver septiembre');
      // Vuelve arriba: lo primero que se ve es de qué mes es.
      expect(find.text('Gastaste en septiembre'), findsOneWidget);
    });

    testWidgets('busca sin importar tildes y dice cuánto suma', (tester) async {
      await openTransactions(tester);
      await search(tester, 'exito');
      expect(find.text('Éxito Chapinero'), findsOneWidget);
      expect(find.text('Starbucks Torre 72'), findsNothing);
      expect(find.text(r'1 movimiento: gastaste $85.400.'), findsOneWidget);
      // La cifra del mes no cambia al buscar.
      expect(find.text(r'$511.900'), findsOneWidget);
    });

    testWidgets('sin resultados ofrece quitar los filtros', (tester) async {
      await openTransactions(tester);
      await search(tester, 'zzz');
      expect(find.text('Nada coincide con “zzz”'), findsOneWidget);
      await tapText(tester, 'Quitar filtros');
      expect(find.text('Éxito Chapinero'), findsOneWidget);
    });

    testWidgets('si está en otro mes, lo dice y lleva', (tester) async {
      await openTransactions(tester);
      await search(tester, 'arriendo');
      expect(
        find.text('En octubre no hay. Hay 1 en otras fechas.'),
        findsOneWidget,
      );
      await tapText(tester, 'Buscar en todas las fechas');
      expect(find.text('Arriendo septiembre'), findsOneWidget);
    });

    testWidgets('el tipo se cambia a un toque', (tester) async {
      await openTransactions(tester, size: const Size(390, 1600));
      await tapSeen(tester, 'Ingresos');
      expect(find.text('Anticipo proyecto UX'), findsOneWidget);
      expect(find.text('Éxito Chapinero'), findsNothing);
    });

    testWidgets('un mes que apenas empieza ofrece el anterior', (tester) async {
      await openTransactions(
        tester,
        overrides: [
          nowProvider.overrideWithBuild((_, _) => DateTime(2026, 11, 1, 9)),
        ],
      );
      expect(find.text('Aún nada en noviembre'), findsOneWidget);
      // No hay filtros que quitar.
      expect(find.text('Quitar filtros'), findsNothing);
      await tapText(tester, 'Ver octubre');
      expect(find.text('Gastaste en octubre'), findsOneWidget);
      expect(find.text('Éxito Chapinero'), findsOneWidget);
    });

    testWidgets('sin ningún movimiento invita a empezar', (tester) async {
      await openTransactions(
        tester,
        overrides: [using(FakeTransactions(items: const []))],
      );
      expect(find.text('Aquí verás en qué se va tu plata'), findsOneWidget);
      await tapText(tester, 'Registrar gasto');
      expect(find.text('¿Cuánto gastaste?'), findsOneWidget);
    });

    testWidgets('si todo está en la otra vista, lo dice', (tester) async {
      final personal = Transaction(
        id: 'p1',
        title: 'Panadería',
        amount: 8000,
        kind: TransactionKind.expense,
        accountId: 'nequi',
        categoryId: 'salidas',
        ownership: Ownership.personal,
        date: testNow,
      );
      await openTransactions(
        tester,
        prefs: {'scope': 'business'},
        overrides: [
          using(FakeTransactions(items: [personal])),
        ],
      );
      expect(find.text('Nada en Negocio todavía'), findsOneWidget);
      expect(
        find.text('El movimiento que tienes está en Personal.'),
        findsOneWidget,
      );
      await tapText(tester, 'Ver Personal');
      expect(find.text('Gastaste en octubre'), findsOneWidget);
    });

    testWidgets('si falla la carga, se puede reintentar', (tester) async {
      await openTransactions(
        tester,
        overrides: [using(FakeTransactions(failures: 1))],
      );
      expect(find.text('No pudimos cargar tus movimientos'), findsOneWidget);
      await tapText(tester, 'Reintentar');
      expect(find.text('Gastaste en octubre'), findsOneWidget);
    });

    testWidgets('más opciones lleva a lo que se hace de vez en cuando', (
      tester,
    ) async {
      await openTransactions(tester);
      await tapNamed(tester, 'Más opciones');
      expect(find.text('Resumen'), findsOneWidget);
      expect(find.text('Reglas'), findsOneWidget);
      await tapText(tester, 'Importar extracto');
      expect(find.text('Elegir archivo'), findsOneWidget);
    });

    testWidgets('un historial de mil no construye mil filas', (tester) async {
      final many = [
        for (var i = 0; i < 1000; i++)
          Transaction(
            id: 'n$i',
            title: 'Compra $i',
            amount: 1000 + i,
            kind: TransactionKind.expense,
            accountId: 'nequi',
            categoryId: 'mercado',
            ownership: Ownership.personal,
            date: testNow.subtract(Duration(minutes: i)),
          ),
      ];
      await openTransactions(
        tester,
        overrides: [using(FakeTransactions(items: many))],
      );
      expect(find.textContaining('Compra ').evaluate().length, lessThan(30));
    });
  });

  group('Filtros', () {
    testWidgets('dice cuántos quedan y nada cambia hasta confirmar', (
      tester,
    ) async {
      await openTransactions(tester, size: const Size(390, 1600));
      await tapSeen(tester, 'Filtros');
      expect(find.text('Ver 15 movimientos'), findsOneWidget);
      await tapText(tester, 'Todo el historial');
      await tapText(tester, 'Mercado');
      expect(find.text('Ver 4 movimientos'), findsOneWidget);
      // Cerrar sin confirmar los deja como estaban.
      await closeSheet(tester);
      expect(find.text('Filtros'), findsOneWidget);
      expect(find.text('Gastaste en octubre'), findsOneWidget);

      await tapSeen(tester, 'Filtros');
      await tapText(tester, 'Todo el historial');
      await tapText(tester, 'Mercado');
      await applyFilters(tester);
      expect(find.text('Filtros 2'), findsOneWidget);
      expect(find.text('Gastaste desde julio'), findsOneWidget);
      expect(find.text('Éxito Chapinero'), findsNWidgets(4));
    });

    testWidgets('cada uno se quita con su propio toque', (tester) async {
      await openTransactions(tester, size: const Size(390, 1600));
      await tapSeen(tester, 'Filtros');
      await tapText(tester, 'Todo el historial');
      await tapText(tester, 'Mercado');
      await applyFilters(tester);
      await tapNamed(tester, 'Quitar el filtro Mercado');
      expect(find.text('Filtros 1'), findsOneWidget);
      await tapNamed(tester, 'Quitar el filtro Todo el historial');
      expect(find.text('Filtros'), findsOneWidget);
      expect(find.text('Gastaste en octubre'), findsOneWidget);
    });

    testWidgets('si no queda nada, no deja ver una lista vacía', (
      tester,
    ) async {
      await openTransactions(tester, size: const Size(390, 1600));
      await tapSeen(tester, 'Filtros');
      await tapText(tester, 'Hogar');
      expect(find.text('Nada con estos filtros'), findsOneWidget);
      await tapText(tester, 'Quitar filtros');
      expect(find.text('Ver 15 movimientos'), findsOneWidget);
    });

    testWidgets('al cambiar de vista sigue el mes que se estaba viendo', (
      tester,
    ) async {
      await openTransactions(tester);
      await tapNamed(tester, 'Ver septiembre');
      await tapSeen(tester, 'Personal');
      expect(find.text('Gastaste en septiembre'), findsOneWidget);
    });
  });

  group('Una sola cuenta', () {
    testWidgets('muestra la suya sin tocar los filtros de la pestaña', (
      tester,
    ) async {
      final container = await openTransactions(
        tester,
        size: const Size(390, 1600),
      );
      await open(tester, container, Routes.accountTransactions('bancolombia'));
      expect(find.text('Gastaste con Bancolombia en octubre'), findsOneWidget);
      expect(semanticsLabel('81.700 pesos'), findsOneWidget);
      expect(find.text('Starbucks Torre 72'), findsOneWidget);
      expect(find.text('Rappi pedido'), findsNothing);
      await tapNamed(tester, 'Ver septiembre');
      await search(tester, 'arriendo');
      expect(find.text('Arriendo septiembre'), findsOneWidget);
      expect(container.read(transactionFilterProvider).isDefault, isTrue);
      await goBack(tester);
      expect(find.text('Gastaste en octubre'), findsOneWidget);
    });

    testWidgets('en una tarjeta cuenta los gastos, no lo que entró', (
      tester,
    ) async {
      final container = await openTransactions(tester);
      await open(tester, container, Routes.accountTransactions('visa'));
      expect(find.text('Hasta hoy, en 3 gastos.'), findsOneWidget);
      expect(find.byTooltip('Cómo lo calculamos'), findsNothing);
    });

    testWidgets('sin movimientos, el gasto se anota con esa cuenta', (
      tester,
    ) async {
      final container = await openTransactions(tester);
      await open(tester, container, Routes.accountTransactions('nu'));
      expect(
        find.text('Aún no hay movimientos en Tarjeta Mastercard ••\u00A08812'),
        findsOneWidget,
      );
      await tapText(tester, 'Registrar gasto');
      expect(find.text('Tarjeta Mastercard ••\u00A08812'), findsOneWidget);
      // Venir con la cuenta puesta no cuenta como algo escrito.
      await closeTask(tester);
      expect(find.text('¿Descartar este gasto?'), findsNothing);
    });

    testWidgets('si la cuenta ya no está, hay salida', (tester) async {
      final container = await openTransactions(tester);
      await open(tester, container, Routes.accountTransactions('otra'));
      expect(find.text('Esta cuenta ya no está en Inti'), findsOneWidget);
      expect(find.text('Ver tus cuentas'), findsOneWidget);
    });
  });

  group('Traslados por revisar', () {
    testWidgets('van de a uno, con origen y destino, y se puede deshacer', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await openTransactions(tester);
      await tapSeen(tester, '2 traslados por revisar');
      expect(find.text('1 de 2'), findsOneWidget);
      expect(
        find.text('¿Pasaste esta plata entre tus cuentas?'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(RegExp('^Salió de Bancolombia')),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel(RegExp('^Llegó a Nequi')), findsOneWidget);
      await tapText(tester, 'Sí, es un traslado');
      expect(find.text('2 de 2'), findsOneWidget);
      await tapNamed(tester, 'Deshacer la respuesta anterior');
      expect(find.text('1 de 2'), findsOneWidget);
      expect(find.text(r'$300.000'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('al terminar dice qué dejó de contar', (tester) async {
      await openTransactions(tester);
      await tapSeen(tester, '2 traslados por revisar');
      await tapText(tester, 'No, fue un gasto');
      await tapText(tester, 'Sí, es un traslado');
      expect(find.text('Todo en orden'), findsOneWidget);
      expect(
        find.text(
          r'Los $120.000 que pasaste entre tus cuentas no cuentan como gasto.',
        ),
        findsOneWidget,
      );
      await tapText(tester, 'Listo');
      expect(find.textContaining('por revisar'), findsNothing);
      // El que no era un traslado ahora sí cuenta.
      expect(find.text(r'$811.900'), findsOneWidget);
    });

    testWidgets('dos toques seguidos no responden por el siguiente', (
      tester,
    ) async {
      final repo = SlowTransactions();
      final container = await openTransactions(
        tester,
        overrides: [using(repo)],
      );
      await open(tester, container, Routes.reviewTransfers);
      final yes = find.text('Sí, es un traslado');
      await tester.tap(yes);
      await tester.pump();
      await tester.tap(find.text('Guardando…'), warnIfMissed: false);
      await tester.tap(find.text('No, fue un gasto'), warnIfMissed: false);
      await tester.pump();
      repo.gate.complete();
      await tester.pumpAndSettle();
      expect(repo.updates.map((t) => t.id), ['t7']);
      expect(find.text('2 de 2'), findsOneWidget);
    });
  });

  group('Detalle', () {
    testWidgets('dice dónde, cuánto y cuándo, y no borra lo del banco', (
      tester,
    ) async {
      final container = await openTransactions(
        tester,
        size: const Size(390, 1600),
      );
      await open(tester, container, Routes.transaction('t1'));
      expect(find.text('Éxito Chapinero'), findsWidgets);
      expect(find.text('Sábado, 24 de octubre, 14:32'), findsOneWidget);
      expect(semanticsLabel('menos 85.400 pesos'), findsOneWidget);
      expect(find.textContaining('pero no eliminarlo'), findsOneWidget);
      expect(find.text('Eliminar movimiento'), findsNothing);
      // Las otras veces en el mismo sitio, a la vista.
      expect(find.text('Tus 4 pagos aquí'), findsOneWidget);
      expect(find.text('Más alto de lo normal'), findsOneWidget);
    });

    testWidgets('un cobro doble lleva al otro', (tester) async {
      final container = await openTransactions(tester);
      await open(tester, container, Routes.transaction('t20'));
      expect(find.text('Puede estar cobrado dos veces'), findsOneWidget);
      await tapText(tester, 'Ver el otro cobro');
      expect(find.text('Viernes, 23 de octubre, 20:10'), findsOneWidget);
    });

    testWidgets('cambia la categoría y se puede deshacer', (tester) async {
      final container = await openTransactions(tester);
      await open(tester, container, Routes.transaction('t1'));
      await tapText(tester, 'Categoría');
      await tapText(tester, 'Salud');
      expect(find.text('Quedó en Salud'), findsOneWidget);
      expect(find.text('Salud'), findsOneWidget);
      await tapText(tester, 'Deshacer');
      expect(find.text('Mercado'), findsOneWidget);
    });

    testWidgets('usarla siempre crea la regla, y deshacer la quita', (
      tester,
    ) async {
      final container = await openTransactions(tester);
      await open(tester, container, Routes.transaction('t1'));
      await tapText(tester, 'Categoría');
      await tapText(tester, 'Usar siempre para este comercio');
      await tapText(tester, 'Salud');
      expect(find.text('Desde ahora, siempre en Salud'), findsOneWidget);
      final rule = container.read(categoryRulesProvider).single;
      expect((rule.keyword, rule.categoryId), ('Éxito Chapinero', 'salud'));
      await tapText(tester, 'Deshacer');
      expect(container.read(categoryRulesProvider), isEmpty);
    });

    testWidgets('sin comercio no ofrece reglas de ese comercio', (
      tester,
    ) async {
      final container = await openTransactions(
        tester,
        overrides: [
          using(
            FakeTransactions(
              items: [
                Transaction(
                  id: 'm1',
                  title: 'Gasto en efectivo',
                  amount: 8000,
                  kind: TransactionKind.expense,
                  accountId: 'nequi',
                  categoryId: 'otros',
                  ownership: Ownership.personal,
                  date: testNow,
                  source: TransactionSource.manual,
                ),
              ],
            ),
          ),
        ],
      );
      await open(tester, container, Routes.transaction('m1'));
      expect(find.text('Crear una regla con este comercio'), findsNothing);
      await tapText(tester, 'Categoría');
      expect(find.text('Usar siempre para este comercio'), findsNothing);
      await tapText(tester, 'Mercado');
    });

    testWidgets('un registro propio se elimina y se puede deshacer', (
      tester,
    ) async {
      final container = await openTransactions(
        tester,
        size: const Size(390, 1600),
      );
      int nequi() => container
          .read(accountsProvider)
          .requireValue
          .firstWhere((a) => a.id == 'nequi')
          .balance;
      final saving = container
          .read(ledgerProvider)
          .record(
            kind: TransactionKind.expense,
            amount: 20000,
            accountId: 'nequi',
            categoryId: 'mercado',
            ownership: Ownership.personal,
            title: 'Tienda de la esquina',
          );
      await tester.pumpAndSettle();
      final t = await saving;
      expect(nequi(), 830000);
      await open(tester, container, Routes.transaction(t.id));
      await tapText(tester, 'Eliminar movimiento');
      expect(find.text('Eliminamos Tienda de la esquina'), findsOneWidget);
      expect(find.text('Gastaste en octubre'), findsOneWidget);
      expect(nequi(), 850000);
      await tapText(tester, 'Deshacer');
      expect(find.text('Tienda de la esquina'), findsOneWidget);
      expect(nequi(), 830000);
    });

    testWidgets('pasa un movimiento a Negocio', (tester) async {
      final container = await openTransactions(
        tester,
        size: const Size(390, 1600),
      );
      await open(tester, container, Routes.transaction('t1'));
      expect(find.text('¿Es personal o del negocio?'), findsOneWidget);
      await tapText(tester, 'Negocio');
      expect(find.text('Ahora cuenta en Negocio'), findsOneWidget);
    });

    testWidgets('marca un gasto como traslado', (tester) async {
      final container = await openTransactions(
        tester,
        size: const Size(390, 1600),
      );
      await open(tester, container, Routes.transaction('t4'));
      await tapText(tester, 'Fue un traslado entre tus cuentas');
      // Hay que decir a dónde llegó: si no, el patrimonio quedaría corto.
      expect(find.text('¿A dónde llegó?'), findsOneWidget);
      await tapText(tester, 'Nequi');
      expect(find.text('Ya no cuenta como gasto'), findsOneWidget);
      expect(find.text('No fue un traslado'), findsOneWidget);
      expect(find.text('Nequi'), findsOneWidget);
      await tapText(tester, 'Deshacer');
      expect(find.text('Starbucks Torre 72'), findsWidgets);
    });

    testWidgets('sin decir a dónde llegó, sigue siendo un gasto', (
      tester,
    ) async {
      final container = await openTransactions(
        tester,
        size: const Size(390, 1600),
      );
      await open(tester, container, Routes.transaction('t4'));
      await tapText(tester, 'Fue un traslado entre tus cuentas');
      await tester.tapAt(const Offset(195, 40));
      await tester.pumpAndSettle();
      expect(find.text('Fue un traslado entre tus cuentas'), findsOneWidget);
    });

    testWidgets('un retiro del cajero suma al efectivo', (tester) async {
      final container = await openTransactions(
        tester,
        size: const Size(390, 1600),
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
      int balance() => container
          .read(accountsProvider)
          .requireValue
          .firstWhere((a) => a.kind == AccountKind.cash)
          .balance;
      await open(tester, container, Routes.transaction('t4'));
      await tapText(tester, 'Fue un traslado entre tus cuentas');
      await tapText(tester, 'Efectivo');
      expect(balance(), 38500);
      expect(
        find.text(r'La llevas a mano: le sumamos $18.500'),
        findsOneWidget,
      );
      await tapText(tester, 'Deshacer');
      expect(balance(), 20000);
    });

    testWidgets('dos cambios seguidos: el segundo no pisa al primero', (
      tester,
    ) async {
      final container = await openTransactions(
        tester,
        size: const Size(390, 1600),
      );
      await open(tester, container, Routes.transaction('t4'));
      await tapText(tester, 'Categoría');
      await tester.tap(find.text('Salud').last);
      await tester.pump();
      await tester.tap(find.text('Negocio').last);
      await tester.pumpAndSettle();
      final t = container.read(transactionByIdProvider('t4')).requireValue!;
      expect(t.categoryId, Categories.health.id);
      expect(t.ownership, Ownership.business);
    });

    testWidgets('un posible traslado se responde ahí mismo', (tester) async {
      final container = await openTransactions(tester);
      await open(tester, container, Routes.transaction('t7'));
      expect(find.text('Posible traslado'), findsWidgets);
      await tapText(tester, 'Sí, es un traslado');
      expect(find.text('Traslado'), findsWidgets);
      expect(container.read(transfersToReviewProvider).value, hasLength(1));
    });

    testWidgets('guarda una nota', (tester) async {
      final container = await openTransactions(
        tester,
        size: const Size(390, 1600),
      );
      await open(tester, container, Routes.transaction('t1'));
      await writeIn(tester, 'Nota', 'Mercado de la semana');
      await tapText(tester, 'Guardar nota');
      expect(find.text('Guardamos la nota'), findsOneWidget);
      expect(find.text('Guardar nota'), findsNothing);
    });

    testWidgets('no pierde una nota sin guardar', (tester) async {
      final container = await openTransactions(
        tester,
        size: const Size(390, 1600),
      );
      await open(tester, container, Routes.transaction('t1'));
      await writeIn(tester, 'Nota', 'Mercado de la semana');
      await goBack(tester);
      expect(find.text('¿Descartar la nota?'), findsOneWidget);
      await tapText(tester, 'Seguir editando');
      expect(find.text('Mercado de la semana'), findsOneWidget);
    });

    testWidgets('si no se guarda el cambio, lo dice y queda como estaba', (
      tester,
    ) async {
      final repo = SlowTransactions();
      final container = await openTransactions(
        tester,
        overrides: [using(repo)],
      );
      await open(tester, container, Routes.transaction('t1'));
      await tapText(tester, 'Categoría');
      await tapText(tester, 'Salud');
      repo.gate.completeError(Exception('sin respuesta'));
      await tester.pumpAndSettle();
      expect(
        find.text('No pudimos guardar el cambio. Intenta de nuevo.'),
        findsOneWidget,
      );
      expect(find.text('Mercado'), findsOneWidget);
    });

    testWidgets('si ya no existe, hay salida', (tester) async {
      final container = await openTransactions(tester);
      await open(tester, container, Routes.transaction('no-existe'));
      expect(find.text('Este movimiento ya no está'), findsOneWidget);
      await tapText(tester, 'Ver movimientos');
      expect(find.text('Gastaste en octubre'), findsOneWidget);
    });
  });

  group('Capturas y accesibilidad', () {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('lista (${mode.name})', (tester) async {
        final handle = tester.ensureSemantics();
        await openTransactions(tester, mode: mode, size: const Size(390, 1600));
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/transactions_${mode.name}.png'),
        );
        await expectAccessible(tester);
        handle.dispose();
      });
    }

    testWidgets('lista con texto al 200 %', (tester) async {
      await openTransactions(tester, textScale: 2, size: const Size(390, 3200));
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/transactions_text200.png'),
      );
    });

    testWidgets('lista en pantalla angosta (320 px)', (tester) async {
      await openTransactions(tester, size: const Size(320, 1400));
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/transactions_320.png'),
      );
    });

    testWidgets('hoja de filtros', (tester) async {
      final handle = tester.ensureSemantics();
      await openTransactions(tester);
      await tapSeen(tester, 'Filtros');
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/transactions_filters.png'),
      );
      await expectAccessible(tester);
      handle.dispose();
    });

    testWidgets('filtros puestos y sin resultados', (tester) async {
      await openTransactions(tester, size: const Size(390, 1400));
      await tapSeen(tester, 'Filtros');
      await tapText(tester, 'Todo el historial');
      await tapText(tester, 'Mercado');
      await applyFilters(tester);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/transactions_filters_full.png'),
      );
      await search(tester, 'zzz');
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/transactions_no_results.png'),
      );
    });

    testWidgets('una sola cuenta', (tester) async {
      final handle = tester.ensureSemantics();
      final container = await openTransactions(tester);
      await open(tester, container, Routes.accountTransactions('bancolombia'));
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/account_transactions.png'),
      );
      await expectAccessible(tester);
      handle.dispose();
    });

    testWidgets('detalle y revisión', (tester) async {
      final handle = tester.ensureSemantics();
      final container = await openTransactions(
        tester,
        size: const Size(390, 1200),
      );
      await open(tester, container, Routes.transaction('t1'));
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/transaction_detail.png'),
      );
      await expectAccessible(tester);
      await goBack(tester);
      await open(tester, container, Routes.reviewTransfers);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/review_transfers.png'),
      );
      await expectAccessible(tester);
      handle.dispose();
    });

    testWidgets('detalle y revisión con texto al 200 %', (tester) async {
      final container = await openTransactions(
        tester,
        textScale: 2,
        size: const Size(390, 2400),
      );
      await open(tester, container, Routes.transaction('t1'));
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/transaction_detail_text200.png'),
      );
      await goBack(tester);
      await open(tester, container, Routes.reviewTransfers);
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/review_transfers_text200.png'),
      );
    });

    testWidgets('detalle de un gasto con tarjeta', (tester) async {
      final container = await openTransactions(
        tester,
        size: const Size(390, 1200),
      );
      await open(tester, container, Routes.transaction('t6'));
      expect(
        find.text('Pagaste con Tarjeta Visa ••\u00A04521'),
        findsOneWidget,
      );
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/transaction_detail_card.png'),
      );
    });
  });
}

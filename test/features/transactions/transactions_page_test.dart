import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/scope/scope_provider.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/business/data/business_ledger.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/business/domain/bill.dart';
import 'package:inti/features/business/domain/business.dart' show Invoice;
import 'package:inti/features/business/domain/reconcile.dart';
import 'package:inti/features/business/presentation/invoice_detail_page.dart';
import 'package:inti/features/home/domain/home_data.dart';
import 'package:inti/features/rules/data/rules_provider.dart';
import 'package:inti/features/transactions/data/ledger.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:inti/features/transactions/domain/transaction_filter.dart';
import 'package:inti/features/transactions/presentation/transactions_controller.dart';
import 'package:inti/features/transactions/presentation/widgets/transactions_search.dart';

import '../../helpers/actions.dart';
import '../../helpers/pump.dart';
import '../../helpers/screens/app_screen.dart' show accountsAre;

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

/// Lo que el lector dice solo, sin que nadie toque: las regiones vivas.
List<String> announced(WidgetTester tester) {
  final out = <String>[];
  bool walk(SemanticsNode n) {
    final d = n.getSemanticsData();
    if (d.flagsCollection.isLiveRegion) out.add(d.label);
    n.visitChildren(walk);
    return true;
  }

  final views = tester.binding.renderViews;
  walk(views.first.owner!.semanticsOwner!.rootSemanticsNode!);
  return out;
}

/// Movimientos que ya cargaron y cuya siguiente actualización falla.
class LiveTransactions {
  late StreamController<List<Transaction>> _out;

  late final Override override = transactionsProvider.overrideWith((ref) {
    final out = _out = StreamController<List<Transaction>>();
    final sub = ref
        .watch(transactionsRepositoryProvider)
        .watch()
        .listen(out.add);
    ref.onDispose(sub.cancel);
    return out.stream;
  });

  void fail() => _out.addError(Exception('sin red'));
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

    testWidgets('sin resultados ofrece borrar la búsqueda, no filtros que '
        'no hay', (tester) async {
      await openTransactions(tester);
      await search(tester, 'zzz');
      expect(find.text('Nada coincide con «zzz»'), findsOneWidget);
      expect(find.text('Quitar filtros'), findsNothing);
      await tapText(tester, 'Borrar búsqueda');
      expect(find.text('Éxito Chapinero'), findsOneWidget);
      // Con un filtro puesto, sí.
      await tapSeen(tester, 'Ingresos');
      await search(tester, 'zzz');
      await tapText(tester, 'Quitar filtros');
      expect(find.text('Éxito Chapinero'), findsOneWidget);
    });

    testWidgets('encuentra por el valor que llegó en un mensaje del banco', (
      tester,
    ) async {
      await openTransactions(tester);
      expect(find.text('Comercio, cuenta o valor'), findsOneWidget);
      await search(tester, r'$85.400');
      expect(find.text('Éxito Chapinero'), findsOneWidget);
      expect(find.text('Starbucks Torre 72'), findsNothing);
    });

    testWidgets('lo que está por revisar no suma, y se dice', (tester) async {
      Transaction t(String id, String title, int amount, {bool pay = false}) =>
          Transaction(
            id: id,
            title: title,
            amount: amount,
            kind: TransactionKind.expense,
            accountId: 'nequi',
            categoryId: 'otros',
            ownership: Ownership.personal,
            date: DateTime(2026, 10, pay ? 20 : 21),
            needsReview: pay,
            source: TransactionSource.imported,
          );
      await openTransactions(
        tester,
        size: const Size(390, 1600),
        overrides: [
          using(
            FakeTransactions(
              items: [
                t('a', 'Pago tarjeta Visa', 900000, pay: true),
                t('b', 'Traslado a Nequi', 250000, pay: true),
                t('c', 'Restaurante', 80000),
              ],
            ),
          ),
        ],
      );
      expect(headline('80.000 pesos'), findsOneWidget);
      expect(
        find.text('Hasta hoy no ha entrado plata. Sin contar 2 por revisar.'),
        findsOneWidget,
      );
      // El día que solo trae de esos no dice "Pasaste $0".
      expect(find.text(r'Por revisar $1.150.000'), findsOneWidget);
      expect(find.textContaining(r'$0'), findsNothing);
      await tapNamed(tester, 'Cómo lo calculamos');
      expect(
        find.textContaining(r'Tampoco sumamos $1.150.000 de 2 movimientos'),
        findsOneWidget,
      );
      await closeSheet(tester);
      // Buscar solo de esos tampoco se queda sin qué decir.
      await search(tester, 'pago');
      expect(
        find.text(r'1 movimiento por revisar, por $900.000.'),
        findsOneWidget,
      );
      await search(tester, 'a');
      expect(
        find.text(r'3 movimientos: gastaste $80.000 y quedan 2 por revisar.'),
        findsOneWidget,
      );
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

    testWidgets('el tipo se cambia a un toque, y la cifra también', (
      tester,
    ) async {
      await openTransactions(tester, size: const Size(390, 1600));
      await tapSeen(tester, 'Ingresos');
      expect(find.text('Anticipo proyecto UX'), findsOneWidget);
      expect(find.text('Éxito Chapinero'), findsNothing);
      expect(find.text('Entraron en octubre'), findsOneWidget);
      expect(headline('5.571.000 pesos'), findsOneWidget);
      await tapText(tester, 'Traslados');
      expect(find.text('Pasaste entre tus cuentas en octubre'), findsOneWidget);
      expect(headline('420.000 pesos'), findsOneWidget);
    });

    testWidgets('el mes, el tipo y la vista que cambian la cifra se oyen', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await openTransactions(tester, size: const Size(390, 1600));
      expect(announced(tester), isEmpty);
      await tapNamed(tester, 'Ver septiembre');
      expect(
        announced(tester),
        contains('Gastaste en septiembre: 1.286.800 pesos'),
      );
      await tapNamed(tester, 'Ver octubre');
      await tapSeen(tester, 'Negocio');
      expect(announced(tester), contains('Gastaste en octubre: 142.000 pesos'));
      await tapSeen(tester, 'Ingresos');
      expect(
        announced(tester),
        contains('Entraron en octubre: 5.421.000 pesos'),
      );
      handle.dispose();
    });

    testWidgets('«Ver en qué se fue» abre el resumen del mes que se mira', (
      tester,
    ) async {
      await openTransactions(tester);
      await tapNamed(tester, 'Ver septiembre');
      await tapNamed(tester, 'Cómo lo calculamos');
      await tapText(tester, 'Ver en qué se fue');
      expect(find.text('Del 1 al 30 de septiembre.'), findsOneWidget);
    });

    testWidgets('si está en la otra parte de la plata, lo dice y lleva', (
      tester,
    ) async {
      final container = await openTransactions(
        tester,
        prefs: {'scope': 'personal'},
      );
      await search(tester, 'figma');
      expect(
        find.text('En Personal no hay nada que diga «figma»'),
        findsOneWidget,
      );
      expect(find.text('En Todo hay 1: es del negocio.'), findsOneWidget);
      expect(find.text('Borrar búsqueda'), findsOneWidget);
      await tapText(tester, 'Ver Todo');
      expect(container.read(scopeProvider), Scope.all);
      // La búsqueda sigue puesta y ya hay qué ver.
      expect(find.text('Figma y Notion'), findsOneWidget);
    });

    testWidgets('con el negocio oculto no nombra lo que hay en él', (
      tester,
    ) async {
      await openTransactions(
        tester,
        prefs: {
          'session_user': jsonEncode({
            ...testUser.toJson(),
            'hasBusiness': false,
          }),
        },
      );
      await search(tester, 'figma');
      expect(find.text('Nada coincide con «figma»'), findsOneWidget);
      expect(find.textContaining('En Todo hay'), findsNothing);
    });

    testWidgets('si todo está en la otra vista, lleva allá; con el negocio '
        'oculto no lo nombra', (tester) async {
      final business = FakeTransactions(
        items: [
          for (final id in ['a', 'b'])
            Transaction(
              id: id,
              title: 'Hosting',
              amount: 50000,
              kind: TransactionKind.expense,
              accountId: 'davivienda',
              categoryId: 'software',
              ownership: Ownership.business,
              date: DateTime(2026, 10, 20),
            ),
        ],
      );
      final container = await openTransactions(
        tester,
        prefs: {'scope': 'personal'},
        overrides: [using(business)],
      );
      expect(find.text('Nada en Personal todavía'), findsOneWidget);
      expect(
        find.text('Los 2 movimientos que tienes están en Negocio.'),
        findsOneWidget,
      );
      await tapText(tester, 'Ver Negocio');
      expect(container.read(scopeProvider), Scope.business);
      expect(find.text('Hosting'), findsNWidgets(2));
      await openTransactions(
        tester,
        prefs: {
          'session_user': jsonEncode({
            ...testUser.toJson(),
            'hasBusiness': false,
          }),
        },
        overrides: [using(business)],
      );
      expect(find.text('Aquí verás en qué se va tu plata'), findsOneWidget);
      expect(find.textContaining('Negocio'), findsNothing);
      // Las reglas y los extractos también sirven antes del primer movimiento.
      await tapText(tester, 'Reglas');
      expect(find.text('Aquí verás en qué se va tu plata'), findsNothing);
    });

    testWidgets('si falla una actualización, sigue lo que había y lo dice', (
      tester,
    ) async {
      final live = LiveTransactions();
      final container = await openTransactions(
        tester,
        overrides: [live.override],
      );
      for (final (route, seen) in [
        (null, 'Gastaste en octubre'),
        (
          Routes.accountTransactions('bancolombia'),
          'Gastaste con Bancolombia en octubre',
        ),
        (Routes.transaction('t1'), 'Éxito Chapinero'),
        (Routes.reviewTransfers, '1 de 2'),
      ]) {
        if (route != null) await open(tester, container, route);
        expect(find.text(seen), findsWidgets);
        expect(find.textContaining('No pudimos actualizar'), findsNothing);
        live.fail();
        await tester.pumpAndSettle();
        expect(find.text(seen), findsWidgets, reason: '$route');
        expect(
          find.text('No pudimos actualizar tus movimientos'),
          findsOneWidget,
          reason: '$route',
        );
        // Reintentar los vuelve a pedir y el aviso se va.
        await tapText(tester, 'Reintentar');
        expect(find.textContaining('No pudimos actualizar'), findsNothing);
        if (route != null) await goBack(tester);
      }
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
      // Ya tiene bancos: no le pide conectar uno.
      expect(find.text('Conectar un banco'), findsNothing);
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

  testWidgets('si se quita la cuenta por la que se filtraba, se suelta', (
    tester,
  ) async {
    final container = await pumpApp(tester);
    container
        .read(transactionFilterProvider.notifier)
        .set(const TransactionFilter(accountIds: {'nequi', 'bancolombia'}));
    container.read(routerProvider).go(Routes.transactions);
    await tester.pumpAndSettle();
    final accounts = container.read(accountsRepositoryProvider);
    unawaited(accounts.remove('nequi'));
    await tester.pumpAndSettle();
    // La otra sigue.
    expect(container.read(transactionFilterProvider).accountIds, {
      'bancolombia',
    });
    expect(find.text('Gastaste con Bancolombia en octubre'), findsOneWidget);
    unawaited(accounts.remove('bancolombia'));
    await tester.pumpAndSettle();
    expect(find.text('Gastaste en octubre'), findsOneWidget);
    expect(find.text('Filtros'), findsOneWidget);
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
      // La cifra es de lo que se pidió, y no se repite en gris.
      expect(find.text('Gastaste en Mercado desde julio'), findsOneWidget);
      expect(headline('190.400 pesos'), findsOneWidget);
      expect(find.textContaining('4 movimientos'), findsNothing);
      expect(find.text('Éxito Chapinero'), findsNWidgets(4));
    });

    testWidgets('las cuentas del negocio llevan su nombre', (tester) async {
      await openTransactions(tester, size: const Size(390, 1600));
      await tapSeen(tester, 'Filtros');
      expect(find.text('Davivienda, negocio'), findsOneWidget);
      expect(find.text('Nequi'), findsOneWidget);
      await tapText(tester, 'Davivienda, negocio');
      await applyFilters(tester);
      expect(find.text('Gastaste con Davivienda en octubre'), findsOneWidget);
      // La cuenta sigue al ver Negocio, y se suelta en Personal.
      await tapSeen(tester, 'Negocio');
      expect(find.text('Filtros 1'), findsOneWidget);
      await tapSeen(tester, 'Personal');
      expect(find.text('Filtros'), findsOneWidget);
      // Donde todas son del negocio no hace falta decirlo.
      await tapSeen(tester, 'Negocio');
      await tapSeen(tester, 'Filtros');
      expect(find.text('Davivienda'), findsOneWidget);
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

  group('Mientras carga', () {
    /// Dónde empieza lo que va debajo de la cifra.
    Future<double> topOf(
      WidgetTester tester,
      String? route,
      Finder content, {
      required bool loading,
      double textScale = 1,
    }) async {
      final container = await pumpApp(
        tester,
        textScale: textScale,
        size: const Size(390, 1600),
        settle: !loading,
        overrides: [
          if (loading)
            transactionsProvider.overrideWith(
              (ref) => Stream.fromFuture(Completer<List<Transaction>>().future),
            ),
        ],
      );
      final router = container.read(routerProvider);
      if (route == null) {
        router.go(Routes.transactions);
      } else {
        unawaited(router.push<void>(route));
      }
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      if (!loading) await tester.pumpAndSettle();
      final top = tester.getTopLeft(content.first).dy;
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
      return top;
    }

    for (final scale in [1.0, 1.3]) {
      testWidgets('nada salta cuando llegan los datos (letra x$scale)', (
        tester,
      ) async {
        for (final (name, route, content) in [
          ('Movimientos', null, find.byType(TransactionsSearch)),
          (
            'cuenta',
            // El nombre de la tarjeta ocupa más renglones que el de una cuenta.
            Routes.accountTransactions('nequi'),
            find.byType(TransactionsSearch),
          ),
          ('movimiento', Routes.transaction('t4'), find.byType(PickField)),
          (
            'traslados',
            Routes.reviewTransfers,
            find.text('¿Pasaste esta plata entre tus cuentas?'),
          ),
        ]) {
          final before = await topOf(
            tester,
            route,
            name == 'traslados'
                // La primera línea de la pregunta.
                ? find.byWidgetPredicate(
                    (w) => w is Skeleton && w.width == 280 && w.height == 24,
                  )
                : find.byType(SkeletonRows),
            loading: true,
            textScale: scale,
          );
          final after = await topOf(
            tester,
            route,
            content,
            loading: false,
            textScale: scale,
          );
          // Las filas de carga traen su aire arriba. Antes todo se corría de 66
          // a 195 puntos.
          expect(before, closeTo(after, 28), reason: name);
        }
      });
    }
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

    testWidgets('explica solo lo de esa cuenta, y buscar en todas las fechas '
        'se puede quitar', (tester) async {
      final container = await openTransactions(
        tester,
        size: const Size(390, 1600),
      );
      await open(tester, container, Routes.accountTransactions('bancolombia'));
      await tapNamed(tester, 'Cómo lo calculamos');
      expect(find.text('Bancolombia en octubre'), findsOneWidget);
      expect(find.text('Ver el resumen de todas tus cuentas'), findsOneWidget);
      await closeSheet(tester);
      await search(tester, 'arriendo');
      await tapText(tester, 'Buscar en todas las fechas');
      expect(
        find.text('Gastaste con Bancolombia desde septiembre'),
        findsOneWidget,
      );
      await tapNamed(tester, 'Quitar el filtro Todo el historial');
      expect(find.text('Gastaste con Bancolombia en octubre'), findsOneWidget);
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

    testWidgets('sin las cuentas no dice que la cuenta ya no está', (
      tester,
    ) async {
      final container = await openTransactions(
        tester,
        size: const Size(390, 1600),
        overrides: [
          accountsProvider.overrideWith(
            (_) => const Stream<List<Account>>.empty(),
          ),
        ],
      );
      await open(tester, container, Routes.transaction('t1'));
      expect(find.text('Pagaste con una de tus cuentas'), findsOneWidget);
      expect(find.textContaining('ya no está en Inti'), findsNothing);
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

    testWidgets('borrar el pago de una factura dice que vuelve a deberse', (
      tester,
    ) async {
      final container = await openTransactions(
        tester,
        size: const Size(390, 1600),
      );
      int owed() =>
          container.read(homeDataProvider).requireValue.business.receivable;
      final before = owed();
      final saving = container
          .read(businessLedgerProvider)
          .collect('f-42', accountId: 'daviplata');
      await tester.pumpAndSettle();
      await saving;
      expect(owed(), before - 1785000);

      await open(
        tester,
        container,
        Routes.transaction(invoicePaymentId('f-42')),
      );
      await tapText(tester, 'Eliminar movimiento');
      expect(
        find.text(
          'Eliminamos el pago. La factura F-0042 vuelve a quedar pendiente',
        ),
        findsOneWidget,
      );
      expect(owed(), before);
      await tapText(tester, 'Deshacer');
      expect(owed(), before - 1785000);
    });

    testWidgets('borrar el pago a un proveedor dice que le sigues debiendo', (
      tester,
    ) async {
      final container = await openTransactions(
        tester,
        size: const Size(390, 1600),
      );
      int available() =>
          container.read(homeDataProvider).requireValue.summary.available;
      final before = available();
      final saving = container
          .read(businessLedgerProvider)
          .pay('b-2', accountId: 'daviplata');
      await tester.pumpAndSettle();
      await saving;
      await open(tester, container, Routes.transaction(billPaymentId('b-2')));
      await tapText(tester, 'Eliminar movimiento');
      expect(
        find.text(
          'Eliminamos el pago. Le sigues debiendo a Papelería El Norte',
        ),
        findsOneWidget,
      );
      expect(available(), before);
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

    testWidgets('lo que llegó de otra cuenta se ve en la suya, y con nombre de '
        'traslado', (tester) async {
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
              balance: 0,
              ownership: Ownership.personal,
            ),
      );
      Transaction? saved;
      unawaited(
        container
            .read(ledgerProvider)
            .record(
              kind: TransactionKind.expense,
              amount: 60000,
              accountId: 'bancolombia',
              categoryId: 'otros',
              ownership: Ownership.personal,
              title: 'Gasto',
            )
            .then((t) => saved = t),
      );
      await tester.pumpAndSettle();
      await open(tester, container, Routes.transaction(saved!.id));
      await tapText(tester, 'Fue un traslado entre tus cuentas');
      await tapText(tester, 'Efectivo');
      await open(tester, container, Routes.accountTransactions('manual-0'));
      // La cabecera, la fila y el saldo cuentan lo mismo.
      expect(
        find.text(r'Hasta hoy entraron $60.000 de tus otras cuentas.'),
        findsOneWidget,
      );
      expect(find.text('De Bancolombia a Efectivo'), findsOneWidget);
      expect(find.text('Gasto'), findsNothing);
      expect(find.text(r'+$60.000'), findsOneWidget);
      await tapNamed(tester, 'Cómo lo calculamos');
      expect(find.text('Llegaron de otras cuentas'), findsOneWidget);
      expect(find.text(r'+$60.000'), findsNWidgets(2));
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

    testWidgets('cambiar la nota de un pago no lo separa de su factura', (
      tester,
    ) async {
      final container = await openTransactions(
        tester,
        size: const Size(390, 1600),
      );
      final paid = container
          .read(invoicesProvider)
          .requireValue
          .firstWhere((i) => i.id == 'f-41');
      Transaction deposit() =>
          container.read(transactionByIdProvider('t25')).requireValue!;
      unawaited(
        container
            .read(businessLedgerProvider)
            .confirm(
              ReconcileSuggestion(
                invoice: paid,
                deposit: deposit(),
                confidence: MatchConfidence.exact,
              ),
            ),
      );
      await tester.pumpAndSettle();
      expect(deposit().note, 'Factura F-0041');

      await open(tester, container, Routes.transaction('t25'));
      String written() =>
          tester.widget<TextField>(find.byType(TextField)).controller!.text;
      // La nota es de la persona; la factura va en su propia fila.
      expect(written(), isEmpty);
      expect(find.text('Guardar nota'), findsNothing);
      for (final (note, saved) in [
        ('Llegó tarde', 'Llegó tarde. Factura F-0041'),
        ('Con recargo.', 'Con recargo. Factura F-0041'),
        ('', 'Factura F-0041'),
      ]) {
        await writeIn(tester, 'Nota', note);
        await tapText(tester, 'Guardar nota');
        expect(deposit().note, saved);
        expect(written(), note.replaceAll('.', ''));
        expect(find.text('Guardar nota'), findsNothing);
        expect(invoicesPaidBy(deposit(), [paid]), [paid]);
      }
      await tapText(tester, 'Pagó la factura F-0041');
      expect(find.byType(InvoiceDetailPage), findsOneWidget);
    });

    testWidgets('si el pago de una factura era un traslado, se dice que se '
        'vuelve a deber', (tester) async {
      final container = await openTransactions(
        tester,
        size: const Size(390, 1600),
      );
      Invoice invoice() => container
          .read(invoicesProvider)
          .requireValue
          .firstWhere((i) => i.id == 'f-41');
      Transaction deposit() =>
          container.read(transactionByIdProvider('t25')).requireValue!;
      unawaited(
        container
            .read(businessLedgerProvider)
            .confirm(
              ReconcileSuggestion(
                invoice: invoice(),
                deposit: deposit(),
                confidence: MatchConfidence.exact,
              ),
            ),
      );
      await tester.pumpAndSettle();
      expect(invoice().paidOn, isNotNull);

      await open(tester, container, Routes.transaction('t25'));
      await tapText(tester, 'Fue un traslado entre tus cuentas');
      if (find.text('¿De dónde salió?').evaluate().isNotEmpty) {
        await tapText(tester, 'Nequi');
      }
      expect(deposit().isTransfer, isTrue);
      expect(invoice().paidOn, isNull);
      expect(
        find.text(
          'Ya no cuenta como ingreso. La factura F-0041 vuelve a quedar '
          'pendiente',
        ),
        findsOneWidget,
      );
      await tapText(tester, 'Deshacer');
      expect(deposit().isIncome, isTrue);
      expect(invoice().paidOn, isNotNull);
      expect(find.text('Pagó la factura F-0041'), findsOneWidget);
    });

    testWidgets('lo que se anotó al cobrar se corrige en su factura', (
      tester,
    ) async {
      final container = await openTransactions(
        tester,
        size: const Size(390, 1600),
      );
      unawaited(
        container
            .read(businessLedgerProvider)
            .collect('f-42', accountId: 'davivienda'),
      );
      await tester.pumpAndSettle();
      await open(
        tester,
        container,
        Routes.transaction(invoicePaymentId('f-42')),
      );
      expect(find.text('Pagó la factura F-0042'), findsOneWidget);
      expect(find.text('Fue un traslado entre tus cuentas'), findsNothing);
    });

    testWidgets(
      'sin las cuentas todavía, un traslado no dice que ya no están',
      (tester) async {
        final container = await openTransactions(
          tester,
          size: const Size(390, 1600),
          overrides: [accountsAre(() => const Stream<List<Account>>.empty())],
        );
        unawaited(
          container.read(routerProvider).push<void>(Routes.transaction('t2')),
        );
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(find.textContaining('ya no está en Inti'), findsNothing);
        expect(find.text('No reconocemos la cuenta'), findsNothing);
        expect(find.text('Todavía no sabemos cuál'), findsWidgets);
      },
    );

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

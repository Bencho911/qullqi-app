import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderContainer;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/accounts/presentation/account_request.dart';
import 'package:inti/features/accounts/presentation/widgets/account_picker.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

import '../../helpers/actions.dart';
import '../../helpers/money_flows.dart';
import '../../helpers/pump.dart';

/// Agregar una cuenta a mitad de otra cosa. (Desde "Mover plata" está en sus
/// propias pruebas.)
void main() {
  List<String> open(ProviderContainer c) => [
    for (final m
        in c.read(routerProvider).routerDelegate.currentConfiguration.matches)
      m.matchedLocation,
  ];

  /// Lo que muestra el campo [label].
  String chosen(WidgetTester tester, [String label = 'Pagaste con']) => tester
      .widget<PickField>(
        find.byWidgetPredicate((w) => w is PickField && w.label == label),
      )
      .value;

  Future<void> addByHand(WidgetTester tester, String name) async {
    await tapText(tester, 'Agregar una cuenta');
    await tapText(tester, 'Agregar una cuenta a mano');
    await writeIn(tester, '¿Cómo la llamas?', name);
    await tapText(tester, 'Agregar cuenta');
  }

  Future<void> connect(WidgetTester tester, String bank) async {
    await tapText(tester, bank);
    await tester.ensureVisible(find.byType(CheckMark));
    await tester.tap(find.byType(CheckMark));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Conectar $bank').last);
    await tester.pumpAndSettle();
  }

  group('Desde Registrar gasto', () {
    testWidgets('a mano: vuelve con la cuenta elegida y lo escrito', (
      tester,
    ) async {
      final container = await openAt(tester, Routes.addExpense);
      await typeAmount(tester, '45000');
      await tapText(tester, 'Pagaste con');
      await addByHand(tester, 'Alcancía');
      expect(open(container), [Routes.home, Routes.addExpense]);
      expect(chosen(tester), 'Alcancía');
      expect(find.text(r'$45.000'), findsOneWidget);
      // Un aviso breve taparía las teclas, y no dice nada que no se vea.
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('con un banco: lo mismo, por el botón o por la X', (
      tester,
    ) async {
      final container = await openAt(tester, Routes.addExpense);
      await typeAmount(tester, '45000');
      await tapText(tester, 'Pagaste con');
      await tapText(tester, 'Agregar una cuenta');
      await connect(tester, 'BBVA');
      await tapText(tester, 'Usar esta cuenta');
      expect(open(container), [Routes.home, Routes.addExpense]);
      expect(chosen(tester), 'BBVA');
      expect(find.text(r'$45.000'), findsOneWidget);

      await tapText(tester, 'Pagaste con');
      await tapText(tester, 'Agregar una cuenta');
      await connect(tester, 'Banco de Bogotá');
      // Ya quedó conectada: cerrar también la entrega.
      await closeTask(tester);
      expect(open(container), [Routes.home, Routes.addExpense]);
      expect(chosen(tester), 'Banco de Bogotá');
    });

    testWidgets('arrepentirse deja todo como estaba', (tester) async {
      final container = await openAt(tester, Routes.addExpense);
      await typeAmount(tester, '45000');
      final before = chosen(tester);
      await tapText(tester, 'Pagaste con');
      await tapText(tester, 'Agregar una cuenta');
      await closeTask(tester);
      expect(open(container), [Routes.home, Routes.addExpense]);
      expect(chosen(tester), before);
      expect(find.text(r'$45.000'), findsOneWidget);
    });

    testWidgets('sin ninguna cuenta, conectar una sigue con el gasto', (
      tester,
    ) async {
      final repo = MockAccountsRepository(
        now: () => testNow,
        latency: Duration.zero,
      );
      for (final id in [
        'bancolombia',
        'nequi',
        'davivienda',
        'daviplata',
        'visa',
        'nu',
      ]) {
        unawaited(repo.remove(id));
      }
      final container = await openAt(
        tester,
        Routes.addExpense,
        overrides: [accountsRepositoryProvider.overrideWith((_) => repo)],
      );
      expect(find.text('¿Dónde tienes la plata?'), findsOneWidget);
      await tapText(tester, 'Conectar un banco');
      await connect(tester, 'BBVA');
      await tapText(tester, 'Usar esta cuenta');
      expect(open(container), [Routes.home, Routes.addExpense]);
      expect(chosen(tester), 'BBVA');
    });
  });

  testWidgets('desde Importar extracto vuelve con la cuenta elegida', (
    tester,
  ) async {
    final container = await openAt(tester, Routes.importStatement);
    await tapText(tester, '¿De qué cuenta es?');
    await addByHand(tester, 'Confiar');
    expect(open(container), [Routes.home, Routes.importStatement]);
    expect(chosen(tester, '¿De qué cuenta es?'), 'Confiar');
    expect(find.text('Elegir archivo'), findsOneWidget);
  });

  testWidgets('si no contesta, no lo saca del formulario', (tester) async {
    final container = await openAt(
      tester,
      Routes.addExpense,
      overrides: [accountsRepositoryProvider.overrideWith((_) => _Silent())],
    );
    await typeAmount(tester, '45000');
    await tapText(tester, 'Pagaste con');
    await tapText(tester, 'Agregar una cuenta');
    await tapText(tester, 'Davivienda');
    await tester.tap(find.text('Reconectar Davivienda').last);
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('No sabemos si quedó conectada'), findsWidgets);
    // Ir a Cuentas borraría el gasto que está debajo: no se ofrece.
    expect(find.text('Ver tus cuentas'), findsNothing);
    await tapText(tester, 'Volver a lo que hacías');
    expect(open(container), [Routes.home, Routes.addExpense]);
    expect(find.text(r'$45.000'), findsOneWidget);
  });

  testWidgets('si la cuenta por reconectar ya no está, vuelve al formulario', (
    tester,
  ) async {
    final container = await openAt(tester, Routes.addExpense);
    await typeAmount(tester, '45000');
    unawaited(
      container
          .read(routerProvider)
          .push<String>(
            Routes.reconnect('ya-no-esta'),
            extra: const AccountRequest(),
          ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Esta cuenta ya no está en Inti'), findsOneWidget);
    await tapText(tester, 'Volver a lo que hacías');
    expect(open(container), [Routes.home, Routes.addExpense]);
    expect(find.text(r'$45.000'), findsOneWidget);
  });

  testWidgets('con el negocio oculto sus cuentas no salen en ningún selector', (
    tester,
  ) async {
    for (final business in [true, false]) {
      final container = await openAt(
        tester,
        Routes.addExpense,
        prefs: {
          'session_user': jsonEncode(
            testUser.copyWith(hasBusiness: business).toJson(),
          ),
        },
      );
      await tapText(tester, 'Pagaste con');
      final daviplata = find.widgetWithText(RowTile, 'Daviplata');
      expect(daviplata, business ? findsOneWidget : findsNothing);
      expect(find.widgetWithText(RowTile, 'Nequi'), findsOneWidget);
      await closeSheet(tester);
      container.read(routerProvider).go(Routes.home);
      await tester.pumpAndSettle();
    }
  });

  // La cuenta recién agregada no estaba en la lista cuando se abrió: si se
  // buscara ahí, la persona volvería sin que se anotara nada, y sin saberlo.
  group('Agregarla desde "¿de qué cuenta?" deja hecho lo que se empezó', () {
    testWidgets('un cobro', (tester) async {
      await openAt(tester, Routes.invoice('f-42'));
      await tapText(tester, 'Ya me pagaron');
      await addByHand(tester, 'Alcancía');
      expect(find.text(r'Entraron $1.785.000 a Alcancía'), findsOneWidget);
      expect(find.text('Ya me pagaron'), findsNothing);
    });

    testWidgets('el pago a un proveedor', (tester) async {
      await openAt(tester, Routes.bills);
      await tapText(tester, 'Papelería El Norte: Insumos de oficina');
      await tapText(tester, 'Ya le pagué');
      await addByHand(tester, 'Alcancía');
      expect(find.text(r'Salieron $180.000 de Alcancía'), findsOneWidget);
    });

    testWidgets('un pago fijo', (tester) async {
      final container = await pumpApp(tester, size: const Size(390, 2400));
      container.read(routerProvider).go(Routes.payments);
      await tester.pumpAndSettle();
      await tapNamed(tester, RegExp('^Arriendo'));
      await tapText(tester, 'Ya lo pagué');
      await addByHand(tester, 'Alcancía');
      expect(find.text(r'Salieron $1.200.000 de Alcancía'), findsOneWidget);
    });

    testWidgets('el IVA', (tester) async {
      final container = await pumpApp(
        tester,
        clock: () => DateTime(2026, 11, 5, 10),
      );
      await push(tester, container, Routes.iva);
      await tapText(tester, 'Ya lo pagué');
      await addByHand(tester, 'Alcancía');
      expect(find.textContaining('de Alcancía'), findsOneWidget);
      expect(find.text('Ya lo pagué'), findsNothing);
    });

    testWidgets('un traslado, desde el movimiento', (tester) async {
      final container = await openAt(tester, Routes.transaction('t4'));
      await tapText(tester, 'Fue un traslado entre tus cuentas');
      await addByHand(tester, 'Alcancía');
      final t = container
          .read(transactionsProvider)
          .requireValue
          .firstWhere((t) => t.id == 't4');
      expect(t.kind, TransactionKind.transfer);
      expect(accountOf(container, t.counterpartId!).shortName, 'Alcancía');
      expect(find.text('No fue un traslado'), findsOneWidget);
    });

    testWidgets('un traslado, al revisarlos', (tester) async {
      final container = await openAt(tester, Routes.reviewTransfers);
      final asked = container
          .read(transactionsProvider)
          .requireValue
          .where((t) => t.needsReview)
          .map((t) => t.id)
          .toSet();
      await tapText(tester, 'No fue esa cuenta');
      await addByHand(tester, 'Alcancía');
      expect(find.text('Alcancía'), findsOneWidget);
      await tapText(tester, 'Sí, es un traslado');
      final done = container
          .read(transactionsProvider)
          .requireValue
          .where((t) => asked.contains(t.id) && !t.needsReview)
          .single;
      expect(accountOf(container, done.counterpartId!).shortName, 'Alcancía');
    });
  });

  testWidgets('con una respuesta que no es una cuenta, no se confunden', (
    tester,
  ) async {
    // "Ya lo pagué" pregunta con qué, y también acepta "Ya está en mis
    // movimientos". Una cuenta recién agregada se reconoce por no ser esa.
    late Future<String?> answer;
    final container = await pumpApp(tester);
    final context = tester.element(find.byType(Scaffold).first);
    answer = pickAccount(
      context,
      title: '¿Con qué lo pagaste?',
      accounts: const <Account>[],
      extra: const PickOption(value: 'ya-esta', title: 'Ya está anotado'),
    );
    await tester.pumpAndSettle();
    await addByHand(tester, 'Alcancía');
    String? got = 'sin respuesta';
    unawaited(answer.then((v) => got = v));
    await tester.pumpAndSettle();
    final added = container
        .read(accountsProvider)
        .requireValue
        .firstWhere((a) => a.shortName == 'Alcancía');
    expect(got, added.id);
  });
}

/// Un banco que no contesta al renovar el permiso.
class _Silent extends MockAccountsRepository {
  _Silent() : super(now: () => testNow, latency: Duration.zero);

  @override
  Future<void> reconnect(String accountId) => Completer<void>().future;
}

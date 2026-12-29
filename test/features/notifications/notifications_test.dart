import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/async/combine.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/data/latency.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/storage/prefs.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/business/data/business_back_office.dart';
import 'package:inti/features/business/data/business_ledger.dart';
import 'package:inti/features/investments/data/investments_repository.dart';
import 'package:inti/features/notifications/data/notices.dart';
import 'package:inti/features/notifications/domain/notice.dart';
import 'package:inti/features/planning/data/plans_repository.dart';
import 'package:inti/features/profile/data/notification_prefs.dart';
import 'package:inti/features/transactions/data/ledger.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/actions.dart';
import '../../helpers/pump.dart';

Future<void> openNotifications(WidgetTester tester) =>
    tapNamed(tester, RegExp('^Avisos'));

/// Una cuenta al día y ninguna inversión: nada que reconectar.
final List<Override> allFine = [
  investmentsProvider.overrideWith((ref) => Stream.value(const [])),
  accountsProvider.overrideWith(
    (ref) => Stream.value([
      Account(
        id: 'nequi',
        institution: 'Nequi',
        kind: AccountKind.wallet,
        last4: '1234',
        ownership: Ownership.personal,
        balance: 850000,
        status: ConnectionStatus.connected,
        lastSync: testNow,
      ),
    ]),
  ),
];

/// Apaga todos los avisos menos [keep].
Map<String, Object> only(Set<NoticeKind> keep) => {
  'notices_off': [
    for (final k in NoticeKind.values)
      if (!keep.contains(k)) k.name,
  ],
};

void main() {
  testWidgets('primero lo que hay que resolver, y lo urgente antes', (
    tester,
  ) async {
    final container = await pumpApp(tester);
    final notices = container.read(noticesProvider).requireValue;
    final titles = notices.map((n) => n.title).toList();
    expect(titles.first, 'Reconecta Davivienda');
    expect(titles, contains('Paga tu tarjeta Visa ••\u00A04521'));
    expect(titles, contains('Te pasaste en Suscripciones'));
    expect(titles, contains('Vas en el 85 % de Mercado'));
    expect(titles, contains('2 movimientos parecen traslados'));
    expect(titles, contains(r'Entraron $2.500.000'));
    // Inversiones: permiso vencido y un CDT que vence en 6 días.
    expect(titles, contains('Reconecta Protección'));
    expect(titles, contains('Se acerca el vencimiento de CDT Confiar'));

    // Lo que solo informa va después de todo lo que pide hacer algo.
    final firstNews = notices.indexWhere((n) => !n.actionable);
    expect(notices.skip(firstNews).where((n) => n.actionable), isEmpty);
    // Dentro de cada grupo, de lo más urgente a lo menos.
    for (final group in [notices.take(firstNews), notices.skip(firstNews)]) {
      final tones = group.map((n) => n.tone.index).toList();
      expect(tones, [...tones]..sort((a, b) => b.compareTo(a)));
    }
  });

  testWidgets('una misma causa da un solo aviso', (tester) async {
    final container = await pumpApp(tester);
    final about = container
        .read(noticesProvider)
        .requireValue
        .where((n) => '${n.title} ${n.body}'.contains('Café Origen'));
    // Hay un depósito que parece pagar la factura vencida: basta confirmarlo.
    expect(about.single.title, 'Parece que Café Origen S.A.S. ya pagó');
    expect(about.single.route, Routes.reconcile);
  });

  testWidgets('mirar no resuelve: la campana sigue contando lo pendiente', (
    tester,
  ) async {
    final container = await pumpApp(tester, size: const Size(390, 2400));
    final pending = container
        .read(noticesProvider)
        .requireValue
        .where((n) => n.actionable)
        .length;
    final bell = find.byTooltip('Avisos, $pending por resolver');
    expect(bell, findsOneWidget);
    await openNotifications(tester);
    // Primero lo que hay que resolver.
    expect(
      tester.getTopLeft(find.textContaining('Por resolver')).dy,
      lessThan(tester.getTopLeft(find.text('Novedades')).dy),
    );
    // Lo que no se había visto lo dice con una palabra, solo la primera vez.
    expect(find.text('Nuevo'), findsWidgets);
    await goBack(tester);
    expect(bell, findsOneWidget);
    await openNotifications(tester);
    expect(find.text('Nuevo'), findsNothing);
  });

  testWidgets('lo nuevo se marca aunque haya que bajar para verlo', (
    tester,
  ) async {
    // En un teléfono las novedades se dibujan al bajar, cuando la visita ya
    // las dio por vistas.
    await pumpApp(tester);
    await openNotifications(tester);
    expect(find.text('Novedades').hitTestable(), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Netflix subió de precio'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Nuevo'), findsWidgets);
  });

  testWidgets('cada pendiente dice qué se hace y lleva a donde se resuelve', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final container = await pumpApp(tester, size: const Size(390, 2400));
    await openNotifications(tester);
    // El lector oye el monto en pesos y la acción, en un solo control.
    expect(
      tester.getSemantics(
        find.bySemanticsLabel(
          'Paga tu tarjeta Visa terminada en 4521. Vence en 3 días: '
          '1.320.000 pesos. Pagar',
        ),
      ),
      isSemantics(isButton: true, hasTapAction: true),
    );
    await tapText(tester, 'Parece que Café Origen S.A.S. ya pagó');
    expect(
      container.read(routerProvider).state.uri.toString(),
      Routes.reconcile,
    );
    handle.dispose();
  });

  testWidgets('lo que ofrece cada aviso se encuentra al llegar, con ese '
      'nombre', (tester) async {
    // Qué se busca en la pantalla que abre cada botón.
    const there = {
      'Reconectar': 'Reconectar ',
      'Pagar': 'Pagar tarjeta',
      'Confirmar': 'Pagos por confirmar',
      'Revisar': 'Traslados por revisar',
      'Ver cobro': 'cobrado dos veces',
      'Ver factura': 'Factura F-',
      'Ver fechas': 'Tus fechas',
      'Ver inversión': 'Cuándo vence',
      'Ver pago': 'Pagos a proveedores',
    };
    final handle = tester.ensureSemantics();
    final container = await pumpApp(
      tester,
      size: const Size(390, 2400),
      // Cinco días antes de una fecha de impuestos.
      clock: () => DateTime(2026, 11, 4, 9),
      prefs: {'tax_document': '{"type":"cedula","number":"1032454242"}'},
    );
    List<Notice> pending() => [
      for (final n in container.read(noticesProvider).requireValue)
        if (n.actionable) n,
    ];
    final seen = <String>{};
    Future<void> visit(Notice n) async {
      if (!seen.add(n.actionLabel!)) return;
      final expected = there[n.actionLabel];
      expect(expected, isNotNull, reason: '«${n.actionLabel}» es nuevo');
      final router = container.read(routerProvider);
      unawaited(router.push<void>(n.route));
      await tester.pumpAndSettle();
      expect(
        find.bySemanticsLabel(RegExp(expected!)),
        findsWidgets,
        reason: '${n.title}: ${n.actionLabel}',
      );
      router.pop();
      await tester.pumpAndSettle();
    }

    for (final n in pending()) {
      await visit(n);
    }
    // Si el depósito no era de esa factura, la vencida vuelve a avisar.
    unawaited(
      container
          .read(dismissedReconcileProvider.notifier)
          .add(
            container.read(reconcileSuggestionsProvider).requireValue.single.id,
          ),
    );
    await tester.pumpAndSettle();
    for (final n in pending()) {
      await visit(n);
    }
    expect(seen, there.keys.toSet());
    handle.dispose();
  });

  group('Los que no se van solos se pueden cerrar', () {
    testWidgets('desde Avisos, con Deshacer', (tester) async {
      final handle = tester.ensureSemantics();
      final container = await pumpApp(tester, size: const Size(390, 2400));
      int bell() => container.read(pendingNoticesCountProvider);
      final before = bell();
      await openNotifications(tester);
      expect(find.text('Se acerca el vencimiento de CDT Confiar'), findsOne);
      // El lector sabe de qué aviso es el botón.
      expect(
        tester.getSemantics(find.text('Ya lo sé')),
        isSemantics(
          label: 'Ya lo sé',
          hint: 'Se acerca el vencimiento de CDT Confiar',
          isButton: true,
          hasTapAction: true,
        ),
      );
      await tapText(tester, 'Ya lo sé');
      expect(
        find.text('Se acerca el vencimiento de CDT Confiar'),
        findsNothing,
      );
      expect(find.text('Listo, no te lo recordamos más'), findsOneWidget);
      expect(bell(), before - 1);
      await tapText(tester, 'Deshacer');
      expect(find.text('Se acerca el vencimiento de CDT Confiar'), findsOne);
      expect(bell(), before);
      handle.dispose();
    });

    testWidgets('se recuerda al volver a abrir la app', (tester) async {
      final container = await pumpApp(
        tester,
        prefs: {
          'notices_dismissed': ['maturity:cdt-confiar:2026-10-30'],
        },
      );
      expect(
        container.read(noticesProvider).requireValue.map((n) => n.title),
        isNot(contains('Se acerca el vencimiento de CDT Confiar')),
      );
    });

    testWidgets('un cobro duplicado se aclara en el movimiento y se va de '
        'todas partes', (tester) async {
      final container = await pumpApp(tester, size: const Size(390, 2400));
      final duplicate = container
          .read(noticesProvider)
          .requireValue
          .firstWhere((n) => n.title.startsWith('Posible cobro duplicado'));
      unawaited(container.read(routerProvider).push<void>(duplicate.route));
      await tester.pumpAndSettle();
      expect(find.text('Puede estar cobrado dos veces'), findsOneWidget);
      await tapText(tester, 'Fueron dos compras');
      expect(find.text('Puede estar cobrado dos veces'), findsNothing);
      expect(
        container.read(noticesProvider).requireValue.map((n) => n.id),
        isNot(contains(duplicate.id)),
      );
      await tapText(tester, 'Deshacer');
      expect(find.text('Puede estar cobrado dos veces'), findsOneWidget);
    });
  });

  testWidgets('resolver todo deja la campana en cero', (tester) async {
    final container = await pumpApp(tester, size: const Size(390, 2400));
    int bell() => container.read(pendingNoticesCountProvider);
    expect(bell(), 8);
    unawaited(
      container.read(accountsRepositoryProvider).reconnect('davivienda'),
    );
    unawaited(
      container
          .read(investmentsRepositoryProvider)
          .reconnect('pension-proteccion'),
    );
    final business = container.read(businessLedgerProvider);
    final bill = container
        .read(billsProvider)
        .requireValue
        .firstWhere((b) => b.supplier == 'Papelería El Norte');
    unawaited(business.pay(bill.id, accountId: 'daviplata'));
    unawaited(
      business.confirm(
        container.read(reconcileSuggestionsProvider).requireValue.single,
      ),
    );
    await tester.pumpAndSettle();
    // Con el mínimo de la tarjeta alcanza para que deje de insistir.
    final LocalLedger(:accounts, :transactions) = container.read(
      localLedgerProvider,
    );
    unawaited(accounts.applyDelta('visa', 180000));
    for (final t in container.read(transactionsProvider).requireValue) {
      if (t.needsReview) {
        unawaited(transactions.update(t.copyWith(needsReview: false)));
      }
    }
    await tester.pumpAndSettle();
    expect(bell(), 2);
    await openNotifications(tester);
    expect(
      find.text(
        r'Si pagas $1.140.000 hasta el 27 de octubre, no te cobran intereses.',
      ),
      findsOneWidget,
    );
    await tapText(tester, 'Fueron dos compras');
    await tapText(tester, 'Ya lo sé');
    expect(bell(), 0);
    expect(find.text('Todo en orden'), findsOneWidget);
    await goBack(tester);
    expect(find.byTooltip('Avisos'), findsOneWidget);
    expect(
      find.text('Todo en orden. No tienes nada por resolver.'),
      findsOneWidget,
    );
  });

  testWidgets('sin nada por resolver lo celebra y deja las novedades', (
    tester,
  ) async {
    await pumpApp(
      tester,
      overrides: allFine,
      prefs: only({NoticeKind.bigMovements}),
    );
    await openNotifications(tester);
    expect(find.text('Todo en orden'), findsOneWidget);
    expect(find.textContaining('Por resolver'), findsNothing);
    expect(find.text('Novedades'), findsOneWidget);
  });

  testWidgets('sin ningún aviso no queda una pantalla vacía', (tester) async {
    await pumpApp(tester, overrides: allFine, prefs: only({}));
    await openNotifications(tester);
    expect(find.text('Todo en orden'), findsOneWidget);
    expect(find.text('Novedades'), findsNothing);
  });

  testWidgets('si falla una fuente se puede reintentar', (tester) async {
    var works = false;
    final container = await pumpApp(
      tester,
      overrides: [
        budgetsProvider.overrideWith(
          (ref) => works
              ? Stream.value(const [])
              : Stream.error(Exception('sin respuesta')),
        ),
      ],
    );
    unawaited(container.read(routerProvider).push<void>(Routes.notifications));
    await tester.pumpAndSettle();
    expect(find.text('No pudimos cargar tus avisos'), findsOneWidget);
    // El cielo de la falla llega hasta arriba, sin una franja con título.
    final page = find.ancestor(
      of: find.text('No pudimos cargar tus avisos'),
      matching: find.byType(AppPage),
    );
    expect(tester.widget<AppPage>(page).sky, isTrue);
    works = true;
    await tapText(tester, 'Reintentar');
    expect(find.text('Reconecta Davivienda'), findsOneWidget);
  });

  test('una falla se sabe desde el primer momento, aunque se esté '
      'reintentando sola', () async {
    SharedPreferences.setMockInitialValues({
      'session_user': jsonEncode(testUser.toJson()),
    });
    // Como en la app: `pumpApp` no reintenta.
    final container = ProviderContainer(
      retry: retryPolicy,
      overrides: [
        sharedPreferencesProvider.overrideWithValue(
          await SharedPreferences.getInstance(),
        ),
        clockProvider.overrideWithValue(() => testNow),
        mockLatencyProvider.overrideWithValue(Duration.zero),
        budgetsProvider.overrideWith(
          (ref) => Stream.error(Exception('sin respuesta')),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.listen(noticesProvider, (_, _) {});
    await pumpEventQueue();
    final notices = container.read(noticesProvider);
    expect(notices.hasError, isTrue);
    expect(notices.isLoading, isTrue, reason: 'el botón dice «Cargando…»');
  });

  testWidgets('si falla una actualización, no borra lo que se leía y lo dice', (
    tester,
  ) async {
    var works = true;
    final container = await pumpApp(
      tester,
      overrides: [
        budgetsProvider.overrideWith(
          (ref) => works
              ? Stream.value(const [])
              : Stream.error(Exception('sin respuesta')),
        ),
      ],
    );
    await openNotifications(tester);
    works = false;
    container.invalidate(budgetsProvider);
    await tester.pumpAndSettle();
    expect(find.text('Reconecta Davivienda'), findsOneWidget);
    expect(find.text('No pudimos actualizar tus presupuestos'), findsOneWidget);
  });

  testWidgets('apagar un tipo de aviso lo quita', (tester) async {
    final container = await pumpApp(tester);
    await container
        .read(noticePrefsProvider.notifier)
        .toggle(NoticeKind.budgets, on: false);
    await tester.pump();
    final notices = container.read(noticesProvider).requireValue;
    expect(notices.where((n) => n.kind == NoticeKind.budgets), isEmpty);
    // Los de conexión no se pueden apagar.
    expect(notices.where((n) => n.kind == null), isNotEmpty);
  });

  testWidgets('sin negocio no hay avisos del negocio', (tester) async {
    final container = await pumpApp(
      tester,
      prefs: {
        'session_user': jsonEncode(
          testUser.copyWith(hasBusiness: false).toJson(),
        ),
      },
    );
    final notices = container.read(noticesProvider).requireValue;
    expect(notices.where((n) => n.kind == NoticeKind.invoices), isEmpty);
    expect(notices.where((n) => n.title.contains('Software')), isEmpty);
    expect(notices.where((n) => n.title.contains('Entraron')), isEmpty);
    expect(notices.where((n) => n.title.contains('CDT Confiar')), isEmpty);
  });

  group('Capturas y accesibilidad', () {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('avisos (${mode.name})', (tester) async {
        final handle = tester.ensureSemantics();
        await pumpApp(tester, mode: mode, size: const Size(390, 1900));
        await openNotifications(tester);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/notifications_${mode.name}.png'),
        );
        await expectAccessible(tester);
        handle.dispose();
      });

      testWidgets('todo en orden (${mode.name})', (tester) async {
        final handle = tester.ensureSemantics();
        await pumpApp(
          tester,
          mode: mode,
          overrides: allFine,
          prefs: only({NoticeKind.bigMovements}),
        );
        await openNotifications(tester);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/all_clear_${mode.name}.png'),
        );
        await expectAccessible(tester);
        handle.dispose();
      });
    }
  });
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/quick_actions_service.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/app/shortcuts.dart';
import 'package:inti/core/phone/phone_theme.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/storage/prefs.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/commitments/data/commitments_repository.dart';
import 'package:inti/features/home/domain/money_summary.dart';
import 'package:inti/features/investments/data/investments_repository.dart';
import 'package:inti/features/investments/domain/investment.dart';
import 'package:inti/features/notifications/domain/notice.dart';
import 'package:inti/features/profile/data/push_prefs.dart';
import 'package:inti/features/recurring/domain/recurring.dart';
import 'package:inti/features/reminders/data/local_notifier.dart';
import 'package:inti/features/reminders/domain/reminders.dart';
import 'package:inti/features/taxes/domain/tax_calendar.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:inti/features/widgets/data/widget_bridge.dart';
import 'package:inti/features/widgets/domain/widget_snapshot.dart';

import '../../helpers/pump.dart';

const _tall = Size(390, 1700);

/// Recuerda lo que se le pidió, en vez de hablar con el teléfono.
class FakeBridge implements WidgetBridge {
  final published = <WidgetSnapshot>[];
  int cleared = 0;

  @override
  Future<void> publish(WidgetSnapshot snapshot) async =>
      published.add(snapshot);

  @override
  Future<void> clear() async => cleared++;
}

class FakeNotifier implements LocalNotifier {
  FakeNotifier({this.grant = true});

  /// Si el teléfono los deja. Cambia como cambiaría en sus ajustes.
  bool grant;
  final plans = <List<Reminder>>[];
  int permissionRequests = 0;
  void Function(String route)? onOpen;

  @override
  Future<void> init({required void Function(String route) onOpen}) async {
    this.onOpen = onOpen;
  }

  @override
  Future<bool> requestPermission() async {
    permissionRequests++;
    return grant;
  }

  @override
  Future<bool> allowed() async => grant;

  @override
  Future<void> replaceAll(List<Reminder> reminders) async =>
      plans.add(reminders);

  final shown = <Reminder>[];

  @override
  Future<void> showNow(Reminder reminder) async => shown.add(reminder);
}

/// En las pruebas no hay teléfono que conteste: sin esto, preparar los avisos y
/// los atajos espera para siempre a que guarde la apariencia.
class FakePhoneTheme implements PhoneTheme {
  const FakePhoneTheme();

  @override
  Future<void> remember(ThemeMode mode) async {}
}

final Override phoneAnswers = phoneThemeProvider.overrideWithValue(
  const FakePhoneTheme(),
);

class FakeQuickActions implements QuickActionsService {
  void Function(String id)? onAction;

  @override
  Future<void> init(void Function(String id) onAction) async {
    this.onAction = onAction;
  }
}

void main() {
  final now = DateTime(2026, 10, 24, 14, 45);

  group('Identificadores', () {
    test('son estables y distintos', () {
      expect(stableId('pago:visa:0'), stableId('pago:visa:0'));
      expect(stableId('pago:visa:0'), isNot(stableId('pago:visa:3')));
      expect(stableId('x'), greaterThanOrEqualTo(0));
      expect(stableId('un identificador largo' * 20), lessThan(1 << 31));
    });
  });

  group('Recordatorios', () {
    late List<UpcomingPayment> payments;
    late List<Reminder> all;

    setUpAll(() async {
      final accounts = await MockAccountsRepository(
        now: () => now,
        latency: Duration.zero,
      ).watch().first;
      final commitments = await MockCommitmentsRepository(
        now: () => now,
        latency: Duration.zero,
      ).watch().first;
      final txs = await MockTransactionsRepository(
        now: () => now,
        latency: Duration.zero,
      ).watch().first;
      final invoices = await MockInvoicesRepository(
        now: () => now,
        latency: Duration.zero,
      ).watch().first;
      final investments = await MockInvestmentsRepository(
        now: () => now,
        latency: Duration.zero,
      ).watch().first;
      payments = upcomingPayments(
        accounts: accounts,
        commitments: commitments,
        scope: Scope.all,
        now: now,
      );
      all = buildReminders(
        now: now,
        payments: payments,
        invoices: invoices,
        investments: investments,
        recurring: detectRecurring(txs, now),
        obligations: buildTaxCalendar(
          document: const TaxDocument(
            type: TaxDocumentType.cedula,
            number: '1032454242',
          ),
          now: now,
          hasBusiness: true,
        ),
        enabled: NoticeKind.values.toSet(),
        hasBusiness: true,
      );
    });

    test('solo hay recordatorios en el futuro, en orden', () {
      expect(all, isNotEmpty);
      expect(all.length, lessThanOrEqualTo(maxReminders));
      for (final r in all) {
        expect(r.when.isAfter(now), isTrue);
      }
      for (var i = 1; i < all.length; i++) {
        expect(all[i].when.isBefore(all[i - 1].when), isFalse);
      }
      // Sin repetidos: cada uno tiene su propio identificador.
      expect({for (final r in all) r.id}, hasLength(all.length));
    });

    test('la tarjeta Visa avisa el día del pago, con su mínimo', () {
      final visa = all.firstWhere((r) => r.route == '/cuenta/visa');
      expect(visa.title, 'Paga tu tarjeta Visa ••\u00A04521');
      expect(visa.subtitle, 'Vence hoy');
      expect(visa.body, r'$1.320.000, mínimo $180.000');
      expect(visa.when, DateTime(2026, 10, 27, dueDayHour));
      expect(visa.kind, NoticeKind.payments);
    });

    test('un pago lejano avisa 3 días antes y el mismo día', () {
      final nu = all.where((r) => r.route == '/cuenta/nu').toList();
      expect(nu.map((r) => r.subtitle), ['Vence en 3 días', 'Vence hoy']);
      expect(nu.first.when, DateTime(2026, 11, 17, reminderHour));
      expect(nu.last.when, DateTime(2026, 11, 20, dueDayHour));
    });

    test('cada pago lleva a donde se resuelve', () {
      String routeFor(UpcomingPayment p) => buildReminders(
        now: now,
        payments: [p],
        invoices: const [],
        investments: const [],
        recurring: const [],
        obligations: const [],
        enabled: NoticeKind.values.toSet(),
        hasBusiness: true,
      ).first.route;
      UpcomingPayment payment(
        String id,
        PaymentKind kind, {
        String? accountId,
      }) => UpcomingPayment(
        id: id,
        title: 'Un pago',
        amount: 100000,
        due: now.add(const Duration(days: 10)),
        ownership: Ownership.business,
        kind: kind,
        accountId: accountId,
      );
      // A un proveedor se le paga desde su lista, igual que en la campana.
      expect(
        routeFor(payment('bill:papeleria', PaymentKind.bill)),
        '/cuentas-por-pagar',
      );
      expect(routeFor(payment('iva', PaymentKind.tax)), '/iva');
      expect(
        routeFor(payment('card-visa', PaymentKind.card, accountId: 'visa')),
        '/cuenta/visa',
      );
      // Un pago fijo solo está anotado: se ve con los demás.
      expect(
        routeFor(payment('arriendo', PaymentKind.bill)),
        '/planes?seccion=pagos',
      );
    });

    test('con el mínimo cubierto recuerda los intereses, no "mínimo 0"', () {
      final covered = buildReminders(
        now: now,
        payments: [
          UpcomingPayment(
            id: 'card-visa',
            title: 'Tarjeta Visa ••\u00A04521',
            amount: 1140000,
            due: DateTime(2026, 11, 2),
            ownership: Ownership.personal,
            kind: PaymentKind.card,
            accountId: 'visa',
            minimum: 0,
          ),
        ],
        invoices: const [],
        investments: const [],
        recurring: const [],
        obligations: const [],
        enabled: NoticeKind.values.toSet(),
        hasBusiness: true,
      ).first;
      expect(
        covered.title,
        'Evita los intereses de tu tarjeta Visa ••\u00A04521',
      );
      expect(
        covered.body,
        r'Ya cubriste el mínimo. Faltan $1.140.000 del pago total.',
      );
    });

    test('ningún recordatorio lleva punto medio ni dos puntos seguidos', () {
      for (final r in all) {
        final text = '${r.title} ${r.subtitle} ${r.body}';
        expect(text, isNot(contains('·')));
        expect(text, isNot(contains('..')));
      }
    });

    test('lo que se dio por visto en los avisos no suena en el teléfono', () {
      final cdt = Investment(
        id: 'cdt',
        name: 'CDT Confiar',
        kind: InvestmentKind.cdt,
        ownership: Ownership.personal,
        invested: 1000000,
        value: 1000000,
        openedOn: DateTime(2026, 5, 20),
        status: ConnectionStatus.manual,
        lastSync: now,
        maturity: DateTime(2026, 11, 20),
      );
      final pila = Obligation(
        kind: ObligationKind.pila,
        title: 'Seguridad social (PILA)',
        detail: 'Aportes de octubre',
        due: DateTime(2026, 11, 9),
      );
      List<Reminder> plan(Set<String> dismissed) => buildReminders(
        now: now,
        payments: const [],
        invoices: const [],
        investments: [cdt],
        recurring: const [],
        obligations: [pila],
        enabled: NoticeKind.values.toSet(),
        hasBusiness: true,
        dismissed: dismissed,
      );
      expect(plan(const {}), hasLength(2));
      expect(plan({maturityNoticeId(cdt), taxNoticeId(pila)}), isEmpty);
    });

    test('apagar un tipo de aviso quita sus recordatorios', () {
      final without = buildReminders(
        now: now,
        payments: payments,
        invoices: const [],
        investments: const [],
        recurring: const [],
        obligations: const [],
        enabled: NoticeKind.values.toSet()..remove(NoticeKind.payments),
        hasBusiness: true,
      );
      expect(without, isEmpty);
    });

    test('sin negocio no hay recordatorios del negocio', () {
      final personal = buildReminders(
        now: now,
        payments: payments,
        invoices: const [],
        investments: const [],
        recurring: const [],
        obligations: const [],
        enabled: NoticeKind.values.toSet(),
        hasBusiness: false,
      );
      expect(personal.any((r) => r.title.contains('Claro')), isFalse);
      expect(personal.any((r) => r.title.contains('IVA')), isFalse);
      expect(personal.any((r) => r.route == '/cuenta/visa'), isTrue);
    });

    test('ni de sus cobros que se repiten ni de sus inversiones', () {
      final charge = Transaction(
        id: 'a',
        title: 'Adobe Creative',
        amount: 142000,
        kind: TransactionKind.expense,
        accountId: 'daviplata',
        categoryId: Categories.software.id,
        ownership: Ownership.business,
        date: now.subtract(const Duration(days: 20)),
      );
      final cdt = Investment(
        id: 'cdt',
        name: 'CDT del negocio',
        kind: InvestmentKind.cdt,
        ownership: Ownership.business,
        invested: 1000000,
        value: 1000000,
        openedOn: now.subtract(const Duration(days: 30)),
        status: ConnectionStatus.manual,
        lastSync: now,
        maturity: now.add(const Duration(days: 60)),
      );
      List<Reminder> when({required bool hasBusiness}) => buildReminders(
        now: now,
        payments: const [],
        invoices: const [],
        investments: [cdt],
        recurring: [
          RecurringCharge(
            key: 'adobe creative',
            title: charge.title,
            categoryId: charge.categoryId,
            ownership: charge.ownership,
            accountId: charge.accountId,
            amount: charge.amount,
            lastDate: charge.date,
            nextDate: now.add(const Duration(days: 10)),
            history: [charge],
          ),
        ],
        obligations: const [],
        enabled: NoticeKind.values.toSet(),
        hasBusiness: hasBusiness,
      );
      expect(when(hasBusiness: true), hasLength(2));
      expect(when(hasBusiness: false), isEmpty);
    });

    test('lo que guarda cada notificación se puede leer', () {
      final r = all.first;
      final data = decodePayload(r.payload)!;
      expect(data['route'], r.route);
      expect(data['title'], r.title);
      expect(decodePayload('no es json'), isNull);
      expect(decodePayload(null), isNull);
      expect(decodePayload('[1,2]'), isNull);
    });
  });

  group('No molestar', () {
    Reminder at(int h) => Reminder(
      id: h,
      when: DateTime(2026, 10, 28, h),
      title: 't',
      subtitle: 's',
      body: 'b',
      route: Routes.home,
      kind: NoticeKind.payments,
    );

    test('lo de la noche pasa a la mañana siguiente', () {
      final r = applyQuietHours([at(23)], QuietHours.night).single;
      expect(r.when, DateTime(2026, 10, 29, 7));
    });

    test('lo de la madrugada espera a que termine el silencio', () {
      final r = applyQuietHours([at(5)], QuietHours.night).single;
      expect(r.when, DateTime(2026, 10, 28, 7));
    });

    test('lo del día no se toca', () {
      final r = applyQuietHours([at(9), at(8)], QuietHours.night);
      expect(r.map((x) => x.when.hour), [9, 8]);
      expect(applyQuietHours([at(23)], QuietHours.off).single.when.hour, 23);
    });
  });

  group('Atajos', () {
    test('los del ícono dicen lo mismo que la app', () {
      expect(AppShortcuts.quickActions.map((q) => q.title), [
        'Registrar gasto',
        'Mover plata',
        'Escanear factura',
        'Ver lo disponible para gastar',
      ]);
    });

    test('cada atajo lleva a una pantalla real', () {
      for (final q in AppShortcuts.quickActions) {
        expect(AppShortcuts.routeFor(q.id), isNotNull, reason: q.id);
      }
      expect(AppShortcuts.routeFor(AppShortcuts.addExpense), Routes.addExpense);
      expect(AppShortcuts.routeFor('no-existe'), isNull);
      expect(
        AppShortcuts.linkFor(AppShortcuts.moveMoney),
        'inti:///atajo/mover-plata',
      );
    });

    testWidgets('el enlace del atajo abre la pantalla', (tester) async {
      final container = await pumpApp(tester, size: _tall);
      unawaited(
        container
            .read(routerProvider)
            .push<void>('/atajo/${AppShortcuts.addExpense}'),
      );
      await tester.pumpAndSettle();
      expect(find.text('¿Cuánto gastaste?'), findsOneWidget);
    });

    testWidgets('lo que dejó Siri se abre al arrancar y se borra', (
      tester,
    ) async {
      final container = await pumpApp(
        tester,
        size: _tall,
        prefs: {pendingShortcutKey: AppShortcuts.moveMoney},
        overrides: [phoneAnswers],
      );
      await tester.pumpAndSettle();
      expect(find.text('Mover plata'), findsWidgets);
      // La nota se borra: no vuelve a abrirse la próxima vez.
      expect(
        container.read(sharedPreferencesProvider).getString(pendingShortcutKey),
        isNull,
      );
    });

    testWidgets('un atajo del ícono abre su pantalla', (tester) async {
      final quick = FakeQuickActions();
      await pumpApp(
        tester,
        size: _tall,
        overrides: [
          phoneAnswers,
          quickActionsProvider.overrideWithValue(quick),
        ],
      );
      expect(quick.onAction, isNotNull);
      quick.onAction!(AppShortcuts.scanReceipt);
      await tester.pumpAndSettle();
      expect(find.textContaining('factura'), findsWidgets);
    });

    testWidgets('tocar una notificación abre su pantalla', (tester) async {
      final notifier = FakeNotifier();
      await pumpApp(
        tester,
        size: _tall,
        overrides: [
          phoneAnswers,
          localNotifierProvider.overrideWithValue(notifier),
        ],
      );
      expect(notifier.onOpen, isNotNull);
      notifier.onOpen!(Routes.notifications);
      await tester.pumpAndSettle();
      expect(find.text('Avisos'), findsWidgets);
    });
  });

  group('Lo que ven los widgets', () {
    testWidgets('la foto resume el Inicio', (tester) async {
      final bridge = FakeBridge();
      final container = await pumpApp(
        tester,
        size: _tall,
        overrides: [widgetBridgeProvider.overrideWithValue(bridge)],
      );
      final s = container.read(widgetSnapshotProvider)!;
      expect(s.scopeLabel, 'Todo');
      expect(s.firstName, 'Camilo');
      expect(s.amountsHidden, isFalse);
      expect(s.available, 3208672);
      expect(s.payments, hasLength(widgetPaymentCount));
      expect(s.payments.first.title, startsWith('Papelería El Norte'));
      // Se publicó en cuanto hubo datos.
      expect(bridge.published, isNotEmpty);
      expect(bridge.published.last.available, 3208672);
    });

    testWidgets('si la persona oculta los montos, no salen', (tester) async {
      final container = await pumpApp(
        tester,
        size: _tall,
        prefs: {'widget_amounts': false},
      );
      final s = container.read(widgetSnapshotProvider)!;
      expect(s.amountsHidden, isTrue);
      expect(s.available, isNull);
      expect(s.perDay, isNull);
      expect(s.netWorth, isNull);
      expect(s.payments.every((p) => p.amount == null), isTrue);
      // Los títulos y los días sí: ayudan sin revelar cifras.
      expect(s.payments.first.title, isNotEmpty);
    });

    testWidgets('con la sesión bloqueada no hay nada que mostrar', (
      tester,
    ) async {
      final container = await pumpApp(tester, size: _tall, lockOnStart: true);
      expect(container.read(widgetSnapshotProvider), isNull);
    });
  });

  group('Avisos del teléfono (programación)', () {
    testWidgets('activados, se programa lo que viene', (tester) async {
      final notifier = FakeNotifier();
      await pumpApp(
        tester,
        size: _tall,
        prefs: {'push_enabled': true},
        overrides: [localNotifierProvider.overrideWithValue(notifier)],
      );
      expect(notifier.plans, isNotEmpty);
      expect(notifier.plans.last, isNotEmpty);
    });

    testWidgets('apagados, no queda nada programado', (tester) async {
      final notifier = FakeNotifier();
      await pumpApp(
        tester,
        size: _tall,
        overrides: [localNotifierProvider.overrideWithValue(notifier)],
      );
      expect(notifier.plans.last, isEmpty);
    });

    testWidgets('sin permiso del teléfono no se programa; al darlo, sí', (
      tester,
    ) async {
      final notifier = FakeNotifier(grant: false);
      await pumpApp(
        tester,
        size: _tall,
        prefs: {'push_enabled': true},
        overrides: [localNotifierProvider.overrideWithValue(notifier)],
      );
      expect(notifier.plans.last, isEmpty);
      // Lo permite en los ajustes y vuelve: no puede quedar sin recordatorios
      // porque "el plan no cambió".
      notifier.grant = true;
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(notifier.plans.last, isNotEmpty);
    });

    testWidgets('el aviso de prueba no habla de un pago', (tester) async {
      final notifier = FakeNotifier();
      final container = await pumpApp(
        tester,
        size: _tall,
        prefs: {'push_enabled': true},
        overrides: [localNotifierProvider.overrideWithValue(notifier)],
      );
      unawaited(
        container.read(routerProvider).push<void>(Routes.notificationSettings),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Enviar un aviso de prueba'));
      await tester.pumpAndSettle();
      final sent = notifier.shown.single;
      expect(sent.title, 'Aviso de prueba');
      expect(
        '${sent.title} ${sent.subtitle} ${sent.body}',
        isNot(contains(r'$')),
      );
      expect(sent.route, Routes.notifications);
    });

    testWidgets('con permiso concedido queda activo', (tester) async {
      final notifier = FakeNotifier();
      final container = await pumpApp(
        tester,
        size: _tall,
        overrides: [localNotifierProvider.overrideWithValue(notifier)],
      );
      unawaited(
        container.read(routerProvider).push<void>(Routes.notificationSettings),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Switch).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Permitir avisos'));
      await tester.pumpAndSettle();
      expect(container.read(pushPrefsProvider).enabled, isTrue);
    });
  });

  group('Montos en los widgets (ajuste)', () {
    testWidgets(
      'el interruptor del Perfil lo cambia y lo recuerda',
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
      (tester) async {
        final container = await pumpApp(tester, size: _tall);
        unawaited(container.read(routerProvider).push<void>(Routes.profile));
        await tester.pumpAndSettle();
        await scrollIntoView(
          tester,
          find.text('Mostrar montos en los widgets'),
        );
        expect(container.read(widgetAmountsProvider), isTrue);
        await tester.tap(find.text('Mostrar montos en los widgets'));
        await tester.pumpAndSettle();
        expect(container.read(widgetAmountsProvider), isFalse);
      },
    );
  });
}

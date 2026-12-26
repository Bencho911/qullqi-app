import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderContainer;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/security/biometrics_pref.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/storage/prefs.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/commitments/data/open_commitments.dart';
import 'package:inti/features/notifications/data/notices.dart';
import 'package:inti/features/profile/data/notification_prefs.dart';
import 'package:inti/features/profile/data/push_prefs.dart';
import 'package:inti/features/recurring/data/recurring_provider.dart';
import 'package:inti/features/rules/data/rules_provider.dart';
import 'package:inti/features/sharing/data/sharing_repositories.dart';
import 'package:inti/features/sharing/domain/sharing.dart';
import 'package:inti/features/taxes/data/tax_document_provider.dart';
import 'package:inti/features/taxes/domain/tax_calendar.dart';
import 'package:inti/features/transactions/data/ledger.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:inti/features/widgets/data/widget_bridge.dart';
import 'package:inti/features/widgets/domain/widget_snapshot.dart';

import '../../helpers/actions.dart';
import '../../helpers/pump.dart';

/// Lo último que se dejó escrito para los widgets.
class FakeWidgets implements WidgetBridge {
  String? shown;

  @override
  Future<void> publish(WidgetSnapshot snapshot) async =>
      shown = snapshot.encode();

  @override
  Future<void> clear() async => shown = null;
}

/// Un banco lento, y que a veces no contesta.
class SlowMovements extends MockTransactionsRepository {
  SlowMovements({required this.fails})
    : super(now: () => testNow, latency: const Duration(milliseconds: 700));

  final bool fails;

  @override
  Stream<List<Transaction>> watch() => fails
      ? Stream.fromFuture(
          Future.delayed(latency, () => throw Exception('sin respuesta')),
        )
      : super.watch();
}

const tall = Size(390, 2400);
const secret = 'Bar secreto';

/// Espera también a lo que tarda en responder el banco lento.
Future<void> settle(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.pump(const Duration(seconds: 2));
  await tester.pumpAndSettle();
}

Future<void> typePin(WidgetTester tester, String pin) async {
  for (final d in pin.split('')) {
    await tester.tap(
      find.descendant(of: find.byType(NumberPad), matching: find.text(d)).last,
    );
    await tester.pump();
  }
  await tester.pump(const Duration(milliseconds: 200));
}

/// La primera persona usa Inti: deja algo suyo en cada parte.
Future<void> liveIn(WidgetTester tester, ProviderContainer c) async {
  await tester.runAsync(() async {
    await c
        .read(taxDocumentProvider.notifier)
        .save(
          const TaxDocument(type: TaxDocumentType.cedula, number: '1020304821'),
        );
    await c
        .read(categoryRulesProvider.notifier)
        .add(keyword: secret, categoryId: 'salidas');
    await c.read(dismissedNoticesProvider.notifier).add('big:t2');
    await c.read(dismissedChargesProvider.notifier).add('netflix');
    await c.read(settledPaymentsProvider.notifier).add('arriendo@2026-11-1');
    await c.read(biometricsEnabledProvider.notifier).set(enabled: true);
    await c.read(pushPrefsProvider.notifier).setEnabled(enabled: true);
    await c
        .read(noticePrefsProvider.notifier)
        .toggle(NoticeKind.bigMovements, on: false);
    await c
        .read(debtsRepositoryProvider)
        .add(
          person: secret,
          amount: 50000,
          direction: DebtDirection.iOwe,
          concept: 'Una ronda',
        );
  });
  unawaited(
    c
        .read(ledgerProvider)
        .record(
          kind: TransactionKind.expense,
          amount: 777000,
          accountId: 'nequi',
          categoryId: 'salidas',
          ownership: Ownership.personal,
          title: secret,
        ),
  );
  await settle(tester);
}

bool sees(ProviderContainer c) =>
    (c.read(transactionsProvider).value ?? const []).any(
      (t) => t.title == secret,
    );

Future<void> signOut(WidgetTester tester, ProviderContainer c) async {
  c.read(routerProvider).go(Routes.home);
  await tester.pumpAndSettle();
  unawaited(c.read(routerProvider).push<void>(Routes.profile));
  await tester.pumpAndSettle();
  await tapText(tester, 'Cerrar sesión');
  await tester.tap(find.widgetWithText(FilledButton, 'Cerrar sesión'));
  await tester.pumpAndSettle();
}

/// Entra con [email] y crea su PIN. Se queda justo al terminar de escribirlo.
Future<void> signIn(WidgetTester tester, String email) async {
  await tapText(tester, 'Ya tengo cuenta');
  await writeIn(tester, 'Correo', email);
  await writeIn(tester, 'Contraseña', 'Clave2026!');
  await tapText(tester, 'Entrar');
  await typePin(tester, '482915');
  await tester.pumpAndSettle();
  await typePin(tester, '482915');
  await tester.pumpAndSettle();
  await tester.tap(find.text('Ahora no'));
}

void main() {
  late FakeWidgets widgets;

  Future<ProviderContainer> start(
    WidgetTester tester, {
    List<Override> overrides = const [],
  }) async {
    widgets = FakeWidgets();
    final c = await pumpApp(
      tester,
      size: tall,
      prefs: {'haptics': false},
      overrides: [
        widgetBridgeProvider.overrideWithValue(widgets),
        ...overrides,
      ],
    );
    await liveIn(tester, c);
    return c;
  }

  testWidgets('quien entra después no encuentra nada de la persona anterior', (
    tester,
  ) async {
    final c = await start(tester);
    expect(sees(c), isTrue);
    await signOut(tester, c);
    expect(widgets.shown, isNull);
    await signIn(tester, 'otra@persona.co');
    await tester.pumpAndSettle();

    expect(find.text('Disponible para gastar'), findsOneWidget);
    expect(c.read(currentUserProvider).email, 'otra@persona.co');
    expect(sees(c), isFalse);
    expect(c.read(taxDocumentProvider), isNull);
    expect(c.read(categoryRulesProvider), isEmpty);
    expect(c.read(dismissedNoticesProvider), isEmpty);
    expect(c.read(dismissedChargesProvider), isEmpty);
    expect(c.read(settledPaymentsProvider), isEmpty);
    expect(c.read(biometricsEnabledProvider), isFalse);
    expect(c.read(pushPrefsProvider).enabled, isFalse);
    expect(c.read(noticePrefsProvider), contains(NoticeKind.bigMovements));
    final debts = c.listen(personDebtsProvider, (_, _) {});
    await settle(tester);
    expect(
      debts.read().requireValue.map((d) => d.person),
      isNot(contains(secret)),
    );
    // Ni guardado en el teléfono: solo queda lo que es del teléfono, y quién
    // entró.
    final prefs = c.read(sharedPreferencesProvider);
    expect(prefs.getKeys(), {
      'theme_mode',
      'haptics',
      'session_user',
      'last_person',
      'biometrics_enabled',
    });
    expect(prefs.getBool('haptics'), isFalse);
    // El widget muestra lo de quien entró.
    expect(widgets.shown, isNotNull);
    expect(widgets.shown, isNot(contains(secret)));
  });

  testWidgets('si vuelve la misma persona, encuentra lo suyo', (tester) async {
    final c = await start(tester);
    await signOut(tester, c);
    // Su correo no queda escrito en el teléfono del que salió.
    final prefs = c.read(sharedPreferencesProvider);
    for (final key in prefs.getKeys()) {
      expect('${prefs.get(key)}', isNot(contains(testUser.email)), reason: key);
    }
    await signIn(tester, testUser.email.toUpperCase());
    await tester.pumpAndSettle();
    expect(sees(c), isTrue);
    expect(c.read(taxDocumentProvider)?.number, '1020304821');
    expect(c.read(categoryRulesProvider).single.keyword, secret);
    expect(c.read(pushPrefsProvider).enabled, isTrue);
  });

  testWidgets('ni por un instante se ve lo de la otra persona', (tester) async {
    final c = await start(
      tester,
      overrides: [
        transactionsRepositoryProvider.overrideWith(
          (_) => SlowMovements(fails: false),
        ),
      ],
    );
    expect(sees(c), isTrue);
    await signOut(tester, c);
    await signIn(tester, 'otra@persona.co');
    // Cada momento, desde que toca hasta que la app queda quieta.
    var opened = false;
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (c.read(sessionProvider).status != SessionStatus.unlocked) continue;
      opened = true;
      expect(sees(c), isFalse, reason: 'a los ${i * 50} ms');
      expect(find.textContaining('777.000'), findsNothing);
    }
    expect(opened, isTrue);
  });

  testWidgets('si no se pudo traer lo suyo, no entra viendo lo ajeno', (
    tester,
  ) async {
    var fails = false;
    final c = await start(
      tester,
      overrides: [
        transactionsRepositoryProvider.overrideWith(
          (_) => SlowMovements(fails: fails),
        ),
      ],
    );
    await signOut(tester, c);
    fails = true;
    await signIn(tester, 'otra@persona.co');
    await settle(tester);
    expect(c.read(sessionProvider).status, SessionStatus.signedOut);
    expect(find.textContaining('No pudimos traer tus datos'), findsOneWidget);
    // Con internet otra vez, basta escribir el PIN. No vuelve a preguntar.
    fails = false;
    await typePin(tester, '482915');
    await settle(tester);
    expect(find.text('Disponible para gastar'), findsOneWidget);
    expect(sees(c), isFalse);
  });

  testWidgets(
    'al eliminar la cuenta se va todo, aunque entre el mismo correo',
    (tester) async {
      final c = await start(tester);
      unawaited(c.read(routerProvider).push<void>(Routes.myData));
      await tester.pumpAndSettle();
      await tapText(tester, 'Eliminar mi cuenta de Inti');
      await tester.tap(
        find.widgetWithText(FilledButton, 'Eliminar mi cuenta de Inti'),
      );
      await tester.pumpAndSettle();
      await typePin(tester, '123456');
      await tester.pumpAndSettle();
      expect(find.text('Eliminamos tu cuenta de Inti'), findsOneWidget);
      expect(c.read(sharedPreferencesProvider).getKeys(), {
        'theme_mode',
        'haptics',
      });
      await signIn(tester, testUser.email);
      await tester.pumpAndSettle();
      expect(c.read(sessionProvider).status, SessionStatus.unlocked);
      expect(sees(c), isFalse);
      expect(c.read(categoryRulesProvider), isEmpty);
    },
  );
}

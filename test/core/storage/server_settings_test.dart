import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/api/server_copy.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/storage/prefs.dart';
import 'package:inti/features/business/data/business_back_office.dart';
import 'package:inti/features/commitments/data/open_commitments.dart';
import 'package:inti/features/notifications/data/dismissed_notices.dart';
import 'package:inti/features/profile/data/notification_prefs.dart';
import 'package:inti/features/recurring/data/recurring_provider.dart';
import 'package:inti/features/taxes/data/tax_document_provider.dart';
import 'package:inti/features/taxes/domain/tax_calendar.dart';

import '../../helpers/fake_phone.dart';
import '../../helpers/fake_server.dart';
import '../../helpers/pump.dart' show scrollIntoView, testNow;

/// Los ajustes y las respuestas que siguen a la persona de un teléfono a otro.
void main() {
  late FakeServer server;
  late FakePerson ana;
  late FakePhone phone;

  void check(String what, Future<void> Function(WidgetTester t) body) =>
      testWidgets(what, (t) async {
        server = FakeServer();
        ana = server.person(hasBusiness: true);
        phone = FakePhone(server);
        await phone.signIn(ana);
        await body(t);
        await phone.stop();
      });

  /// La app de Ana, sin pantallas, ya con lo que hay en el servidor.
  Future<ProviderContainer> run(WidgetTester t, [FakePhone? which]) async {
    final app = await (which ?? phone).run();
    app.read(sessionProvider);
    await t.pump();
    return app;
  }

  /// Otro teléfono de Ana, donde entra por primera vez.
  Future<ProviderContainer> otherPhone(WidgetTester t) async {
    final other = FakePhone(server);
    await other.signIn(ana);
    final app = await run(t, other);
    addTearDown(other.stop);
    return app;
  }

  Future<void> refresh(WidgetTester t, ProviderContainer app) async {
    app.read(serverCopyProvider)!.refresh().ignore();
    await t.pump(const Duration(seconds: 3));
  }

  group('Los avisos que apaga', () {
    List<Object?> off() => ana.only('settings')['noticesOff']! as List;

    check('quedan en su cuenta y siguen apagados en otro teléfono', (t) async {
      final app = await run(t);
      await app
          .read(noticePrefsProvider.notifier)
          .toggle(NoticeKind.budgets, on: false);
      expect(off(), ['budgets']);
      expect(
        app.read(noticePrefsProvider),
        isNot(contains(NoticeKind.budgets)),
      );
      expect(
        app.read(sharedPreferencesProvider).getKeys(),
        isNot(contains('notices_off')),
      );
      final other = await otherPhone(t);
      expect(
        other.read(noticePrefsProvider),
        isNot(contains(NoticeKind.budgets)),
      );
      // Y lo que cambie allá llega aquí.
      await other
          .read(noticePrefsProvider.notifier)
          .toggle(NoticeKind.budgets, on: true);
      await refresh(t, app);
      expect(
        app.read(noticePrefsProvider),
        hasLength(NoticeKind.values.length),
      );
    });

    check('dos seguidos quedan los dos, sin devolverse mientras tanto', (
      t,
    ) async {
      final app = await run(t);
      final seen = <int>[];
      app.listen(noticePrefsProvider, (_, on) => seen.add(on.length));
      server.delay = const Duration(seconds: 1);
      final notifier = app.read(noticePrefsProvider.notifier);
      unawaited(notifier.toggle(NoticeKind.budgets, on: false));
      unawaited(notifier.toggle(NoticeKind.payments, on: false));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      await t.pump(const Duration(seconds: 1));
      expect(off(), unorderedEquals(['budgets', 'payments']));
      final all = NoticeKind.values.length;
      expect(seen.toSet(), {all - 1, all - 2});
      expect(seen.last, all - 2);
    });

    check('si no se pudo guardar, vuelve a como estaba y falla', (t) async {
      final app = await run(t);
      server.offline = true;
      final asked = expectLater(
        app
            .read(noticePrefsProvider.notifier)
            .toggle(NoticeKind.budgets, on: false),
        throwsA(isA<ApiException>()),
      );
      await t.pump(const Duration(seconds: 3));
      await asked;
      expect(app.read(noticePrefsProvider), contains(NoticeKind.budgets));
      expect(off(), isEmpty);
    });

    check('los de una versión más nueva de Inti se respetan', (t) async {
      ana.put('settings', {
        ...ana.only('settings'),
        'noticesOff': ['algo-nuevo', 'budgets'],
      });
      final app = await run(t);
      await app
          .read(noticePrefsProvider.notifier)
          .toggle(NoticeKind.budgets, on: true);
      expect(off(), ['algo-nuevo']);
    });

    testWidgets('en la pantalla, si falla el interruptor vuelve y lo dice', (
      t,
    ) async {
      server = FakeServer();
      ana = server.person();
      phone = FakePhone(server);
      await phone.signIn(ana);
      final app = await phone.open(t);
      unawaited(
        app.read(routerProvider).push<void>(Routes.notificationSettings),
      );
      await t.pumpAndSettle();
      final title = find.text(NoticeKind.budgets.title);
      await scrollIntoView(t, title);
      server.offline = true;
      await t.tap(title);
      await t.pump(const Duration(seconds: 1));
      await t.pump(const Duration(seconds: 2));
      expect(
        find.text('No pudimos cambiar ese aviso. Sigue como estaba.'),
        findsOneWidget,
      );
      expect(app.read(noticePrefsProvider), contains(NoticeKind.budgets));
      await phone.close(t);
    });
  });

  group('Lo que ya respondió', () {
    check('va a su cuenta, cada pregunta con su nombre', (t) async {
      final app = await run(t);
      await app.read(dismissedNoticesProvider.notifier).add('big:t2');
      await app.read(dismissedChargesProvider.notifier).add('netflix|personal');
      await app.read(dismissedReconcileProvider.notifier).add('f-1:m-1');
      expect(
        ana.list('answers').map((a) => a['id']),
        unorderedEquals([
          'notice:big:t2',
          'recurring:netflix|personal',
          'deposit:f-1:m-1',
        ]),
      );
      expect(app.read(dismissedNoticesProvider), {'big:t2'});
      expect(app.read(dismissedChargesProvider), {'netflix|personal'});
      expect(app.read(dismissedReconcileProvider), {'f-1:m-1'});
      // En un teléfono nuevo no se le vuelve a preguntar.
      final other = await otherPhone(t);
      expect(other.read(dismissedNoticesProvider), {'big:t2'});
      expect(other.read(dismissedReconcileProvider), {'f-1:m-1'});
    });

    check('deshacer la quita en todas partes', (t) async {
      final app = await run(t);
      final dismissed = app.read(dismissedNoticesProvider.notifier);
      await dismissed.addAll(['a', 'b']);
      await dismissed.remove('a');
      expect(app.read(dismissedNoticesProvider), {'b'});
      expect(ana.list('answers').map((a) => a['key']), ['b']);
    });

    check('no se da por respondida hasta que el servidor la guarde', (t) async {
      final app = await run(t);
      final dismissed = app.read(dismissedNoticesProvider.notifier);
      server.offline = true;
      final asked = expectLater(
        dismissed.add('big:t2'),
        throwsA(isA<ApiException>()),
      );
      expect(app.read(dismissedNoticesProvider), isEmpty);
      await t.pump(const Duration(seconds: 3));
      await asked;
      expect(app.read(dismissedNoticesProvider), isEmpty);
      server.offline = false;
      await dismissed.add('big:t2');
      expect(app.read(dismissedNoticesProvider), {'big:t2'});
    });

    check('sin internet, las de antes siguen ahí', (t) async {
      var app = await run(t);
      await app.read(dismissedNoticesProvider.notifier).add('big:t2');
      await phone.stop();
      server.offline = true;
      app = await run(t);
      expect(app.read(dismissedNoticesProvider), {'big:t2'});
      await t.pump(const Duration(seconds: 3));
    });

    check('lo que todavía no va al servidor se queda en el teléfono', (
      t,
    ) async {
      final app = await run(t);
      server.calls.clear();
      await app
          .read(settledPaymentsProvider.notifier)
          .add('arriendo@2026-11-1');
      expect(server.calls, isEmpty);
      expect(app.read(settledPaymentsProvider), {'arriendo@2026-11-1'});
    });
  });

  group('El documento de impuestos', () {
    const cedula = TaxDocument(
      type: TaxDocumentType.cedula,
      number: '1020304821',
    );

    check('a la cuenta solo suben el tipo y dos números', (t) async {
      final app = await run(t);
      await app.read(taxDocumentProvider.notifier).save(cedula);
      expect(ana.only('settings')['taxDocument'], {
        'type': 'cedula',
        'last2': '21',
      });
      for (final call in server.calls) {
        expect('${call.body}', isNot(contains('1020304821')));
      }
      expect(app.read(taxDocumentProvider)!.number, '1020304821');
      expect('${phone.copy.saved}', isNot(contains('1020304821')));
    });

    check('en otro teléfono las fechas son las mismas', (t) async {
      final app = await run(t);
      await app.read(taxDocumentProvider.notifier).save(cedula);
      final other = (await otherPhone(t)).read(taxDocumentProvider)!;
      expect(other.isValid, isFalse);
      expect(other.masked, 'Cédula •••• 21');
      expect(other.spoken, 'Cédula terminada en 21');
      List<String> dates(TaxDocument d) => [
        for (final o in buildTaxCalendar(
          document: d,
          now: testNow,
          hasBusiness: true,
        ))
          o.id,
      ];
      expect(dates(other), dates(cedula));
    });

    check('si lo cambia allá, aquí deja de valer el de antes', (t) async {
      final app = await run(t);
      await app.read(taxDocumentProvider.notifier).save(cedula);
      final other = await otherPhone(t);
      await other
          .read(taxDocumentProvider.notifier)
          .save(
            const TaxDocument(type: TaxDocumentType.nit, number: '900123455'),
          );
      await refresh(t, app);
      expect(app.read(taxDocumentProvider)!.masked, 'NIT •••• 55');
      await other.read(taxDocumentProvider.notifier).clear();
      await refresh(t, app);
      expect(app.read(taxDocumentProvider), isNull);
    });

    check('si no se pudo guardar, no queda a medias', (t) async {
      final app = await run(t);
      server.offline = true;
      final asked = expectLater(
        app.read(taxDocumentProvider.notifier).save(cedula),
        throwsA(isA<ApiException>()),
      );
      await t.pump(const Duration(seconds: 3));
      await asked;
      expect(app.read(taxDocumentProvider), isNull);
      expect(
        app.read(sharedPreferencesProvider).getKeys(),
        isNot(contains('tax_document')),
      );
    });

    check('de un número raro se saben los dos últimos', (t) async {
      expect(
        const TaxDocument(type: TaxDocumentType.cedula, number: '7').lastTwo,
        '07',
      );
      expect(
        const TaxDocument(type: TaxDocumentType.cedula, number: '00').order,
        100,
      );
    });
  });
}

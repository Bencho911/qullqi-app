import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/shortcuts.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/home/domain/forecast.dart';
import 'package:inti/features/home/domain/home_data.dart';
import 'package:inti/features/home/domain/money_summary.dart';
import 'package:inti/features/notifications/data/notices.dart';
import 'package:inti/features/widgets/data/widget_bridge.dart';
import 'package:inti/features/widgets/domain/widget_snapshot.dart';

import '../../helpers/pump.dart';
import '../../helpers/screens/app_screen.dart';
import '../../helpers/screens/primeros_dias.dart';

/// Las cuentas de siempre con [total] de plata: los pagos no cambian.
Override withOnly(int total) => accountsAre(
  () => MockAccountsRepository(now: () => testNow, latency: Duration.zero)
      .watch()
      .map(
        (all) => [
          for (final a in all)
            if (a.isCard)
              a
            else
              a.copyWith(balance: a.id == 'bancolombia' ? total : 0),
        ],
      ),
);

Future<Map<String, dynamic>> snapshot(
  WidgetTester tester, {
  Map<String, Object> prefs = const {},
  List<Override> overrides = const [],
  DateTime? now,
}) async {
  final container = await pumpApp(
    tester,
    prefs: prefs,
    overrides: overrides,
    clock: now == null ? null : () => now,
  );
  return jsonDecode(container.read(widgetSnapshotProvider)!.encode())
      as Map<String, dynamic>;
}

UpcomingPayment payment(
  PaymentKind kind, {
  String title = 'Un pago',
  int? minimum,
}) => UpcomingPayment(
  id: 'x',
  title: title,
  amount: 100000,
  due: DateTime(2026, 11, 12),
  ownership: Ownership.personal,
  kind: kind,
  minimum: minimum,
);

void main() {
  group('Fechas', () {
    testWidgets('cada pago lleva el día que vence, no cuántos faltan', (
      tester,
    ) async {
      final json = await snapshot(tester);
      final payments = (json['payments'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      expect(payments, hasLength(widgetPaymentCount));
      expect(payments.map((p) => p['due']).take(3), [
        '2026-10-21',
        '2026-10-27',
        '2026-10-29',
      ]);
      // Con un número fijo, el widget seguiría diciendo "Vence en 3 días"
      // hasta que alguien abriera la app.
      expect(payments.first, isNot(contains('daysLeft')));
      expect(json['updatedAt'], startsWith('2026-10-24'));
      expect(json['updatedOn'], '24 de octubre');
    });

    test('pasada la fecha no asegura que esté vencido lo que no se sabe', () {
      WidgetPayment of(UpcomingPayment p) =>
          WidgetPayment.of(p, showAmount: true);
      // Un pago fijo sin pagar sí está vencido.
      expect(of(payment(PaymentKind.bill)).pastLabel, isNull);
      expect(of(payment(PaymentKind.card, minimum: 40000)).pastLabel, isNull);
      // La del IVA es una fecha de referencia.
      expect(
        of(payment(PaymentKind.tax)).pastLabel,
        'Era hacia el 12 de noviembre',
      );
      // Con el mínimo cubierto, lo que falta sigue en la deuda.
      final covered = of(payment(PaymentKind.card, minimum: 0));
      expect(covered.pastLabel, 'Era hasta el 12 de noviembre');
      expect(covered.calm, isTrue);
      expect(of(payment(PaymentKind.card, minimum: 40000)).calm, isFalse);
    });

    test('el nombre corto deja los números de la tarjeta', () {
      String short(UpcomingPayment p) =>
          WidgetPayment.of(p, showAmount: true).shortTitle;
      expect(
        short(payment(PaymentKind.card, title: 'Tarjeta Visa ••\u00A04521')),
        'Visa ••\u00A04521',
      );
      expect(
        short(
          payment(
            PaymentKind.bill,
            title: 'Papelería El Norte: Insumos de oficina',
          ),
        ),
        'Papelería El Norte',
      );
      expect(short(payment(PaymentKind.bill, title: 'Arriendo')), 'Arriendo');
    });
  });

  group('Cifras', () {
    testWidgets('los avisos son los de la campana', (tester) async {
      final container = await pumpApp(tester);
      final bell = container.read(pendingNoticesCountProvider);
      expect(bell, greaterThan(0));
      expect(container.read(widgetSnapshotProvider)!.unread, bell);
    });

    for (final scope in Scope.values) {
      testWidgets('"por día" es el mismo del Inicio (${scope.label})', (
        tester,
      ) async {
        final container = await pumpApp(tester, prefs: {'scope': scope.name});
        final s = container.read(widgetSnapshotProvider)!;
        final home = container.read(homeDataProvider).requireValue;
        expect(s.perDay, home.forecast.perDay);
        // Gastándolo cada día todavía alcanza para todo lo que vence.
        expect(
          s.perDay! * home.forecast.daysLeft,
          lessThanOrEqualTo(s.available!),
        );
        expect(s.perDayUntil, DateTime(2026, 10, 31));
      });
    }

    testWidgets('sin disponible no hay "por día"', (tester) async {
      final json = await snapshot(tester, overrides: [withOnly(120000)]);
      expect(json['available'], 120000 - 4591328);
      expect(json['perDay'], isNull);
      expect(json['perDayUntil'], isNull);
    });

    testWidgets('el último día del mes no hay días entre los que repartir', (
      tester,
    ) async {
      final json = await snapshot(tester, now: DateTime(2026, 10, 31, 9));
      expect(json['available'], greaterThan(0));
      expect(json['perDay'], isNull);
    });

    testWidgets('sin cuentas no dice "Disponible: 0"', (tester) async {
      final json = await snapshot(
        tester,
        overrides: [accountsAre(() => Stream.value(const []))],
      );
      expect(json['available'], isNull);
      expect(
        json['spoken'],
        'Aún no tienes cuentas en Inti. Agrega una y te digo cuánto puedes '
        'gastar.',
      );
    });
  });

  group('Lo que contesta Siri', () {
    testWidgets('cuánto hay, cuánto por día y hasta cuándo', (tester) async {
      final json = await snapshot(tester);
      expect(
        json['spoken'],
        'Puedes gastar 3.208.672 pesos después de pagar lo que vence en los '
        'próximos 30 días. Alcanza para 401.084 pesos por día hasta el 31 de '
        'octubre.',
      );
    });

    testWidgets('si es solo una parte, lo dice', (tester) async {
      final json = await snapshot(tester, prefs: {'scope': 'business'});
      expect(
        json['spoken'],
        startsWith('En tu negocio, puedes gastar 2.217.672 pesos'),
      );
    });

    testWidgets('cuando falta, cuánto y para qué, sin "menos"', (tester) async {
      final json = await snapshot(tester, overrides: [withOnly(120000)]);
      expect(
        json['spoken'],
        'Te faltan 4.471.328 pesos para cubrir lo que vence en los próximos '
        '30 días.',
      );
    });

    testWidgets('en rojo sin pagos, no dice que es para pagar', (tester) async {
      Future<Object?> spoken(String screen) async {
        final json = await snapshot(
          tester,
          overrides: firstDaysScreens
              .firstWhere((s) => s.name == screen)
              .overrides,
        );
        return json['spoken'];
      }

      expect(
        await spoken('100c-nueva-inicio-en-rojo'),
        'Te faltan 25.000 pesos para salir del rojo. No tienes pagos en los '
        'próximos 30 días.',
      );
      expect(
        await spoken('100d-nueva-inicio-en-rojo-y-debe'),
        'Te faltan 640.000 pesos para cubrir lo que vence en los próximos 30 '
        'días y salir del rojo.',
      );
    });

    testWidgets('cuando alcanza justo', (tester) async {
      final json = await snapshot(tester, overrides: [withOnly(4591328)]);
      expect(json['available'], 0);
      expect(json['spoken'], 'No te queda nada disponible para gastar.');
    });

    testWidgets('avisa si al ritmo que lleva no llega a fin de mes', (
      tester,
    ) async {
      final container = await pumpApp(tester);
      final s = buildWidgetSnapshot(
        data: HomeData(
          scope: Scope.all,
          now: testNow,
          summary: const MoneySummary(
            liquid: 100000,
            committed: 0,
            netWorth: 100000,
            payments: [],
          ),
          forecast: const MonthForecast(
            daysLeft: 8,
            dueThisMonth: 0,
            free: 100000,
            perDay: 12500,
            typicalDaily: 50000,
            projectedEnd: -250000,
          ),
          byOwnership: const {},
          accounts: const [],
          recent: const [],
          needsReconnect: const [],
          hasAnyAccount: true,
          business: container.read(homeDataProvider).requireValue.business,
        ),
        unread: 0,
        firstName: 'Camilo',
        showAmounts: true,
      );
      expect(s.runsShort, isTrue);
      expect(
        s.spoken,
        'Puedes gastar 100.000 pesos después de pagar lo que vence en los '
        'próximos 30 días. Alcanza para 12.500 pesos por día hasta el 31 de '
        'octubre. Ojo: al ritmo que llevas, te quedas corto antes de que '
        'termine octubre.',
      );
    });

    testWidgets('con los montos ocultos no los dice', (tester) async {
      final json = await snapshot(tester, prefs: {'widget_amounts': false});
      expect(json['spoken'], 'Ocultaste los montos. Abre Inti para verlos.');
      expect(json['available'], isNull);
      expect(json['perDay'], isNull);
      expect(json['perDayUntil'], isNull);
    });
  });

  // El código de iPhone no se compila en Windows: aquí se revisa al menos que
  // pida lo que la app escribe.
  group('El código de iPhone', () {
    final widget = File('ios/IntiWidget/IntiWidget.swift').readAsStringSync();
    final siri = File('ios/Runner/IntiShortcuts.swift').readAsStringSync();

    /// Los campos de `struct [name]`: nombre y si puede faltar.
    Map<String, bool> fields(String name) {
      final body = widget
          .split(RegExp('struct $name: Codable {'))[1]
          .split(RegExp(r'static |\n    }'))
          .first;
      return {
        for (final m in RegExp(
          r'^ +var (\w+): (?:\w+|\[\w+\])(\??)\r?$',
          multiLine: true,
        ).allMatches(body))
          m[1]!: m[2]!.isNotEmpty,
      };
    }

    testWidgets('lee los campos que la app escribe', (tester) async {
      final json = await snapshot(tester);
      final payment =
          (json['payments'] as List<dynamic>).first as Map<String, dynamic>;
      final ofPayment = fields('Payment');
      expect(ofPayment.keys.toSet(), payment.keys.toSet());
      for (final MapEntry(:key, value: optional) in ofPayment.entries) {
        if (!optional) expect(payment[key], isNotNull, reason: key);
      }
      final own = widget
          .split('static let format')[1]
          .split('/// Datos de ejemplo')
          .first
          .split('\n')
          .map((l) => RegExp(r'^ +var (\w+): (.+?)\r?$').firstMatch(l))
          .nonNulls;
      expect(own, isNotEmpty);
      for (final m in own) {
        expect(json, contains(m[1]), reason: m[1]);
        if (!m[2]!.endsWith('?')) {
          expect(json[m[1]], isNotNull, reason: m[1]);
        }
      }
    });

    test('conoce el formato que escribe la app', () {
      expect(
        widget,
        contains('static let format = ${WidgetSnapshot.version}\n'.trim()),
      );
      expect(widget, contains('snapshot.version == QSnapshot.format'));
    });

    test('sus enlaces y sus atajos existen', () {
      final ids = [
        for (final m in RegExp(
          r'QLink\.shortcut\("([^"]+)"\)|\bid: "([^"]+)"',
        ).allMatches(widget))
          m[1] ?? m[2]!,
        for (final m in RegExp(r'setRoute\("([^"]+)"\)').allMatches(siri))
          m[1]!,
      ];
      expect(ids, hasLength(greaterThan(8)));
      for (final id in ids) {
        expect(AppShortcuts.routeFor(id), isNotNull, reason: id);
      }
      expect(siri, contains('"flutter.$pendingShortcutKey"'));
      expect(siri, contains('"flutter.$snapshotPrefsKey"'));
      for (final kind in iosWidgetKinds) {
        expect(widget, contains('let kind = "$kind"'));
      }
    });

    test('usa las palabras y la marca de Inti', () {
      for (final code in [widget, siri]) {
        expect(code, isNot(contains('leaf')), reason: 'la marca anterior');
        expect(
          code.toLowerCase(),
          isNot(matches(RegExp(r'\b(mi|tu) disponible'))),
        );
        // Un punto medio en una frase se lee "punto".
        expect(code, isNot(contains(' · ')));
      }
    });
  });
}

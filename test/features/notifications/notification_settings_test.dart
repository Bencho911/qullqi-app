import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/phone/phone_settings.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/profile/data/push_prefs.dart';
import 'package:inti/features/reminders/data/local_notifier.dart';
import 'package:inti/features/reminders/domain/reminders.dart';

import '../../helpers/actions.dart';
import '../../helpers/pump.dart';

/// Un teléfono con su permiso de avisos y su pantalla de ajustes.
class FakePhone implements LocalNotifier, PhoneSettings {
  FakePhone({this.allows = true, this.opens = true});

  /// Lo que dicen los ajustes del teléfono sobre los avisos de Inti.
  bool allows;

  /// Si deja abrir sus ajustes desde la app.
  final bool opens;

  int asked = 0;
  final List<bool> opened = [];
  final List<Reminder> shown = [];

  @override
  Future<bool> open({bool notifications = false}) async {
    opened.add(notifications);
    return opens;
  }

  @override
  Future<bool> requestPermission() async {
    asked++;
    return allows;
  }

  @override
  Future<bool> allowed() async => allows;

  @override
  Future<void> init({required void Function(String route) onOpen}) async {}

  @override
  Future<void> replaceAll(List<Reminder> reminders) async {}

  @override
  Future<void> showNow(Reminder reminder) async => shown.add(reminder);
}

Future<ProviderContainer> openSettings(
  WidgetTester tester,
  FakePhone phone, {
  bool enabled = true,
  double textScale = 1,
}) async {
  final container = await pumpApp(
    tester,
    textScale: textScale,
    prefs: {'push_enabled': enabled},
    overrides: [
      localNotifierProvider.overrideWithValue(phone),
      phoneSettingsProvider.overrideWithValue(phone),
    ],
  );
  unawaited(
    container.read(routerProvider).push<void>(Routes.notificationSettings),
  );
  await tester.pumpAndSettle();
  return container;
}

/// Sale de Inti, pasa [outside] y vuelve.
Future<void> leaveAndReturn(WidgetTester tester, VoidCallback outside) async {
  final binding = tester.binding
    ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
    ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
    ..handleAppLifecycleStateChanged(AppLifecycleState.paused);
  outside();
  binding
    ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
    ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
    ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await tester.pumpAndSettle();
}

bool isOn(WidgetTester tester) => tester
    .widget<SwitchTile>(
      find.widgetWithText(SwitchTile, 'Avisos en este teléfono'),
    )
    .value;

const blocked = 'Tu teléfono no deja que Inti te avise';

/// Lo que el lector dice sin que nadie lo toque.
List<String> spokenAlone(WidgetTester tester) => [
  for (final n
      in find.semantics
          .byPredicate(
            (n) => n.getSemanticsData().flagsCollection.isLiveRegion,
            describeMatch: (_) => 'regiones vivas',
          )
          .evaluate())
    n.getSemanticsData().label.replaceAll('\n', ' '),
];

void main() {
  group('Si el teléfono no deja', () {
    testWidgets('al abrir la pantalla no los muestra encendidos', (
      tester,
    ) async {
      await openSettings(tester, FakePhone(allows: false));
      expect(isOn(tester), isFalse);
      expect(find.textContaining('Llegan a las'), findsNothing);
      expect(find.text('Horas de silencio'), findsNothing);
      expect(find.text(blocked), findsOneWidget);
    });

    testWidgets('al abrirla se lo pregunta al teléfono, no a la memoria', (
      tester,
    ) async {
      final phone = FakePhone();
      final container = await openSettings(tester, phone);
      await goBack(tester);
      // Un cambio que Inti no alcanzó a notar.
      phone.allows = false;
      unawaited(
        container.read(routerProvider).push<void>(Routes.notificationSettings),
      );
      await tester.pumpAndSettle();
      expect(isOn(tester), isFalse);
      expect(find.text(blocked), findsOneWidget);
    });

    testWidgets('si los quitan afuera, al volver lo dice', (tester) async {
      final phone = FakePhone();
      await openSettings(tester, phone);
      expect(isOn(tester), isTrue);
      expect(find.text(blocked), findsNothing);
      await leaveAndReturn(tester, () => phone.allows = false);
      expect(isOn(tester), isFalse);
      expect(find.text(blocked), findsOneWidget);
    });

    testWidgets('abre los ajustes del teléfono y al volver quedan encendidos', (
      tester,
    ) async {
      final phone = FakePhone(allows: false);
      await openSettings(tester, phone);
      await tapText(tester, 'Abrir ajustes');
      expect(phone.opened, [true], reason: 'directo en los avisos');
      await leaveAndReturn(tester, () => phone.allows = true);
      expect(isOn(tester), isTrue);
      expect(find.text(blocked), findsNothing);
      expect(find.text('Avisos encendidos en este teléfono'), findsOneWidget);
    });

    testWidgets('si vuelve sin haberlos permitido, lo dice', (tester) async {
      final handle = tester.ensureSemantics();
      final phone = FakePhone(allows: false);
      await openSettings(tester, phone);
      await tapText(tester, 'Abrir ajustes');
      expect(find.text(blocked), findsOneWidget);
      await leaveAndReturn(tester, () {});
      expect(isOn(tester), isFalse);
      // La franja cambia: el lector la vuelve a decir.
      expect(
        spokenAlone(tester).single,
        startsWith('Tu teléfono sigue sin dejar que Inti te avise'),
      );
      handle.dispose();
    });

    testWidgets('si no se pueden abrir, dice por dónde se llega', (
      tester,
    ) async {
      final phone = FakePhone(allows: false, opens: false);
      await openSettings(tester, phone);
      expect(find.textContaining('entra a Notificaciones'), findsNothing);
      await tapText(tester, 'Abrir ajustes');
      expect(find.textContaining('entra a Notificaciones'), findsOneWidget);
      // Fue por su cuenta: igual se encienden al volver.
      await leaveAndReturn(tester, () => phone.allows = true);
      expect(isOn(tester), isTrue);
    });

    testWidgets('el interruptor lleva a donde se arregla', (tester) async {
      final phone = FakePhone(allows: false);
      await openSettings(tester, phone);
      await tapText(tester, 'Avisos en este teléfono');
      expect(phone.opened, [true]);
      expect(isOn(tester), isFalse);
    });

    testWidgets('la franja se dice sola, y su botón va aparte', (tester) async {
      final handle = tester.ensureSemantics();
      await openSettings(tester, FakePhone(allows: false));
      final said = spokenAlone(tester).single;
      expect(said, startsWith(blocked));
      expect(said, contains('en los ajustes del teléfono'));
      expect(
        tester.getSemantics(find.text('Abrir ajustes')),
        isSemantics(label: 'Abrir ajustes', isButton: true, hasTapAction: true),
      );
      handle.dispose();
    });
  });

  group('Al encenderlos', () {
    testWidgets('primero para qué sirven; después pregunta el teléfono', (
      tester,
    ) async {
      final phone = FakePhone(allows: false);
      final container = await openSettings(tester, phone, enabled: false);
      expect(find.text(blocked), findsNothing, reason: 'aún no los quiere');
      await tapText(tester, 'Avisos en este teléfono');
      expect(phone.asked, 0);
      await tapText(tester, 'Permitir avisos');
      expect(phone.asked, 1);
      // Dijo que no: no quedan encendidos, y la franja no se va sola.
      expect(isOn(tester), isFalse);
      await tester.pump(const Duration(seconds: 30));
      expect(find.text(blocked), findsOneWidget);
      // Apagarlos de verdad es otra cosa: ya no hay nada que arreglar.
      unawaited(
        container.read(pushPrefsProvider.notifier).setEnabled(enabled: false),
      );
      await tester.pumpAndSettle();
      expect(find.text(blocked), findsNothing);
    });

    testWidgets('si el teléfono no contesta, lo dice y no los da por hechos', (
      tester,
    ) async {
      await openSettings(tester, _SilentPhone(), enabled: false);
      await tapText(tester, 'Avisos en este teléfono');
      await tapText(tester, 'Permitir avisos');
      expect(isOn(tester), isFalse);
      expect(
        find.text('Tu teléfono no respondió. Intenta de nuevo.'),
        findsOneWidget,
      );
    });
  });

  testWidgets('«Horas de silencio» se oye una sola vez', (tester) async {
    final handle = tester.ensureSemantics();
    await openSettings(tester, FakePhone());
    await tester.ensureVisible(find.text('Horas de silencio'));
    await tester.pumpAndSettle();
    expect(
      find.semantics.byPredicate(
        (n) => n.getSemanticsData().label.contains('Horas de silencio'),
        describeMatch: (_) => 'nodos que lo dicen',
      ),
      findsOne,
    );
    handle.dispose();
  });

  group('En Avisos, una fila para recibirlos en el teléfono', () {
    Future<void> openNotices(
      WidgetTester tester,
      FakePhone phone, {
      required bool on,
    }) async {
      await pumpApp(
        tester,
        size: const Size(390, 3200),
        prefs: {'push_enabled': on},
        overrides: [localNotifierProvider.overrideWithValue(phone)],
      );
      await tapNamed(tester, RegExp('^Avisos'));
    }

    final row = find.text('Recibirlos en el teléfono');

    testWidgets('mientras estén apagados, y lleva a encenderlos', (
      tester,
    ) async {
      await openNotices(tester, FakePhone(), on: false);
      expect(row, findsOneWidget);
      await tapText(tester, 'Recibirlos en el teléfono');
      expect(find.text('Ajustes de avisos'), findsWidgets);
      await tapText(tester, 'Avisos en este teléfono');
      await tapText(tester, 'Permitir avisos');
      await goBack(tester);
      expect(row, findsNothing);
    });

    testWidgets('si ya llegan, no sale', (tester) async {
      await openNotices(tester, FakePhone(), on: true);
      expect(row, findsNothing);
    });

    testWidgets('si es el teléfono el que no deja, lo dice', (tester) async {
      await openNotices(tester, FakePhone(allows: false), on: true);
      expect(row, findsOneWidget);
      expect(find.text(blocked), findsOneWidget);
    });
  });

  group('Lo que se le consulta al teléfono', () {
    const channel = MethodChannel('dexterous.com/flutter/local_notifications');

    void answer(Map<String, Object?> answers) {
      TestWidgetsFlutterBinding.ensureInitialized();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            ..setMockMethodCallHandler(
              channel,
              (call) async => answers[call.method],
            );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    }

    Future<bool> allowedOn(TargetPlatform platform) async {
      debugDefaultTargetPlatformOverride = platform;
      try {
        return await FlutterLocalNotifier().allowed();
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    }

    Map<String, Object?> avisosChannel(Importance importance) => {
      'id': 'avisos',
      'name': 'Avisos de Inti',
      'description': '',
      'groupId': null,
      'showBadge': true,
      'importance': importance.value,
      'bypassDnd': false,
      'playSound': true,
      'enableLights': false,
      'enableVibration': true,
      'vibrationPattern': null,
      'ledColor': 0,
      'audioAttributesUsage': 5,
    };

    test('en Android, el permiso de la app y el de «Avisos de Inti»', () async {
      AndroidFlutterLocalNotificationsPlugin.registerWith();
      answer({'areNotificationsEnabled': false});
      expect(await allowedOn(TargetPlatform.android), isFalse);
      answer({'areNotificationsEnabled': true});
      expect(await allowedOn(TargetPlatform.android), isTrue);
      answer({
        'areNotificationsEnabled': true,
        'getNotificationChannels': [avisosChannel(Importance.high)],
      });
      expect(await allowedOn(TargetPlatform.android), isTrue);
      // Dejó la app encendida y apagó solo el canal: tampoco llegan.
      answer({
        'areNotificationsEnabled': true,
        'getNotificationChannels': [avisosChannel(Importance.none)],
      });
      expect(await allowedOn(TargetPlatform.android), isFalse);
      // Un canal que no se entiende no apaga nada.
      answer({
        'areNotificationsEnabled': true,
        'getNotificationChannels': [
          {'id': 'avisos', 'importance': -1000},
        ],
      });
      expect(await allowedOn(TargetPlatform.android), isTrue);
    });

    test('en iPhone, el permiso completo o el provisional', () async {
      IOSFlutterLocalNotificationsPlugin.registerWith();
      answer({
        'checkPermissions': {'isEnabled': false},
      });
      expect(await allowedOn(TargetPlatform.iOS), isFalse);
      answer({
        'checkPermissions': {'isEnabled': true},
      });
      expect(await allowedOn(TargetPlatform.iOS), isTrue);
      answer({
        'checkPermissions': {'isEnabled': false, 'isProvisionalEnabled': true},
      });
      expect(await allowedOn(TargetPlatform.iOS), isTrue);
    });
  });
}

/// Un teléfono que falla al preguntarle.
class _SilentPhone extends FakePhone {
  @override
  Future<bool> requestPermission() async => throw PlatformException(code: 'no');
}

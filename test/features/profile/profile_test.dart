import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderContainer;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/app/shell/scope_switcher.dart';
import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/phone/phone_settings.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/scope/scope_provider.dart';
import 'package:inti/core/security/biometrics_pref.dart';
import 'package:inti/core/security/identity.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/storage/prefs.dart';
import 'package:inti/core/theme/theme_mode.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/auth/data/auth_repository.dart';
import 'package:inti/features/profile/data/devices_repository.dart';

import '../../helpers/actions.dart';
import '../../helpers/pump.dart';

const tall = Size(390, 1800);

Future<ProviderContainer> openProfile(
  WidgetTester tester, {
  ThemeMode mode = ThemeMode.light,
  Size size = tall,
  double textScale = 1,
  bool boldText = false,
  IdentityVerifier? identity,
  String route = Routes.profile,
  Map<String, Object> prefs = const {},
  List<Override> overrides = const [],
}) async {
  final container = await pumpApp(
    tester,
    mode: mode,
    size: size,
    textScale: textScale,
    boldText: boldText,
    identity: identity,
    prefs: prefs,
    overrides: overrides,
  );
  unawaited(container.read(routerProvider).push<void>(route));
  await tester.pumpAndSettle();
  return container;
}

Future<void> typePin(WidgetTester tester, String pin) async {
  for (final d in pin.split('')) {
    await tester.tap(
      find.descendant(of: find.byType(NumberPad), matching: find.text(d)),
    );
    await tester.pump();
  }
  // El sexto punto se queda un instante antes de revisar.
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pumpAndSettle();
}

/// Un teléfono que contesta [answer] al pedirle la huella. Se puede arreglar
/// desde afuera, como en los ajustes de verdad.
class Reader extends MockIdentityVerifier {
  Reader(this.answer) : super(latency: Duration.zero);

  BiometricResult answer;

  @override
  Future<bool> hasBiometrics() async => switch (answer) {
    BiometricResult.noSensor ||
    BiometricResult.notEnrolled ||
    BiometricResult.denied ||
    BiometricResult.lockedOut => false,
    _ => true,
  };

  @override
  Future<BiometricResult> verifyBiometrics(String reason) async => answer;
}

class FakeSettings implements PhoneSettings {
  FakeSettings({required this.opens});

  final bool opens;
  int asked = 0;

  @override
  Future<bool> open({bool notifications = false}) async {
    asked++;
    return opens;
  }
}

void main() {
  testWidgets('el perfil solo tiene tu cuenta y los ajustes', (tester) async {
    await openProfile(tester);
    // Las herramientas viven en su pestaña.
    for (final gone in [
      'Conexiones con bancos',
      'Herramientas del negocio',
      'Compartir con otros',
      'Impuestos y obligaciones',
      'Reglas de categorías',
    ]) {
      expect(find.text(gone), findsNothing, reason: gone);
    }
  });

  testWidgets(
    'los montos en los widgets se eligen solo donde hay widgets',
    (tester) async {
      await openProfile(tester);
      expect(find.text('Vibración'), findsOneWidget);
      expect(
        find.text('Mostrar montos en los widgets'),
        defaultTargetPlatform == TargetPlatform.iOS
            ? findsOneWidget
            : findsNothing,
      );
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
  );

  group('Nombre y celular', () {
    testWidgets('se cambian y se guardan', (tester) async {
      final container = await openProfile(tester);
      await tapText(tester, 'Camilo Restrepo Gómez');
      await writeIn(tester, 'Nombre y apellido', 'Camila Restrepo');
      await writeIn(tester, 'Celular', '3001112233');
      await tapText(tester, 'Guardar datos');
      expect(find.text('Guardamos tus datos'), findsOneWidget);
      expect(find.text('Camila Restrepo'), findsOneWidget);
      expect(container.read(currentUserProvider).phone, '+57 300 111 2233');
    });

    testWidgets('el lector lee tus datos sin repetir puntos', (tester) async {
      final handle = tester.ensureSemantics();
      final container = await openProfile(tester);
      final user = container.read(currentUserProvider);
      unawaited(
        container
            .read(sessionProvider.notifier)
            .update(user.copyWith(fullName: 'Camilo Restrepo G.')),
      );
      await tester.pumpAndSettle();
      expect(
        find.bySemanticsLabel(
          'Camilo Restrepo G. ${user.email}. ${user.phone}. '
          'Cambiar nombre o celular',
        ),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('un dato mal escrito se explica bajo su campo', (tester) async {
      await openProfile(tester, route: Routes.editProfile);
      await writeIn(tester, 'Nombre y apellido', 'Camila');
      await writeIn(tester, 'Celular', '601555');
      await tapText(tester, 'Guardar datos');
      expect(find.text('Escribe tu nombre y tu apellido.'), findsOneWidget);
      expect(find.text('Son 10 dígitos y empiezan por 3.'), findsOneWidget);
    });

    testWidgets('cerrar con cambios sin guardar pregunta', (tester) async {
      await openProfile(tester);
      await tapText(tester, 'Camilo Restrepo Gómez');
      // Sin cambios se cierra de una vez.
      await closeTask(tester);
      expect(find.text('¿Descartar los cambios?'), findsNothing);
      await tapText(tester, 'Camilo Restrepo Gómez');
      await writeIn(tester, 'Celular', '3001112233');
      await closeTask(tester);
      expect(find.text('¿Descartar los cambios?'), findsOneWidget);
      await tapText(tester, 'Seguir editando');
      await closeTask(tester);
      await tapText(tester, 'Descartar cambios');
      expect(find.text('+57\u00A0310\u00A0555\u00A00142'), findsOneWidget);
      expect(find.textContaining('300'), findsNothing);
    });
  });

  group('PIN', () {
    testWidgets('cambiarlo pide el actual y repetir el nuevo', (tester) async {
      final container = await openProfile(tester, route: Routes.changePin);
      await typePin(tester, '000000');
      expect(
        find.text('El PIN no coincide. Te quedan 2 intentos.'),
        findsOneWidget,
      );
      await typePin(tester, '123456');
      expect(find.text('Crea tu PIN nuevo'), findsOneWidget);
      await typePin(tester, '482915');
      await typePin(tester, '482916');
      expect(
        find.text('No coincide con el nuevo. Escríbelo otra vez.'),
        findsOneWidget,
      );
      await typePin(tester, '482915');
      expect(find.text('Cambiamos tu PIN'), findsOneWidget);
      // checkPin espera una demora: corre fuera del reloj simulado.
      final ok = await tester.runAsync(
        () => container.read(identityVerifierProvider).checkPin('482915'),
      );
      expect(ok, isTrue);
    });
  });

  group('Huella o rostro', () {
    testWidgets('activarla pide el PIN y reconocerla, y se recuerda', (
      tester,
    ) async {
      final container = await openProfile(tester);
      await tapText(tester, 'Entrar con huella o rostro');
      // Con la app abierta, otra persona con su huella en este teléfono podría
      // encenderla para sí: primero el PIN.
      expect(container.read(biometricsEnabledProvider), isFalse);
      expect(find.text('Usar huella o rostro'), findsNothing);
      await typePin(tester, '123456');
      expect(container.read(biometricsEnabledProvider), isTrue);
      expect(
        container.read(sharedPreferencesProvider).getBool('biometrics_enabled'),
        isTrue,
      );
    });

    testWidgets('si no se puede, dice por qué y qué hacer, y queda apagada', (
      tester,
    ) async {
      for (final (answer, why, todo) in [
        (
          BiometricResult.noSensor,
          'Este teléfono no tiene lector',
          'Sigues entrando con tu PIN',
        ),
        (
          BiometricResult.notEnrolled,
          'Aún no has registrado huella o rostro',
          'en la parte de seguridad',
        ),
        (
          BiometricResult.denied,
          'Inti no tiene permiso',
          'Permítelo en los ajustes de Inti',
        ),
        (
          BiometricResult.lockedOut,
          'Tu teléfono apagó el lector un rato',
          'desbloquéalo con su clave',
        ),
      ]) {
        final container = await openProfile(tester, identity: Reader(answer));
        await tapText(tester, 'Entrar con huella o rostro');
        // Para algo que no va a servir no se pide el PIN.
        expect(find.byType(NumberPad), findsNothing);
        expect(find.textContaining(why), findsOneWidget, reason: '$answer');
        expect(find.textContaining(todo), findsOneWidget, reason: '$answer');
        // Los ajustes de Inti solo arreglan el permiso.
        expect(
          find.text('Abrir ajustes'),
          answer == BiometricResult.denied ? findsOneWidget : findsNothing,
        );
        expect(container.read(biometricsEnabledProvider), isFalse);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('si no reconoce lo dice; si la persona se arrepiente, no', (
      tester,
    ) async {
      for (final (answer, said) in [
        (BiometricResult.notRecognized, findsOneWidget),
        (BiometricResult.dismissed, findsNothing),
      ]) {
        final container = await openProfile(tester, identity: Reader(answer));
        await tapText(tester, 'Entrar con huella o rostro');
        await typePin(tester, '123456');
        expect(find.textContaining('No pudimos reconocerte'), said);
        expect(find.byType(SnackBar), said);
        expect(container.read(biometricsEnabledProvider), isFalse);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('abre los ajustes de Inti y, al volver arreglado, se quita', (
      tester,
    ) async {
      final reader = Reader(BiometricResult.denied);
      final settings = FakeSettings(opens: true);
      await openProfile(
        tester,
        identity: reader,
        overrides: [phoneSettingsProvider.overrideWithValue(settings)],
      );
      await tapText(tester, 'Entrar con huella o rostro');
      await tapText(tester, 'Abrir ajustes');
      expect(settings.asked, 1);
      reader.answer = BiometricResult.recognized;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.textContaining('Inti no tiene permiso'), findsNothing);
    });

    testWidgets('si no se pueden abrir los ajustes, dice por dónde se llega', (
      tester,
    ) async {
      await openProfile(
        tester,
        identity: Reader(BiometricResult.denied),
        overrides: [
          phoneSettingsProvider.overrideWithValue(FakeSettings(opens: false)),
        ],
      );
      await tapText(tester, 'Entrar con huella o rostro');
      await tapText(tester, 'Abrir ajustes');
      expect(find.textContaining('busca Inti y permite'), findsOneWidget);
      expect(find.text('Abrir ajustes'), findsNothing);
    });

    testWidgets(
      'encendida sin huellas en el teléfono: el interruptor no miente',
      (tester) async {
        await openProfile(
          tester,
          identity: Reader(BiometricResult.notEnrolled),
          prefs: {'biometrics_enabled': true},
        );
        expect(find.textContaining('por ahora entras y'), findsOneWidget);
      },
    );
  });

  group('Tengo negocio', () {
    testWidgets('ocultarlo dice qué se deja de ver y se puede deshacer', (
      tester,
    ) async {
      final container = await openProfile(tester, prefs: {'scope': 'business'});
      const label = 'Tengo negocio o soy independiente';
      await tapText(tester, label);
      expect(find.text('2 cuentas del negocio'), findsOneWidget);
      expect(find.text(r'$3.750.000'), findsOneWidget);
      // Arrepentirse no cambia nada.
      await tapText(tester, 'Mejor no');
      expect(container.read(currentUserProvider).hasBusiness, isTrue);

      await tapText(tester, label);
      await tapText(tester, 'Ocultar mi negocio');
      expect(container.read(currentUserProvider).hasBusiness, isFalse);
      expect(container.read(scopeProvider), Scope.personal);
      await tapText(tester, 'Deshacer');
      expect(container.read(currentUserProvider).hasBusiness, isTrue);
      expect(container.read(scopeProvider), Scope.business);
      expect(find.text('Tu negocio está otra vez a la vista'), findsOneWidget);
    });

    testWidgets('sin negocio no hay selector ni avisos de facturas', (
      tester,
    ) async {
      final container = await openProfile(
        tester,
        prefs: {
          'session_user': jsonEncode(
            testUser.copyWith(hasBusiness: false).toJson(),
          ),
        },
      );
      expect(find.textContaining('8 de 8 encendidos'), findsOneWidget);
      // Encenderlo no pregunta: no esconde nada.
      await tapText(tester, 'Tengo negocio o soy independiente');
      expect(container.read(currentUserProvider).hasBusiness, isTrue);
      expect(find.textContaining('10 de 10 encendidos'), findsOneWidget);
      await goBack(tester);
      expect(find.byType(ScopeSwitcher), findsOneWidget);
    });
  });

  group('Ajustes de la app', () {
    testWidgets('apagar un aviso se refleja en el perfil', (tester) async {
      await openProfile(tester);
      expect(
        find.text('10 de 10 encendidos. Solo en la campana.'),
        findsOneWidget,
      );
      await tapText(tester, 'Avisos');
      await tapText(tester, 'Movimientos grandes');
      await goBack(tester);
      expect(
        find.text('9 de 10 encendidos. Solo en la campana.'),
        findsOneWidget,
      );
    });

    testWidgets('la vibración se apaga y se recuerda', (tester) async {
      addTearDown(() => Haptics.enabled = true);
      final container = await openProfile(tester);
      await tapText(tester, 'Vibración');
      expect(container.read(hapticsEnabledProvider), isFalse);
      expect(Haptics.enabled, isFalse);
      expect(
        container.read(sharedPreferencesProvider).getBool('haptics'),
        isFalse,
      );
    });

    testWidgets('elegir la noche se ve y se recuerda', (tester) async {
      final handle = tester.ensureSemantics();
      final container = await openProfile(tester);
      await tapNamed(tester, 'Noche');
      expect(container.read(themeModeProvider), ThemeMode.dark);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Noche')),
        isSemantics(isSelected: true, isButton: true, hasTapAction: true),
      );
      handle.dispose();
    });

    testWidgets('los nombres de la apariencia caben en 320 puntos', (
      tester,
    ) async {
      for (final (width, bold) in [(320.0, false), (360.0, true)]) {
        await openProfile(tester, size: Size(width, 2400), boldText: bold);
        for (final name in ['Automática', 'Día', 'Noche']) {
          final text = find.text(name);
          final sample = find.ancestor(
            of: text,
            matching: find.byType(Pressable),
          );
          final shown = tester.getRect(text);
          expect(shown.left, greaterThan(tester.getRect(sample).left));
          expect(shown.right, lessThan(tester.getRect(sample).right));
          // Entero, y sin haber bajado la letra para lograrlo.
          expect(
            shown.width,
            closeTo(tester.getSize(text).width, 0.1),
            reason: '$name en $width',
          );
          expect(
            tester.renderObject<RenderParagraph>(text).didExceedMaxLines,
            isFalse,
          );
          expect(
            tester
                .renderObject<RenderParagraph>(text)
                .getMaxIntrinsicWidth(double.infinity),
            lessThanOrEqualTo(tester.getSize(text).width + 0.5),
            reason: '$name en $width${bold ? ' en negrita' : ''}',
          );
        }
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('el correo de ayuda se copia', (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      await openProfile(tester);
      await tapText(tester, 'Escríbenos');
      expect(copied, 'ayuda@inti.app');
      expect(find.text('Copiamos ayuda@inti.app'), findsOneWidget);
    });
  });

  group('Dispositivos', () {
    testWidgets('cerrar la sesión en los demás se mantiene', (tester) async {
      await openProfile(tester);
      await tapText(tester, 'Dispositivos con tu cuenta');
      expect(find.text('iPad'), findsOneWidget);
      await tapText(tester, 'Cerrar sesión en los demás');
      await tester.tap(
        find.widgetWithText(FilledButton, 'Cerrar sesión en los demás'),
      );
      await tester.pumpAndSettle();
      expect(find.text('iPad'), findsNothing);
      // Al volver a entrar sigue cerrada.
      await goBack(tester);
      await tapText(tester, 'Dispositivos con tu cuenta');
      expect(find.text('iPad'), findsNothing);
      expect(
        find.text('Tu sesión no está abierta en ningún otro.'),
        findsOneWidget,
      );
      expect(find.text('¿No reconoces alguno?'), findsNothing);
      expect(find.text('Cambiar contraseña'), findsOneWidget);
    });

    testWidgets('mientras carga nada se corre: la fila que falta ya está', (
      tester,
    ) async {
      // También con la letra al doble.
      for (final scale in [1.0, 2.0]) {
        final answer = Completer<List<SignedDevice>>();
        final container = await pumpApp(
          tester,
          size: tall,
          textScale: scale,
          overrides: [
            devicesRepositoryProvider.overrideWithValue(_LateDevices(answer)),
          ],
        );
        unawaited(container.read(routerProvider).push<void>(Routes.devices));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        double top(String text) => tester.getTopLeft(find.text(text)).dy;
        const below = [
          '¿No reconoces alguno?',
          'Cerrar sesión en los demás',
          'Cambiar contraseña',
        ];
        final before = {for (final t in below) t: top(t)};
        // Todavía no hay nada que cerrar.
        await tester.tap(find.text('Cerrar sesión en los demás'));
        await tester.pump();
        expect(find.text('¿Cerrar sesión en los demás?'), findsNothing);
        answer.complete(const [
          SignedDevice(id: 'ipad', name: 'iPad', lastSeen: 'Cali, ayer'),
        ]);
        await tester.pumpAndSettle();
        expect(find.text('iPad'), findsOneWidget);
        for (final t in below) {
          expect(top(t), before[t], reason: '$t a $scale');
        }
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('si no carga, lo dice un aviso y deja reintentar', (
      tester,
    ) async {
      final devices = _FlakyDevices();
      final container = await pumpApp(
        tester,
        size: tall,
        overrides: [devicesRepositoryProvider.overrideWithValue(devices)],
      );
      unawaited(container.read(routerProvider).push<void>(Routes.devices));
      await tester.pumpAndSettle();
      expect(
        find.text('No pudimos cargar los demás dispositivos'),
        findsOneWidget,
      );
      // Un aviso, no un paisaje a media pantalla.
      expect(find.byType(StateView), findsNothing);
      expect(find.text('Cambiar contraseña'), findsOneWidget);
      devices.works = true;
      await tapText(tester, 'Reintentar');
      expect(find.text('iPad'), findsOneWidget);
    });

    testWidgets('si no se pudo cerrar, lo dice y los sigue mostrando', (
      tester,
    ) async {
      final container = await pumpApp(
        tester,
        size: tall,
        overrides: [
          devicesRepositoryProvider.overrideWithValue(_StuckDevices()),
        ],
      );
      unawaited(container.read(routerProvider).push<void>(Routes.devices));
      await tester.pumpAndSettle();
      await tapText(tester, 'Cerrar sesión en los demás');
      await tester.tap(
        find.widgetWithText(FilledButton, 'Cerrar sesión en los demás'),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('No pudimos cerrarlas.'), findsOneWidget);
      expect(find.text('iPad'), findsOneWidget);
    });

    testWidgets('cambiar la contraseña envía un enlace al correo', (
      tester,
    ) async {
      final auth = _CountingAuth();
      final container = await pumpApp(
        tester,
        size: tall,
        overrides: [authRepositoryProvider.overrideWithValue(auth)],
      );
      unawaited(container.read(routerProvider).push<void>(Routes.devices));
      await tester.pumpAndSettle();
      await tapText(tester, 'Cambiar contraseña');
      expect(auth.resets, [testUser.email]);
      expect(
        find.text('Te enviamos un enlace a ${testUser.email}'),
        findsOneWidget,
      );
    });
  });

  testWidgets('cerrar sesión dice qué se conserva y vuelve a la bienvenida', (
    tester,
  ) async {
    final container = await openProfile(tester);
    await tapText(tester, 'Cerrar sesión');
    expect(find.textContaining('siguen guardados'), findsOneWidget);
    await tapText(tester, 'Seguir en Inti');
    expect(container.read(sessionProvider).status, SessionStatus.unlocked);
    await tapText(tester, 'Cerrar sesión');
    await tester.tap(find.widgetWithText(FilledButton, 'Cerrar sesión'));
    await tester.pumpAndSettle();
    expect(find.text('Ya tengo cuenta'), findsOneWidget);
    expect(await container.read(identityVerifierProvider).hasPin(), isFalse);
  });

  group('Capturas y accesibilidad', () {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('perfil (${mode.name})', (tester) async {
        final handle = tester.ensureSemantics();
        await openProfile(tester, mode: mode);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/profile_${mode.name}.png'),
        );
        await expectAccessible(tester);
        handle.dispose();
      });
    }

    testWidgets('subpáginas', (tester) async {
      final handle = tester.ensureSemantics();
      final container = await pumpApp(tester, size: tall);
      for (final (route, name) in [
        (Routes.editProfile, 'edit'),
        (Routes.notificationSettings, 'notices'),
        (Routes.devices, 'devices'),
      ]) {
        unawaited(container.read(routerProvider).push<void>(route));
        await tester.pumpAndSettle();
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/profile_$name.png'),
        );
        await expectAccessible(tester);
        // "Nombre y celular" es un formulario (cierra); las demás vuelven.
        await tester.tap(
          find.byWidgetPredicate((w) => w is BackButton || w is CloseButton),
        );
        await tester.pumpAndSettle();
      }
      handle.dispose();
    });

    testWidgets('perfil con texto al 200 %', (tester) async {
      await openProfile(tester, textScale: 2, size: const Size(390, 4000));
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/profile_text200.png'),
      );
    });
  });
}

class _LateDevices extends MockDevicesRepository {
  _LateDevices(this.answer) : super(latency: Duration.zero);

  final Completer<List<SignedDevice>> answer;

  @override
  Future<List<SignedDevice>> others() => answer.future;
}

class _FlakyDevices extends MockDevicesRepository {
  _FlakyDevices() : super(latency: Duration.zero);

  bool works = false;

  @override
  Future<List<SignedDevice>> others() async =>
      works ? await super.others() : throw Exception('sin respuesta');
}

class _StuckDevices extends MockDevicesRepository {
  _StuckDevices() : super(latency: Duration.zero);

  @override
  Future<void> closeOthers() async => throw Exception('sin respuesta');
}

class _CountingAuth extends MockAuthRepository {
  _CountingAuth() : super(latency: Duration.zero);

  final resets = <String>[];

  @override
  Future<void> sendPasswordReset(String email) async => resets.add(email);
}

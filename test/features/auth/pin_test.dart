import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderContainer;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/security/confirm_identity.dart';
import 'package:inti/core/security/identity.dart';
import 'package:inti/core/security/pin_attempts.dart';
import 'package:inti/core/security/pin_rules.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/storage/prefs.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/auth/presentation/lock_page.dart';
import 'package:local_auth/local_auth.dart';
import 'package:local_auth_android/local_auth_android.dart' show AuthMessages;

import '../../helpers/actions.dart';
import '../../helpers/pump.dart';

/// El lector del teléfono, con la respuesta que se le pida.
class FakeSensor extends LocalAuthentication {
  FakeSensor({this.answer, this.error, this.hasReader = true});

  final bool? answer;
  final LocalAuthExceptionCode? error;
  final bool hasReader;

  @override
  Future<bool> get canCheckBiometrics async => hasReader;

  @override
  Future<List<BiometricType>> getAvailableBiometrics() async =>
      error == null && hasReader ? const [BiometricType.strong] : const [];

  @override
  Future<bool> authenticate({
    required String localizedReason,
    Iterable<AuthMessages> authMessages = const [],
    bool biometricOnly = false,
    bool sensitiveTransaction = true,
    bool persistAcrossBackgrounding = false,
  }) async {
    if (error case final code?) throw LocalAuthException(code: code);
    return answer!;
  }
}

/// Almacén que deja de guardar después de [writes] escrituras.
class FullVault extends FlutterSecureStorage {
  FullVault(this.writes);

  int writes;

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (writes-- <= 0) throw Exception('lleno');
    await super.write(key: key, value: value);
  }
}

/// Cierra la pregunta del teléfono para escribir su PIN.
class PrefersPin extends MockIdentityVerifier {
  PrefersPin() : super(latency: Duration.zero);

  @override
  Future<BiometricResult> verifyBiometrics(String reason) async =>
      BiometricResult.dismissed;
}

/// El teléfono no tiene lector.
class NoReader extends MockIdentityVerifier {
  NoReader() : super(latency: Duration.zero);

  @override
  Future<bool> hasBiometrics() async => false;
}

Future<void> typePin(WidgetTester tester, String pin) async {
  for (final d in pin.split('')) {
    await tester.tap(
      find.descendant(of: find.byType(NumberPad), matching: find.text(d)).last,
    );
    await tester.pump();
  }
  // El sexto punto se queda un instante antes de revisar.
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pumpAndSettle();
}

/// Pide confirmar que eres tú, como lo hace mover plata.
Future<bool?> Function() askIdentity({bool pinOnly = false}) {
  bool? answer;
  unawaited(
    confirmIdentity(
      rootNavigatorKey.currentContext!,
      reason: r'Para mover $300.000 a Nequi.',
      pinOnly: pinOnly,
    ).then((ok) => answer = ok),
  );
  return () async => answer;
}

SessionStatus status(ProviderContainer c) => c.read(sessionProvider).status;

void main() {
  group('Un PIN fácil no se acepta', () {
    test('ni repetido, ni seguido, ni con dibujo, ni con fecha', () {
      for (final (pin, why) in [
        ('000000', 'repetido'),
        ('777777', 'repetido'),
        ('123456', 'seguidos'),
        ('654321', 'seguidos'),
        ('890123', 'seguidos'),
        ('121212', 'orden fácil'),
        ('111222', 'orden fácil'),
        ('123123', 'orden fácil'),
        ('147258', 'orden fácil'),
        ('112233', 'orden fácil'),
        // Mes y año, año y mes, día-mes-año y al revés.
        ('101990', 'fecha'),
        ('199010', 'fecha'),
        ('241026', 'fecha'),
        ('901024', 'fecha'),
        ('290200', 'fecha'),
      ]) {
        expect(easyPin(pin), contains(why), reason: pin);
      }
    });

    test('uno cualquiera sí', () {
      for (final pin in ['482915', '730468', '915273', '604817', '350299']) {
        expect(easyPin(pin), isNull, reason: pin);
      }
    });

    testWidgets('al crearlo dice por qué y deja escribir otro', (tester) async {
      final container = await pumpApp(tester, signedIn: false);
      unawaited(container.read(routerProvider).push<void>(Routes.createPin));
      await tester.pumpAndSettle();
      await typePin(tester, '123456');
      expect(find.textContaining('Los números seguidos'), findsOneWidget);
      expect(find.text('Crea tu PIN'), findsOneWidget);
      await typePin(tester, '199010');
      expect(find.textContaining('Parece una fecha'), findsOneWidget);
      await typePin(tester, '482915');
      expect(find.text('Repite tu PIN'), findsOneWidget);
    });

    testWidgets('al cambiarlo tampoco, ni el mismo que ya tenía', (
      tester,
    ) async {
      final container = await pumpApp(
        tester,
        identity: MockIdentityVerifier(latency: Duration.zero),
      );
      // Quien ya tiene uno fácil puede seguir entrando con él.
      await tester.runAsync(
        () => container.read(identityVerifierProvider).setPin('604817'),
      );
      unawaited(container.read(routerProvider).push<void>(Routes.changePin));
      await tester.pumpAndSettle();
      await typePin(tester, '604817');
      await typePin(tester, '000000');
      expect(find.textContaining('Un solo número repetido'), findsOneWidget);
      await typePin(tester, '604817');
      expect(
        find.text('Ese es el PIN que ya tienes. Prueba con otro.'),
        findsOneWidget,
      );
      await typePin(tester, '482915');
      expect(find.text('Repite tu PIN nuevo'), findsOneWidget);
    });
  });

  group('Los intentos se cuentan en un solo sitio', () {
    testWidgets('cerrar la hoja no regala más: al tercero, se bloquea', (
      tester,
    ) async {
      final container = await pumpApp(tester);
      var answer = askIdentity();
      await tester.pumpAndSettle();
      expect(find.textContaining('intento'), findsNothing);
      await typePin(tester, '111111');
      expect(find.textContaining('Te quedan 2 intentos'), findsOneWidget);
      // Ya quedó anotado en el teléfono: cerrar la app tampoco lo borra.
      expect(container.read(sharedPreferencesProvider).getInt('pin_failed'), 1);
      await closeSheet(tester);
      expect(await answer(), isFalse);

      // La hoja nueva ya sabe que falló uno.
      answer = askIdentity();
      await tester.pumpAndSettle();
      expect(find.text('Te quedan 2 intentos.'), findsOneWidget);
      await typePin(tester, '222222');
      expect(find.textContaining('Te queda 1 intento'), findsOneWidget);
      await closeSheet(tester);

      answer = askIdentity(pinOnly: true);
      await tester.pumpAndSettle();
      await typePin(tester, '333333');
      expect(await answer(), isFalse);
      expect(status(container), SessionStatus.locked);
      expect(await container.read(identityVerifierProvider).hasPin(), isFalse);
      // Dice qué pasó, que la plata no se movió y qué hacer.
      expect(find.textContaining('no coincidió 3 veces'), findsOneWidget);
      expect(find.textContaining('No se movió plata'), findsOneWidget);
      expect(find.text('Entrar con mi correo'), findsOneWidget);
      expect(find.byType(NumberPad), findsNothing);
    });

    testWidgets(
      'los del bloqueo, los de confirmar y los de cambiarlo se suman',
      (tester) async {
        final container = await pumpApp(tester, lockOnStart: true);
        await typePin(tester, '111111');
        expect(container.read(pinAttemptsProvider), 1);
        // Entrar bien los perdona.
        await typePin(tester, '123456');
        expect(container.read(pinAttemptsProvider), 0);

        askIdentity();
        await tester.pumpAndSettle();
        await typePin(tester, '111111');
        await closeSheet(tester);
        unawaited(container.read(routerProvider).push<void>(Routes.changePin));
        await tester.pumpAndSettle();
        expect(find.text('Te quedan 2 intentos.'), findsOneWidget);
        await typePin(tester, '222222');
        await closeTask(tester);
        container.read(sessionProvider.notifier).lock();
        await tester.pumpAndSettle();
        await typePin(tester, '333333');
        expect(find.textContaining('no coincidió 3 veces'), findsOneWidget);
      },
    );

    testWidgets('cambiar el PIN también bloquea al tercero', (tester) async {
      final container = await pumpApp(tester, prefs: {'pin_failed': 2});
      unawaited(container.read(routerProvider).push<void>(Routes.changePin));
      await tester.pumpAndSettle();
      await typePin(tester, '111111');
      expect(status(container), SessionStatus.locked);
      expect(find.byType(LockPage), findsOneWidget);
      expect(find.text('Entrar con mi correo'), findsOneWidget);
    });

    testWidgets('la cuenta sobrevive a cerrar la app', (tester) async {
      final container = await pumpApp(tester, prefs: {'pin_failed': 2});
      final answer = askIdentity();
      await tester.pumpAndSettle();
      expect(find.textContaining('Te queda 1 intento'), findsOneWidget);
      await typePin(tester, '123456');
      expect(await answer(), isTrue);
      expect(container.read(pinAttemptsProvider), 0);
    });
  });

  group('La huella al confirmar', () {
    testWidgets('apagada en el perfil, no se ofrece', (tester) async {
      await pumpApp(tester);
      askIdentity();
      await tester.pumpAndSettle();
      expect(find.text('Confirma que eres tú'), findsOneWidget);
      expect(find.text('Usar huella o rostro'), findsNothing);
    });

    testWidgets('encendida, confirma y perdona los errores del PIN', (
      tester,
    ) async {
      final container = await pumpApp(
        tester,
        prefs: {'biometrics_enabled': true, 'pin_failed': 1},
      );
      final answer = askIdentity();
      await tester.pumpAndSettle();
      await tapText(tester, 'Usar huella o rostro');
      expect(await answer(), isTrue);
      expect(container.read(pinAttemptsProvider), 0);
    });

    testWidgets('encendida pero sin lector, tampoco se ofrece', (tester) async {
      await pumpApp(
        tester,
        prefs: {'biometrics_enabled': true},
        identity: NoReader(),
      );
      askIdentity();
      await tester.pumpAndSettle();
      expect(find.text('Usar huella o rostro'), findsNothing);
      await typePin(tester, '123456');
      expect(find.text('Confirma que eres tú'), findsNothing);
    });

    testWidgets('el ícono es el de lo que el teléfono va a pedir', (
      tester,
    ) async {
      for (final (name, platform, bottom, icon, other) in [
        // El que tiene botón de inicio (no reserva nada abajo) trae Touch ID.
        (
          'Face ID',
          TargetPlatform.iOS,
          68,
          AppIcons.face,
          AppIcons.fingerprint,
        ),
        (
          'Touch ID',
          TargetPlatform.iOS,
          0,
          AppIcons.fingerprint,
          AppIcons.face,
        ),
        (
          'Android',
          TargetPlatform.android,
          48,
          AppIcons.fingerprint,
          AppIcons.face,
        ),
      ]) {
        debugDefaultTargetPlatformOverride = platform;
        tester.view.viewPadding = FakeViewPadding(bottom: bottom.toDouble());
        try {
          final container = await pumpApp(
            tester,
            lockOnStart: true,
            identity: PrefersPin(),
            prefs: {'biometrics_enabled': true},
          );
          void expectIcon(String where) {
            expect(find.byIcon(icon), findsOneWidget, reason: where);
            expect(find.byIcon(other), findsNothing, reason: where);
          }

          expectIcon('bloqueo: $name');
          await typePin(tester, '123456');
          askIdentity();
          await tester.pumpAndSettle();
          expectIcon('confirmar: $name');
          await closeSheet(tester);
          unawaited(container.read(routerProvider).push<void>(Routes.profile));
          await tester.pumpAndSettle();
          expectIcon('perfil: $name');
          await tester.pumpWidget(const SizedBox());
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      }
    });

    testWidgets('un monto alto pide el PIN aunque esté encendida', (
      tester,
    ) async {
      await pumpApp(tester, prefs: {'biometrics_enabled': true});
      askIdentity(pinOnly: true);
      await tester.pumpAndSettle();
      expect(find.text('Usar huella o rostro'), findsNothing);
    });
  });

  group('Lo que dice el teléfono', () {
    Future<BiometricResult> ask(FakeSensor sensor) =>
        DeviceIdentityVerifier(auth: sensor).verifyBiometrics('Prueba');

    test('cada falla de la huella tiene su motivo', () async {
      expect(await ask(FakeSensor(answer: true)), BiometricResult.recognized);
      expect(
        await ask(FakeSensor(answer: false)),
        BiometricResult.notRecognized,
      );
      for (final (code, result) in [
        // Tocar "Usar PIN" no es una falla.
        (LocalAuthExceptionCode.userCanceled, BiometricResult.dismissed),
        (
          LocalAuthExceptionCode.noBiometricsEnrolled,
          BiometricResult.notEnrolled,
        ),
        (LocalAuthExceptionCode.noCredentialsSet, BiometricResult.notEnrolled),
        (LocalAuthExceptionCode.temporaryLockout, BiometricResult.lockedOut),
        (LocalAuthExceptionCode.biometricLockout, BiometricResult.lockedOut),
        (LocalAuthExceptionCode.deviceError, BiometricResult.unavailable),
        // Con lector, iPhone dice esto cuando se le negó Face ID a la app.
        (LocalAuthExceptionCode.noBiometricHardware, BiometricResult.denied),
      ]) {
        expect(await ask(FakeSensor(error: code)), result, reason: code.name);
      }
      expect(
        await ask(
          FakeSensor(
            error: LocalAuthExceptionCode.noBiometricHardware,
            hasReader: false,
          ),
        ),
        BiometricResult.noSensor,
      );
    });

    test('un lector sin huellas registradas no se ofrece', () async {
      Future<bool> offered(FakeSensor sensor) =>
          DeviceIdentityVerifier(auth: sensor).hasBiometrics();
      expect(await offered(FakeSensor(answer: true)), isTrue);
      expect(
        await offered(
          FakeSensor(error: LocalAuthExceptionCode.noBiometricsEnrolled),
        ),
        isFalse,
      );
    });
  });

  group('El PIN guardado', () {
    setUp(TestWidgetsFlutterBinding.ensureInitialized);

    test('se revisa, se cambia y se borra', () async {
      FlutterSecureStorage.setMockInitialValues({});
      final identity = DeviceIdentityVerifier();
      expect(await identity.hasPin(), isFalse);
      expect(await identity.checkPin('482915'), isFalse);
      await identity.setPin('482915');
      expect(await identity.checkPin('482915'), isTrue);
      expect(await identity.checkPin('482916'), isFalse);
      // Nunca queda escrito.
      final saved = await const FlutterSecureStorage().readAll();
      expect(saved.values.join(), isNot(contains('482915')));
      await identity.clearPin();
      expect(await identity.hasPin(), isFalse);
    });

    test('el que guardó la versión anterior sigue sirviendo', () async {
      // La sal y la huella, cada una en su sitio.
      FlutterSecureStorage.setMockInitialValues({
        'pin_salt': 'sal',
        'pin_hash': '${sha256.convert(utf8.encode('sal:482915'))}',
      });
      final identity = DeviceIdentityVerifier();
      expect(await identity.hasPin(), isTrue);
      expect(await identity.checkPin('482915'), isTrue);
      expect(await identity.checkPin('111111'), isFalse);
    });

    test('si guardar el nuevo se corta, el de antes sigue sirviendo', () async {
      // Se corte donde se corte: nadie se queda con un PIN a medias.
      for (final writes in [0, 1]) {
        FlutterSecureStorage.setMockInitialValues({});
        await DeviceIdentityVerifier().setPin('482915');
        final identity = DeviceIdentityVerifier(storage: FullVault(writes));
        var saved = true;
        try {
          await identity.setPin('730468');
        } on Object {
          saved = false;
        }
        expect(await identity.checkPin('730468'), saved, reason: '$writes');
        expect(await identity.checkPin('482915'), !saved, reason: '$writes');
      }
    });
  });
}

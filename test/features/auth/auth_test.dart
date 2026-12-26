import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderContainer;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/security/biometrics_pref.dart';
import 'package:inti/core/security/identity.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/auth/data/auth_repository.dart';
import 'package:inti/features/auth/presentation/validators.dart';
import 'package:inti/features/auth/presentation/welcome_page.dart';
import 'package:inti/features/auth/presentation/widgets/access_fields.dart';
import 'package:inti/features/auth/presentation/widgets/story_landscape.dart';

import '../../helpers/actions.dart';
import '../../helpers/pump.dart';

/// Servidor que cuenta lo que se le pide y puede fallar.
class FakeAuth extends MockAuthRepository {
  FakeAuth({this.delay = Duration.zero}) : super(latency: Duration.zero);

  final Duration delay;
  bool offline = false;
  final calls = <String>[];

  Future<void> _call(String name) async {
    calls.add(name);
    await Future<void>.delayed(delay);
    if (offline) throw Exception('sin respuesta');
  }

  @override
  Future<void> startSignUp({
    required String fullName,
    required String email,
    required String password,
    required bool hasBusiness,
  }) async {
    await _call('startSignUp');
    await super.startSignUp(
      fullName: fullName,
      email: email,
      password: password,
      hasBusiness: hasBusiness,
    );
  }

  @override
  Future<void> sendCode(String phone) async {
    await _call('sendCode $phone');
    await super.sendCode(phone);
  }

  @override
  Future<AppUser> signIn({
    required String email,
    required String password,
  }) async {
    await _call('signIn');
    return await super.signIn(email: email, password: password);
  }

  @override
  Future<void> sendPasswordReset(String email) =>
      _call('sendPasswordReset $email');
}

/// Teléfono que no reconoce la huella de quien lo tiene.
class NoFinger extends MockIdentityVerifier {
  NoFinger([this.answer = BiometricResult.notRecognized])
    : super(latency: Duration.zero);

  BiometricResult answer;
  int asked = 0;

  @override
  Future<BiometricResult> verifyBiometrics(String reason) async {
    asked++;
    return answer;
  }
}

/// Almacén seguro dañado: se sabe que hay un PIN, pero no se puede leer.
class BrokenVault extends MockIdentityVerifier {
  BrokenVault() : super(latency: Duration.zero);

  @override
  Future<bool> checkPin(String pin) async => throw Exception('dañado');

  @override
  Future<void> clearPin() async => throw Exception('dañado');
}

/// Almacén seguro que ni siquiera deja saber si hay un PIN, ni guardarlo
/// mientras [stuck].
class LockedVault extends MockIdentityVerifier {
  LockedVault() : super(latency: Duration.zero);

  bool stuck = true;

  @override
  Future<bool> hasPin() async => throw Exception('dañado');

  @override
  Future<void> setPin(String pin) async {
    if (stuck) throw Exception('dañado');
    await super.setPin(pin);
  }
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

/// Abre una pantalla de acceso encima de la bienvenida.
Future<ProviderContainer> openAccess(
  WidgetTester tester,
  String route, {
  FakeAuth? auth,
  IdentityVerifier? identity,
  Size size = const Size(390, 1000),
  double textScale = 1,
  Object? extra,
  Map<String, Object> prefs = const {},
  bool animations = false,
}) async {
  final container = await pumpApp(
    tester,
    signedIn: false,
    size: size,
    textScale: textScale,
    identity: identity,
    prefs: prefs,
    animations: animations,
    overrides: [
      if (auth != null) authRepositoryProvider.overrideWithValue(auth),
    ],
  );
  unawaited(container.read(routerProvider).push<void>(route, extra: extra));
  await tester.pumpAndSettle();
  return container;
}

/// Un teléfono que ya usaba la persona de ese correo.
Map<String, Object> usedBy(String email) => {
  'last_person': '${sha256.convert(utf8.encode(email))}',
};

/// Lo que se le dijo al teléfono sobre guardar la contraseña: `true`, que la
/// ofrezca; `false`, que la olvide.
List<bool> saveRequests(WidgetTester tester) => [
  for (final call in tester.testTextInput.log)
    if (call.method == 'TextInput.finishAutofillContext')
      call.arguments as bool,
];

Future<void> acceptAll(WidgetTester tester) async {
  for (final i in [0, 1]) {
    final box = find.byType(CheckMark).at(i);
    await tester.ensureVisible(box);
    await tester.tap(box);
    await tester.pumpAndSettle();
  }
}

Future<void> fillSignUp(
  WidgetTester tester, {
  String email = 'ana@correo.co',
}) async {
  await writeIn(tester, 'Nombre y apellido', 'Ana Gómez');
  await writeIn(tester, 'Correo', email);
  await writeIn(tester, 'Crea una contraseña', 'Clave2026!');
  await acceptAll(tester);
}

String textIn(WidgetTester tester, int field) =>
    tester.widget<TextField>(find.byType(TextField).at(field)).controller!.text;

/// Si el lector dice [text] por su cuenta cuando aparece o cambia.
bool isLive(WidgetTester tester, String text) => tester
    .getSemantics(find.text(text))
    .getSemanticsData()
    .flagsCollection
    .isLiveRegion;

void main() {
  group('Validaciones', () {
    test('correo, nombre, contraseña y celular', () {
      expect(Validate.email('ana@correo.co'), isNull);
      expect(Validate.email('ana@correo'), isNotNull);
      expect(Validate.name('Ana'), isNotNull);
      expect(Validate.name('Ana Gómez'), isNull);
      expect(Validate.password('1234567'), isNotNull);
      expect(Validate.phone('3105550142'), isNull);
      expect(Validate.phone('+57 310 555 0142'), isNull);
      expect(Validate.phone('6015550142'), isNotNull);
      expect(Validate.formatPhone('3105550142'), '310 555 0142');
      expect(Validate.formatPhone('31055'), '310 55');
    });

    test('fuerza de la contraseña', () {
      expect(PasswordStrength.of('abcdefgh'), PasswordStrength.weak);
      expect(PasswordStrength.of('abcdefgh12'), PasswordStrength.fair);
      expect(PasswordStrength.of('Abcdefgh12!'), PasswordStrength.strong);
    });

    test('el celular se agrupa solo y deja pegar el número con 57', () {
      const f = PhoneInputFormatter();
      TextEditingValue typed(String text, [int? at]) => TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: at ?? text.length),
      );
      String after(String old, String now) =>
          f.formatEditUpdate(typed(old), typed(now)).text;
      expect(after('310', '3105'), '310 5');
      expect(after('', '+57 310 555 0142'), '310 555 0142');
      // Una cifra de más no corre las que ya estaban.
      expect(after('310 555 0142', '310 555 01429'), '310 555 0142');
      // Al corregir en la mitad, el cursor se queda donde iba.
      final mid = f.formatEditUpdate(typed('310 55', 1), typed('3210 55', 2));
      expect(mid.text, '321 055');
      expect(mid.selection.end, 2);
    });
  });

  group('Bienvenida', () {
    testWidgets('dice en qué idea vas y se avanza deslizando o con el botón', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpApp(tester, signedIn: false);
      // Lo que solo hace Inti va de primero: no hay que deslizar para verlo.
      expect(
        find.semantics.byLabel('Idea 1 de 3. Lo que sí puedes gastar'),
        findsOneWidget,
      );
      await tester.fling(
        find.byType(StoryLandscape),
        const Offset(-300, 0),
        900,
      );
      await tester.pumpAndSettle();
      expect(find.semantics.byLabel(RegExp('^Idea 2 de 3')), findsOneWidget);
      expect(find.semantics.byLabel(RegExp('^Idea 1 de 3')), findsNothing);
      await tapNamed(tester, 'Siguiente idea');
      expect(find.semantics.byLabel(RegExp('^Idea 3 de 3')), findsOneWidget);
      await tapNamed(tester, 'Volver a la primera idea');
      expect(find.semantics.byLabel(RegExp('^Idea 1 de 3')), findsOneWidget);
      handle.dispose();
    });

    testWidgets('crear cuenta y entrar siempre están a la vista', (
      tester,
    ) async {
      for (final (size, scale) in const [
        (Size(320, 640), 1.0),
        (Size(844, 390), 1.0),
        (Size(390, 844), 2.0),
        (Size(834, 1194), 1.0),
        // Pantalla dividida, y un teléfono bajito acostado con letra grande.
        (Size(360, 400), 1.0),
        (Size(390, 420), 1.0),
        (Size(412, 450), 1.3),
        (Size(568, 320), 1.3),
      ]) {
        await pumpApp(tester, signedIn: false, size: size, textScale: scale);
        for (final label in ['Crear cuenta', 'Ya tengo cuenta']) {
          expect(
            find.text(label).hitTestable(),
            findsOneWidget,
            reason: '$size',
          );
        }
        // También se puede avanzar sin deslizar.
        expect(find.byTooltip('Siguiente idea').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
        // El titular se ve entero.
        final title = tester.getRect(find.textContaining('Lo que sí'));
        expect(
          tester.getRect(find.byType(StoryLandscape)).top,
          greaterThanOrEqualTo(title.bottom),
          reason: '$size',
        );
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('dice cómo se llama la pantalla', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpApp(tester, signedIn: false);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Bienvenida a Inti')),
        isSemantics(namesRoute: true),
      );
      handle.dispose();
    });

    testWidgets('el paisaje sigue al dedo; con movimiento reducido no', (
      tester,
    ) async {
      Future<double> halfway({required bool reduced}) async {
        await pumpScreen(
          tester,
          Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
              child: const WelcomePage(),
            ),
          ),
        );
        final land = find.byType(StoryLandscape);
        final finger = await tester.startGesture(tester.getCenter(land));
        await finger.moveBy(const Offset(-30, 0));
        await finger.moveBy(const Offset(-60, 0));
        await tester.pump();
        final at = tester.widget<StoryLandscape>(land).at.value;
        await finger.up();
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox());
        return at;
      }

      expect(await halfway(reduced: false), greaterThan(0.1));
      expect(await halfway(reduced: true), 0);
    });
  });

  group('Registro', () {
    testWidgets('completo, en cuatro pasos, hasta entrar a la app', (
      tester,
    ) async {
      final container = await pumpApp(
        tester,
        signedIn: false,
        size: const Size(390, 1000),
      );
      await tapText(tester, 'Crear cuenta');
      expect(find.text('Paso 1 de 4'), findsOneWidget);
      // Sin datos no avanza, dice qué falta y va al primero.
      await tapText(tester, 'Continuar');
      expect(find.text('Escribe tu nombre y tu apellido.'), findsOneWidget);
      expect(find.text('Acepta los términos para continuar.'), findsOneWidget);
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText).first)
            .focusNode
            .hasFocus,
        isTrue,
      );
      await fillSignUp(tester);
      expect(find.text('Contraseña fuerte.'), findsOneWidget);
      await tapText(tester, 'Continuar');

      expect(find.text('Paso 2 de 4'), findsOneWidget);
      await writeIn(tester, 'Celular', '3105550142');
      await tapText(tester, 'Enviar código');

      expect(find.text('Paso 3 de 4'), findsOneWidget);
      expect(
        find.textContaining('+57\u00A0310\u00A0555\u00A00142'),
        findsOneWidget,
      );
      // Se envía solo al completar los seis dígitos.
      await tester.enterText(find.byType(TextField), '111111');
      await tester.pumpAndSettle();
      expect(
        find.text('El código no coincide. Revísalo en el SMS.'),
        findsOneWidget,
      );
      expect(textIn(tester, 0), isEmpty);
      // También pegado con texto alrededor.
      await tester.enterText(find.byType(TextField), 'Inti: 123 456');
      await tester.pumpAndSettle();

      expect(find.text('Paso 4 de 4'), findsOneWidget);
      expect(find.text('Crea tu PIN'), findsOneWidget);
      // La cuenta ya existe: el teléfono ofrece guardar la contraseña.
      expect(saveRequests(tester), [true]);
      await typePin(tester, '482915');
      expect(find.text('Repite tu PIN'), findsOneWidget);
      await typePin(tester, '482915');
      expect(find.text('¿Entrar con huella o rostro?'), findsOneWidget);
      await tapText(tester, 'Usar huella o rostro');
      expect(find.text('Disponible para gastar'), findsOneWidget);
      expect(container.read(biometricsEnabledProvider), isTrue);
      expect(container.read(currentUserProvider).fullName, 'Ana Gómez');
    });

    testWidgets('si se abandona, no se ofrece guardar la contraseña', (
      tester,
    ) async {
      await openAccess(tester, Routes.signUp);
      await fillSignUp(tester);
      await tapText(tester, 'Continuar');
      await goBack(tester);
      await goBack(tester);
      expect(saveRequests(tester), isNot(contains(true)));
    });

    testWidgets('el error del código queda a la vista con el teclado abierto', (
      tester,
    ) async {
      for (final (size, keyboard, scale) in const [
        (Size(320, 568), 253.0, 1.0),
        (Size(375, 667), 260.0, 1.0),
        (Size(390, 844), 336.0, 1.3),
        (Size(360, 640), 270.0, 2.0),
        // Aquí el mensaje mide tres renglones.
        (Size(320, 640), 253.0, 2.0),
      ]) {
        await openAccess(
          tester,
          Routes.signUpCode,
          extra: '3105550142',
          size: size,
          textScale: scale,
          // El mensaje se despliega: hay que seguirlo hasta que termine.
          animations: true,
        );
        tester.view.viewInsets = FakeViewPadding(bottom: keyboard * 2);
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), '111111');
        await tester.pumpAndSettle();
        final message = tester.getRect(
          find.text('El código no coincide. Revísalo en el SMS.'),
        );
        final view = tester.getRect(find.byType(CustomScrollView));
        expect(message.bottom, lessThanOrEqualTo(view.bottom), reason: '$size');
        expect(message.top, greaterThanOrEqualTo(view.top), reason: '$size');
        // Y las casillas, donde se escribe otra vez.
        final slots = tester.getRect(find.byType(TextField));
        expect(slots.top, greaterThanOrEqualTo(view.top), reason: '$size');
        tester.view.viewInsets = FakeViewPadding.zero;
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('el celular se ve entero aunque la letra sea enorme', (
      tester,
    ) async {
      for (final (size, scale) in const [
        (Size(320, 640), 2.0),
        (Size(320, 640), 1.0),
        (Size(390, 844), 2.0),
      ]) {
        await openAccess(
          tester,
          Routes.signUpPhone,
          size: size,
          textScale: scale,
        );
        await writeIn(tester, 'Celular', '3105550142');
        final field = tester.state<EditableTextState>(
          find.byType(EditableText),
        );
        // Lo escrito no es más ancho que el campo: no hay nada escondido.
        expect(
          field.renderEditable.maxScrollExtent,
          0,
          reason: '$size a $scale',
        );
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('"siguiente" en el teclado pasa al campo que sigue', (
      tester,
    ) async {
      await openAccess(tester, Routes.signUp);
      bool focused(int i) => tester
          .widget<EditableText>(find.byType(EditableText).at(i))
          .focusNode
          .hasFocus;
      await tester.showKeyboard(find.byType(TextField).first);
      for (final next in [1, 2]) {
        await tester.testTextInput.receiveAction(TextInputAction.next);
        await tester.pumpAndSettle();
        expect(focused(next), isTrue);
      }
      // Al final guarda el teclado y deja ver lo que falta.
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(focused(2), isFalse);
    });

    testWidgets('volver no borra lo escrito', (tester) async {
      await openAccess(tester, Routes.signUp);
      await fillSignUp(tester);
      await tapText(tester, 'Continuar');
      await writeIn(tester, 'Celular', '3105550142');
      await goBack(tester);
      expect(textIn(tester, 0), 'Ana Gómez');
      expect(textIn(tester, 2), 'Clave2026!');
      // El celular tampoco, ni los datos al salir a la bienvenida.
      await tapText(tester, 'Continuar');
      expect(textIn(tester, 0), '310 555 0142');
      await goBack(tester);
      await goBack(tester);
      await tapText(tester, 'Crear cuenta');
      expect(textIn(tester, 0), 'Ana Gómez');
      expect(textIn(tester, 1), 'ana@correo.co');
      expect(textIn(tester, 2), isEmpty);
    });

    testWidgets('dos toques seguidos crean una sola cuenta', (tester) async {
      final auth = FakeAuth(delay: const Duration(milliseconds: 300));
      await openAccess(tester, Routes.signUp, auth: auth);
      await fillSignUp(tester);
      await tester.tap(find.text('Continuar'));
      await tester.pump();
      await tester.tap(find.text('Revisando tus datos…'));
      await tester.pumpAndSettle();
      expect(auth.calls, ['startSignUp']);
    });

    testWidgets('si se pierde la respuesta, lo dice y no borra nada', (
      tester,
    ) async {
      final auth = FakeAuth()..offline = true;
      await openAccess(tester, Routes.signUp, auth: auth);
      await fillSignUp(tester);
      await tapText(tester, 'Continuar');
      expect(
        find.textContaining('No pudimos crear tu cuenta.'),
        findsOneWidget,
      );
      expect(textIn(tester, 0), 'Ana Gómez');
      auth.offline = false;
      await tapText(tester, 'Continuar');
      expect(find.text('Tu celular'), findsOneWidget);
    });

    testWidgets('un correo con cuenta lleva a entrar con él', (tester) async {
      await openAccess(tester, Routes.signUp);
      await fillSignUp(tester, email: 'ya@existe.co');
      await tapText(tester, 'Continuar');
      expect(find.text('Ya hay una cuenta con este correo.'), findsOneWidget);
      await tapText(tester, 'Entrar con este correo');
      expect(find.text('Hola de nuevo'), findsOneWidget);
      expect(textIn(tester, 0), 'ya@existe.co');
    });

    testWidgets('sin número, el paso del código vuelve a pedirlo', (
      tester,
    ) async {
      await openAccess(tester, Routes.signUpCode);
      expect(find.text('Tu celular'), findsOneWidget);
      expect(find.text('Escribe el código'), findsNothing);
    });

    testWidgets('pedir otro código después de 30 segundos y corregir', (
      tester,
    ) async {
      final auth = FakeAuth();
      await openAccess(tester, Routes.signUpPhone, auth: auth);
      await writeIn(tester, 'Celular', '3105550142');
      await tapText(tester, 'Enviar código');
      expect(find.text('Pedir otro código'), findsNothing);
      expect(find.textContaining('Pide otro en 30 s'), findsOneWidget);
      for (var s = 0; s < 30; s++) {
        await tester.pump(const Duration(seconds: 1));
      }
      await tapText(tester, 'Pedir otro código');
      expect(find.text('Te enviamos un código nuevo'), findsOneWidget);
      expect(auth.calls, ['sendCode 310 555 0142', 'sendCode 310 555 0142']);
      await tapText(tester, 'Corregir el número');
      expect(textIn(tester, 0), '310 555 0142');
    });

    testWidgets('un PIN que no coincide se repite o se cambia', (tester) async {
      final handle = tester.ensureSemantics();
      await openAccess(tester, Routes.createPin);
      expect(isLive(tester, 'Crea tu PIN'), isFalse);
      await typePin(tester, '482915');
      // El lector oye que ahora hay que repetirlo, sin que nadie toque.
      expect(isLive(tester, 'Repite tu PIN'), isTrue);
      await typePin(tester, '482914');
      expect(
        find.text('No coincide con el primero. Escríbelo otra vez.'),
        findsOneWidget,
      );
      await tapText(tester, 'Crear otro PIN');
      expect(find.text('Crea tu PIN'), findsOneWidget);
      handle.dispose();
    });
  });

  group('Entrar', () {
    testWidgets('en su teléfono, que ya tiene su PIN, entra directo', (
      tester,
    ) async {
      await openAccess(tester, Routes.signIn, prefs: usedBy('ana@correo.co'));
      // Las mayúsculas y los espacios no la hacen otra persona.
      await writeIn(tester, 'Correo', ' Ana@correo.co ');
      await writeIn(tester, 'Contraseña', 'Clave2026!');
      await tapText(tester, 'Entrar');
      expect(find.text('Disponible para gastar'), findsOneWidget);
      expect(saveRequests(tester).first, isTrue);
    });

    testWidgets('un PIN de otra persona, o de antes de reinstalar, no sirve', (
      tester,
    ) async {
      for (final prefs in [usedBy('otra@correo.co'), <String, Object>{}]) {
        final container = await openAccess(tester, Routes.signIn, prefs: prefs);
        await writeIn(tester, 'Correo', 'ana@correo.co');
        await writeIn(tester, 'Contraseña', 'Clave2026!');
        await tapText(tester, 'Entrar');
        expect(find.text('Crea tu PIN'), findsOneWidget);
        expect(container.read(sessionProvider).status, SessionStatus.signedOut);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('si el teléfono no puede leer el PIN lo dice y se crea otro', (
      tester,
    ) async {
      final identity = LockedVault();
      await openAccess(
        tester,
        Routes.signIn,
        identity: identity,
        prefs: usedBy('ana@correo.co'),
      );
      await writeIn(tester, 'Correo', 'ana@correo.co');
      await writeIn(tester, 'Contraseña', 'Clave2026!');
      await tapText(tester, 'Entrar');
      expect(tester.takeException(), isNull);
      expect(find.textContaining('No pudimos leer el PIN'), findsOneWidget);
      expect(find.text('Crea tu PIN'), findsOneWidget);
      // Si tampoco lo puede guardar, dice qué hacer y deja intentar otra vez.
      await typePin(tester, '482915');
      await typePin(tester, '482915');
      expect(
        find.textContaining('reinícialo y entra con tu correo'),
        findsOneWidget,
      );
      identity.stuck = false;
      await typePin(tester, '482915');
      await tapText(tester, 'Ahora no');
      expect(find.text('Disponible para gastar'), findsOneWidget);
    });

    testWidgets('en un teléfono nuevo primero crea su PIN', (tester) async {
      await openAccess(
        tester,
        Routes.signIn,
        identity: MockIdentityVerifier(latency: Duration.zero, withPin: false),
      );
      await writeIn(tester, 'Correo', 'ana@correo.co');
      await writeIn(tester, 'Contraseña', 'Clave2026!');
      await tapText(tester, 'Entrar');
      expect(find.text('Crea tu PIN'), findsOneWidget);
      // No es un registro: no hay pasos.
      expect(find.text('Paso 4 de 4'), findsNothing);
    });

    testWidgets('una contraseña equivocada se explica sin decir cuál dato es', (
      tester,
    ) async {
      await openAccess(tester, Routes.signIn);
      await writeIn(tester, 'Correo', 'ana@correo.co');
      await writeIn(tester, 'Contraseña', 'error1234');
      await tapText(tester, 'Entrar');
      expect(
        find.text('El correo o la contraseña no coinciden.'),
        findsOneWidget,
      );
      // Al corregir, el error se va.
      await writeIn(tester, 'Contraseña', 'error12345');
      expect(
        find.text('El correo o la contraseña no coinciden.'),
        findsNothing,
      );
    });

    testWidgets('la contraseña se puede ver', (tester) async {
      await openAccess(tester, Routes.signIn);
      bool hidden() =>
          tester.widget<TextField>(find.byType(TextField).at(1)).obscureText;
      expect(hidden(), isTrue);
      await tapNamed(tester, 'Mostrar contraseña');
      expect(hidden(), isFalse);
      await tapNamed(tester, 'Ocultar contraseña');
      expect(hidden(), isTrue);
    });

    testWidgets('recuperar la contraseña no dice si el correo existe', (
      tester,
    ) async {
      final auth = FakeAuth();
      await openAccess(tester, Routes.signIn, auth: auth);
      await writeIn(tester, 'Correo', 'ana@correo.co');
      await tapText(tester, '¿Olvidaste tu contraseña?');
      // El correo ya viene escrito.
      await tapText(tester, 'Enviar enlace');
      expect(auth.calls, ['sendPasswordReset ana@correo.co']);
      expect(
        find.textContaining('Si ana@\u200Bcorreo.co tiene una cuenta'),
        findsOneWidget,
      );
      await tapText(tester, 'Volver a entrar');
      expect(find.text('Hola de nuevo'), findsOneWidget);
    });

    testWidgets('al enviar el enlace el lector lo dice solo', (tester) async {
      final handle = tester.ensureSemantics();
      await openAccess(tester, Routes.resetPassword);
      await writeIn(tester, 'Correo', 'ana@correo.co');
      await tapText(tester, 'Enviar enlace');
      expect(isLive(tester, 'Revisa tu correo'), isTrue);
      handle.dispose();
    });

    testWidgets('al volver de recuperar no queda el error ni la contraseña', (
      tester,
    ) async {
      await openAccess(tester, Routes.signIn);
      await writeIn(tester, 'Correo', 'ana@correo.co');
      await writeIn(tester, 'Contraseña', 'error1234');
      await tapText(tester, 'Entrar');
      const rejected = 'El correo o la contraseña no coinciden.';
      expect(find.text(rejected), findsOneWidget);
      await tapText(tester, '¿Olvidaste tu contraseña?');
      await writeIn(tester, 'Correo', 'ana.gomez@correo.co');
      await tapText(tester, 'Enviar enlace');
      await tapText(tester, 'Volver a entrar');
      expect(find.text(rejected), findsNothing);
      expect(textIn(tester, 0), 'ana.gomez@correo.co');
      expect(textIn(tester, 1), isEmpty);
    });

    testWidgets('no se puede entrar a la app sin sesión', (tester) async {
      final container = await pumpApp(tester, signedIn: false);
      container.read(routerProvider).go(Routes.accounts);
      await tester.pumpAndSettle();
      expect(find.byType(WelcomePage), findsOneWidget);
      expect(container.read(sessionProvider).status, SessionStatus.signedOut);
    });
  });

  group('Bloqueo', () {
    Future<ProviderContainer> locked(
      WidgetTester tester, {
      IdentityVerifier? identity,
      Map<String, Object> prefs = const {},
    }) => pumpApp(
      tester,
      lockOnStart: true,
      size: const Size(390, 1000),
      identity: identity,
      prefs: prefs,
    );

    SessionStatus status(ProviderContainer c) => c.read(sessionProvider).status;

    testWidgets('al abrir pide el PIN y lo acepta', (tester) async {
      final container = await locked(tester);
      expect(find.text('Escribe tu PIN para entrar.'), findsOneWidget);
      await typePin(tester, '123456');
      expect(status(container), SessionStatus.unlocked);
      expect(find.text('Disponible para gastar'), findsOneWidget);
    });

    testWidgets('tres PIN equivocados: lo explica y lleva a entrar', (
      tester,
    ) async {
      final container = await locked(tester);
      await typePin(tester, '000000');
      expect(
        find.text('El PIN no coincide. Te quedan 2 intentos.'),
        findsOneWidget,
      );
      await typePin(tester, '000000');
      // Se dice antes qué pasa si falla otra vez.
      expect(
        find.text(
          'El PIN no coincide. Te queda 1 intento: si falla, entras con tu '
          'correo.',
        ),
        findsOneWidget,
      );
      await typePin(tester, '000000');
      expect(find.textContaining('siguen guardados'), findsOneWidget);
      // El PIN ya no sirve, aunque se cierre la app aquí.
      expect(await container.read(identityVerifierProvider).hasPin(), isFalse);
      await tapText(tester, 'Entrar con mi correo');
      expect(status(container), SessionStatus.signedOut);
      expect(find.text('Hola de nuevo'), findsOneWidget);
      expect(textIn(tester, 0), testUser.email);
      await goBack(tester);
      expect(find.byType(WelcomePage), findsOneWidget);
    });

    testWidgets('cerrar y abrir la app no regala intentos', (tester) async {
      await locked(tester, prefs: {'pin_failed': 2});
      await typePin(tester, '000000');
      expect(find.text('Entrar con mi correo'), findsOneWidget);
      // Ni siquiera cerrándola en la pantalla que lo explica.
      await tester.pumpWidget(const SizedBox());
      await locked(tester, prefs: {'pin_failed': 3});
      expect(find.byType(NumberPad), findsNothing);
      expect(find.textContaining('no coincidió 3 veces'), findsOneWidget);
    });

    testWidgets('si el teléfono no puede leer el PIN, no se queda trabado', (
      tester,
    ) async {
      await locked(tester, identity: BrokenVault());
      await typePin(tester, '123456');
      expect(
        find.text('No pudimos revisar tu PIN. Escríbelo otra vez.'),
        findsOneWidget,
      );
      // Siempre queda la salida.
      await tapText(tester, 'Cerrar sesión');
      await tester.tap(find.widgetWithText(FilledButton, 'Cerrar sesión'));
      await tester.pumpAndSettle();
      expect(find.byType(WelcomePage), findsOneWidget);
    });

    testWidgets('sin PIN en el teléfono no pide uno imposible', (tester) async {
      await locked(
        tester,
        identity: MockIdentityVerifier(latency: Duration.zero, withPin: false),
      );
      expect(find.byType(NumberPad), findsNothing);
      expect(find.text('Entrar con mi correo'), findsOneWidget);
    });

    testWidgets('si la huella no va a servir, dice por qué y no la ofrece', (
      tester,
    ) async {
      final identity = NoFinger(BiometricResult.notEnrolled);
      await locked(
        tester,
        identity: identity,
        prefs: {'biometrics_enabled': true},
      );
      expect(find.textContaining('ya no tiene ninguna huella'), findsOneWidget);
      expect(find.text('Usar huella o rostro'), findsNothing);
    });

    testWidgets(
      'elegir "Usar PIN" en la pregunta del teléfono no es un error',
      (tester) async {
        await locked(
          tester,
          identity: NoFinger(BiometricResult.dismissed),
          prefs: {'biometrics_enabled': true},
        );
        expect(find.textContaining('reconocerte'), findsNothing);
        expect(find.text('Usar huella o rostro'), findsOneWidget);
      },
    );

    testWidgets('al agotar los intentos el lector lo dice solo', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await locked(tester, prefs: {'pin_failed': 2});
      expect(find.textContaining('Te queda 1 intento'), findsOneWidget);
      await typePin(tester, '000000');
      expect(isLive(tester, 'Entra con tu correo'), isTrue);
      handle.dispose();
    });

    testWidgets('girar el teléfono a mitad del PIN no borra lo escrito', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final container = await locked(tester);
      Future<void> turn(Size size) async {
        tester.view.physicalSize = size * 2;
        await tester.pumpAndSettle();
      }

      for (final (route, pin) in [
        (null, '123456'),
        (Routes.changePin, '123456'),
      ]) {
        if (route != null) {
          unawaited(container.read(routerProvider).push<void>(route));
        }
        await turn(const Size(390, 844));
        for (final d in pin.substring(0, 3).split('')) {
          await tester.tap(
            find.descendant(of: find.byType(NumberPad), matching: find.text(d)),
          );
          await tester.pumpAndSettle();
        }
        await turn(const Size(844, 390));
        expect(find.bySemanticsLabel('PIN: 3 de 6 dígitos'), findsOneWidget);
        await turn(const Size(390, 844));
        expect(find.bySemanticsLabel('PIN: 3 de 6 dígitos'), findsOneWidget);
        await typePin(tester, pin.substring(3));
      }
      expect(status(container), SessionStatus.unlocked);
      expect(find.text('Crea tu PIN nuevo'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('pide la huella sola y, si falla, deja el PIN', (tester) async {
      final identity = NoFinger();
      final container = await locked(
        tester,
        identity: identity,
        prefs: {'biometrics_enabled': true},
      );
      expect(identity.asked, 1);
      expect(
        find.text('No pudimos reconocerte. Escribe tu PIN.'),
        findsOneWidget,
      );
      await tapText(tester, 'Usar huella o rostro');
      expect(identity.asked, 2);
      await typePin(tester, '123456');
      expect(status(container), SessionStatus.unlocked);
    });

    testWidgets('con la huella activada entra sin escribir', (tester) async {
      final container = await locked(
        tester,
        prefs: {'biometrics_enabled': true},
      );
      expect(status(container), SessionStatus.unlocked);
    });

    testWidgets('cerrar sesión pregunta y dice qué se conserva', (
      tester,
    ) async {
      final container = await locked(tester);
      // Lejos del teclado.
      expect(
        tester.getBottomLeft(find.text('Cerrar sesión')).dy,
        lessThan(tester.getTopLeft(find.byType(NumberPad)).dy - 200),
      );
      await tapText(tester, 'Cerrar sesión');
      expect(find.textContaining('siguen guardados'), findsOneWidget);
      await tapText(tester, 'Seguir en Inti');
      expect(status(container), SessionStatus.locked);
      await tapText(tester, 'Cerrar sesión');
      await tester.tap(find.widgetWithText(FilledButton, 'Cerrar sesión'));
      await tester.pumpAndSettle();
      expect(find.byType(WelcomePage), findsOneWidget);
    });

    testWidgets('si olvidó el PIN entra con su correo', (tester) async {
      await locked(tester);
      expect(find.text('Olvidé mi PIN'), findsNothing);
      await typePin(tester, '000000');
      await tapText(tester, 'Olvidé mi PIN');
      await tapText(tester, 'Entrar con mi correo');
      expect(find.text('Hola de nuevo'), findsOneWidget);
    });

    testWidgets('la hora y los botones de Android se leen de día y de noche', (
      tester,
    ) async {
      for (final (mode, ink, onGround) in [
        (ThemeMode.light, Brightness.dark, Brightness.light),
        (ThemeMode.dark, Brightness.light, Brightness.dark),
      ]) {
        await pumpApp(tester, mode: mode, lockOnStart: true);
        await tester.pump();
        var style = SystemChrome.latestStyle!;
        expect(style.statusBarIconBrightness, ink);
        expect(style.systemNavigationBarIconBrightness, ink);
        await tester.pumpWidget(const SizedBox());
        // En la bienvenida los botones quedan sobre la tierra, al revés.
        await pumpApp(tester, mode: mode, signedIn: false);
        await tester.pump();
        style = SystemChrome.latestStyle!;
        expect(style.statusBarIconBrightness, ink);
        expect(style.systemNavigationBarIconBrightness, onGround);
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  group('Capturas y accesibilidad', () {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('bienvenida y desbloqueo (${mode.name})', (tester) async {
        final handle = tester.ensureSemantics();
        await pumpApp(tester, mode: mode, signedIn: false);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/welcome_${mode.name}.png'),
        );
        await expectAccessible(tester);
        await tester.pumpWidget(const SizedBox());
        await pumpApp(tester, mode: mode, lockOnStart: true);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/lock_${mode.name}.png'),
        );
        await expectAccessible(tester);
        handle.dispose();
      });
    }

    testWidgets('registro, código y entrar', (tester) async {
      final handle = tester.ensureSemantics();
      final container = await pumpApp(
        tester,
        signedIn: false,
        // Alto: lo que tapa el pie no se puede medir.
        size: const Size(390, 1000),
      );
      final router = container.read(routerProvider);
      for (final (route, extra, name) in [
        (Routes.signUp, null, 'sign_up'),
        (Routes.signUpCode, '3105550142', 'sign_up_code'),
        (Routes.signIn, null, 'sign_in'),
      ]) {
        unawaited(router.push<void>(route, extra: extra));
        await tester.pumpAndSettle();
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/$name.png'),
        );
        await expectAccessible(tester);
        await goBack(tester);
      }
      handle.dispose();
    });

    testWidgets('acceso con texto al 200 %', (tester) async {
      await pumpApp(
        tester,
        signedIn: false,
        textScale: 2,
        size: const Size(390, 1400),
      );
      expect(tester.takeException(), isNull);
      await tapText(tester, 'Crear cuenta');
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/sign_up_text200.png'),
      );
    });
  });
}

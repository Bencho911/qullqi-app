import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/api/api_client.dart';
import 'package:inti/core/api/api_config.dart';
import 'package:inti/core/api/copy_store.dart';
import 'package:inti/core/api/json.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/data/latency.dart';
import 'package:inti/core/security/identity.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/storage/prefs.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_server.dart';
import 'pump.dart';

/// Un teléfono con Inti, que habla con [server]. Recuerda lo que la app guarda,
/// así que se puede cerrar y volver a abrir.
///
/// ```dart
/// final phone = FakePhone(server);
/// await phone.signIn(ana);                 // ya había entrado aquí
/// final app = await phone.open(tester);    // abre la app
/// await phone.close(tester);
/// server.offline = true;
/// await phone.open(tester);                // sin red, ve su copia
/// ```
///
/// Sin pantallas, con [run] basta un `test`.
class FakePhone {
  FakePhone(this.server);

  final FakeServer server;

  /// El almacén seguro.
  final vault = MemoryVault();

  /// La copia del servidor.
  final copy = MemoryCopyStore();

  /// Las preferencias.
  final prefs = <String, Object>{};

  late IdentityVerifier identity = MockIdentityVerifier(
    latency: Duration.zero,
    withPin: false,
  );

  ProviderContainer? _app;

  List<Override> get overrides => [
    apiBaseUrlProvider.overrideWithValue(Uri.parse('https://api.inti.app')),
    httpClientProvider.overrideWithValue(server.client),
    secureStorageProvider.overrideWithValue(vault),
    copyStoreProvider.overrideWithValue(copy),
  ];

  /// Deja abierta la sesión de [who], como si hubiera entrado antes. Con
  /// [withCopy], ya había bajado sus datos.
  Future<void> signIn(FakePerson who, {bool withCopy = true}) async {
    identity = MockIdentityVerifier(latency: Duration.zero);
    final session = who.openSession(
      installationId: vault.values['installation_id'],
      name: 'Teléfono Android',
    );
    final app = await run();
    await enter(app, session);
    if (!withCopy) copy.saved = null;
    await stop();
  }

  /// Entra con lo que respondió el servidor al abrir la sesión.
  static Future<void> enter(ProviderContainer app, Json session) async {
    app.read(sessionProvider);
    // Al abrir, la app se deshace de una sesión que no sea de nadie.
    await _settle();
    await app.read(apiClientProvider)!.openSession(session);
    await app
        .read(sessionProvider.notifier)
        .open(AppUser.fromServer(session['user']! as Json));
    await _settle();
  }

  /// Lo que quedó por hacer sin que pase el tiempo: en una prueba de pantallas
  /// el reloj solo corre con `pump`.
  static Future<void> _settle() async {
    for (var i = 0; i < 100; i++) {
      await Future<void>.value();
    }
  }

  /// Un contenedor con lo de este teléfono, sin pantallas.
  Future<ProviderContainer> run() async {
    await stop();
    SharedPreferences.setMockInitialValues({...prefs});
    return _app = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        sharedPreferencesProvider.overrideWithValue(
          await SharedPreferences.getInstance(),
        ),
        clockProvider.overrideWithValue(() => testNow),
        mockLatencyProvider.overrideWithValue(Duration.zero),
        identityVerifierProvider.overrideWithValue(identity),
        ...overrides,
      ],
    );
  }

  /// Abre la app.
  Future<ProviderContainer> open(
    WidgetTester tester, {
    bool locked = false,
    Size size = const Size(390, 1000),
    List<Override> overrides = const [],
    DateTime Function()? clock,
    bool settle = true,
  }) async {
    await stop();
    return _app = await pumpApp(
      tester,
      signedIn: false,
      lockOnStart: locked,
      size: size,
      prefs: prefs,
      identity: identity,
      clock: clock,
      overrides: [...this.overrides, ...overrides],
      settle: settle,
    );
  }

  /// Cierra la app. Lo que guardó se queda en el teléfono.
  Future<void> close(WidgetTester tester) async {
    await stop();
    await tester.pumpWidget(const SizedBox.shrink());
  }

  Future<void> stop() async {
    final app = _app;
    if (app == null) return;
    _app = null;
    final saved = app.read(sharedPreferencesProvider);
    prefs
      ..clear()
      ..addAll({
        for (final key in saved.getKeys())
          key: switch (saved.get(key)) {
            // Se vuelve a leer como lista de textos.
            final List<Object?> list => list.cast<String>(),
            final value => value!,
          },
      });
    app.dispose();
  }
}

/// El almacén seguro, en memoria. Con [broken] no deja leer ni guardar; con
/// [full], solo leer.
class MemoryVault extends FlutterSecureStorage {
  MemoryVault();

  final values = <String, String>{};
  bool broken = false;
  bool full = false;

  void _check() {
    if (broken) throw Exception('almacén dañado');
  }

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    _check();
    return values[key];
  }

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
    _check();
    if (full) throw Exception('almacén lleno');
    value == null ? values.remove(key) : values[key] = value;
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    _check();
    values.remove(key);
  }
}

/// La copia guardada, en memoria.
class MemoryCopyStore implements CopyStore {
  Json? saved;

  @override
  Future<Json?> read() async => saved;

  @override
  Future<void> write(Json copy) async => saved = copy;

  @override
  Future<void> delete() async => saved = null;
}

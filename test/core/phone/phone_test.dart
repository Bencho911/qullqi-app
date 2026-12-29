import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/phone/phone_settings.dart';
import 'package:inti/core/storage/prefs.dart';
import 'package:inti/core/theme/theme_mode.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _channel = MethodChannel('co.inti.app/telefono');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];

  void answer(Future<Object?>? Function(MethodCall call) handler) =>
      messenger.setMockMethodCallHandler(_channel, (call) {
        calls.add(call);
        return handler(call);
      });

  setUp(calls.clear);
  tearDown(() => messenger.setMockMethodCallHandler(_channel, null));

  test('abre los ajustes de Inti, o directo los avisos', () async {
    answer((_) async => true);
    const phone = NativePhoneSettings();
    expect(await phone.open(), isTrue);
    expect(await phone.open(notifications: true), isTrue);
    expect(calls.map((c) => (c.method, c.arguments)), [
      ('ajustes', null),
      ('ajustes', 'avisos'),
    ]);
  });

  test('si el teléfono no deja, lo dice en vez de fallar', () async {
    const phone = NativePhoneSettings();
    expect(await phone.open(), isFalse, reason: 'sin quien lo atienda');
    answer((_) async => throw PlatformException(code: 'no'));
    expect(await phone.open(), isFalse);
  });

  test('al cambiar la apariencia, el arranque también la recuerda', () async {
    answer((_) async => null);
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(
          await SharedPreferences.getInstance(),
        ),
      ],
    );
    addTearDown(container.dispose);
    unawaited(
      container.read(themeModeProvider.notifier).select(ThemeMode.dark),
    );
    await pumpEventQueue();
    expect(calls.single.method, 'tema');
    expect(calls.single.arguments, 'dark');
  });
}

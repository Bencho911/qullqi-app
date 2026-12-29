import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/session/forget_person.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/storage/prefs.dart';
import 'package:inti/features/bank_notices/data/bank_notice_reader.dart';
import 'package:inti/features/bank_notices/data/mock_bank_notice_reader.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _channel = MethodChannel('co.inti.app/avisos');

const _ana = AppUser(
  fullName: 'Ana Rojas',
  email: 'ana@correo.co',
  phone: '3105550142',
  hasBusiness: false,
);

const _luis = AppUser(
  fullName: 'Luis Peña',
  email: 'luis@correo.co',
  phone: '3105550143',
  hasBusiness: false,
);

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

  group('En Android', () {
    test('dice cómo va, tal como lo cuenta el lector', () async {
      answer(
        (_) async => {
          'support': 'yes',
          'status': 'ok',
          'owner': 'ana',
          'rejected': null,
          'pending': 3,
          'gaps': 1,
          'covered': 2,
          'checkedAt': 1793040300123,
          'noticeAt': null,
          'catalogVersion': 12,
        },
      );
      final reader = NativeBankNoticeReader();
      final now = await reader.state();
      expect(now.support, ReaderSupport.yes);
      expect(now.status, ReaderStatus.ok);
      expect(now.works, isTrue);
      expect(now.owner, 'ana');
      expect((now.pending, now.gaps, now.covered), (3, 1, 2));
      expect(now.checkedAt, DateTime.fromMillisecondsSinceEpoch(1793040300123));
      expect(now.noticeAt, isNull);
      expect(now.catalogVersion, 12);
      await reader.test();
      expect(calls.map((c) => c.method), ['estado', 'probar']);
    });

    test('nunca dice que funciona si no está probado', () async {
      Future<BankReaderState> withThis(Map<String, Object?> map) {
        answer((_) async => {'support': 'yes', 'owner': 'ana', ...map});
        return NativeBankNoticeReader().state();
      }

      expect((await withThis({'status': 'ok'})).works, isTrue);
      for (final status in ['unproven', 'deaf', 'no_access', 'nuevo', null]) {
        expect(
          (await withThis({'status': status})).works,
          isFalse,
          reason: '$status',
        );
      }
      expect(
        (await withThis({'status': 'ok', 'owner': null})).works,
        isFalse,
        reason: 'apagado',
      );
      expect(
        (await withThis({'status': 'ok', 'rejected': 'device_unknown'})).works,
        isFalse,
        reason: 'el servidor no lo recibe',
      );
      expect(
        (await withThis({'support': 'low_memory'})).support,
        ReaderSupport.lowMemory,
      );
      expect(
        (await withThis({'support': 'work_profile'})).support,
        ReaderSupport.workProfile,
      );
    });

    test('pide lo que hace falta con los nombres que espera', () async {
      answer(
        (call) async => switch (call.method) {
          'permiso' => true,
          'desvincular' => 4,
          'catalogo' => 13,
          _ => null,
        },
      );
      final reader = NativeBankNoticeReader();
      expect(await reader.openPermission(), isTrue);
      await reader.link(
        server: 'https://api.inti.co',
        device: 'd1',
        secret: 's1',
        owner: 'ana',
      );
      expect(await reader.stop(), 4);
      expect(await reader.stop(erase: true), 4);
      expect(await reader.useCatalog('{"version":13}'), 13);
      expect(calls.map((c) => c.method), [
        'permiso',
        'vincular',
        'desvincular',
        'desvincular',
        'catalogo',
      ]);
      expect(calls.map((c) => c.arguments), [
        null,
        {
          'server': 'https://api.inti.co',
          'device': 'd1',
          'secret': 's1',
          'owner': 'ana',
        },
        {'erase': false},
        {'erase': true},
        '{"version":13}',
      ]);
    });

    test('si no quedó leyendo, falla en vez de callarse', () async {
      answer((_) async => throw PlatformException(code: 'lector'));
      final reader = NativeBankNoticeReader();
      await expectLater(reader.state(), throwsA(isA<PlatformException>()));
      await expectLater(
        reader.link(server: 's', device: 'd', secret: 'x', owner: 'ana'),
        throwsA(isA<PlatformException>()),
      );
      await expectLater(reader.stop(), throwsA(isA<PlatformException>()));
    });

    test('avisa cuando el servidor recibió un lote', () async {
      final reader = NativeBankNoticeReader();
      final received = <int>[];
      final sub = reader.delivered.listen(received.add);
      addTearDown(sub.cancel);
      for (final count in [2, 50]) {
        await messenger.handlePlatformMessage(
          _channel.name,
          _channel.codec.encodeMethodCall(MethodCall('entregado', count)),
          null,
        );
      }
      expect(received, [2, 50]);
    });

    test('habla con las mismas palabras que el lado de Kotlin', () {
      const kotlin =
          'android/app/src/main/kotlin/co/inti/app/capture/CaptureBridge.kt';
      const dart = 'lib/features/bank_notices/data/bank_notice_reader.dart';
      final native = File(kotlin).readAsStringSync();
      final app = File(dart).readAsStringSync();
      expect(native, contains('"${_channel.name}"'));
      final methods = {
        for (final m in RegExp(
          r"(?:invokeMethod<\w+>|_ask)\(\s*'(\w+)'",
        ).allMatches(app))
          m[1]!,
      };
      expect(methods, hasLength(7));
      // Pegar un aviso solo hace falta en iPhone.
      for (final method in methods.difference({'pegar'})) {
        expect(native, contains('"$method" ->'));
      }
      expect(native, contains('invokeMethod("entregado"'));
      final fields = {
        for (final m in RegExp(
          r"(?:map\[|time\(|count\()'(\w+)'",
        ).allMatches(app))
          m[1]!,
      };
      expect(fields, hasLength(10));
      for (final field in fields) {
        expect(native, contains('"$field" to'));
      }
    });
  });

  group('Donde no se puede', () {
    test('lo dice, y no deja creer que quedó leyendo', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final reader = container.read(bankNoticeReaderProvider);
      expect((await reader.state()).support, ReaderSupport.unavailable);
      expect((await reader.test()).works, isFalse);
      expect(await reader.openPermission(), isFalse);
      expect(await reader.stop(), 0);
      await expectLater(
        reader.link(server: 's', device: 'd', secret: 'x', owner: 'ana'),
        throwsUnsupportedError,
      );
    });
  });

  test('el permiso se vuelve a mirar al regresar a Inti', () async {
    final reader = MockBankNoticeReader();
    final container = ProviderContainer(
      overrides: [bankNoticeReaderProvider.overrideWithValue(reader)],
    );
    addTearDown(container.dispose);
    final sub = container.listen(bankReaderStateProvider, (_, _) {});
    addTearDown(sub.close);
    Future<ReaderStatus> seen() async =>
        (await container.read(bankReaderStateProvider.future)).status;

    expect(await seen(), ReaderStatus.noAccess);
    // La persona sale a los ajustes, da el permiso y vuelve.
    reader.allow();
    [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ].forEach(
      TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged,
    );
    await pumpEventQueue();
    expect(await seen(), ReaderStatus.ok);
  });

  group('La lectura es de una sola persona', () {
    late List<bool> stops;
    late bool fails;

    Future<ProviderContainer> phone() async {
      stops = [];
      fails = false;
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(
            await SharedPreferences.getInstance(),
          ),
          stopReadingProvider.overrideWithValue(({erase = false}) async {
            if (fails) throw PlatformException(code: 'lector');
            stops.add(erase);
          }),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    test(
      'al cerrar la sesión se apaga, y a quien vuelve no se le borra',
      () async {
        final container = await phone();
        final session = container.read(sessionProvider.notifier);
        await session.open(_ana);
        stops.clear();
        await session.signOut();
        expect(stops, [false]);
        await session.open(_ana);
        expect(stops, [false]);
      },
    );

    test('si entra otra, primero se borra lo de la anterior', () async {
      final container = await phone();
      final session = container.read(sessionProvider.notifier);
      await session.open(_ana);
      await session.signOut();
      stops.clear();
      await session.open(_luis);
      expect(stops, [true]);
      expect(container.read(sessionProvider).user?.email, _luis.email);
    });

    test('si no se pudo apagar, no entra nadie más', () async {
      final container = await phone();
      final session = container.read(sessionProvider.notifier);
      await session.open(_ana);
      await session.signOut();
      fails = true;
      await expectLater(session.open(_luis), throwsA(isA<PlatformException>()));
      expect(container.read(sessionProvider).status, SessionStatus.signedOut);
    });

    test('una sesión se cierra aunque el lector falle', () async {
      final container = await phone();
      final session = container.read(sessionProvider.notifier);
      await session.open(_ana);
      fails = true;
      await session.signOut();
      expect(container.read(sessionProvider).status, SessionStatus.signedOut);
    });
  });

  test('el de mentira se porta como el teléfono', () async {
    final reader = MockBankNoticeReader();
    expect((await reader.state()).works, isFalse);
    reader.allow();
    expect((await reader.state()).works, isFalse, reason: 'sin vincular');
    await reader.link(server: 's', device: 'd', secret: 'x', owner: 'ana');
    expect((await reader.state()).works, isTrue);
    final received = <int>[];
    final sub = reader.delivered.listen(received.add);
    addTearDown(sub.cancel);
    reader.deliver(3);
    await pumpEventQueue();
    expect(received, [3]);
    reader.allow(access: false);
    expect((await reader.state()).status, ReaderStatus.noAccess);
    expect((await reader.state()).owner, 'ana');
    await reader.stop();
    expect((await reader.state()).owner, isNull);
    expect(await reader.openPermission(), isTrue);
    expect(reader.permissionRequests, 1);
  });
}

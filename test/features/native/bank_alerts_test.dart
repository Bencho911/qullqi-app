import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/features/bank_notices/presentation/ios_paste_button.dart';
import 'package:inti/features/reminders/data/local_notifier.dart';
import 'package:mocktail/mocktail.dart';

// La lectura de los avisos del banco en iPhone está en Swift, y aquí no se
// puede compilar. Esta prueba cuida lo que no se puede romper sin que nadie lo
// note: los nombres que quedan grabados en los atajos que la gente ya instaló,
// lo que se manda al servidor y las expresiones del filtro. Lo demás lo prueba
// ios/RunnerTests en Codemagic.

const _notices = 'ios/Runner/BankNotices';

String _read(String path) =>
    File(path).readAsStringSync().replaceAll('\r\n', '\n');

/// El código sin sus comentarios.
String _code(String path) =>
    _read(path).replaceAll(RegExp(r'^\s*//.*$', multiLine: true), '');

class _Plugin extends Mock implements FlutterLocalNotificationsPlugin;

void main() {
  final intent = _code('$_notices/SaveBankAlertIntent.swift');
  final store = _code('ios/Shared/AlertStore.swift');
  final health = _code('$_notices/AlertHealth.swift');
  final uploader = _code('$_notices/AlertUploader.swift');
  final link = _code('$_notices/CaptureLink.swift');
  final plugin = _code('$_notices/BankNoticesPlugin.swift');
  final info = _read('ios/Runner/Info.plist');

  group('El atajo que la gente ya instaló', () {
    test('no cambia de nombre', () {
      expect(
        intent,
        contains(
          '@available(iOS 16.0, *)\nstruct SaveBankAlertIntent: AppIntent {',
        ),
      );
      expect(intent, contains('persistentIdentifier = "SaveBankAlertIntent"'));
      expect(
        intent,
        contains('title: LocalizedStringResource = "Guardar aviso del banco"'),
      );
    });

    test('no cambia sus parámetros, y todos pueden faltar', () {
      final parameters = [
        for (final m in RegExp(
          r'@Parameter\(title: "([^"]+)"[^)]*\)\s+var (\w+): (\w+)(\??)',
        ).allMatches(intent))
          (name: m[2], title: m[1], type: m[3], optional: m[4] == '?'),
      ];
      expect(parameters, [
        (name: 'body', title: 'Texto', type: 'String', optional: true),
        (name: 'alertTitle', title: 'Título', type: 'String', optional: true),
        (
          name: 'alertSubtitle',
          title: 'Subtítulo',
          type: 'String',
          optional: true,
        ),
        (name: 'appName', title: 'App', type: 'String', optional: true),
        (
          name: 'appId',
          title: 'Identificador de la app',
          type: 'String',
          optional: true,
        ),
        (name: 'sender', title: 'Remitente', type: 'String', optional: true),
        (name: 'receivedAt', title: 'Fecha', type: 'Date', optional: true),
      ]);
      expect('@Parameter'.allMatches(intent), hasLength(parameters.length));
    });

    test('no devuelve nada ni pregunta nada', () {
      // iOS preguntaría si puede hacerlo, y con el teléfono bloqueado nadie
      // contesta: ese aviso se perdería.
      expect(
        intent,
        contains('func perform() async throws -> some IntentResult {'),
      );
      for (final asks in [
        'ReturnsValue',
        'ProvidesDialog',
        'ShowsSnippet',
        'OpensIntent',
        'IntentDialog',
        'requestValue',
        'requestConfirmation',
        'requestChoice',
        'needsValueError',
        'continueInForeground',
      ]) {
        expect(intent, isNot(contains(asks)));
      }
      final results = RegExp(r'\.result\(([^)]*)\)').allMatches(intent);
      expect(results, isNotEmpty);
      expect(results.map((m) => m[1]).toSet(), {''});
    });

    test('corre con el teléfono bloqueado y sin abrir Inti', () {
      expect(intent, contains('static let openAppWhenRun = false'));
      expect(intent, contains('IntentAuthenticationPolicy = .alwaysAllowed'));
      expect(
        intent,
        contains(
          '@available(iOS 26.0, *)\n'
          '    static var supportedModes: IntentModes { .background }',
        ),
      );
    });

    test('mira si está encendida, guarda y después manda', () {
      final perform = intent.split('func perform()')[1].split('\n    }\n')[0];
      final steps = [
        'guard AlertSettings.isOn else { return .result() }',
        'AlertStore.shared.append(safe)',
        'AlertUploader.shared.drain()',
      ].map(perform.indexOf).toList();
      expect(steps, everyElement(isNonNegative));
      expect(steps, [...steps]..sort());
      // Si el disco falla, el atajo falla a la vista.
      expect(perform, contains('throw SaveAlertError.notSaved'));
    });
  });

  group('Lo que queda en el teléfono', () {
    test('cada archivo se protege hasta el primer desbloqueo', () {
      const protected =
          '[.atomic, .completeFileProtectionUntilFirstUserAuthentication]';
      final code = Directory('ios')
          .listSync(recursive: true)
          .whereType<File>()
          .where(
            (f) => RegExp('(Shared|BankNotices|IntiShare)').hasMatch(f.path),
          )
          .where((f) => f.path.endsWith('.swift'))
          .map((f) => _code(f.path))
          .join();
      expect(
        protected.allMatches(code),
        hasLength('data.write('.allMatches(code).length),
      );
      expect(protected.allMatches(code), hasLength(2));
      expect(store, contains('values.isExcludedFromBackup = true'));
      // Nunca lo que dice un aviso en los registros del teléfono.
      expect(code, isNot(matches(RegExp(r'\b(print|NSLog|os_log|Logger)\('))));
    });

    test('la credencial no sale de este teléfono', () {
      expect(
        link,
        contains('kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly'),
      );
      expect(link, isNot(contains('kSecAttrSynchronizable')));
    });
  });

  group('Lo que se manda al servidor (docs/CONTRATO.md, sección 8)', () {
    test('las rutas y la credencial', () {
      expect(link, contains(r'"\(server)/v1/capture/\(path)"'));
      expect(link, contains(r'"Inti-Capture \(device).\(secret)"'));
      expect(
        RegExp(r'\.call\("(\w+)"')
            .allMatches(uploader)
            .map((m) => m[1])
            .toSet(),
        {'notices', 'beat', 'catalog'},
      );
      expect(uploader, contains('body: ["notices": batch.map'));
      expect(uploader, contains('reply.json["received"]'));
      expect(uploader, contains('said["resendSince"]'));
      expect(uploader, contains('said["catalogVersion"]'));
    });

    test('un aviso tiene los campos del contrato y ninguno más', () {
      final body = store.split('struct BankAlert')[1].split('\n}\n').first;
      final fields = RegExp(
        r'^    var (\w+)',
        multiLine: true,
      ).allMatches(body).map((m) => m[1]).toSet();
      const contract = {
        'id', 'source', 'app', 'appName', 'sender', 'title', 'subtitle', //
        'text', 'eventAt', 'postedAt', 'flags',
      };
      expect(fields, contract);
      // Milisegundos enteros: con decimales, el servidor los rechaza.
      expect(body, contains('var eventAt: Int?'));
      expect(body, contains('var postedAt = BankAlert.millis(Date())'));
      expect(body, contains('case notification = "ios_notification"'));
      expect(body, contains('case message = "ios_message"'));
      expect(body, contains('case share = "ios_share"'));
      expect(body, contains('case paste\n'));
      expect(body, contains('case hidden\n'));
      expect(body, contains('case masked\n'));
    });

    test('el latido', () {
      final beat = health.split('static func beat(')[1].split('return body')[0];
      final fields =
          RegExp(r'"(\w+)"(?::|\])').allMatches(beat).map((m) => m[1]).toSet()
            ..remove('CFBundleShortVersionString');
      expect(fields, {'status', 'pending', 'heard', 'gaps', 'appVersion'});
      expect(
        health,
        contains('["from": from, "to": to, "reason": why, "recovered": 0]'),
      );
      final statuses = RegExp(r'^        case (\w+)$', multiLine: true)
          .allMatches(health.split('enum Status')[1].split('\n    }')[0])
          .map((m) => m[1])
          .toSet();
      expect(statuses, {'ok', 'unproven', 'deaf'});
    });

    test('máximo ocho segundos y de a cincuenta', () {
      expect(uploader, contains('static let limit: TimeInterval = 8\n'));
      expect(uploader, contains('private static let batch = 50\n'));
    });
  });

  group('Lo que une las partes', () {
    test('iOS encuentra la tarea, la extensión y la lectura por su nombre', () {
      final id = RegExp('static let id = "([^"]+)"')
          .firstMatch(_read('$_notices/AlertRefresh.swift'))![1]!;
      expect(
        info,
        contains(
          '<key>BGTaskSchedulerPermittedIdentifiers</key>\n'
          '\t<array>\n\t\t<string>$id</string>',
        ),
      );
      expect(
        info,
        contains(
          '<key>UIBackgroundModes</key>\n\t<array>\n\t\t<string>fetch</string>',
        ),
      );
      expect(plugin, contains('@objc(BankNoticesPlugin)'));
      expect(
        _read('ios/Runner/AppDelegate.swift'),
        contains('NSClassFromString("BankNoticesPlugin")'),
      );
      expect(
        _read('ios/IntiShare/ShareViewController.swift'),
        contains('@objc(ShareViewController)'),
      );
      expect(
        _read('ios/IntiShare/Info.plist'),
        contains(
          '<key>NSExtensionPrincipalClass</key>\n'
          '\t\t<string>ShareViewController</string>',
        ),
      );
      for (final entitlements in [
        'ios/Runner/Runner.entitlements',
        'ios/IntiShare/IntiShare.entitlements',
      ]) {
        expect(
          _read(entitlements),
          contains('<string>group.co.inti.app</string>'),
        );
      }
      expect(store, contains('static let group = "group.co.inti.app"'));
    });

    test('los archivos entran al proyecto de Xcode, también sin firmar', () {
      final script = _read('ios/scripts/add_bank_notices.rb');
      for (final m in RegExp(
        r"compile\('([^']+)'|file\('([^']+)'\)|add_extension\('([^']+)'",
      ).allMatches(script)) {
        final path = 'ios/${m[1] ?? m[2] ?? m[3]}';
        expect(
          FileSystemEntity.typeSync(path),
          isNot(FileSystemEntityType.notFound),
          reason: path,
        );
      }
      final flows = _read('codemagic.yaml').split(RegExp(r'\n  (?=ios-)'));
      expect(flows, hasLength(4));
      for (final flow in flows.skip(1)) {
        expect(flow, contains('ruby ios/scripts/add_bank_notices.rb'));
      }
      expect(flows[1], contains('xcode-project run-tests'));
    });

    test('la app habla con la lectura con las mismas palabras', () {
      expect(plugin, contains('name: "co.inti.app/avisos"'));
      const methods = {
        'estado', 'permiso', 'vincular', 'desvincular', 'probar', 'catalogo', //
      };
      final cases = RegExp(
        r'^        case "(\w+)":$',
        multiLine: true,
      ).allMatches(plugin).map((m) => m[1]!).toSet();
      expect(cases, {...methods, 'pegar'});
      expect(plugin, contains('invokeMethod("entregado"'));
      const answers = {
        'support', 'status', 'owner', 'rejected', 'pending', 'gaps', //
        'covered', 'checkedAt', 'noticeAt', 'catalogVersion',
      };
      final state = plugin.split('func state()')[1].split('return state')[0];
      expect(
        RegExp(r'"(\w+)"(?::|\])').allMatches(state).map((m) => m[1]).toSet(),
        answers,
      );

      // La interfaz la comparte con Android (`CaptureBridge.kt`).
      final shared = File(
        'lib/features/bank_notices/data/bank_notice_reader.dart',
      );
      if (!shared.existsSync()) return;
      final app = shared.readAsStringSync();
      expect(
        RegExp(r"(?:invokeMethod<\w+>|_ask)\(\s*'(\w+)'")
            .allMatches(app)
            .map((m) => m[1])
            .toSet()
            .difference({...methods, 'pegar'}),
        isEmpty,
      );
      expect(
        RegExp(r"(?:map\[|time\(|count\()'(\w+)'")
            .allMatches(app)
            .map((m) => m[1])
            .toSet()
            .difference(answers),
        isEmpty,
      );
    });

    test('el latido no daña los recordatorios de la app', () async {
      // El paquete lista todo lo programado y espera un número en cada uno.
      expect(health, contains('content.userInfo = ["NotificationId": 0]'));

      final phone = _Plugin();
      when(phone.pendingNotificationRequests).thenAnswer(
        (_) async => const [
          PendingNotificationRequest(7, 'Paga tu tarjeta', '', null),
          PendingNotificationRequest(0, 'El latido', '', null),
        ],
      );
      when(() => phone.cancel(id: any(named: 'id'))).thenAnswer((_) async {});
      // Sin recordatorios que programar se borran los de la app, y no «todo»:
      // con el latido se iría la prueba de cada día.
      await FlutterLocalNotifier(plugin: phone).replaceAll(const []);
      verify(() => phone.cancel(id: 7)).called(1);
      verifyNever(phone.cancelAllPendingNotifications);
      verifyNever(phone.cancelAll);
    });
  });

  group('El botón de pegar', () {
    Widget button(ValueChanged<String> onPasted) => Directionality(
      textDirection: TextDirection.ltr,
      child: Center(child: IosPasteButton(onPasted: onPasted)),
    );

    testWidgets('entrega lo pegado', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final messenger = tester.binding.defaultBinaryMessenger;
      Object? asked;
      messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
        call,
      ) async {
        if (call.method == 'create') asked = call.arguments;
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(
          SystemChannels.platform_views,
          null,
        ),
      );

      final pasted = <String>[];
      await tester.pumpWidget(button(pasted.add));
      await tester.pumpAndSettle();
      final view = asked! as Map<Object?, Object?>;
      final swift = _code('$_notices/PasteButton.swift');
      expect(swift, contains('viewType = "${view['viewType']}"'));
      expect(swift, contains(r'"\(PasteButton.viewType)/\(viewId)"'));
      expect(swift, contains('invokeMethod("pegado"'));

      await messenger.handlePlatformMessage(
        'co.inti.app/pegar/${view['id']}',
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('pegado', 'Bancolombia: Pagaste…'),
        ),
        null,
      );
      expect(pasted, ['Bancolombia: Pagaste…']);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('en Android no ocupa lugar', (tester) async {
      await tester.pumpWidget(button((_) {}));
      expect(tester.getSize(find.byType(IosPasteButton)), Size.zero);
    });
  });

  group('El filtro', () {
    final gate = _Gate(_read('ios/Shared/AlertGate.swift'));
    final file = jsonDecode(
      _read('ios/RunnerTests/avisos_ejemplos.json'),
    ) as Map<String, dynamic>;
    final catalog = (file['catalogo'] as Map<String, dynamic>).map(
      (k, v) => MapEntry(k, (v as List<dynamic>).cast<String>()),
    );
    final cases = (file['casos'] as List<dynamic>).cast<Map<String, dynamic>>();

    test('trae ejemplos de sobra', () => expect(cases.length, greaterThan(80)));

    for (final (i, example) in cases.indexed) {
      test('$i. ${example['caso']}', () {
        final given = example['aviso'] as Map<String, dynamic>;
        final changes = example['queda'] as Map<String, dynamic>?;
        final expected = changes == null
            ? null
            : ({...given, ...changes}..removeWhere((_, v) => v == null));
        expect(gate.keep(given, catalog), expected);
      });
    }

    test('son las mismas expresiones de Android', () {
      final kotlin = File(
        'android/app/src/main/kotlin/co/inti/app/capture/Catalog.kt',
      );
      if (!kotlin.existsSync()) return;
      final android = _Kotlin(kotlin.readAsStringSync());
      expect(gate.money, android['AMOUNT']);
      expect(gate.moves, android['MOVE']);
      expect(gate.secret, android['SECRET']);
      expect(gate.code, android['CODE']);
      expect(gate.safe, android['SAFE']);
      expect(gate.isYour, '^${android['IS_YOUR']}\$');
    });
  });
}

/// Las reglas de `AlertGate.swift`, con las expresiones sacadas de ese archivo:
/// si alguien daña una, falla aquí y no en un teléfono.
class _Gate {
  _Gate(this._swift);

  final String _swift;

  late final String money = _pattern('amount');
  late final String moves = _pattern('moves');
  late final String secret = _pattern('secret');
  late final String code = _pattern('code');
  late final String safe = '$money|${_pattern('safe')}';
  late final String isYour = _pattern('isYour');

  late final Set<String?> _chats = RegExp('"([^"]+)"')
      .allMatches(_swift.split('chats: Set<String> = [')[1].split(']')[0])
      .map((m) => m[1])
      .toSet();

  /// Los pedazos de una expresión van sumados, o en una lista unida con «|».
  String _pattern(String name) {
    final body = _swift
        .split('static let $name = ')[1]
        .split(RegExp(r'\n\n|\n {4}(?:static|private) '))[0];
    final whole = StringBuffer();
    var end = 0;
    for (final m in RegExp('#"(.*?)"#').allMatches(body)) {
      if (end > 0 && !body.substring(end, m.start).contains('+')) {
        whole.write('|');
      }
      whole.write(m[1]);
      end = m.end;
    }
    return '$whole';
  }

  List<Match> _find(String pattern, String text) =>
      RegExp(pattern).allMatches(text).toList();

  Map<String, dynamic>? keep(
    Map<String, dynamic> alert,
    Map<String, List<String>> catalog,
  ) {
    final names = {for (final n in catalog['senderNames']!) _fold(n)};
    String field(String name) => alert[name] as String? ?? '';
    final source = field('source');
    final digits = field('sender')
        .replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');
    final known = source == 'ios_message'
        ? catalog['senders']!.contains(digits)
        : catalog['packages']!.contains(field('app')) ||
              names.contains(_fold(field('appName')));

    final parts = [field('title'), field('subtitle'), field('text')];
    final empty = {'', 'notificacion', 'notification', _fold(field('appName'))};
    if (parts.map(_fold).every((p) => empty.contains(p) || names.contains(p))) {
      if (!known) return null;
      return {
        ...alert,
        'flags': ['hidden'],
      }..removeWhere((k, _) => {'title', 'subtitle', 'text'}.contains(k));
    }

    final whole = parts.join('\n');
    final seen = _plain(whole);
    final hasMoney = _find(money, seen).isNotEmpty;
    final hasMove = _find(moves, seen).isNotEmpty;
    final long = names.where((n) => n.length > 3).map(RegExp.escape).join('|');
    final looksLikeOne =
        hasMove && (hasMoney || _find('\\b(?:$long)\\b', seen).isNotEmpty);
    final couldBe =
        digits.isEmpty ||
        names.contains(_fold(field('sender'))) ||
        RegExp(r'^\d{5,6}$').hasMatch(digits);
    final fromBank = switch (source) {
      'ios_share' || 'paste' => true,
      'ios_notification' =>
        known || looksLikeOne && !_chats.contains(field('app')),
      _ => known || looksLikeOne && couldBe,
    };
    if (!fromBank) return null;

    final masked = _mask(whole);
    if (masked == whole) return alert;
    if (!hasMoney && !hasMove) return null;
    var at = 0;
    String next(String part) {
      final from = at;
      at += part.length + 1;
      return masked.substring(from, from + part.length);
    }

    return {
      ...alert,
      'title': next(parts[0]),
      'subtitle': next(parts[1]),
      'text': next(parts[2]),
      'flags': ['masked'],
    }..removeWhere((_, v) => v == '');
  }

  String _mask(String text) {
    final seen = _plain(text);
    final words = _find(secret, seen);
    final kept = _find(safe, seen);
    final out = text.split('');
    for (final number in _find(code, seen)) {
      if (kept.any((k) => k.start < number.end && number.start < k.end)) {
        continue;
      }
      final hidden = words.any((w) {
        final gap = number.start - w.end;
        if (gap >= 0 && gap < 120) return true;
        if (w.start <= number.end) return false;
        return _find(isYour, seen.substring(number.end, w.start)).isNotEmpty;
      });
      if (!hidden) continue;
      for (var i = number.start; i < number.end; i++) {
        if (RegExp(r'\d').hasMatch(out[i])) out[i] = '•';
      }
    }
    return out.join();
  }

  static const _accents = {
    'á': 'a', 'é': 'e', 'í': 'i', 'ó': 'o', 'ú': 'u', 'ü': 'u', 'ñ': 'n', //
    '\u00A0': ' ',
  };

  static String _plain(String text) =>
      text.toLowerCase().split('').map((c) => _accents[c] ?? c).join();

  static String _fold(String text) =>
      _plain(text)
          .replaceAll(RegExp(r'[\p{Cf}\p{Mn}]', unicode: true), '')
          .split(RegExp(r'\s+'))
          .where((w) => w.isNotEmpty)
          .join(' ');
}

/// Las expresiones de `Catalog.kt`, por el nombre de su constante.
class _Kotlin {
  _Kotlin(String source) : _source = source.replaceAll('\r\n', '\n');

  final String _source;

  String operator [](String name) {
    final body = _source.split(RegExp('val $name = '))[1].split('\n\n')[0];
    final parts = RegExp('"""(.*?)"""').allMatches(body).map((m) => m[1]);
    final amount = body.contains(RegExp(r'\bAMOUNT\b')) ? this['AMOUNT'] : '';
    return amount + parts.join();
  }
}

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderContainer;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/security/identity.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/share/share_service.dart';
import 'package:inti/core/storage/prefs.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/auth/data/auth_repository.dart';
import 'package:inti/features/privacy/data/my_data.dart';
import 'package:inti/features/privacy/domain/data_export.dart';
import 'package:inti/features/profile/data/notification_prefs.dart';
import 'package:inti/features/rules/data/rules_provider.dart';
import 'package:inti/features/sales/data/sales_repositories.dart';

import '../../helpers/actions.dart';
import '../../helpers/pump.dart';

/// Recuerda los archivos que se compartieron.
class FakeShare implements ShareService {
  final files = <({String name, String mimeType, String content})>[];

  @override
  Future<bool> file(
    String content, {
    required String name,
    required String mimeType,
    Rect? origin,
  }) async {
    files.add((name: name, mimeType: mimeType, content: content));
    return true;
  }

  @override
  Future<bool> text(String text, {String? subject, Rect? origin}) async => true;
}

class SlowAuth extends MockAuthRepository {
  SlowAuth() : super(latency: Duration.zero);

  final done = Completer<void>();
  int asked = 0;

  @override
  Future<void> deleteAccount() {
    asked++;
    return done.future;
  }
}

class FailingAuth extends MockAuthRepository {
  FailingAuth() : super(latency: Duration.zero);

  @override
  Future<void> deleteAccount() async => throw Exception('sin respuesta');
}

Future<ProviderContainer> openMyData(
  WidgetTester tester, {
  List<Override> overrides = const [],
  Map<String, Object> prefs = const {},
}) async {
  final container = await pumpApp(
    tester,
    size: const Size(390, 1300),
    overrides: overrides,
    prefs: prefs,
  );
  unawaited(container.read(routerProvider).push<void>(Routes.myData));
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
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('la copia sale como archivo y lleva todo lo que se ve', (
    tester,
  ) async {
    final share = FakeShare();
    final container = await openMyData(
      tester,
      overrides: [shareServiceProvider.overrideWithValue(share)],
      prefs: {
        'tax_document': '{"type":"cedula","number":"1020304821"}',
        'settled_payments': ['arriendo@2026-11-1'],
        'notices_dismissed': ['big:t2'],
      },
    );
    await tapText(tester, 'Todo, para otra app');
    await typePin(tester, '123456');
    final file = share.files.single;
    expect(file.name, 'inti-copia-2026-10-24.json');
    final doc = jsonDecode(file.content) as Map<String, dynamic>;
    final counts = container.read(myDataProvider).requireValue.export.counts;
    // También lo de otras personas y lo del negocio, que antes faltaba.
    expect(
      counts.keys,
      containsAll([
        'movimientos',
        'pagos_fijos',
        'grupos',
        'deudas_con_personas',
        'cotizaciones',
        'enlaces_de_pago',
      ]),
    );
    for (final e in counts.entries) {
      expect(doc[e.key] as List<dynamic>, hasLength(e.value), reason: e.key);
    }
    final invoice = (doc['facturas'] as List<dynamic>).first;
    expect((invoice as Map<String, dynamic>).keys, contains('concepto'));
    // Lo que vive en el teléfono también es suyo.
    final settings = doc['ajustes'] as Map<String, dynamic>;
    expect(settings['apariencia'], 'Día');
    expect(settings['avisos_encendidos'], hasLength(NoticeKind.values.length));
    final answers = doc['respuestas'] as Map<String, dynamic>;
    expect(answers['pagos_que_ya_hizo'], ['arriendo@2026-11-1']);
    expect(answers['avisos_resueltos'], ['big:t2']);
    final person = doc['persona'] as Map<String, dynamic>;
    expect(person['documento'], {'tipo': 'Cédula', 'numero': '1020304821'});
  });

  testWidgets('dice si tiene tu documento, sin mostrarlo entero', (
    tester,
  ) async {
    await openMyData(tester);
    expect(find.text('Documento para impuestos'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await openMyData(
      tester,
      prefs: {'tax_document': '{"type":"cedula","number":"1020304821"}'},
    );
    expect(find.text('Documento para impuestos'), findsOneWidget);
    expect(find.textContaining('1020304821'), findsNothing);
  });

  testWidgets('si algo no se pudo actualizar, lo dice antes de copiar', (
    tester,
  ) async {
    var works = true;
    final container = await openMyData(
      tester,
      overrides: [
        quotesProvider.overrideWith(
          (ref) => works
              ? Stream.value(const [])
              : Stream.error(Exception('sin respuesta')),
        ),
      ],
    );
    expect(find.textContaining('No pudimos actualizar'), findsNothing);
    works = false;
    container.invalidate(quotesProvider);
    await tester.pumpAndSettle();
    expect(find.textContaining('No pudimos actualizar'), findsOneWidget);
  });

  testWidgets('los movimientos salen para Excel', (tester) async {
    final share = FakeShare();
    await openMyData(
      tester,
      overrides: [shareServiceProvider.overrideWithValue(share)],
    );
    await tapText(tester, 'Movimientos en Excel');
    await typePin(tester, '123456');
    final file = share.files.single;
    expect(file.name, 'inti-movimientos-2026-10-24.csv');
    expect(file.mimeType, 'text/csv');
    final lines = file.content.split('\n');
    expect(lines.first, transactionsCsvHeader);
    expect(lines, hasLength(26));
  });

  testWidgets('sin hoja de compartir queda copiado y lo dice', (tester) async {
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
    await openMyData(tester, prefs: {'biometrics_enabled': true});
    await tapText(tester, 'Todo, para otra app');
    await tapText(tester, 'Usar huella o rostro');
    expect(find.text('Copiamos todos tus datos'), findsOneWidget);
    expect(copied, contains(testUser.email));
  });

  testWidgets('sin confirmar quién es no sale nada', (tester) async {
    final share = FakeShare();
    await openMyData(
      tester,
      overrides: [shareServiceProvider.overrideWithValue(share)],
    );
    await tapText(tester, 'Todo, para otra app');
    await closeSheet(tester);
    expect(share.files, isEmpty);
  });

  testWidgets('si falta una fuente no deja sacar una copia incompleta', (
    tester,
  ) async {
    var works = false;
    final share = FakeShare();
    await openMyData(
      tester,
      overrides: [
        shareServiceProvider.overrideWithValue(share),
        quotesProvider.overrideWith(
          (ref) => works
              ? Stream.value(const [])
              : Stream.error(Exception('sin respuesta')),
        ),
      ],
    );
    expect(find.text('No pudimos cargar todos tus datos'), findsOneWidget);
    await tapText(tester, 'Todo, para otra app');
    expect(find.text('Confirma que eres tú'), findsNothing);
    works = true;
    await tapText(tester, 'Reintentar');
    expect(find.text('No pudimos cargar todos tus datos'), findsNothing);
    await tapText(tester, 'Todo, para otra app');
    expect(find.text('Confirma que eres tú'), findsOneWidget);
  });

  testWidgets('eliminar la cuenta pide el PIN y lo confirma al final', (
    tester,
  ) async {
    final container = await openMyData(
      tester,
      prefs: {
        'category_rules': ['{"keyword":"uber","categoryId":"transport"}'],
        'notices_seen': ['big:t2'],
        'push_enabled': true,
      },
    );
    expect(container.read(categoryRulesProvider), hasLength(1));
    await tapText(tester, 'Eliminar mi cuenta de Inti');
    await tester.tap(
      find.widgetWithText(FilledButton, 'Eliminar mi cuenta de Inti'),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('monto alto'), findsNothing);
    // Solo el PIN: es lo más delicado que se puede hacer.
    expect(find.text('Usar huella o rostro'), findsNothing);
    await typePin(tester, '123456');
    expect(container.read(sessionProvider).status, SessionStatus.signedOut);
    expect(await container.read(identityVerifierProvider).hasPin(), isFalse);
    expect(find.text('Eliminamos tu cuenta de Inti'), findsOneWidget);
    expect(find.text('Crear cuenta').hitTestable(), findsOneWidget);
    // Lo que era de la persona tampoco queda en el teléfono.
    final left = container.read(sharedPreferencesProvider).getKeys();
    expect(left.difference({'theme_mode', 'haptics'}), isEmpty);
    expect(container.read(categoryRulesProvider), isEmpty);
  });

  testWidgets('mientras se elimina lo dice y no se puede pedir otra vez', (
    tester,
  ) async {
    final auth = SlowAuth();
    final container = await openMyData(
      tester,
      overrides: [authRepositoryProvider.overrideWithValue(auth)],
    );
    await tapText(tester, 'Eliminar mi cuenta de Inti');
    await tester.tap(
      find.widgetWithText(FilledButton, 'Eliminar mi cuenta de Inti'),
    );
    await tester.pumpAndSettle();
    await typePin(tester, '123456');
    expect(find.text('Eliminando tu cuenta…'), findsOneWidget);
    await tester.tap(find.text('Eliminando tu cuenta…'));
    await tester.pumpAndSettle();
    expect(find.text('¿Eliminar tu cuenta de Inti?'), findsNothing);
    // Salir de la pantalla no la deja a medias: la cuenta ya no existe.
    await goBack(tester);
    auth.done.complete();
    await tester.pumpAndSettle();
    expect(auth.asked, 1);
    expect(container.read(sessionProvider).status, SessionStatus.signedOut);
    expect(find.text('Eliminamos tu cuenta de Inti'), findsOneWidget);
  });

  testWidgets('si no se pudo eliminar, todo sigue como estaba', (tester) async {
    final container = await openMyData(
      tester,
      overrides: [authRepositoryProvider.overrideWithValue(FailingAuth())],
    );
    await tapText(tester, 'Eliminar mi cuenta de Inti');
    await tester.tap(
      find.widgetWithText(FilledButton, 'Eliminar mi cuenta de Inti'),
    );
    await tester.pumpAndSettle();
    await typePin(tester, '123456');
    expect(
      find.text('No pudimos eliminar tu cuenta. Sigue como estaba.'),
      findsOneWidget,
    );
    expect(container.read(sessionProvider).status, SessionStatus.unlocked);
  });
}

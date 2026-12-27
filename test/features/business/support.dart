import 'dart:async';
import 'dart:ui' show Rect, Size;

import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderContainer;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/core/share/share_service.dart';
import 'package:inti/features/business/data/business_back_office.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/business/domain/bill.dart';
import 'package:inti/features/business/domain/business.dart';

import '../../helpers/pump.dart';

/// Pantalla larga: todo a la vista sin desplazar.
const tall = Size(390, 1700);

/// Lo que tarda el servidor en las pruebas de doble toque.
const slow = Duration(milliseconds: 600);

/// Espera lo que falte por guardar en un repositorio lento.
Future<void> serverReplies(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(slow);
  }
  await tester.pumpAndSettle();
}

/// Abre la app y, encima del Inicio, [route].
Future<ProviderContainer> openRoute(
  WidgetTester tester,
  String route, {
  ThemeMode mode = ThemeMode.light,
  double textScale = 1,
  Size size = tall,
  Map<String, Object> prefs = const {},
  List<Override> overrides = const [],
  bool settle = true,
  DateTime Function()? clock,
}) async {
  final container = await pumpApp(
    tester,
    clock: clock,
    mode: mode,
    textScale: textScale,
    size: size,
    prefs: prefs,
    overrides: overrides,
    settle: settle,
  );
  unawaited(container.read(routerProvider).push<void>(route));
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
  }
  return container;
}

/// Lee lo guardado. Con el Inicio tapado su proveedor está en pausa: se le
/// pregunta al repositorio.
Future<T> read<T>(WidgetTester tester, Stream<T> stream) async =>
    (await tester.runAsync(() => stream.first)) as T;

Future<List<Invoice>> invoicesOf(WidgetTester tester, ProviderContainer c) =>
    read(tester, c.read(invoicesRepositoryProvider).watch());

/// Guarda lo que se comparte en vez de abrir la hoja del teléfono.
class SharedOut implements ShareService {
  final texts = <String>[];
  final files = <({String name, String mimeType, String content})>[];

  Override get asOverride => shareServiceProvider.overrideWithValue(this);

  @override
  Future<bool> text(String text, {String? subject, Rect? origin}) async {
    texts.add(text);
    return true;
  }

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
}

/// Facturas que responden lo que diga la prueba.
class FixedInvoices extends MockInvoicesRepository {
  FixedInvoices(this.source)
    : super(now: () => testNow, latency: Duration.zero);

  final Stream<List<Invoice>> Function() source;

  Override get asOverride => invoicesRepositoryProvider.overrideWithValue(this);

  @override
  Stream<List<Invoice>> watch() => source();
}

class FixedBills extends MockBillsRepository {
  FixedBills(this.source) : super(now: () => testNow, latency: Duration.zero);

  final Stream<List<Bill>> Function() source;

  Override get asOverride => billsRepositoryProvider.overrideWithValue(this);

  @override
  Stream<List<Bill>> watch() => source();
}

/// Facturas de demostración con la demora de un servidor.
Override slowInvoices() => invoicesRepositoryProvider.overrideWith((ref) {
  final repo = MockInvoicesRepository(now: () => testNow, latency: slow);
  ref.onDispose(repo.dispose);
  return repo;
});

Override slowBills() => billsRepositoryProvider.overrideWith((ref) {
  final repo = MockBillsRepository(now: () => testNow, latency: slow);
  ref.onDispose(repo.dispose);
  return repo;
});

/// Una factura de prueba.
Invoice invoice(
  String id,
  String client,
  int base,
  DateTime issued, {
  DateTime? due,
  DateTime? paidOn,
  bool chargesIva = true,
}) => Invoice(
  id: id,
  client: client,
  number: 'F-${id.padLeft(4, '0')}',
  base: base,
  chargesIva: chargesIva,
  issued: issued,
  due: due ?? issued.add(const Duration(days: 15)),
  paidOn: paidOn,
);

/// Abre [route] en una app que ya está corriendo.
Future<void> openOn(
  WidgetTester tester,
  ProviderContainer container,
  String route,
) async {
  unawaited(container.read(routerProvider).push<void>(route));
  await tester.pumpAndSettle();
}

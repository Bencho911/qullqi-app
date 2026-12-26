import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

import 'pump.dart';

/// El botón de la huella en Android.
const useSensor = 'Usar huella o rostro';

/// Toca teclas del teclado numérico propio.
Future<void> typeAmount(WidgetTester tester, String digits) async {
  for (final d in digits.split('')) {
    await tester.tap(find.bySemanticsLabel(d).last);
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

/// Escribe el PIN y espera a que se revise: el último punto alcanza a llenarse
/// antes de la respuesta.
Future<void> typePin(WidgetTester tester, String pin) async {
  await typeAmount(tester, pin);
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pumpAndSettle();
}

Future<ProviderContainer> openAt(
  WidgetTester tester,
  String route, {
  Object? extra,
  ThemeMode mode = ThemeMode.light,
  Size size = phone,
  double textScale = 1,
  List<Override> overrides = const [],
  Map<String, Object> prefs = const {},
}) async {
  final container = await pumpApp(
    tester,
    mode: mode,
    size: size,
    textScale: textScale,
    overrides: overrides,
    // Aquí se confirma con la huella: solo se ofrece a quien la encendió.
    prefs: {'biometrics_enabled': true, ...prefs},
  );
  await push(tester, container, route, extra: extra);
  return container;
}

Future<void> push(
  WidgetTester tester,
  ProviderContainer container,
  String route, {
  Object? extra,
}) async {
  unawaited(container.read(routerProvider).push<void>(route, extra: extra));
  await tester.pumpAndSettle();
}

Account accountOf(ProviderContainer c, String id) =>
    c.read(accountsProvider).requireValue.firstWhere((a) => a.id == id);

List<Transaction> manualOf(ProviderContainer c) => c
    .read(transactionsProvider)
    .requireValue
    .where((t) => t.source == TransactionSource.manual)
    .toList();

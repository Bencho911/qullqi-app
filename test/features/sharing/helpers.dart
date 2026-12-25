import 'dart:async';
import 'dart:ui' show Rect, Size;

import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderContainer;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/core/share/share_service.dart';
import 'package:inti/core/widgets/keypad.dart';
import 'package:inti/features/sharing/data/sharing_repositories.dart';
import 'package:inti/features/sharing/domain/sharing.dart';

import '../../helpers/pump.dart';

/// Alto de sobra: todo queda construido sin desplazar.
const tall = Size(390, 1700);

/// Abre [route] encima del Inicio, como en la app.
Future<ProviderContainer> openRoute(
  WidgetTester tester,
  String route, {
  ThemeMode mode = ThemeMode.light,
  double textScale = 1,
  Size size = tall,
  List<Override> overrides = const [],
}) async {
  final container = await pumpApp(
    tester,
    mode: mode,
    textScale: textScale,
    size: size,
    overrides: overrides,
  );
  unawaited(container.read(routerProvider).push<void>(route));
  await tester.pumpAndSettle();
  return container;
}

/// Abre otra pantalla encima de la que está.
Future<void> goTo(
  WidgetTester tester,
  ProviderContainer container,
  String route,
) async {
  unawaited(container.read(routerProvider).push<void>(route));
  await tester.pumpAndSettle();
}

/// Escribe un monto en el teclado de Inti.
Future<void> typeAmount(WidgetTester tester, int amount) async {
  for (final key in '$amount'.split('')) {
    await tester.tap(
      find.descendant(of: find.byType(AmountKeypad), matching: find.text(key)),
    );
  }
  await tester.pumpAndSettle();
}

/// Lo que se compartió, en vez de abrir la hoja del teléfono.
class SharedTexts implements ShareService {
  final List<String> sent = [];

  Override get asOverride => shareServiceProvider.overrideWithValue(this);

  @override
  Future<bool> text(String text, {String? subject, Rect? origin}) async {
    sent.add(text);
    return true;
  }

  @override
  Future<bool> file(
    String content, {
    required String name,
    required String mimeType,
    Rect? origin,
  }) async => true;
}

Exception _offline() => Exception('sin conexión');

/// Grupos que se pueden dañar o demorar a mitad de una prueba.
class TestGroups extends MockGroupsRepository {
  TestGroups() : super(now: () => testNow, latency: Duration.zero);

  /// Lo que se guarde falla.
  bool failing = false;

  /// Lo que se guarde espera a que esto termine.
  Completer<void>? gate;
  int saved = 0;

  Override get asOverride => groupsRepositoryProvider.overrideWithValue(this);

  Future<void> _check() async {
    await gate?.future;
    if (failing) throw _offline();
    saved++;
  }

  @override
  Future<SharedExpense> addExpense({
    required String groupId,
    required String title,
    required int amount,
    required String paidBy,
    required List<String> participants,
    Map<String, int>? shares,
  }) async {
    await _check();
    final expense = await super.addExpense(
      groupId: groupId,
      title: title,
      amount: amount,
      paidBy: paidBy,
      participants: participants,
      shares: shares,
    );
    return expense;
  }

  @override
  Future<List<Settlement>> settleAll({
    required String groupId,
    required List<Transfer> transfers,
  }) async {
    await _check();
    final paid = await super.settleAll(groupId: groupId, transfers: transfers);
    return paid;
  }

  @override
  Future<void> deleteExpense(String id) async {
    await _check();
    await super.deleteExpense(id);
  }

  @override
  Future<void> deleteGroup(String id) async {
    await _check();
    await super.deleteGroup(id);
  }
}

/// Grupos fijos, para ver un estado concreto.
class FixedGroups extends MockGroupsRepository {
  FixedGroups({this.groups = const [], this.expenses = const []})
    : super(now: () => testNow, latency: Duration.zero);

  final List<SharedGroup> groups;
  final List<SharedExpense> expenses;

  Override get asOverride => groupsRepositoryProvider.overrideWithValue(this);

  @override
  Stream<List<SharedGroup>> watchGroups() => Stream.value(groups);

  @override
  Stream<List<SharedExpense>> watchExpenses() => Stream.value(expenses);
}

/// Grupos donde una de las fuentes falla hasta que se [repair]a.
class BrokenGroups extends MockGroupsRepository {
  BrokenGroups({this.groupsFail = false, this.expensesFail = false})
    : super(now: () => testNow, latency: Duration.zero);

  bool groupsFail;
  bool expensesFail;

  Override get asOverride => groupsRepositoryProvider.overrideWithValue(this);

  void repair() => groupsFail = expensesFail = false;

  @override
  Stream<List<SharedGroup>> watchGroups() =>
      groupsFail ? Stream.error(_offline()) : super.watchGroups();

  @override
  Stream<List<SharedExpense>> watchExpenses() =>
      expensesFail ? Stream.error(_offline()) : super.watchExpenses();
}

/// Deudas que se pueden dañar a mitad de una prueba.
class TestDebts extends MockDebtsRepository {
  TestDebts({this.failing = false, this.initial})
    : super(now: () => testNow, latency: Duration.zero);

  bool failing;
  final List<PersonDebt>? initial;

  /// Cuántas veces se anotó de a una.
  int addedOneByOne = 0;

  Override get asOverride => debtsRepositoryProvider.overrideWithValue(this);

  @override
  Stream<List<PersonDebt>> watch() =>
      initial == null ? super.watch() : Stream.value(initial!);

  @override
  Future<PersonDebt> add({
    required String person,
    required int amount,
    required DebtDirection direction,
    required String concept,
    DateTime? date,
  }) async {
    // Como en el error original: la primera pasa y la segunda se cae.
    addedOneByOne++;
    if (failing && addedOneByOne > 1) throw _offline();
    final added = await super.addAll([
      DebtDraft(
        person: person,
        amount: amount,
        direction: direction,
        concept: concept,
        date: date,
      ),
    ]);
    return added.single;
  }

  @override
  Future<List<PersonDebt>> addAll(List<DebtDraft> drafts) async {
    if (failing) throw _offline();
    final added = await super.addAll(drafts);
    return added;
  }

  @override
  Future<void> markSettled(String id) async {
    if (failing) throw _offline();
    await super.markSettled(id);
  }

  @override
  Future<void> delete(String id) async {
    if (failing) throw _offline();
    await super.delete(id);
  }
}

/// Metas fijas, para ver un estado concreto.
class FixedGoals extends MockSharedGoalsRepository {
  FixedGoals(this.goals) : super(now: () => testNow, latency: Duration.zero);

  final List<SharedGoal> goals;

  Override get asOverride =>
      sharedGoalsRepositoryProvider.overrideWithValue(this);

  @override
  Stream<List<SharedGoal>> watch() => Stream.value(goals);
}

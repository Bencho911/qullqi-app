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

/// Una fuente que funciona hasta que [fail] daña su actualización: lo que ya se
/// veía sigue ahí, pero es viejo.
class Failing {
  final _fails = StreamController<void>.broadcast();
  bool _down = false;

  /// [source], mientras no falle.
  Stream<T> watch<T>(Stream<T> source) {
    if (_down) return Stream.error(_offline());
    late final StreamController<T> out;
    StreamSubscription<T>? data;
    StreamSubscription<void>? fails;
    out = StreamController<T>(
      onListen: () {
        data = source.listen(out.add);
        fails = _fails.stream.listen((_) => out.addError(_offline()));
      },
      onCancel: () async {
        await data?.cancel();
        await fails?.cancel();
      },
    );
    return out.stream;
  }

  void fail() {
    _down = true;
    _fails.add(null);
  }

  void repair() => _down = false;
}

/// Guarda, pero la respuesta se pierde en el camino: la app cree que falló.
///
/// Es lo que pasa con mala señal, y por lo que reintentar podía repetir una
/// deuda o un pago.
mixin _LosesReplies {
  bool losing = true;

  Future<T> lose<T>(Future<T> saved) async {
    final value = await saved;
    if (losing) throw _offline();
    return value;
  }
}

/// Grupos donde se pierde la respuesta de lo que se guarda.
class LostGroups extends MockGroupsRepository with _LosesReplies {
  LostGroups() : super(now: () => testNow, latency: Duration.zero);

  Override get asOverride => groupsRepositoryProvider.overrideWithValue(this);

  @override
  Future<SharedGroup> createGroup({
    required String name,
    required GroupKind kind,
    required List<String> otherMembers,
    String? requestId,
  }) => lose(
    super.createGroup(
      name: name,
      kind: kind,
      otherMembers: otherMembers,
      requestId: requestId,
    ),
  );

  @override
  Future<void> addMember({required String groupId, required String name}) =>
      lose(super.addMember(groupId: groupId, name: name));

  @override
  Future<SharedExpense> addExpense({
    required String groupId,
    required String title,
    required int amount,
    required String paidBy,
    required List<String> participants,
    Map<String, int>? shares,
    String? requestId,
  }) => lose(
    super.addExpense(
      groupId: groupId,
      title: title,
      amount: amount,
      paidBy: paidBy,
      participants: participants,
      shares: shares,
      requestId: requestId,
    ),
  );

  @override
  Future<List<Settlement>> settleAll({
    required String groupId,
    required List<Transfer> transfers,
    String? requestId,
  }) => lose(
    super.settleAll(
      groupId: groupId,
      transfers: transfers,
      requestId: requestId,
    ),
  );
}

/// Deudas donde se pierde la respuesta de lo que se anota.
class LostDebts extends MockDebtsRepository with _LosesReplies {
  LostDebts() : super(now: () => testNow, latency: Duration.zero);

  Override get asOverride => debtsRepositoryProvider.overrideWithValue(this);

  @override
  Future<List<PersonDebt>> addAll(
    List<DebtDraft> drafts, {
    String? requestId,
  }) => lose(super.addAll(drafts, requestId: requestId));
}

/// Metas compartidas donde se pierde la respuesta de lo que se guarda.
class LostGoals extends MockSharedGoalsRepository with _LosesReplies {
  LostGoals() : super(now: () => testNow, latency: Duration.zero);

  Override get asOverride =>
      sharedGoalsRepositoryProvider.overrideWithValue(this);

  @override
  Future<SharedGoal> create({
    required String name,
    required int target,
    required List<String> otherMembers,
    String? requestId,
  }) => lose(
    super.create(
      name: name,
      target: target,
      otherMembers: otherMembers,
      requestId: requestId,
    ),
  );

  @override
  Future<void> contribute(
    String goalId,
    String personId,
    int amount, {
    String? requestId,
  }) => lose(super.contribute(goalId, personId, amount, requestId: requestId));

  @override
  Future<void> undoContribution(String goalId, {required String requestId}) =>
      lose(super.undoContribution(goalId, requestId: requestId));
}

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
    String? requestId,
  }) async {
    await _check();
    final expense = await super.addExpense(
      groupId: groupId,
      title: title,
      amount: amount,
      paidBy: paidBy,
      participants: participants,
      shares: shares,
      requestId: requestId,
    );
    return expense;
  }

  @override
  Future<List<Settlement>> settleAll({
    required String groupId,
    required List<Transfer> transfers,
    String? requestId,
  }) async {
    await _check();
    final paid = await super.settleAll(
      groupId: groupId,
      transfers: transfers,
      requestId: requestId,
    );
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
    String? requestId,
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
    ], requestId: requestId);
    return added.single;
  }

  @override
  Future<List<PersonDebt>> addAll(
    List<DebtDraft> drafts, {
    String? requestId,
  }) async {
    if (failing) throw _offline();
    final added = await super.addAll(drafts, requestId: requestId);
    return added;
  }

  @override
  Future<void> markSettled(String id, {DateTime? on}) async {
    if (failing) throw _offline();
    await super.markSettled(id, on: on);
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

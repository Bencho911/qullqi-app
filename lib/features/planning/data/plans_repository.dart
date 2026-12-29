import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/data/latency.dart';
import 'package:inti/core/data/live_stream.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/planning/domain/plans.dart';

/// Presupuestos y metas de la persona.
///
/// Con el mismo `requestId`, repetir una solicitud devuelve lo que ya quedó en
/// vez de guardarlo otra vez: la respuesta se pudo perder en el camino.
abstract interface class PlansRepository {
  Stream<List<Budget>> watchBudgets();
  Stream<List<Goal>> watchGoals();

  /// Crea un presupuesto o, con [id], cambia el que ya existe.
  Future<Budget> saveBudget({
    required String categoryId,
    required int limit,
    required Ownership ownership,
    String? id,
    String? requestId,
  });
  Future<void> deleteBudget(String id);

  Future<Goal> createGoal({
    required String name,
    required int target,
    required Ownership ownership,
    DateTime? deadline,
    String? requestId,
  });

  /// Separa plata para la meta. La plata sigue en tu cuenta: es un
  /// compromiso contigo, no un movimiento.
  Future<void> contribute(String goalId, int amount, {String? requestId});

  /// Deshace [contribute]: quita de la meta lo que se separó con ese
  /// [requestId]. Repetirlo no quita nada más, y ese número ya no vuelve a
  /// servir para separar: un intento que llegue tarde tampoco cuenta.
  Future<void> undoContribution(String goalId, {required String requestId});
  Future<void> deleteGoal(String id);
}

final plansRepositoryProvider = Provider<PlansRepository>((ref) {
  final repo = MockPlansRepository(
    now: ref.watch(clockProvider),
    latency: ref.watch(mockLatencyProvider),
    demo: ref.watch(demoDataProvider),
  );
  ref.onDispose(repo.dispose);
  return repo;
});

final budgetsProvider = StreamProvider<List<Budget>>(
  (ref) => ref.watch(plansRepositoryProvider).watchBudgets(),
);

final goalsProvider = StreamProvider<List<Goal>>(
  (ref) => ref.watch(plansRepositoryProvider).watchGoals(),
);

class MockPlansRepository implements PlansRepository {
  MockPlansRepository({
    required this.now,
    required this.latency,
    bool demo = true,
  }) : _goals = demo ? _seedGoals(now()) : const [],
       _budgets = demo ? _seedBudgets : const [];

  final DateTime Function() now;
  final Duration latency;
  int _seq = 0;

  /// Lo que ya se guardó con cada `requestId`: el presupuesto o la meta.
  final Map<String, String> _byRequest = {};

  /// Lo que se separó con cada `requestId`, para quitar justo eso.
  final Map<String, Contribution> _separated = {};

  List<Budget> _budgets;
  List<Goal> _goals;

  final _budgetChanges = StreamController<List<Budget>>.broadcast();
  final _goalChanges = StreamController<List<Goal>>.broadcast();

  @override
  Stream<List<Budget>> watchBudgets() => liveStream(
    changes: _budgetChanges.stream,
    current: () => _budgets,
    latency: latency,
  );

  @override
  Stream<List<Goal>> watchGoals() => liveStream(
    changes: _goalChanges.stream,
    current: () => _goals,
    latency: latency,
  );

  @override
  Future<Budget> saveBudget({
    required String categoryId,
    required int limit,
    required Ownership ownership,
    String? id,
    String? requestId,
  }) async {
    await Future<void>.delayed(latency ~/ 2);
    final made = _byRequest[requestId];
    final same = _budgets.where((b) => b.id == made).firstOrNull;
    if (id == null && same != null) return same;
    final budget = Budget(
      id: id ?? 'b-${_seq++}',
      categoryId: categoryId,
      limit: limit,
      ownership: ownership,
    );
    final exists = _budgets.any((b) => b.id == budget.id);
    _budgets = exists
        ? [
            for (final b in _budgets)
              if (b.id == budget.id) budget else b,
          ]
        : [..._budgets, budget];
    if (requestId != null) _byRequest[requestId] = budget.id;
    _budgetChanges.add(_budgets);
    return budget;
  }

  @override
  Future<void> deleteBudget(String id) async {
    await Future<void>.delayed(latency ~/ 2);
    _budgets = _budgets.where((b) => b.id != id).toList();
    _budgetChanges.add(_budgets);
  }

  @override
  Future<Goal> createGoal({
    required String name,
    required int target,
    required Ownership ownership,
    DateTime? deadline,
    String? requestId,
  }) async {
    await Future<void>.delayed(latency ~/ 2);
    final made = _byRequest[requestId];
    final same = _goals.where((g) => g.id == made).firstOrNull;
    if (same != null) return same;
    final goal = Goal(
      id: 'g-${_seq++}',
      name: name.trim(),
      target: target,
      ownership: ownership,
      contributions: const [],
      deadline: deadline,
    );
    if (requestId != null) _byRequest[requestId] = goal.id;
    _goals = [..._goals, goal];
    _goalChanges.add(_goals);
    return goal;
  }

  @override
  Future<void> contribute(
    String goalId,
    int amount, {
    String? requestId,
  }) async {
    await Future<void>.delayed(latency ~/ 2);
    if (_byRequest.containsKey(requestId)) return;
    final separated = Contribution(amount: amount, date: now());
    if (requestId != null) {
      _byRequest[requestId] = goalId;
      _separated[requestId] = separated;
    }
    _changeGoal(goalId, (g) => g.withContribution(separated));
  }

  @override
  Future<void> undoContribution(
    String goalId, {
    required String requestId,
  }) async {
    await Future<void>.delayed(latency ~/ 2);
    _byRequest[requestId] = goalId;
    final undone = _separated.remove(requestId);
    if (undone == null) return;
    _changeGoal(goalId, (g) => g.withoutContribution(undone));
  }

  void _changeGoal(String id, Goal Function(Goal g) change) {
    _goals = [
      for (final g in _goals)
        if (g.id == id) change(g) else g,
    ];
    _goalChanges.add(_goals);
  }

  @override
  Future<void> deleteGoal(String id) async {
    await Future<void>.delayed(latency ~/ 2);
    _goals = _goals.where((g) => g.id != id).toList();
    _goalChanges.add(_goals);
  }

  void dispose() {
    unawaited(_budgetChanges.close());
    unawaited(_goalChanges.close());
  }

  static const List<Budget> _seedBudgets = [
    Budget(
      id: 'b-mercado',
      categoryId: 'mercado',
      limit: 100000,
      ownership: Ownership.personal,
    ),
    Budget(
      id: 'b-transporte',
      categoryId: 'transporte',
      limit: 150000,
      ownership: Ownership.personal,
    ),
    Budget(
      id: 'b-salidas',
      categoryId: 'salidas',
      limit: 20000,
      ownership: Ownership.personal,
    ),
    Budget(
      id: 'b-suscripciones',
      categoryId: 'suscripciones',
      limit: 30000,
      ownership: Ownership.personal,
    ),
    Budget(
      id: 'b-software',
      categoryId: 'software',
      limit: 150000,
      ownership: Ownership.business,
    ),
  ];

  static List<Goal> _seedGoals(DateTime now) {
    DateTime monthsAgo(int m, int day) =>
        DateTime(now.year, now.month - m, day);
    return [
      Goal(
        id: 'g-emergencia',
        name: 'Fondo de emergencia',
        target: 6000000,
        ownership: Ownership.personal,
        deadline: DateTime(now.year, now.month + 6),
        contributions: [
          Contribution(amount: 400000, date: monthsAgo(0, 15)),
          Contribution(amount: 400000, date: monthsAgo(1, 15)),
          Contribution(amount: 400000, date: monthsAgo(2, 15)),
          Contribution(amount: 2520000, date: monthsAgo(6, 1)),
        ],
      ),
      Goal(
        id: 'g-cartagena',
        name: 'Viaje a Cartagena',
        target: 2500000,
        ownership: Ownership.personal,
        contributions: [
          Contribution(amount: 300000, date: monthsAgo(0, 2)),
          Contribution(amount: 300000, date: monthsAgo(1, 2)),
        ],
      ),
      Goal(
        id: 'g-computador',
        name: 'Computador nuevo',
        target: 5000000,
        ownership: Ownership.business,
        deadline: DateTime(now.year + 1, now.month),
        contributions: [Contribution(amount: 1200000, date: monthsAgo(1, 20))],
      ),
    ];
  }
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/data/latency.dart';
import 'package:inti/core/data/one_step.dart';
import 'package:inti/core/storage/prefs.dart';
import 'package:inti/features/rules/data/rule_keeper.dart';
import 'package:inti/features/rules/data/rules_provider.dart';
import 'package:inti/features/rules/domain/category_rule.dart';
import 'package:inti/features/transactions/data/ledger.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:inti/features/transactions/domain/transfer_guess.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/pump.dart';

/// Movimientos que cuentan los envíos y pueden fallar.
class _Movements extends MockTransactionsRepository {
  _Movements() : super(now: () => testNow, latency: Duration.zero);

  bool saves = true;
  bool loads = true;
  final sent = <int>[];

  @override
  Stream<List<Transaction>> watch() =>
      loads ? super.watch() : Stream.error(Exception('sin red'));

  @override
  Future<void> updateAll(List<Transaction> changed) async {
    if (!saves) throw Exception('sin red');
    sent.add(changed.length);
    await super.updateAll(changed);
  }
}

void main() {
  /// Los dos pedidos de Rappi de la demostración, que están en Otros.
  const rappi = {'t19', 't20'};
  const toOutings = CategoryRule(keyword: 'Rappi', categoryId: 'salidas');

  late _Movements movements;
  late ProviderContainer c;
  late RuleKeeper keeper;

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'category_rules': [
        '{"keyword":"Uber","categoryId":"transporte"}',
        '{"keyword":"Netflix","categoryId":"suscripciones"}',
      ],
    });
    movements = _Movements();
    c = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(
          await SharedPreferences.getInstance(),
        ),
        clockProvider.overrideWithValue(() => testNow),
        mockLatencyProvider.overrideWithValue(Duration.zero),
        transactionsRepositoryProvider.overrideWithValue(movements),
      ],
    );
    addTearDown(c.dispose);
    keeper = c.read(ruleKeeperProvider);
  });

  List<String> rules() => [
    for (final r in c.read(categoryRulesProvider))
      '${r.keyword} ${r.categoryId}',
  ];
  Future<Transaction> movement(String id) async =>
      (await currentOf(movements.watch())).firstWhere((t) => t.id == id);
  Future<Set<String>> categories() async => {
    for (final id in rappi) (await movement(id)).categoryId,
  };

  test('la regla y sus movimientos cambian juntos, en un envío', () async {
    final undo = await keeper.save(toOutings, apply: rappi);
    expect(rules(), [
      'Uber transporte',
      'Netflix suscripciones',
      'Rappi salidas',
    ]);
    expect(await categories(), {'salidas'});
    expect(movements.sent, [2]);
    await undo();
    expect(rules(), ['Uber transporte', 'Netflix suscripciones']);
    expect(await categories(), {'otros'});
    expect(movements.sent, [2, 2]);
  });

  test('si los movimientos no cambian, la regla tampoco queda', () async {
    movements.saves = false;
    await expectLater(keeper.save(toOutings, apply: rappi), throwsException);
    expect(rules(), hasLength(2));
    movements.saves = true;
    expect(await categories(), {'otros'});
  });

  test('sin movimientos que cambiar, no hace falta poder verlos', () async {
    movements.loads = false;
    final undo = await keeper.save(toOutings);
    expect(rules(), hasLength(3));
    await undo();
    expect(rules(), hasLength(2));
  });

  test('al deshacer, la que reemplazó vuelve a su lugar', () async {
    final uber = c.read(categoryRulesProvider).first;
    final undo = await keeper.save(
      const CategoryRule(keyword: 'Uber Eats', categoryId: 'salidas'),
      instead: uber,
    );
    expect(rules(), ['Netflix suscripciones', 'Uber Eats salidas']);
    await undo();
    expect(rules(), ['Uber transporte', 'Netflix suscripciones']);
  });

  test('eliminarla no toca los movimientos, y se deshace', () async {
    final undo = await keeper.remove(c.read(categoryRulesProvider).first);
    expect(rules(), ['Netflix suscripciones']);
    expect(movements.sent, isEmpty);
    await undo();
    expect(rules(), ['Uber transporte', 'Netflix suscripciones']);
  });

  test('deshacer no le cambia nada a lo que se movió a mano después', () async {
    final undo = await keeper.save(toOutings, apply: rappi);
    final t = await movement('t19');
    await c
        .read(ledgerProvider)
        .change(t, t.copyWith(categoryId: 'mercado', note: 'Para la casa'));
    await undo();
    final (kept, back) = (await movement('t19'), await movement('t20'));
    expect((kept.categoryId, kept.note), ('mercado', 'Para la casa'));
    expect(back.categoryId, 'otros');
  });

  test('uno que se vuelve traslado mientras tanto sigue siéndolo', () async {
    final t = await movement('t19');
    // Dos decisiones seguidas: la segunda espera a la primera.
    final saves = await Future.wait<Object?>([
      c.read(ledgerProvider).change(t, resolveTransfer(t, isTransfer: true)),
      keeper.save(toOutings, apply: rappi),
    ]);
    final moved = await movement('t19');
    expect((moved.isTransfer, moved.categoryId), (true, 'traslado'));
    expect((await movement('t20')).categoryId, 'salidas');
    await (saves.last! as Undo)();
    expect((await movement('t19')).categoryId, 'traslado');
    expect((await movement('t20')).categoryId, 'otros');
  });
}

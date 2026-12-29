import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/data/one_step.dart';
import 'package:inti/features/rules/data/rules_provider.dart';
import 'package:inti/features/rules/domain/category_rule.dart';
import 'package:inti/features/transactions/data/ledger.dart';

/// Guarda las reglas de categoría, junto con los movimientos que cambian.
abstract interface class RuleKeeper {
  /// Guarda [rule] y pasa a su categoría los movimientos [apply] (sus ids). O
  /// quedan los dos cambios o ninguno. Reemplaza a la que tenga la misma
  /// palabra y a [instead], la que se estaba cambiando.
  ///
  /// Al deshacerlo, las reglas que quitó vuelven a su lugar, y la categoría de
  /// antes, solo a los que siguen en la de la regla: alguno pudo moverse a mano
  /// mientras tanto.
  Future<Undo> save(
    CategoryRule rule, {
    CategoryRule? instead,
    Set<String> apply,
  });

  /// Elimina [rule]. Lo que ya clasificó se queda donde está.
  Future<Undo> remove(CategoryRule rule);
}

/// Sin servidor, las reglas viven en el teléfono.
class LocalRuleKeeper implements RuleKeeper {
  const LocalRuleKeeper({
    required this.ledger,
    required this.rules,
    required this.current,
  });

  final LocalLedger ledger;
  final CategoryRulesNotifier rules;

  /// Las reglas que hay ahora.
  final List<CategoryRule> Function() current;

  @override
  Future<Undo> save(
    CategoryRule rule, {
    CategoryRule? instead,
    Set<String> apply = const {},
  }) => ledger.inOneStep((step) async {
    final was = {
      if (apply.isNotEmpty)
        for (final t in await step.all())
          // Pudo volverse un traslado mientras se decidía: ya no es de ahí.
          if (apply.contains(t.id) && !t.isTransfer) t.id: t.categoryId,
    };
    final moved = was.keys.toSet();
    // Primero lo que puede fallar, en un solo envío: si no sale, no queda ni la
    // regla ni la mitad de los movimientos.
    await step.editAll(moved, (t) => t.copyWith(categoryId: rule.categoryId));
    final undoRule = await _change(
      () => rules.add(
        keyword: rule.keyword,
        categoryId: rule.categoryId,
        instead: instead,
      ),
    );
    return () => ledger.inOneStep((step) async {
      await step.editAll(
        moved,
        (t) => t.categoryId == rule.categoryId
            ? t.copyWith(categoryId: was[t.id])
            : t,
      );
      await undoRule();
    });
  });

  @override
  Future<Undo> remove(CategoryRule rule) =>
      _change(() => rules.remove(rule.id));

  Future<Undo> _change(Future<void> Function() change) async {
    final before = current();
    await change();
    final after = current();
    return () => rules.undo(before: before, after: after);
  }
}

final ruleKeeperProvider = Provider<RuleKeeper>(
  (ref) => LocalRuleKeeper(
    ledger: ref.watch(localLedgerProvider),
    rules: ref.watch(categoryRulesProvider.notifier),
    current: () => ref.read(categoryRulesProvider),
  ),
);

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/async/combine.dart';
import 'package:inti/core/storage/prefs.dart';
import 'package:inti/features/rules/domain/category_rule.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';

/// Reglas de categoría de la persona. Se recuerdan en el teléfono.
final categoryRulesProvider =
    NotifierProvider<CategoryRulesNotifier, List<CategoryRule>>(
      CategoryRulesNotifier.new,
    );

class CategoryRulesNotifier extends Notifier<List<CategoryRule>> {
  static const _key = 'category_rules';

  @override
  List<CategoryRule> build() {
    final raw =
        ref.read(sharedPreferencesProvider).getStringList(_key) ?? const [];
    final rules = <CategoryRule>[];
    for (final s in raw) {
      try {
        rules.add(CategoryRule.fromJson(jsonDecode(s) as Map<String, dynamic>));
      } on Object {
        // Una regla dañada se descarta; las demás siguen.
      }
    }
    return rules;
  }

  Future<void> _save() => ref.read(sharedPreferencesProvider).setStringList(
    _key,
    [for (final r in state) jsonEncode(r.toJson())],
  );

  /// Crea la regla; si ya había una con la misma palabra, la reemplaza. Al
  /// cambiar la palabra de una, [instead] es la de antes.
  Future<CategoryRule> add({
    required String keyword,
    required String categoryId,
    CategoryRule? instead,
  }) async {
    final rule = CategoryRule(keyword: keyword.trim(), categoryId: categoryId);
    state = withRule(state, rule, instead: instead);
    await _save();
    return rule;
  }

  Future<void> remove(String id) async {
    state = state.where((r) => r.id != id).toList();
    await _save();
  }

  /// Deja las reglas como estaban antes de un cambio (para "Deshacer").
  Future<void> restore(List<CategoryRule> rules) async {
    state = rules;
    await _save();
  }
}

/// Los movimientos por comercio, para contar y para saber qué cambia una regla.
/// Solo se arma de nuevo si cambian los movimientos.
final merchantsProvider = Provider<AsyncValue<Merchants>>((ref) {
  final txs = ref.watch(transactionsProvider);
  return combineAsync([txs], () => Merchants(txs.requireValue));
});

/// A cuántos movimientos llega cada regla, por su id. Se cuenta una vez, no
/// cada vez que se dibuja la lista.
final ruleReachProvider = Provider<AsyncValue<Map<String, RuleReach>>>((ref) {
  final rules = ref.watch(categoryRulesProvider);
  final merchants = ref.watch(merchantsProvider);
  return combineAsync([
    merchants,
  ], () => reachOf(rules, merchants.requireValue));
});

/// Los comercios sin clasificar a los que más ayuda les da una regla.
final unsortedMerchantsProvider = Provider<List<UnsortedMerchant>>((ref) {
  final rules = ref.watch(categoryRulesProvider);
  final merchants = ref.watch(merchantsProvider).value;
  return merchants == null ? const [] : unsortedMerchants(merchants, rules);
});

import 'package:flutter/foundation.dart' show immutable;

import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:inti/features/transactions/domain/transaction_filter.dart'
    show normalizeForSearch;

/// "Cuando el comercio diga X, la categoría es Y".
@immutable
class CategoryRule {
  const CategoryRule({required this.keyword, required this.categoryId});

  factory CategoryRule.fromJson(Map<String, dynamic> json) => CategoryRule(
    keyword: json['keyword'] as String,
    categoryId: json['categoryId'] as String,
  );

  /// Lo que debe decir el comercio (sin importar mayúsculas ni tildes).
  final String keyword;
  final String categoryId;

  /// Estable y único por palabra: crear otra regla con la misma palabra la
  /// reemplaza.
  String get id => normalizeForSearch(keyword);

  Category get category => Categories.byId(categoryId);

  bool matches(String title) {
    final k = normalizeForSearch(keyword);
    return k.isNotEmpty && normalizeForSearch(title).contains(k);
  }

  Map<String, dynamic> toJson() => {
    'keyword': keyword,
    'categoryId': categoryId,
  };
}

/// La regla que aplica a [title]. Si varias coinciden, gana la palabra más
/// larga (la más específica).
CategoryRule? ruleFor(String title, List<CategoryRule> rules) {
  final hits = rules.where((r) => r.matches(title)).toList()
    ..sort((a, b) => b.keyword.length.compareTo(a.keyword.length));
  return hits.firstOrNull;
}

/// Movimientos de los comercios que nombra la regla. Los traslados no cuentan:
/// no son gastos ni ingresos.
List<Transaction> coveredBy(CategoryRule rule, List<Transaction> all) => all
    .where(
      (t) =>
          t.kind != TransactionKind.transfer &&
          !t.needsReview &&
          rule.matches(t.title),
    )
    .toList();

/// Los que la regla cambiaría de categoría.
List<Transaction> affectedBy(CategoryRule rule, List<Transaction> all) =>
    coveredBy(rule, all).where((t) => t.categoryId != rule.categoryId).toList();

/// Un comercio que se repite sin clasificar.
typedef UnsortedMerchant = ({String title, int count});

/// Comercios que siguen en "Otros" y aparecen más de una vez: los que más
/// ayuda da una regla. Los que ya cubre una no salen.
List<UnsortedMerchant> unsortedMerchants(
  List<Transaction> all,
  List<CategoryRule> rules,
) {
  final found = <String, UnsortedMerchant>{};
  for (final t in all) {
    if (t.kind == TransactionKind.transfer ||
        t.categoryId != Categories.other.id ||
        ruleFor(t.title, rules) != null) {
      continue;
    }
    final key = normalizeForSearch(t.title);
    found[key] = (title: t.title, count: (found[key]?.count ?? 0) + 1);
  }
  return found.values.where((m) => m.count > 1).toList()
    ..sort((a, b) => b.count.compareTo(a.count));
}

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

  Map<String, dynamic> toJson() => {
    'keyword': keyword,
    'categoryId': categoryId,
  };
}

/// Las reglas en orden: primero la más específica (la palabra más larga) y, si
/// empatan, la más nueva.
///
/// Es el único lugar que decide cuál gana. Lo usan lo que se registra, lo que
/// se importa, lo que se cambia al crear una regla y los conteos: así una regla
/// general no pisa lo que ya clasificó otra más específica.
class RuleBook {
  RuleBook(List<CategoryRule> rules)
    : _ordered =
          [
            for (final (i, r) in rules.indexed)
              if (r.id.isNotEmpty) (word: r.id, age: i, rule: r),
          ]..sort((a, b) {
            final length = b.word.length.compareTo(a.word.length);
            return length != 0 ? length : b.age.compareTo(a.age);
          });

  final List<({String word, int age, CategoryRule rule})> _ordered;

  /// La regla que aplica a un comercio, o `null` si ninguna lo nombra.
  CategoryRule? ruleFor(String title) => _ruleFor(normalizeForSearch(title));

  CategoryRule? _ruleFor(String name) {
    for (final r in _ordered) {
      if (name.contains(r.word)) return r.rule;
    }
    return null;
  }
}

/// Las reglas con [rule] agregada. Reemplaza a la que tenga la misma palabra y
/// a [instead], la que se estaba cambiando.
List<CategoryRule> withRule(
  List<CategoryRule> rules,
  CategoryRule rule, {
  CategoryRule? instead,
}) => [
  for (final r in rules)
    if (r.id != rule.id && r.id != instead?.id) r,
  rule,
];

/// Los movimientos que una regla puede clasificar, juntos por comercio. Los
/// traslados no: no son gastos ni ingresos. Los que están por revisar tampoco,
/// hasta que se sepa qué son.
///
/// Cada nombre se lee una vez, aunque se repita mil: la lista de reglas y el
/// editor cuentan sobre esto en cada letra que se escribe.
class Merchants {
  Merchants(List<Transaction> all) {
    for (final t in all) {
      if (t.kind == TransactionKind.transfer || t.needsReview) continue;
      _byName.putIfAbsent(normalizeForSearch(t.title), () => []).add(t);
    }
  }

  final Map<String, List<Transaction>> _byName = {};
}

/// Qué pasa con lo que ya hay al agregar una regla.
@immutable
class RuleChange {
  const RuleChange({required this.affected, required this.ruledByOther});

  /// Los que cambian de categoría.
  final List<Transaction> affected;

  /// Comercios que la palabra también nombra, pero que tienen su propia regla,
  /// más específica: siguen como están.
  final List<String> ruledByOther;
}

/// Lo que cambia [rule] si queda entre [rules], que ya la incluyen.
RuleChange changeOf(
  CategoryRule rule,
  Merchants merchants, {
  required List<CategoryRule> rules,
}) {
  final book = RuleBook(rules);
  final affected = <Transaction>[];
  final other = <String>[];
  for (final MapEntry(key: name, value: list) in merchants._byName.entries) {
    if (rule.id.isEmpty || !name.contains(rule.id)) continue;
    if (book._ruleFor(name)?.id != rule.id) {
      other.add(list.first.title);
      continue;
    }
    affected.addAll(list.where((t) => t.categoryId != rule.categoryId));
  }
  return RuleChange(affected: affected, ruledByOther: other);
}

/// A cuántos movimientos llega una regla.
@immutable
class RuleReach {
  const RuleReach({this.inPlace = 0, this.elsewhere = 0});

  /// Los que ya están en su categoría.
  final int inPlace;

  /// Los que nombra y siguen en otra: se creó sin cambiarlos, o la persona los
  /// movió después.
  final int elsewhere;
}

/// A cuántos llega cada regla, por su id. Un comercio que nombran dos cuenta
/// solo en la que gana.
Map<String, RuleReach> reachOf(List<CategoryRule> rules, Merchants merchants) {
  final book = RuleBook(rules);
  final reach = {for (final r in rules) r.id: const RuleReach()};
  for (final MapEntry(key: name, value: list) in merchants._byName.entries) {
    final rule = book._ruleFor(name);
    if (rule == null) continue;
    final before = reach[rule.id]!;
    final inPlace = list.where((t) => t.categoryId == rule.categoryId).length;
    reach[rule.id] = RuleReach(
      inPlace: before.inPlace + inPlace,
      elsewhere: before.elsewhere + list.length - inPlace,
    );
  }
  return reach;
}

/// Un comercio que se repite sin clasificar.
typedef UnsortedMerchant = ({String title, int count});

/// Comercios que siguen en "Otros" y aparecen más de una vez: los que más
/// ayuda da una regla. Los que ya cubre una no salen.
List<UnsortedMerchant> unsortedMerchants(
  Merchants merchants,
  List<CategoryRule> rules,
) {
  final book = RuleBook(rules);
  final found = <UnsortedMerchant>[];
  for (final MapEntry(key: name, value: list) in merchants._byName.entries) {
    final count = list.where((t) => t.categoryId == Categories.other.id).length;
    if (count < 2 || book._ruleFor(name) != null) continue;
    found.add((title: list.first.title, count: count));
  }
  return found..sort((a, b) {
    final most = b.count.compareTo(a.count);
    return most != 0 ? most : a.title.compareTo(b.title);
  });
}

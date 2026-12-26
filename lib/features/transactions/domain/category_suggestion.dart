import 'package:flutter/foundation.dart' show immutable;

import 'package:inti/features/recurring/domain/recurring.dart';
import 'package:inti/features/rules/domain/category_rule.dart';
import 'package:inti/features/transactions/domain/plain_words.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

/// Categoría probable de un comercio y de dónde sale.
@immutable
class CategorySuggestion {
  const CategorySuggestion(this.categoryId, this.why);

  final String categoryId;

  /// Se le dice a la persona, para que confíe en ella o la cambie.
  final String why;
}

/// Primero manda la regla de la persona; después, la última vez que anotó ese
/// comercio; y si es uno conocido, el suyo. `null` si no hay pista.
CategorySuggestion? suggestCategory(
  String title, {
  required TransactionKind kind,
  required List<CategoryRule> rules,
  required List<Transaction> history,
}) {
  if (title.trim().isEmpty) return null;
  final rule = RuleBook(rules).ruleFor(title);
  if (rule != null) {
    return CategorySuggestion(
      rule.categoryId,
      'Por tu regla de ${rule.keyword}',
    );
  }
  final key = recurringKey(title);
  final last = history
      .where((t) => t.kind == kind && recurringKey(t.title) == key)
      .firstOrNull;
  if (key.isNotEmpty && last != null) {
    return CategorySuggestion(last.categoryId, 'La misma de la última vez');
  }
  final known = categoryByWords(title);
  return known == null
      ? null
      : CategorySuggestion(known, 'Por el nombre del comercio');
}

/// Palabras que dicen de qué es un comercio. Se comparan completas: "Pepsi" no
/// es una EPS, ni "Comida para perro" una tienda Ara. Con * al final también
/// valen por el comienzo: "farma*" es Farmatodo y farmacias.
const _words = {
  'mercado': [
    'exito',
    'carulla',
    'jumbo',
    'olimpica',
    'ara',
    'd1',
    'makro',
    'mercado',
    'mercados',
    'supermercado*',
    'minimercado*',
    'hipermercado*',
  ],
  'transporte': [
    'uber',
    'ubertrip',
    'uberrides',
    'didi',
    'cabify',
    'terpel',
    'texaco',
    'primax',
    'peaje*',
    'gasolina',
    'transmilenio',
  ],
  'salidas': [
    'juan valdez',
    'tostao',
    'restaurante*',
    'rappi',
    'cafe',
    'cafes',
    'cafeteria*',
    'bar',
    'bares',
  ],
  'salud': ['drogueria*', 'farma*', 'cruz verde', 'colsubsidio', 'eps'],
  'hogar': ['arriendo*', 'administracion', 'enel', 'codensa', 'epm', 'vanti'],
  'software': ['google', 'microsoft', 'adobe', 'figma', 'aws', 'github'],
  'suscripciones': [
    'netflix',
    'spotify',
    'disney*',
    'youtube*',
    'claro',
    'tigo',
  ],
};

/// Nombres que llevan una de esas palabras y son otra cosa.
const _notThese = ['mercado libre', 'mercado pago'];

/// Categoría de los comercios más conocidos; `null` si el nombre no dice nada.
/// Si dice dos cosas, gana la más larga: es la más específica.
String? categoryByWords(String text) {
  final name = ' ${plainWords(text)} ';
  if (_notThese.any((n) => name.contains(' $n '))) return null;
  String? found;
  var longest = 0;
  for (final MapEntry(key: id, value: words) in _words.entries) {
    for (final w in words) {
      final start = w.endsWith('*');
      final word = start ? w.substring(0, w.length - 1) : w;
      if (word.length <= longest) continue;
      if (!name.contains(start ? ' $word' : ' $word ')) continue;
      longest = word.length;
      found = id;
    }
  }
  return found;
}

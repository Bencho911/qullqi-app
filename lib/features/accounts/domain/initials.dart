import 'package:flutter/widgets.dart' show StringCharacters;

final RegExp _readable = RegExp(r'[\p{L}\p{N}]', unicode: true);

/// Las dos letras del círculo de una cuenta o de una inversión: "Banco Popular"
/// es "BP"; "Confiar", "CO".
///
/// Se salta lo que no es letra ni número: partir "🏦 Ahorros" por la mitad
/// dibuja un cuadro roto. Si [name] no tiene ninguna, salen de [orElse].
String initialsOf(String name, {required String orElse}) {
  final words = [
    for (final word in name.split(RegExp(r'\s+')))
      if (word.characters.where(_readable.hasMatch).toList() case final letters
          when letters.isNotEmpty)
        letters,
  ];
  if (words.isEmpty) {
    return orElse == name ? '' : initialsOf(orElse, orElse: orElse);
  }
  final letters = words.length > 1
      ? [words[0].first, words[1].first]
      : words.single.take(2);
  return letters.join().toUpperCase();
}

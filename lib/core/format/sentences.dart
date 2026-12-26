/// Une frases sueltas con un punto, sin repetirlo si la frase ya lo trae:
/// "Café Origen S.A.S. Factura F-0041. Vence en 4 días".
String sentences(Iterable<String> parts) {
  final out = StringBuffer();
  for (final part in parts) {
    final s = part.trim();
    if (s.isEmpty) continue;
    if (out.isNotEmpty) {
      out.write(RegExp(r'[.…?!:]$').hasMatch(out.toString()) ? ' ' : '. ');
    }
    out.write(s);
  }
  return out.toString();
}

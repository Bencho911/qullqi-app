/// Los dígitos del celular, sin el 57 si venía con él: "+57 310 555 0142" →
/// "3105550142". Así viaja al servidor.
String phoneDigits(String v) {
  final d = v.replaceAll(RegExp(r'\D'), '');
  return d.length > 10 && d.startsWith('57') ? d.substring(2) : d;
}

/// "3105550142" → "310 555 0142". También sirve a medio escribir.
String formatPhone(String v) {
  final d = phoneDigits(v);
  if (d.length > 10) return v;
  return [
    for (final (from, to) in const [(0, 3), (3, 6), (6, 10)])
      if (d.length > from) d.substring(from, d.length < to ? d.length : to),
  ].join(' ');
}

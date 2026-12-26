/// Minúsculas, sin tildes ni signos: "VALOR ($)" y "Valor" son lo mismo.
String plainWords(String s) {
  const from = 'áàâäãéèêëíìîïóòôöõúùûüñç';
  const to = 'aaaaaeeeeiiiiooooouuuunc';
  final out = StringBuffer();
  var space = false;
  for (final unit in s.toLowerCase().codeUnits) {
    var code = unit;
    if (unit > 0x7F) {
      final i = from.indexOf(String.fromCharCode(unit));
      if (i >= 0) code = to.codeUnitAt(i);
    }
    final keep =
        (code >= 0x61 && code <= 0x7A) || (code >= 0x30 && code <= 0x39);
    if (!keep) {
      space = out.isNotEmpty;
      continue;
    }
    if (space) out.write(' ');
    space = false;
    out.writeCharCode(code);
  }
  return out.toString();
}

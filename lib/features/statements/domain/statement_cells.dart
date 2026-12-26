import 'dart:convert';
import 'dart:typed_data';

import 'package:inti/core/clock/clock.dart';

/// Lo que se entiende de cada celda de un extracto: el texto del archivo, sus
/// renglones, las fechas, los montos y si la plata salió o entró.

/// Los 32 signos que Windows pone donde Latin-1 no tiene nada: ahí viajan el
/// "–" y el "€" de un CSV guardado desde Excel. Un espacio es "ninguno".
const String _windows1252 = '€ ‚ƒ„…†‡ˆ‰Š‹Œ Ž  ‘’“”•–—˜™š›œ žŸ';

String _decodeWindows(Uint8List bytes) => latin1
    .decode(bytes)
    .replaceAllMapped(
      RegExp('[\u0080-\u009F]'),
      (m) => _windows1252[m[0]!.codeUnitAt(0) - 0x80],
    );

String _decodeUtf16(Uint8List bytes, Endian endian) {
  final data = ByteData.sublistView(bytes);
  final units = Uint16List(bytes.length ~/ 2);
  for (var i = 0; i < units.length; i++) {
    units[i] = data.getUint16(i * 2, endian);
  }
  return String.fromCharCodes(units);
}

/// Texto del archivo. Los bancos los mandan en UTF-8, en UTF-16 (el "texto
/// Unicode" de Excel) o en la codificación de Windows.
String decodeStatementText(Uint8List bytes) {
  bool starts(List<int> mark) {
    if (bytes.length < mark.length) return false;
    for (final (i, b) in mark.indexed) {
      if (bytes[i] != b) return false;
    }
    return true;
  }

  if (starts(const [0xEF, 0xBB, 0xBF])) {
    return utf8.decode(Uint8List.sublistView(bytes, 3), allowMalformed: true);
  }
  if (starts(const [0xFF, 0xFE])) {
    return _decodeUtf16(Uint8List.sublistView(bytes, 2), Endian.little);
  }
  if (starts(const [0xFE, 0xFF])) {
    return _decodeUtf16(Uint8List.sublistView(bytes, 2), Endian.big);
  }
  // Sin marca, el UTF-16 se reconoce porque una de cada dos posiciones va en
  // cero: las letras de un extracto caben en un byte.
  final sample = bytes.length < 400 ? bytes.length : 400;
  var even = 0;
  var odd = 0;
  for (var i = 0; i < sample; i++) {
    if (bytes[i] == 0) i.isEven ? even++ : odd++;
  }
  if (sample > 8 && even == 0 && odd > sample * 0.35) {
    return _decodeUtf16(bytes, Endian.little);
  }
  if (sample > 8 && odd == 0 && even > sample * 0.35) {
    return _decodeUtf16(bytes, Endian.big);
  }
  try {
    return utf8.decode(bytes);
  } on FormatException {
    // Un solo byte dañado no puede volver ilegibles todas las tildes.
    final loose = utf8.decode(bytes, allowMalformed: true);
    var lost = 0;
    var kept = 0;
    for (final unit in loose.codeUnits) {
      if (unit == 0xFFFD) {
        lost++;
      } else if (unit > 0x7F) {
        kept++;
      }
    }
    return kept > lost * 4 ? loose : _decodeWindows(bytes);
  }
}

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

/// Más columnas que estas no son un extracto.
const int maxStatementColumns = 60;

/// Divide un renglón. Las comillas solo cuentan si abren la celda: en `TUBO
/// 1/2" PVC` son pulgadas, no el comienzo de un texto que nunca termina.
List<String> splitStatementRow(String line, String separator) {
  final cells = <String>[];
  final cell = StringBuffer();
  var quoted = false;
  var closed = false;
  for (var i = 0; i < line.length; i++) {
    final ch = line[i];
    if (quoted) {
      if (ch != '"') {
        cell.write(ch);
      } else if (i + 1 < line.length && line[i + 1] == '"') {
        cell.write('"');
        i++;
      } else {
        quoted = false;
        closed = true;
      }
    } else if (ch == separator) {
      cells.add(cell.toString().trim());
      cell.clear();
      closed = false;
      if (cells.length >= maxStatementColumns) return cells;
    } else if (ch == '"' && !closed && cell.toString().trim().isEmpty) {
      cell.clear();
      quoted = true;
    } else {
      cell.write(ch);
    }
  }
  // Nunca se cerró: la comilla era del texto.
  if (quoted) {
    return [
      for (final c in line.split(separator).take(maxStatementColumns)) c.trim(),
    ];
  }
  cells.add(cell.toString().trim());
  // El renglón entero venía entre comillas: "24/10/2026;EXITO;-85.400".
  if (cells.length == 1 && closed && cells.single.contains(separator)) {
    return splitStatementRow(cells.single, separator);
  }
  return cells;
}

final RegExp _blank = RegExp(r'[\s\u00A0\u2007\u202F$€]');

/// En Colombia los millones a veces van con apóstrofo: "1'234.567".
final RegExp _millions = RegExp("['’´`]");
final RegExp _currency = RegExp('COP|COL|USD|EUR|PESOS|US');
final RegExp _minus = RegExp('[−–—‐‑]');
final RegExp _side = RegExp(r'(CR|DB|DR|C|D)$');
final RegExp _figures = RegExp(r'^\d+(?:[.,]\d+)*$');
final RegExp _mark = RegExp('[.,]');

/// Un monto de más cifras es un número de cuenta o de referencia.
const int _maxFigures = 12;

/// El número de "1.234.567,89", "-85400", "$ 1,234.00", "(3.500)", "−85.400",
/// "$1'234.567" o "85.400 CR", con sus centavos. `null` si no es un monto.
double? exactStatementAmount(String raw) {
  if (raw.isEmpty || raw.length > 40) return null;
  var s = raw
      .toUpperCase()
      .replaceAll(_blank, '')
      .replaceAll(_minus, '-')
      .replaceAll(_currency, '');
  final millions = s.contains(_millions);
  if (millions) s = s.replaceAll(_millions, '');
  var negative = false;
  if (s.startsWith('(') && s.endsWith(')') && s.length > 2) {
    negative = true;
    s = s.substring(1, s.length - 1);
  }
  final side = _side.firstMatch(s);
  if (side != null) {
    negative = side[1]!.startsWith('D');
    s = s.substring(0, side.start);
  }
  // "(−3.500)" y "3.500- DB" siguen siendo una sola salida.
  if (s.endsWith('-')) {
    negative = true;
    s = s.substring(0, s.length - 1);
  } else if (s.endsWith('+')) {
    s = s.substring(0, s.length - 1);
  }
  if (s.startsWith('-')) {
    negative = true;
    s = s.substring(1);
  } else if (s.startsWith('+')) {
    s = s.substring(1);
  }
  if (s.startsWith(_mark)) s = '0$s';
  if (!_figures.hasMatch(s)) return null;

  final groups = s.split(_mark);
  final marks = s.replaceAll(RegExp(r'\d'), '');
  var cents = '0';
  if (marks.isNotEmpty) {
    final head = groups.first;
    final tail = groups.last;
    final last = marks[marks.length - 1];
    final mixed = marks.contains('.') && marks.contains(',');
    // Con los dos signos, el último es el de los centavos y va una sola vez.
    if (mixed && last.allMatches(marks).length > 1) return null;
    // Con uno solo: tres cifras detrás son miles ("85.400"), salvo que delante
    // no pueda haber un grupo de miles ("85400.000").
    final long = head.length > 3 && !millions;
    final decimal =
        mixed ||
        (marks.length == 1 && (tail.length != 3 || long || head == '0'));
    if (decimal) cents = groups.removeLast();
    // Los miles van de a tres: "24.10.2026" es una fecha, no un monto.
    if (groups.length > 1 &&
        (long || groups.skip(1).any((g) => g.length != 3))) {
      return null;
    }
  }
  final whole = groups.join();
  if (whole.length > _maxFigures) return null;
  final value = double.parse('$whole.$cents');
  return negative ? -value : value;
}

/// [exactStatementAmount] en pesos, sin centavos.
int? parseStatementAmount(String raw) => exactStatementAmount(raw)?.round();

/// "0045210000" es un número de cuenta aunque se deje leer como un monto.
bool looksLikeCode(String raw) => RegExp(r'^0\d+$').hasMatch(raw.trim());

/// Una fecha del año 0001 llenaría el historial de meses vacíos.
const int _firstYear = 1990;

const List<String> _months = [
  'enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', //
  'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre',
  // Hay bancos que exportan con el computador en inglés.
  'january', 'february', 'march', 'april', 'may', 'june', //
  'july', 'august', 'september', 'october', 'november', 'december',
];

int? _monthOf(String word) {
  if (word.length < 3) return null;
  if (word.startsWith('set')) return 9;
  final i = _months.indexWhere((m) => m.startsWith(word));
  return i < 0 ? null : i % 12 + 1;
}

/// Una fecha como está escrita; sin año si el archivo no lo trae.
typedef _Written = ({int? year, int month, int day});

final RegExp _time = RegExp(r'[\sT]+\d{1,2}:\d{2}.*$');
final RegExp _weekday = RegExp(
  r'^(?:lun|mar|mi[eé]|jue|vie|s[aá]b|dom)[a-zé]*[.,]?\s+(?=\d)',
  caseSensitive: false,
);
final RegExp _isoDate = RegExp(r'^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})$');
final RegExp _numericDate = RegExp(
  r'^(\d{1,2})[-/.](\d{1,2})[-/.](\d{4}|\d{2})$',
);
final RegExp _shortDate = RegExp(r'^(\d{1,2})[-/](\d{1,2})$');
final RegExp _compactDate = RegExp(r'^(\d{8})(?:\d{4}|\d{6})?$');
final RegExp _dayFirst = RegExp(
  r'^(\d{1,2}) ?(?:de )?([a-z]{3,10}) ?(?:de |del )?(\d{4}|\d{2})?$',
);
final RegExp _wordFirst = RegExp(r'^([a-z]{3,10}) (\d{1,2})(?: (\d{4}))?$');

int _century(String year) =>
    year.length > 2 ? int.parse(year) : 2000 + int.parse(year);

bool _possible(int? year, int month, int day) =>
    month >= 1 &&
    month <= 12 &&
    day >= 1 &&
    // 2024 fue bisiesto: sin año, el 29 de febrero puede ser.
    day <= DateTime(year ?? 2024, month + 1, 0).day &&
    (year == null || year >= _firstYear);

_Written? _written(String raw, {required bool monthFirst}) {
  if (raw.length > 60) return null;
  final s = raw.trim().replaceFirst(_time, '');
  if (s.length < 3) return null;
  _Written? date(int? year, int month, int day) =>
      _possible(year, month, day) ? (year: year, month: month, day: day) : null;
  _Written? pair(int? year, int a, int b) =>
      monthFirst ? date(year, a, b) : date(year, b, a);

  final first = s.codeUnitAt(0);
  if (first >= 0x30 && first <= 0x39) {
    // Una fecha completa puede traer algo detrás; una sin año, no: "1/2 PVC"
    // es una medida.
    final head = s.split(RegExp(r'[\s,]')).first;
    if (_isoDate.firstMatch(head) case final m?) {
      return date(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
    }
    if (_numericDate.firstMatch(head) case final m?) {
      return pair(_century(m[3]!), int.parse(m[1]!), int.parse(m[2]!));
    }
    if (_shortDate.firstMatch(s) case final m?) {
      return pair(null, int.parse(m[1]!), int.parse(m[2]!));
    }
    if (_compactDate.firstMatch(s) case final m?) {
      int part(int from, int to) => int.parse(m[1]!.substring(from, to));
      return date(part(0, 4), part(4, 6), part(6, 8)) ??
          date(part(4, 8), part(2, 4), part(0, 2));
    }
  }
  final words = plainWords(s);
  if (_dayFirst.firstMatch(words) case final m?) {
    final month = _monthOf(m[2]!);
    final year = m[3] == null ? null : _century(m[3]!);
    return month == null ? null : date(year, month, int.parse(m[1]!));
  }
  if (_wordFirst.firstMatch(words) case final m?) {
    final month = _monthOf(m[1]!);
    final year = m[3] == null ? null : int.parse(m[3]!);
    return month == null ? null : date(year, month, int.parse(m[2]!));
  }
  // "Sábado, 24 de octubre": el día de la semana sobra. Va de último porque
  // "mar 24" también puede ser marzo.
  final rest = s.replaceFirst(_weekday, '');
  return rest == s ? null : _written(rest, monthFirst: monthFirst);
}

/// Fecha de "24/10/2026", "24-10-26", "2026-10-24T14:32", "20261024",
/// "24-oct-2026" o "24 de octubre de 2026". `null` si no es una fecha.
///
/// Con [now] también entiende "24/10": es la última vez que fue ese día, porque
/// un extracto cuenta el pasado. [monthFirst] es para los archivos que escriben
/// "10/24/2026".
DateTime? parseStatementDate(
  String raw, {
  DateTime? now,
  bool monthFirst = false,
}) {
  final w = _written(raw, monthFirst: monthFirst);
  if (w == null) return null;
  final today = now == null ? null : dateOnly(now);
  if (w.year case final year?) {
    final date = DateTime(year, w.month, w.day);
    // Un pago programado puede ser de dentro de unos meses; no de 2099.
    final last = today == null
        ? DateTime(2100)
        : DateTime(today.year + 1, today.month, today.day);
    return date.isAfter(last) ? null : date;
  }
  if (today == null) return null;
  // Lo del puente que viene ya puede estar anotado.
  final last = DateTime(today.year, today.month, today.day + 3);
  for (var year = last.year; year > last.year - 8; year--) {
    if (!_possible(year, w.month, w.day)) continue;
    final date = DateTime(year, w.month, w.day);
    if (!date.isAfter(last)) return date;
  }
  return null;
}

/// "24/10" o "24 oct": es una fecha, pero el archivo no dice de qué año.
bool lacksYear(String raw) {
  final w = _written(raw, monthFirst: false) ?? _written(raw, monthFirst: true);
  return w != null && w.year == null;
}

const Set<String> _outWords = {
  'd', 'db', 'dr', 'deb', 'debito', 'debitos', 'debit', 'nota debito', //
  'cargo', 'cargos', 'retiro', 'egreso', 'salida', 'gasto', 'compra',
};
const Set<String> _intoWords = {
  'c', 'cr', 'cre', 'cred', 'credito', 'creditos', 'credit', //
  'nota credito', 'abono', 'abonos', 'deposito', 'consignacion', //
  'ingreso', 'entrada',
};

/// Si la celda dice que la plata salió ("D", "Débito", "−") o entró ("C",
/// "Crédito", "+"). `null` si no dice ninguna de las dos.
bool? wentOut(String raw) {
  final s = raw.trim();
  if (s.isEmpty || s.length > 20) return null;
  if (s == '+') return false;
  if (s.replaceAll(_minus, '-') == '-') return true;
  final words = plainWords(s);
  if (_outWords.contains(words)) return true;
  return _intoWords.contains(words) ? false : null;
}

/// Lo que nunca lleva minúsculas.
const Set<String> _acronyms = {
  'ach', 'atm', 'cdt', 'dian', 'eps', 'epm', 'etb', 'gmf', 'iva', //
  'ltda', 'nit', 'pos', 'pse', 'pvc', 'qr', 'sas', 'soat',
};
final RegExp _dotted = RegExp(r'^(?:[a-zñ]\.)+[a-zñ]?$');

/// Signos que no se ven y desacomodan el texto de alrededor.
final RegExp _invisible = RegExp(
  '[\u0000-\u001F\u007F-\u009F\u200B-\u200F\u202A-\u202E\u2060-\u2069\uFEFF]+',
);

/// Un texto más largo no es el nombre de un movimiento.
const int _maxDescription = 120;

/// "COMPRA EN  EXITO CALLE 80" queda "Compra en Exito Calle 80".
String tidyDescription(String raw) {
  var s = raw
      .replaceAll(_invisible, ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (s.length > _maxDescription) {
    s = '${s.substring(0, _maxDescription).trimRight()}…';
  }
  if (s != s.toUpperCase()) return s;
  const small = {'en', 'de', 'del', 'la', 'el', 'a', 'y', 'por', 'con'};
  final words = s.toLowerCase().split(' ');
  return [
    for (final (i, w) in words.indexed)
      if (i > 0 && small.contains(w))
        w
      else if (w.isEmpty)
        w
      else if (_acronyms.contains(w) || _dotted.hasMatch(w))
        w.toUpperCase()
      else
        '${w[0].toUpperCase()}${w.substring(1)}',
  ].join(' ');
}

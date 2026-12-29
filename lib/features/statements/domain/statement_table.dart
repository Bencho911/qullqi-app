import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable;

import 'package:inti/features/statements/domain/statement.dart';
import 'package:inti/features/statements/domain/statement_cells.dart';
import 'package:inti/features/transactions/domain/plain_words.dart';

/// Qué trae cada columna del archivo. `null` si no hay una para eso.
@immutable
class StatementColumns {
  const StatementColumns({
    this.date,
    this.description,
    this.amount,
    this.out,
    this.into,
    this.side,
  });

  final int? date;
  final int? description;

  /// El valor, si va en una sola columna.
  final int? amount;

  /// El valor repartido en dos: lo que salió y lo que entró.
  final int? out;
  final int? into;

  /// La que dice "D" o "C" cuando [amount] no trae signo.
  final int? side;

  /// Alcanza para leer movimientos.
  bool get complete =>
      date != null && (amount != null || out != null || into != null);

  StatementColumns copyWith({
    int? Function()? date,
    int? Function()? description,
    int? Function()? amount,
    int? Function()? out,
    int? Function()? into,
    int? Function()? side,
  }) => StatementColumns(
    date: date == null ? this.date : date(),
    description: description == null ? this.description : description(),
    amount: amount == null ? this.amount : amount(),
    out: out == null ? this.out : out(),
    into: into == null ? this.into : into(),
    side: side == null ? this.side : side(),
  );

  @override
  bool operator ==(Object other) =>
      other is StatementColumns &&
      other.date == date &&
      other.description == description &&
      other.amount == amount &&
      other.out == out &&
      other.into == into &&
      other.side == side;

  @override
  int get hashCode => Object.hash(date, description, amount, out, into, side);

  @override
  String toString() =>
      'fecha $date, descripción $description, valor $amount, salió $out, '
      'entró $into, lado $side';
}

/// Lo que se entendió de un extracto.
@immutable
class StatementReading {
  const StatementReading(
    this.lines, {
    this.table,
    this.columns = const StatementColumns(),
    this.sure = true,
    this.saysSide = true,
    this.unread = 0,
    this.firstUnread,
    this.missingYear = false,
  });

  final List<StatementLine> lines;

  /// El archivo entero, si se puede volver a leer con otras columnas.
  final StatementTable? table;
  final StatementColumns columns;

  /// `false` si hubo que escoger entre columnas que se parecen: hay que
  /// preguntarle a la persona.
  final bool sure;

  /// El archivo dice qué salió y qué entró: con un menos, con "D" y "C" o con
  /// una columna para cada cosa.
  final bool saysSide;

  /// Renglones con fecha que no se entendieron y quedaron por fuera, y cómo
  /// venía el primero, para poder buscarlo.
  final int unread;
  final String? firstUnread;

  /// Las fechas venían sin año.
  final bool missingYear;

  /// Quedaron todos del mismo lado: o salieron o entraron.
  bool get oneSided {
    if (lines.isEmpty) return false;
    final first = lines.first.exact < 0;
    return lines.every((l) => (l.exact < 0) == first);
  }

  /// Si los signos van al revés que en una cuenta. En el extracto de una
  /// tarjeta las compras vienen en positivo y los pagos, con un menos.
  bool reversedFor({required bool card}) {
    final c = columns;
    if (c.side != null || c.out != null || c.into != null) return false;
    final names = table?.names ?? const [];
    if (!card && !names.any((n) => plainWords(n).startsWith('cuota'))) {
      return false;
    }
    var paidUp = 0;
    var paidDown = 0;
    var up = 0;
    for (final l in lines) {
      final positive = l.exact > 0;
      if (positive) up++;
      if (_cardPayment.hasMatch(plainWords(l.description))) {
        positive ? paidUp++ : paidDown++;
      }
    }
    // Un pago siempre baja la deuda: su signo dice cómo leer los demás.
    if (paidUp != paidDown) return paidDown > paidUp;
    return up * 2 >= lines.length;
  }
}

final RegExp _cardPayment = RegExp(
  r'\b(?:pago|abono|devolucion|reversion|reintegro|nota credito)\b',
);

/// Más renglones que estos no son el extracto de una persona, y harían esperar
/// a toda la app.
const int maxStatementRows = 20000;
const int maxStatementLines = 5000;

/// Un extracto en columnas, tal como venía.
@immutable
class StatementTable {
  const StatementTable._(
    this.names,
    this.rows, {
    required this.separator,
    required this.now,
  });

  /// Cómo se llama cada columna; "Columna 3" si el archivo no lo dice.
  final List<String> names;

  /// Los renglones que van debajo del encabezado.
  final List<List<String>> rows;
  final String separator;
  final DateTime now;

  /// Un par de valores de esa columna, para reconocerla.
  List<String> examples(int column) {
    final found = <String>{};
    for (final row in rows.take(_sampleRows)) {
      final cell = column < row.length ? row[column] : '';
      if (cell.isEmpty) continue;
      found.add(_short(cell, 28));
      if (found.length == 2) break;
    }
    return found.toList();
  }

  /// Los movimientos según [c]. Los renglones que no lo son (saldos, totales)
  /// se saltan. [limit] es para mostrar solo los primeros.
  StatementReading read(StatementColumns c, {bool sure = true, int? limit}) {
    if (!c.complete) {
      return StatementReading(const [], table: this, columns: c, sure: false);
    }
    final monthFirst = _monthFirst(c.date!);
    final lines = <StatementLine>[];
    var unread = 0;
    String? firstUnread;
    var missingYear = false;
    var saysSide = c.amount == null;
    void skip(List<String> row) {
      unread++;
      firstUnread ??= _short(row.where((c) => c.isNotEmpty).join(', '), 60);
    }

    for (final raw in rows) {
      final row = _fit(raw, c);
      String cell(int? i) {
        final from = row ?? raw;
        return i != null && i < from.length ? from[i] : '';
      }

      final written = cell(c.date);
      final date = parseStatementDate(
        written,
        now: now,
        monthFirst: monthFirst,
      );
      final value = row == null ? null : _valueOf(c, cell);
      if (date == null) {
        // El pie ("Total") no tiene fecha. Uno que sí la quiso traer se cuenta.
        if ((value ?? 0) != 0 && _digit.hasMatch(written)) skip(raw);
        continue;
      }
      if (value == null) {
        skip(raw);
        continue;
      }
      if (value == 0) continue;
      final text = tidyDescription(cell(c.description));
      if (_balance.hasMatch(plainWords(text))) continue;
      saysSide = saysSide || value < 0 || wentOut(cell(c.side)) != null;
      missingYear = missingYear || lacksYear(written);
      lines.add(
        StatementLine(
          date: date,
          description: text.isEmpty ? 'Movimiento' : text,
          amount: value.round(),
          exact: value,
        ),
      );
      if (lines.length == limit) break;
      if (lines.length > maxStatementLines) {
        throw const StatementException(StatementProblem.tooMany);
      }
    }
    return StatementReading(
      lines,
      table: this,
      columns: c,
      sure: sure,
      saysSide: saysSide,
      unread: unread,
      firstUnread: firstUnread,
      missingYear: missingYear,
    );
  }

  /// Con su signo: negativo si salió. `null` si no se entiende, 0 si no hay.
  double? _valueOf(StatementColumns c, String Function(int? i) cell) {
    double? of(int? i) {
      final text = cell(i);
      return text.isEmpty || text == '-' ? 0 : exactStatementAmount(text);
    }

    if (c.amount == null) {
      final out = of(c.out);
      final into = of(c.into);
      return out == null || into == null ? null : into.abs() - out.abs();
    }
    final value = of(c.amount);
    if (value == null) return null;
    return switch (wentOut(cell(c.side))) {
      true => -value.abs(),
      false => value.abs(),
      null => value,
    };
  }

  /// Endereza un renglón con más celdas que columnas: una coma sin comillas lo
  /// partió ("24/10/2026,EXITO,-85,400.00"). `null` si no se sabe dónde: leerlo
  /// así daría $85 donde eran $85.400.
  List<String>? _fit(List<String> row, StatementColumns c) {
    var end = row.length;
    while (end > names.length && row[end - 1].isEmpty) {
      end--;
    }
    final extra = end - names.length;
    if (extra <= 0) return row;
    List<String> join(int at, String glue) => [
      ...row.take(at),
      row.sublist(at, at + extra + 1).join(glue),
      ...row.sublist(at + extra + 1, end),
    ];
    final at = c.amount;
    if (at != null && at + extra < end) {
      final parts = row.sublist(at, at + extra + 1);
      if (_firstThousands.hasMatch(parts.first) &&
          parts.skip(1).every(_nextThousands.hasMatch)) {
        return join(at, ',');
      }
    }
    // O la coma era del texto ("EXITO, CALLE 80").
    final text = c.description;
    if (text == null || text + extra >= end) return null;
    final pieces = row.sublist(text, text + extra + 1);
    return pieces.every(_hasLetter.hasMatch) ? join(text, ', ') : null;
  }

  /// El archivo escribe "10/24/2026": hay días que no pueden ser meses.
  bool _monthFirst(int column) {
    var dayFirst = 0;
    var monthFirst = 0;
    for (final row in rows.take(_sampleRows)) {
      if (column >= row.length || row[column].isEmpty) continue;
      if (parseStatementDate(row[column], now: now) != null) dayFirst++;
      if (parseStatementDate(row[column], now: now, monthFirst: true) != null) {
        monthFirst++;
      }
    }
    return monthFirst > dayFirst;
  }
}

String _short(String text, int most) =>
    text.length > most ? '${text.substring(0, most - 1).trimRight()}…' : text;

final RegExp _digit = RegExp(r'\d');
final RegExp _hasLetter = RegExp('[A-Za-zÁÉÍÓÚÜÑáéíóúüñ]');
final RegExp _firstThousands = RegExp(r'^\D*\d{1,3}$');
final RegExp _nextThousands = RegExp(r'^\d{3}(?:\.\d+)?\D*$');

/// "SALDO ANTERIOR" trae fecha y valor, y no es plata que entró.
final RegExp _balance = RegExp(
  r'^(?:nuevo )?saldo\b|^total(?:es)?$|'
  r'^total (?:de )?(?:debitos|creditos|cargos|abonos|movimientos|general)\b',
);

/// Cuántos renglones se miran para saber cómo viene el archivo.
const int _sampleRows = 200;

/// El encabezado puede venir después de unas líneas con datos del banco.
const int _headerRows = 40;

/// Lee un CSV sin saber de antemano cómo lo arma ese banco: qué separa las
/// columnas, dónde empiezan y qué trae cada una.
///
/// Si no se entiende del todo devuelve lo que se alcanzó a saber, para que la
/// persona elija las columnas. Lanza [StatementException] si ahí no hay
/// movimientos.
StatementReading readStatementText(String text, {required DateTime now}) {
  var rows = [
    for (final line in const LineSplitter().convert(text))
      if (line.trim().isNotEmpty) line,
  ];
  if (rows.length > maxStatementRows) {
    throw const StatementException(StatementProblem.tooMany);
  }
  // Excel anota en la primera línea con qué separó: "sep=;".
  final hint = rows.isEmpty ? null : _separatorHint.firstMatch(rows.first);
  if (hint != null) rows = rows.sublist(1);

  ({String separator, _Guess guess, int read, int even})? best;
  for (final separator in hint == null ? _separators : [hint[1]!]) {
    final sample = [
      for (final r in rows.take(_sampleRows)) splitStatementRow(r, separator),
    ];
    final widths = <int, int>{};
    for (final r in sample) {
      if (r.length > 1) widths[r.length] = (widths[r.length] ?? 0) + 1;
    }
    if (widths.isEmpty) continue;
    final usual = widths.entries.reduce((a, b) => b.value > a.value ? b : a);
    // Con el ancho del encabezado y, si los renglones traen más, con el de
    // ellos: puede faltar un nombre o sobrar una coma sin comillas.
    for (final wide in [false, true]) {
      final guess = _Guess.of(sample, now, usual: usual.key, wide: wide);
      final found = (
        separator: separator,
        guess: guess,
        read: guess
            .table(sample, separator, now)
            .read(guess.columns)
            .lines
            .length,
        even: usual.value,
      );
      // Manda lo que deja leer más movimientos; si nada, lo más parejo.
      if (best == null ||
          found.read > best.read ||
          (best.read == 0 && found.read == 0 && found.even > best.even)) {
        best = found;
      }
    }
  }
  if (best == null) {
    throw const StatementException(StatementProblem.noMovements);
  }
  final table = best.guess.table(
    [for (final r in rows) splitStatementRow(r, best.separator)],
    best.separator,
    now,
  );
  final reading = table.read(best.guess.columns, sure: best.guess.sure);
  if (reading.lines.isEmpty && !table._couldBeStatement) {
    throw const StatementException(StatementProblem.noMovements);
  }
  return reading;
}

const List<String> _separators = [';', '\t', ',', '|'];
final RegExp _separatorHint = RegExp(
  r'^\s*"?sep=(.)"?\s*$',
  caseSensitive: false,
);

extension on StatementTable {
  /// Hay renglones con una fecha y un monto: con las columnas bien puestas
  /// puede salir algo.
  bool get _couldBeStatement => rows
      .take(_sampleRows)
      .any(
        (r) =>
            r.any((c) => _isDate(c, now)) &&
            r.any((c) => !_isDate(c, now) && _isMoney(c)),
      );
}

bool _isDate(String cell, DateTime now) =>
    parseStatementDate(cell, now: now) != null ||
    parseStatementDate(cell, now: now, monthFirst: true) != null;

bool _isMoney(String cell) =>
    !looksLikeCode(cell) && exactStatementAmount(cell) != null;

/// Lo que hay en una columna, contando solo los renglones con fecha.
class _Column {
  int filled = 0;
  int dates = 0;

  /// Fechas con año: "1/12" también puede ser una cuota.
  int fullDates = 0;
  int money = 0;
  int nonzero = 0;
  int negative = 0;
  int outs = 0;
  int intos = 0;
  int texts = 0;
  int letters = 0;
  final Set<String> distinct = {};
  final List<double?> values = [];

  bool get isMoney => money > 0 && money >= filled * 0.8;
  bool get saysSide => filled > 0 && outs + intos >= filled * 0.8;
  bool get isText => texts > 0 && texts >= filled * 0.5;
}

/// Dónde está el encabezado y qué trae cada columna, según sus nombres y lo que
/// hay debajo.
class _Guess {
  const _Guess(this.header, this.width, this.columns, {required this.sure});

  /// [usual] es cuántas celdas traen casi todos los renglones; con [wide] el
  /// encabezado se estira hasta ahí.
  factory _Guess.of(
    List<List<String>> sample,
    DateTime now, {
    required int usual,
    required bool wide,
  }) {
    _Guess? best;
    var known = 0;
    for (final (h, row) in sample.take(_headerRows).indexed) {
      final names = [for (final c in row) plainWords(c)];
      if (!names.any((n) => _hasAny(n, _dateNames))) continue;
      // Un encabezado no trae datos: "Fecha de generación;24/10/2026" es de los
      // del banco, y un movimiento también puede decir "fecha".
      if (row.any((c) => _isDate(c, now) || _isMoney(c))) continue;
      final width = wide ? math.max(row.length, usual) : row.length;
      names.addAll(List.filled(width - names.length, ''));
      final body = _measure(sample.skip(h + 1), width, now);
      final (columns, named, sure) = _choose(names, body);
      if (!columns.complete || named <= known) continue;
      known = named;
      best = _Guess(h, width, columns, sure: sure);
    }
    if (best != null) return best;
    final body = _measure(sample, usual, now);
    final (columns, _, sure) = _choose(List.filled(usual, ''), body);
    return _Guess(-1, usual, columns, sure: sure);
  }

  /// En qué renglón va; -1 si el archivo no trae.
  final int header;
  final int width;
  final StatementColumns columns;
  final bool sure;

  StatementTable table(
    List<List<String>> rows,
    String separator,
    DateTime now,
  ) {
    final top = header < 0 ? const <String>[] : rows[header];
    return StatementTable._(
      [
        for (var i = 0; i < width; i++)
          if (i < top.length && top[i].isNotEmpty)
            top[i]
          else
            'Columna ${i + 1}',
      ],
      rows.sublist(header + 1),
      separator: separator,
      now: now,
    );
  }

  static List<_Column> _measure(
    Iterable<List<String>> rows,
    int width,
    DateTime now,
  ) {
    final columns = [for (var i = 0; i < width; i++) _Column()];
    for (final row in rows) {
      if (!row.any((c) => _isDate(c, now))) continue;
      for (final (i, column) in columns.indexed) {
        final cell = i < row.length ? row[i] : '';
        if (cell.isEmpty) {
          column.values.add(null);
          continue;
        }
        column
          ..filled += 1
          ..distinct.add(cell);
        if (_isDate(cell, now)) {
          column.dates++;
          if (!lacksYear(cell)) column.fullDates++;
          column.values.add(null);
          continue;
        }
        final value = _isMoney(cell) ? exactStatementAmount(cell) : null;
        column.values.add(value);
        if (value != null) {
          column.money++;
          if (value != 0) column.nonzero++;
          if (value < 0) column.negative++;
          continue;
        }
        switch (wentOut(cell)) {
          case true:
            column.outs++;
          case false:
            column.intos++;
          case null:
        }
        final letters = cell.replaceAll(_notLetter, '').length;
        if (letters >= 3) {
          column.texts++;
          column.letters += letters;
        }
      }
    }
    return columns;
  }

  /// Qué trae cada columna, cuántas se supo por su nombre y si no hubo dudas.
  static (StatementColumns, int, bool) _choose(
    List<String> names,
    List<_Column> body,
  ) {
    final used = <int>{};
    var named = 0;

    /// La primera columna libre que se llame como dice la lista y traiga lo que
    /// tiene que traer.
    int? find(
      List<String> wanted,
      bool Function(int i) fits, {
      List<String> never = const [],
      List<String> last = const [],
    }) {
      // Primero el nombre exacto; después, el primero de la lista que lo
      // contenga. Lo de [last] solo si no queda más.
      final passes = <bool Function(String own, String name)>[
        (own, name) => own == name,
        (own, name) => _says(own, name) && !_hasAny(own, last),
        _says,
      ];
      for (final matches in passes) {
        for (final name in wanted) {
          for (final (i, own) in names.indexed) {
            if (used.contains(i) || own.isEmpty || _hasAny(own, never)) {
              continue;
            }
            if (matches(own, name) && fits(i)) return i;
          }
        }
      }
      return null;
    }

    /// Una columna sirve para una sola cosa.
    int? take(int? i) {
      if (i == null) return null;
      if (names[i].isNotEmpty) named++;
      used.add(i);
      return i;
    }

    // La fecha. Si ningún nombre la dice, la que trae más.
    int? mostDates() {
      int? best;
      for (final (i, d) in body.indexed) {
        if (d.dates == 0) continue;
        final b = best == null ? null : body[best];
        if (b == null ||
            d.fullDates > b.fullDates ||
            (d.fullDates == b.fullDates && d.dates > b.dates)) {
          best = i;
        }
      }
      return best;
    }

    final date = take(
      find(_dateNames, (i) => body[i].dates > 0) ?? mostDates(),
    );

    // El valor. Si hay una columna para lo que salió y otra para lo que entró,
    // mandan sobre la que diga "valor": puede ser la del saldo. Con el nombre a
    // favor bastan unos pocos montos: el resto son renglones dañados.
    bool pays(int i) =>
        body[i].nonzero > 0 && body[i].money * 4 >= body[i].filled;
    bool splits(int i) =>
        body[i].filled == 0 || body[i].money == body[i].filled || pays(i);
    var out = find(_outNames, splits, never: _neverMoney);
    var into = find(_intoNames, splits, never: _neverMoney);
    int? amount;
    var sure = true;
    if (out == null || into == null || !(pays(out) || pays(into))) {
      final single = out ?? into;
      amount = find(_amountNames, pays, never: _neverMoney, last: _lastMoney);
      if (amount != null || single == null || !pays(single)) {
        out = null;
        into = null;
      }
    }
    if (amount == null && out == null && into == null) {
      final options = [
        for (var i = 0; i < body.length; i++)
          if (!used.contains(i) &&
              body[i].isMoney &&
              body[i].nonzero > 0 &&
              !_hasAny(names[i], _neverMoney))
            i,
      ];
      if (options.isNotEmpty) (amount, sure) = _valueAmong(options, body);
    }
    take(amount);
    take(out);
    take(into);

    // La que dice si salió o entró.
    int? side;
    if (amount != null) {
      side = find(_sideNames, (i) => body[i].saysSide);
      // Sin nombre, solo si trae de las dos: una columna llena de "C" puede ser
      // cualquier cosa.
      if (side == null && body[amount].negative == 0) {
        final i = body.indexWhere(
          (b) => b.saysSide && b.outs > 0 && b.intos > 0,
        );
        if (i >= 0 && !used.contains(i)) side = i;
      }
      take(side);
    }

    // Qué fue.
    bool text(int i) => body[i].isText;
    var description =
        find(_textNames, text, never: _neverText) ??
        find(_lastTextNames, text, never: _neverText);
    final byName = description != null;
    for (final (i, b) in body.indexed) {
      if (used.contains(i) || i == description || !b.isText) continue;
      final best = description == null ? null : body[description];
      final richer = best == null || b.distinct.length > best.distinct.length;
      // "Compra" en todos los renglones no dice nada si al lado va el comercio.
      final poor =
          best != null &&
          best.filled >= 4 &&
          best.distinct.length * 3 <= best.filled;
      if (best == null ||
          (byName && poor && b.distinct.length > best.distinct.length * 2) ||
          (!byName &&
              (richer ||
                  (b.distinct.length == best.distinct.length &&
                      b.letters > best.letters)))) {
        description = i;
      }
    }
    take(description);

    return (
      StatementColumns(
        date: date,
        description: description,
        amount: amount,
        out: out,
        into: into,
        side: side,
      ),
      named,
      sure,
    );
  }

  /// Entre varias columnas de plata sin nombre, cuál es el valor. La otra suele
  /// ser el saldo: cambia, de un renglón a otro, justo lo que dice el valor.
  static (int, bool) _valueAmong(List<int> options, List<_Column> body) {
    if (options.length == 1) return (options.single, true);
    for (final value in options) {
      for (final balance in options) {
        if (value == balance) continue;
        final v = body[value].values;
        final b = body[balance].values;
        var compared = 0;
        var agreed = 0;
        for (var i = 1; i < v.length; i++) {
          final (now, before) = (b[i], b[i - 1]);
          if (now == null || before == null) continue;
          compared++;
          final step = (now - before).abs();
          final near = [
            v[i],
            v[i - 1],
          ].any((x) => x != null && x != 0 && (x.abs() - step).abs() < 1);
          if (near) agreed++;
        }
        if (compared >= 2 && agreed >= compared * 0.6) return (value, true);
      }
    }
    // El saldo casi nunca es negativo; el valor, sí.
    final signed = options.where((i) => body[i].negative > 0).toList();
    return (signed.length == 1 ? signed.single : options.first, false);
  }
}

final RegExp _notLetter = RegExp('[^A-Za-zÁÉÍÓÚÜÑáéíóúüñ]');

/// [name] trae una palabra que empieza por [word]: "debitos" dice "debito". Las
/// cortas van enteras: "nombre" no dice "no".
bool _says(String name, String word) => word.length > 3
    ? ' $name'.contains(' $word')
    : ' $name '.contains(' $word ');

bool _hasAny(String name, List<String> words) =>
    words.any((w) => _says(name, w));

const List<String> _dateNames = [
  'fecha', 'fecha movimiento', 'fecha de movimiento', //
  'fecha del movimiento', 'fecha transaccion', 'fecha de transaccion', //
  'fecha de la transaccion', 'fecha operacion', 'fecha de operacion', //
  'fecha compra', 'fecha de compra', 'date', 'dia',
];
const List<String> _amountNames = [
  'valor', 'monto', 'importe', 'valor total', 'monto total', //
  'valor movimiento', 'valor del movimiento', 'valor transaccion', //
  'valor de la transaccion', 'valor original', 'valor compra', //
  'valor de la compra', 'valor cop', 'valor pesos', 'valor en pesos', //
  'total', 'amount', 'cantidad',
];
const List<String> _outNames = [
  'debito', 'debitos', 'cargo', 'cargos', 'retiro', 'retiros', //
  'salida', 'salidas', 'egreso', 'egresos', 'gasto', 'gastos', 'debe', //
  'debit',
];
const List<String> _intoNames = [
  'credito', 'creditos', 'abono', 'abonos', 'deposito', 'depositos', //
  'consignacion', 'consignaciones', 'entrada', 'entradas', //
  'ingreso', 'ingresos', 'haber', 'credit',
];

/// Traen cifras que no son el valor de un movimiento.
const List<String> _neverMoney = [
  'saldo', 'balance', 'fecha', 'tasa', 'numero', 'nro', 'no', 'cuenta', //
  'tarjeta', 'referencia', 'codigo', 'documento', 'nit', 'cuotas', //
  'tipo', 'cupo',
];

/// Son plata, pero casi siempre hay otra columna con el total.
const List<String> _lastMoney = [
  'cheque', 'cuota', 'usd', 'dolar', 'eur', 'euro', 'iva', 'gmf', //
  'comision', 'propina', 'base',
];
const List<String> _sideNames = [
  'naturaleza', 'signo', 'debito credito', 'credito debito', 'db cr', //
  'cr db', 'd c', 'dc', 'tipo', 'clase', 'operacion', 'transaccion', //
  'movimiento',
];
const List<String> _textNames = [
  'descripcion', 'concepto', 'detalle', 'comercio', 'establecimiento', //
  'beneficiario', 'titulo', 'nombre', 'motivo', 'transaccion', //
  'observacion', 'description', 'title', 'merchant', 'memo',
];

/// Solo si no hay nada mejor: "Referencia" suele ser un número y "Movimiento"
/// se dice de muchas cosas.
const List<String> _lastTextNames = ['movimiento', 'referencia'];
const List<String> _neverText = [
  'fecha',
  'tipo',
  'numero',
  'nro',
  'no',
  'codigo',
  'id',
  'saldo',
  'valor',
];

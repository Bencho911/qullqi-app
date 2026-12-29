import 'dart:typed_data';

import 'package:flutter/foundation.dart' show immutable;

import 'package:inti/core/clock/clock.dart';
import 'package:inti/features/transactions/domain/category_suggestion.dart';
import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:inti/features/transactions/domain/transaction_filter.dart'
    show normalizeForSearch;

/// Tamaño máximo de un extracto (los de un año caben de sobra).
const int maxStatementBytes = 10 * 1024 * 1024;

/// Formatos que acepta la importación.
enum StatementFormat {
  csv,
  excel,
  pdf;

  static const extensions = ['pdf', 'xlsx', 'xls', 'csv', 'txt'];

  /// `null` si el archivo no es de un formato que leamos.
  static StatementFormat? of(String fileName) {
    final dot = fileName.lastIndexOf('.');
    if (dot < 0) return null;
    return switch (fileName.substring(dot + 1).toLowerCase()) {
      'csv' || 'txt' => StatementFormat.csv,
      'xlsx' || 'xls' => StatementFormat.excel,
      'pdf' => StatementFormat.pdf,
      _ => null,
    };
  }

  /// Lo que dicen los primeros bytes: el nombre a veces miente ("extracto.csv"
  /// que por dentro es un Excel). `null` si es texto o no se sabe.
  static StatementFormat? inside(Uint8List bytes) {
    bool starts(List<int> mark) {
      if (bytes.length < mark.length) return false;
      for (final (i, b) in mark.indexed) {
        if (bytes[i] != b) return false;
      }
      return true;
    }

    // "%PDF".
    if (starts(const [0x25, 0x50, 0x44, 0x46])) return StatementFormat.pdf;
    // Un .xlsx es un zip ("PK"); un .xls de los viejos empieza así.
    if (starts(const [0x50, 0x4B]) || starts(const [0xD0, 0xCF, 0x11, 0xE0])) {
      return StatementFormat.excel;
    }
    return null;
  }
}

/// El archivo que eligió la persona.
@immutable
class StatementFile {
  const StatementFile({required this.name, required this.bytes});

  final String name;
  final Uint8List bytes;

  /// `null` si no es un extracto que podamos leer.
  StatementFormat? get format {
    final named = StatementFormat.of(name);
    return named == null ? null : StatementFormat.inside(bytes) ?? named;
  }
}

/// Un renglón del extracto.
@immutable
class StatementLine {
  const StatementLine({
    required this.date,
    required this.description,
    required this.amount,
    this._exact,
  });

  final DateTime date;
  final String description;

  /// En pesos y con signo: negativo si salió de la cuenta.
  final int amount;

  final double? _exact;

  /// Como venía en el archivo, con centavos y en la moneda de la cuenta.
  double get exact => _exact ?? amount.toDouble();

  /// El mismo, pero al revés: lo que salió, entró.
  StatementLine get opposite => StatementLine(
    date: date,
    description: description,
    amount: -amount,
    exact: -exact,
  );

  /// En pesos, para una cuenta que se lleva en otra moneda.
  StatementLine at(double rate) => StatementLine(
    date: date,
    description: description,
    amount: (exact * rate).round(),
    exact: exact,
  );

  @override
  bool operator ==(Object other) =>
      other is StatementLine &&
      other.date == date &&
      other.description == description &&
      other.amount == amount &&
      other.exact == exact;

  @override
  int get hashCode => Object.hash(date, description, amount, exact);
}

enum StatementProblem {
  unsupported(
    'Ese archivo no es un extracto que podamos leer',
    'Usa el PDF, el Excel o el CSV que descargas de tu banco. Una foto no '
        'sirve.',
  ),
  tooLarge(
    'El archivo es muy grande',
    'Descarga el extracto de menos meses (hasta 10 MB) y elígelo de nuevo.',
  ),
  tooMany(
    'El extracto trae demasiados movimientos',
    'Traemos hasta 5.000 de una vez. Descarga uno de menos meses y elígelo de '
        'nuevo.',
  ),
  noMovements(
    'No encontramos movimientos en el archivo',
    'Mira que sea el extracto de la cuenta y no un certificado o un resumen.',
  ),

  /// Falta la clave. No es una falla: se pide en la misma pantalla.
  protected(
    'Este PDF tiene clave',
    'Escríbela para abrirlo. También sirve el Excel o el CSV.',
  ),
  wrongPassword(
    'Esa clave no abre el PDF',
    'Suele ser tu cédula, sin puntos ni espacios.',
  ),
  cannotOpen(
    'No pudimos abrir tus archivos',
    'El teléfono no nos dejó. Intenta de nuevo.',
  ),
  cannotCompare(
    'No pudimos ver qué movimientos ya tienes',
    'Sin eso podríamos repetirlos. El extracto sí se leyó: intenta de nuevo en '
        'un momento.',
  ),
  failed(
    'No pudimos leer el extracto',
    'Falló de nuestro lado y no se importó nada. Intenta de nuevo en un '
        'momento.',
  );

  StatementProblem(this.title, this.message);

  final String title;
  final String message;
}

class StatementException implements Exception {
  const StatementException(this.problem);

  final StatementProblem problem;

  @override
  String toString() => 'StatementException(${problem.name})';
}

/// Palabras de un traslado entre cuentas propias o un pago de tarjeta.
const _transferWords = [
  'traslado',
  'transferencia a cuenta propia',
  'pago tarjeta',
  'pago tc',
  'abono tarjeta',
];

/// Categoría sugerida para un renglón; la persona puede cambiarla después.
String guessCategory(StatementLine line) {
  final known = categoryByWords(line.description);
  if (known != null) return known;
  return line.amount > 0 ? Categories.transferIn.id : Categories.other.id;
}

/// Si el renglón parece plata entre cuentas propias (se marca para revisar y no
/// cuenta hasta que la persona responda).
///
/// En una tarjeta ([card]) lo que entra es un pago o una devolución: nunca un
/// ingreso, así que siempre se pregunta.
bool looksLikeTransfer(StatementLine line, {bool card = false}) {
  if (card && line.amount > 0) return true;
  final text = normalizeForSearch(line.description);
  return _transferWords.any(text.contains);
}

/// [lines] en pesos, a [rate] cada unidad, sin los que no llegan a uno: los
/// $0,35 de intereses de un día quedarían como un movimiento de $0.
List<StatementLine> inPesos(
  List<StatementLine> lines, {
  required double rate,
}) => [
  for (final l in lines)
    if (l.at(rate) case final pesos when pesos.amount != 0) pesos,
];

/// Un renglón listo para importar.
@immutable
class ImportCandidate {
  const ImportCandidate({required this.line, this.match, this.index = 0});

  final StatementLine line;

  /// El movimiento de la cuenta con la misma fecha y el mismo valor: casi
  /// seguro es este.
  final Transaction? match;

  /// Qué renglón era en el extracto: no cambia al leerlo de otra forma.
  final int index;

  bool get duplicate => match != null;
}

/// Compara el extracto con lo que ya tiene la cuenta, del más reciente al
/// más antiguo. Cada movimiento existente cubre a un solo renglón: dos
/// compras iguales el mismo día no se confunden con una.
List<ImportCandidate> matchStatement(
  List<StatementLine> lines,
  List<Transaction> existing,
  String accountId,
) {
  final pool = <(DateTime, int), List<Transaction>>{};
  for (final t in existing) {
    // Un traslado que ya se sabe que llegó aquí también es de esta cuenta.
    if (!t.touches(accountId)) continue;
    pool
        .putIfAbsent((dateOnly(t.date), t.effectOn(accountId)), () => [])
        .add(t);
  }
  Transaction? take(StatementLine l) {
    final same = pool[(dateOnly(l.date), l.amount)];
    return same == null || same.isEmpty ? null : same.removeAt(0);
  }

  final sorted = lines.indexed.toList()
    ..sort((a, b) {
      final byDate = b.$2.date.compareTo(a.$2.date);
      // El mismo día, en el orden del extracto.
      return byDate != 0 ? byDate : a.$1.compareTo(b.$1);
    });
  return [
    for (final (i, l) in sorted)
      ImportCandidate(line: l, match: take(l), index: i),
  ];
}

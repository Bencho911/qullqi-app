import 'package:flutter/foundation.dart';

import 'package:inti/features/statements/domain/statement.dart';

/// Cuántos renglones se van a traer y cuánta plata suman, para comparar con lo
/// que dice el extracto.
@immutable
class LineTally {
  const LineTally({this.count = 0, this.out = 0, this.into = 0});

  final int count;

  /// Lo que salió y lo que entró, en la moneda de la cuenta.
  final double out;
  final double into;

  LineTally plus(StatementLine line, {required bool foreign, int times = 1}) {
    final value = (foreign ? line.exact : line.amount.toDouble()) * times;
    final left = line.amount < 0;
    return LineTally(
      count: count + times,
      out: left ? out - value : out,
      into: left ? into : into + value,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is LineTally &&
      other.count == count &&
      other.out == out &&
      other.into == into;

  @override
  int get hashCode => Object.hash(count, out, into);
}

/// Qué renglones del extracto se van a traer.
///
/// Cada renglón avisa por su cuenta: marcar uno no reconstruye los otros 399.
class LineSelection {
  /// Los que ya estaban en Inti empiezan sin marcar. [choices] es lo que la
  /// persona ya había marcado o quitado al leer el archivo de otra forma.
  LineSelection(
    this.candidates, {
    Map<int, bool> choices = const {},
    this.foreign = false,
  }) : _choices = {...choices},
       _marks = [
         for (final c in candidates)
           ValueNotifier(choices[c.index] ?? !c.duplicate),
       ] {
    _recount();
  }

  final List<ImportCandidate> candidates;

  /// La cuenta se lleva en otra moneda: las sumas van en ella.
  final bool foreign;
  final List<ValueNotifier<bool>> _marks;
  final Map<int, bool> _choices;

  /// Lo que la persona cambió a mano, por renglón del extracto.
  Map<int, bool> get choices => Map.unmodifiable(_choices);

  /// Lo que hay marcado.
  final ValueNotifier<LineTally> tally = ValueNotifier(const LineTally());

  /// Cuántos ya estaban en Inti.
  late final int duplicates = candidates.where((c) => c.duplicate).length;

  ValueListenable<bool> at(int i) => _marks[i];

  void toggle(int i) {
    final on = !_marks[i].value;
    final c = candidates[i];
    _marks[i].value = on;
    _choices[c.index] = on;
    tally.value = tally.value.plus(
      c.line,
      foreign: foreign,
      times: on ? 1 : -1,
    );
  }

  /// Marca todos los que faltan en Inti.
  void markFresh() {
    _choices.clear();
    _setAll((c) => !c.duplicate);
  }

  void clear() {
    for (final c in candidates) {
      _choices[c.index] = false;
    }
    _setAll((_) => false);
  }

  void _setAll(bool Function(ImportCandidate c) on) {
    for (final (i, c) in candidates.indexed) {
      _marks[i].value = on(c);
    }
    _recount();
  }

  void _recount() {
    var all = const LineTally();
    for (final l in chosen) {
      all = all.plus(l, foreign: foreign);
    }
    tally.value = all;
  }

  List<StatementLine> get chosen => [
    for (final (i, c) in candidates.indexed)
      if (_marks[i].value) c.line,
  ];

  void dispose() {
    tally.dispose();
    for (final m in _marks) {
      m.dispose();
    }
  }
}

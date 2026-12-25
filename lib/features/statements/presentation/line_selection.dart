import 'package:flutter/foundation.dart';

import 'package:inti/features/statements/domain/statement.dart';

/// Qué renglones del extracto se van a traer.
///
/// Cada renglón avisa por su cuenta: marcar uno no reconstruye los otros 399.
class LineSelection {
  /// Los que ya estaban en Inti empiezan sin marcar.
  LineSelection(this.candidates)
    : _marks = [for (final c in candidates) ValueNotifier(!c.duplicate)] {
    count.value = _marks.where((m) => m.value).length;
  }

  final List<ImportCandidate> candidates;
  final List<ValueNotifier<bool>> _marks;

  /// Cuántos hay marcados.
  final ValueNotifier<int> count = ValueNotifier(0);

  /// Cuántos ya estaban en Inti.
  late final int duplicates = candidates.where((c) => c.duplicate).length;

  /// Los que faltan en Inti.
  int get fresh => candidates.length - duplicates;

  ValueListenable<bool> at(int i) => _marks[i];

  void toggle(int i) {
    final mark = _marks[i]..value = !_marks[i].value;
    count.value += mark.value ? 1 : -1;
  }

  /// Marca todos los que faltan en Inti.
  void markFresh() => _setAll((c) => !c.duplicate);

  void clear() => _setAll((_) => false);

  void _setAll(bool Function(ImportCandidate c) on) {
    for (final (i, c) in candidates.indexed) {
      _marks[i].value = on(c);
    }
    count.value = _marks.where((m) => m.value).length;
  }

  List<StatementLine> get chosen => [
    for (final (i, c) in candidates.indexed)
      if (_marks[i].value) c.line,
  ];

  void dispose() {
    count.dispose();
    for (final m in _marks) {
      m.dispose();
    }
  }
}

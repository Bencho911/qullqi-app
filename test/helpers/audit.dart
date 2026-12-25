import 'dart:ui' show CheckedState, Tristate;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'contrast.dart';

/// Revisa lo que se le puede exigir a cualquier pantalla y devuelve los
/// problemas en frases que dicen dónde mirar.
///
/// - Todo lo que se presenta como control se puede activar con lector de
///   pantalla, tiene nombre y mide al menos 48 × 48.
/// - Ningún monto se parte en dos líneas y ninguna palabra se corta.
/// - Con texto normal, nada queda recortado con puntos suspensivos.
List<String> auditScreen(WidgetTester tester, {required bool truncation}) => [
  ..._controls(tester),
  ..._texts(tester, truncation: truncation),
];

Rect _rectOf(SemanticsNode node, double ratio) {
  var transform = Matrix4.identity();
  SemanticsNode? n = node;
  while (n != null) {
    final t = n.transform;
    if (t != null) transform = t.multiplied(transform);
    n = n.parent;
  }
  final r = MatrixUtils.transformRect(transform, node.rect);
  return Rect.fromLTRB(
    r.left / ratio,
    r.top / ratio,
    r.right / ratio,
    r.bottom / ratio,
  );
}

Iterable<String> _controls(WidgetTester tester) sync* {
  final view = tester.binding.renderViews.first;
  final root = view.owner!.semanticsOwner!.rootSemanticsNode!;
  final ratio = tester.view.devicePixelRatio;
  final screen = Offset.zero & view.size;

  final nodes = <SemanticsNode>[];
  void walk(SemanticsNode n) {
    if (!n.isMergedIntoParent) nodes.add(n);
    n.visitChildren((c) {
      walk(c);
      return true;
    });
  }

  walk(root);

  // Ventanas por las que se ve el contenido: la pantalla y cada lista.
  final windows = [
    screen,
    for (final e in find.byType(Scrollable).evaluate())
      if (e.renderObject case final RenderBox box when box.hasSize)
        MatrixUtils.transformRect(
          box.getTransformTo(null),
          Offset.zero & box.size,
        ),
  ];
  for (final n in nodes) {
    final d = n.getSemanticsData();
    final f = d.flagsCollection;
    if (f.isHidden) continue;
    final rect = _rectOf(n, ratio);
    if (rect.isEmpty || !screen.overlaps(rect)) continue;
    // Lo que se asoma a medias por el borde de una lista (o de la pantalla)
    // solo se puede medir en el otro sentido.
    bool near(double a, double b) => (a - b).abs() < 0.6;
    final cutX = windows.any(
      (w) => near(rect.left, w.left) || near(rect.right, w.right),
    );
    final cutY = windows.any(
      (w) => near(rect.top, w.top) || near(rect.bottom, w.bottom),
    );
    final small = (!cutX && rect.width < 47.5) || (!cutY && rect.height < 47.5);
    final name = [
      d.label,
      d.value,
      d.tooltip,
      d.hint,
    ].where((s) => s.trim().isNotEmpty).join(' / ').replaceAll('\n', ' ');
    final where =
        '(${rect.left.round()},${rect.top.round()} '
        '${rect.width.toStringAsFixed(0)}×${rect.height.toStringAsFixed(0)})';
    final tappable =
        d.hasAction(SemanticsAction.tap) ||
        d.hasAction(SemanticsAction.longPress);
    final disabled = f.isEnabled == Tristate.isFalse;
    final looksLikeControl =
        f.isButton ||
        f.isLink ||
        f.isToggled != Tristate.none ||
        f.isChecked != CheckedState.none;
    if (looksLikeControl && !tappable && !disabled) {
      yield 'Control que no se puede activar: "$name" $where';
    }
    if (!tappable) continue;
    if (name.isEmpty) yield 'Control sin nombre $where';
    if (small && !f.isTextField) {
      yield 'Área táctil pequeña: "$name" $where';
    }
  }
}

final RegExp _letter = RegExp('[A-Za-zÁÉÍÓÚÜÑáéíóúüñ0-9@.]');
final RegExp _money = RegExp(r'[−+]?\$[\d.]+');

Iterable<String> _texts(WidgetTester tester, {required bool truncation}) sync* {
  for (final e in find.byType(RichText).evaluate()) {
    final ro = e.renderObject;
    if (ro is! RenderParagraph || !ro.hasSize || ro.size.isEmpty) continue;
    final plain = ro.text.toPlainText();
    if (plain.trim().isEmpty || isIconText(plain.trim())) continue;
    var hidden = false;
    var decorative = false;
    e.visitAncestorElements((a) {
      final w = a.widget;
      if (w is Offstage && w.offstage) hidden = true;
      if (w is Opacity && w.opacity == 0) hidden = true;
      if (w is ExcludeSemantics && w.excluding) decorative = true;
      return !hidden;
    });
    if (hidden) continue;
    if (truncation && !decorative && ro.didExceedMaxLines) {
      yield 'Texto recortado: "$plain"';
    }
    final painter = TextPainter(
      text: ro.text,
      textDirection: ro.textDirection,
      textScaler: ro.textScaler,
      textAlign: ro.textAlign,
      maxLines: ro.maxLines,
      strutStyle: ro.strutStyle,
      textWidthBasis: ro.textWidthBasis,
      textHeightBehavior: ro.textHeightBehavior,
    )..layout(maxWidth: ro.size.width + 0.5);
    var at = 0;
    // Sin salto de línea no hay nada que se parta.
    if (!ro.softWrap) at = plain.length;
    while (at < plain.length) {
      final end = painter.getLineBoundary(TextPosition(offset: at)).end;
      if (end <= at) break;
      if (end < plain.length &&
          _letter.hasMatch(plain[end - 1]) &&
          _letter.hasMatch(plain[end])) {
        final from = (end - 10).clamp(0, plain.length);
        final to = (end + 10).clamp(0, plain.length);
        yield 'Palabra partida: "…${plain.substring(from, end)}|'
            '${plain.substring(end, to)}…"';
      }
      for (final m in _money.allMatches(plain)) {
        if (m.start < end && m.end > end) {
          yield 'Monto partido en dos líneas: "${m.group(0)}"';
        }
      }
      at = end;
    }
    painter.dispose();
  }
}

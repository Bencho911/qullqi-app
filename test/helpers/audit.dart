import 'dart:math' as math;
import 'dart:ui' show CheckedState, Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'contrast.dart';

/// Revisa lo que se le puede exigir a cualquier pantalla, de arriba a abajo, y
/// devuelve los problemas en frases que dicen dónde mirar.
///
/// - Todo lo que se presenta como control se puede activar con lector de
///   pantalla y con teclado físico, tiene nombre y mide al menos 48 × 48.
/// - La pantalla dice cómo se llama al abrirla, y los montos y números de
///   cuenta se oyen como se dicen, no como se escriben.
/// - Ningún monto se parte en dos líneas, ninguna palabra se corta y ningún
///   texto termina en puntos suspensivos, con cualquier tamaño de letra.
Future<List<String>> auditScreen(WidgetTester tester) async {
  final problems = <String>{..._window(tester), ..._routeName(tester)};
  final scroll = _mainScroll(tester);
  if (scroll != null) {
    // De a poco menos de una pantalla: nada queda sin revisar en el corte.
    while (scroll.pixels < scroll.maxScrollExtent - 1) {
      final before = scroll.pixels;
      scroll.jumpTo(
        math.min(
          before + scroll.viewportDimension * 0.7,
          scroll.maxScrollExtent,
        ),
      );
      await tester.pumpAndSettle();
      problems.addAll(_window(tester));
      if (scroll.pixels <= before) break;
    }
    if (scroll.hasContentDimensions) {
      scroll.jumpTo(scroll.minScrollExtent);
      await tester.pumpAndSettle();
    }
  }
  return problems.toList();
}

/// Lo que se ve ahora mismo, sin desplazar.
List<String> _window(WidgetTester tester) => [
  ..._controls(tester),
  ..._texts(tester),
  ..._announcements(tester),
];

/// Lo que el lector dice solo lleva su texto en el mismo nodo: el teléfono
/// anuncia el nombre del nodo marcado, no lo que tiene adentro.
Iterable<String> _announcements(WidgetTester tester) sync* {
  for (final n in _nodes(tester)) {
    final d = n.getSemanticsData();
    if (!d.flagsCollection.isLiveRegion) continue;
    if (d.label.isNotEmpty || d.value.isNotEmpty) continue;
    String? inside;
    void look(SemanticsNode m) {
      final label = m.getSemanticsData().label;
      if (label.isNotEmpty) inside ??= label;
      m.visitChildren((c) {
        look(c);
        return true;
      });
    }

    look(n);
    if (inside != null) yield 'El lector no anunciaría «$inside»';
  }
}

/// El desplazamiento vertical más grande de lo que está al frente (la página,
/// o la hoja que tiene encima).
ScrollPosition? _mainScroll(WidgetTester tester) {
  ScrollPosition? best;
  var area = 0.0;
  for (final e in find.byType(Scrollable).evaluate()) {
    if (isCovered(e)) continue;
    final state = (e as StatefulElement).state as ScrollableState;
    final p = state.position;
    if (p.axis != Axis.vertical || !p.hasContentDimensions) continue;
    final box = e.renderObject;
    if (box is! RenderBox || !box.hasSize) continue;
    final a = box.size.width * box.size.height;
    if (a > area) {
      best = p;
      area = a;
    }
  }
  return best;
}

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

List<SemanticsNode> _nodes(WidgetTester tester) {
  final view = tester.binding.renderViews.first;
  final nodes = <SemanticsNode>[];
  void walk(SemanticsNode n) {
    if (!n.isMergedIntoParent) nodes.add(n);
    n.visitChildren((c) {
      walk(c);
      return true;
    });
  }

  walk(view.owner!.semanticsOwner!.rootSemanticsNode!);
  return nodes;
}

/// El lector dice cómo se llama la pantalla (o la hoja) al abrirla.
Iterable<String> _routeName(WidgetTester tester) sync* {
  final named = _nodes(tester).map((n) => n.getSemanticsData()).where((d) {
    return d.flagsCollection.namesRoute && d.label.trim().isNotEmpty;
  });
  if (named.isEmpty) yield 'La pantalla no dice cómo se llama al abrirla';
}

/// Las teclas de los teclados de Inti: el tabulador las salta a propósito,
/// porque el teclado físico escribe los números directo (ver `NumberPad`).
final RegExp _padKey = RegExp(r'^(\d|Tres ceros|Coma|Borrar .*)$');

/// Lo que el lector diría letra por letra, repetido o sin sentido.
final RegExp _badlySpoken = RegExp(r'\$|••|\.\.(?!\.)|\bnull\b|:\.|,\.|\( ?\)');

Iterable<String> _controls(WidgetTester tester) sync* {
  final view = tester.binding.renderViews.first;
  final ratio = tester.view.devicePixelRatio;
  final screen = Offset.zero & view.size;

  // Ventanas por las que se ve el contenido: la pantalla y cada lista. La barra
  // fija de arriba también tapa lo que le pasa por debajo.
  final windows = [
    screen,
    for (final e in find.byType(Scrollable).evaluate())
      if (e.renderObject case final RenderBox box when box.hasSize)
        MatrixUtils.transformRect(
          box.getTransformTo(null),
          Offset.zero & box.size,
        ),
  ];
  final bars = [
    for (final e in find.byType(AppBar).evaluate())
      if (e.renderObject case final RenderBox box when box.hasSize)
        MatrixUtils.transformRect(
          box.getTransformTo(null),
          Offset.zero & box.size,
        ).bottom,
  ];
  for (final n in _nodes(tester)) {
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
    final cutY =
        windows.any(
          (w) => near(rect.top, w.top) || near(rect.bottom, w.bottom),
        ) ||
        bars.any((b) => near(rect.top, b));
    final small = (!cutX && rect.width < 47.5) || (!cutY && rect.height < 47.5);
    final name = [
      d.label,
      d.value,
      d.tooltip,
      d.hint,
    ].where((s) => s.trim().isNotEmpty).join(' / ').replaceAll('\n', ' ');
    final size =
        '${rect.width.toStringAsFixed(0)}×${rect.height.toStringAsFixed(0)}';
    // Dentro de un campo se oye lo que la persona escribió.
    if (!f.isTextField && _badlySpoken.hasMatch(name)) {
      yield 'Se oye mal: "$name"';
    }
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
      yield 'Control que no se puede activar: "$name"';
    }
    if (!tappable) continue;
    if (name.isEmpty) yield 'Control sin nombre ($size)';
    if (looksLikeControl &&
        !disabled &&
        f.isFocused == Tristate.none &&
        !_padKey.hasMatch(name)) {
      yield 'El teclado físico no llega a: "$name"';
    }
    if (small && !f.isTextField) {
      yield 'Área táctil pequeña ($size): "$name"';
    }
  }
}

final RegExp _letter = RegExp('[A-Za-zÁÉÍÓÚÜÑáéíóúüñ0-9@.]');
final RegExp _money = RegExp(r'[−+]?\$[\d.]+');

Iterable<String> _texts(WidgetTester tester) sync* {
  for (final e in find.byType(RichText).evaluate()) {
    final ro = e.renderObject;
    if (ro is! RenderParagraph || !ro.hasSize || ro.size.isEmpty) continue;
    final plain = ro.text.toPlainText();
    if (plain.trim().isEmpty || isIconText(plain.trim())) continue;
    if (isCovered(e)) continue;
    var hidden = false;
    e.visitAncestorElements((a) {
      final w = a.widget;
      if (w is Offstage && w.offstage) hidden = true;
      if (w is Opacity && w.opacity == 0) hidden = true;
      if (w is FadeTransition && w.opacity.value == 0) hidden = true;
      return !hidden;
    });
    if (hidden) continue;
    if (ro.didExceedMaxLines) yield 'Texto recortado: "$plain"';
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

/// Con el teclado abierto en cada campo de la pantalla, dice cuáles quedan
/// tapados: por el teclado, por el pie o por la barra.
Future<List<String>> auditKeyboard(
  WidgetTester tester, {
  required double keyboard,
}) async {
  final problems = <String>{};
  final ratio = tester.view.devicePixelRatio;
  final fields = find.byType(EditableText);
  final count = fields.evaluate().where((e) => !isCovered(e)).length;
  for (var i = 0; i < count; i++) {
    final all = fields.evaluate().where((e) => !isCovered(e)).toList();
    if (i >= all.length) break;
    final element = all[i];
    final field = find.byElementPredicate((e) => e == element);
    final editable = element.widget as EditableText;
    if (editable.readOnly) continue;
    await tester.ensureVisible(field);
    await tester.pumpAndSettle();
    editable.focusNode.requestFocus();
    tester.view.viewInsets = FakeViewPadding(bottom: keyboard * ratio);
    await tester.pumpAndSettle();
    // El sistema avisa que el teclado terminó de subir.
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    final name = tester.getSemantics(field).label.replaceAll('\n', ' ');
    // Sin el foco, el teclado del teléfono se cierra solo.
    if (editable.focusNode.canRequestFocus && !editable.focusNode.hasFocus) {
      problems.add('El campo "$name" pierde el foco al subir el teclado');
    }
    final rect = tester.getRect(field);
    final visible = _visibleBox(tester, element, keyboard);
    // El cursor y al menos la línea donde se escribe.
    if (rect.top < visible.top - 1 || rect.bottom > visible.bottom + 1) {
      problems.add(
        'El teclado tapa el campo "$name": va de ${rect.top.round()} a '
        '${rect.bottom.round()} y se ve de ${visible.top.round()} a '
        '${visible.bottom.round()}',
      );
    }
    editable.focusNode.unfocus();
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pumpAndSettle();
  }
  return problems.toList();
}

/// Por dónde se ve de verdad un elemento: la lista que lo contiene, sin lo que
/// tapan la barra fija y el teclado.
Rect _visibleBox(WidgetTester tester, Element element, double keyboard) {
  final size = tester.view.physicalSize / tester.view.devicePixelRatio;
  var box = Rect.fromLTRB(0, 0, size.width, size.height - keyboard);
  element.visitAncestorElements((a) {
    if (a.widget is Scrollable) {
      final ro = a.renderObject;
      // El campo mismo se desplaza por dentro: ese no cuenta.
      final own = a.findAncestorWidgetOfExactType<EditableText>() != null;
      if (!own && ro is RenderBox && ro.hasSize) {
        box = box.intersect(
          MatrixUtils.transformRect(
            ro.getTransformTo(null),
            Offset.zero & ro.size,
          ),
        );
      }
    }
    return true;
  });
  for (final e in find.byType(AppBar).evaluate()) {
    if (isCovered(e)) continue;
    final ro = e.renderObject;
    if (ro is! RenderBox || !ro.hasSize) continue;
    final bar = MatrixUtils.transformRect(
      ro.getTransformTo(null),
      Offset.zero & ro.size,
    );
    if (bar.top <= box.top + 1 && bar.bottom > box.top) {
      box = Rect.fromLTRB(box.left, bar.bottom, box.right, box.bottom);
    }
  }
  return box;
}

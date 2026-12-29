import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'package:inti/core/theme/app_tokens.dart';

/// Los datos entre la cifra y el teclado, sin ninguno cortado a la mitad al
/// abrir: el que apenas se asomaría baja completo y se ve al deslizar.
///
/// Un control a medio ver parece dañado, y quien no alcanza a leer la pregunta
/// no la responde. Con letra grande una fila es alta y su comienzo sí se lee:
/// esa se deja donde va, para que se note que hay más.
class WholeRows extends StatefulWidget {
  const WholeRows({required this.children, super.key});

  final List<Widget> children;

  @override
  State<WholeRows> createState() => _WholeRowsState();
}

class _WholeRowsState extends State<WholeRows> {
  /// Lo que se ve de esta columna sin deslizar.
  double _room = double.infinity;

  void _measure() {
    if (!mounted) return;
    final box = context.findRenderObject();
    final viewport = RenderAbstractViewport.maybeOf(box);
    final position = Scrollable.maybeOf(context)?.position;
    if (box == null || viewport == null || position == null) return;
    if (!position.hasViewportDimension) return;
    final start = viewport.getOffsetToReveal(box, 0).offset;
    final room = position.viewportDimension - start;
    if ((room - _room).abs() > 0.5) setState(() => _room = room);
  }

  @override
  Widget build(BuildContext context) {
    // Al girar el teléfono es otro el espacio.
    MediaQuery.sizeOf(context);
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    return _Rows(room: _room, children: widget.children);
  }
}

class _Rows extends MultiChildRenderObjectWidget {
  const _Rows({required this.room, required super.children});

  final double room;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderRows(room);

  @override
  void updateRenderObject(BuildContext context, _RenderRows renderObject) =>
      renderObject.room = room;
}

class _RowData extends ContainerBoxParentData<RenderBox>;

class _RenderRows extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _RowData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _RowData> {
  _RenderRows(this._room);

  double get room => _room;
  double _room;
  set room(double v) {
    if (v == _room) return;
    _room = v;
    markNeedsLayout();
  }

  /// Con menos que esto a la vista no se sabe qué es. Un control mide 48, con 4
  /// de aire que se pueden cortar sin que se note.
  static const double _legible = AppSize.touch - AppSpace.xxs;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _RowData) child.parentData = _RowData();
  }

  Size _place(BoxConstraints constraints, ChildLayouter layout, {bool? move}) {
    final row = BoxConstraints.tightFor(width: constraints.maxWidth);
    var y = 0.0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      final height = layout(child, row).height;
      final seen = _room - y;
      final cut = seen > 0.5 && height > seen;
      if (cut && seen < _legible) y = _room;
      if (move ?? false) {
        (child.parentData! as _RowData).offset = Offset(0, y);
      }
      y += height;
    }
    return constraints.constrain(Size(constraints.maxWidth, y));
  }

  @override
  void performLayout() =>
      size = _place(constraints, ChildLayoutHelper.layoutChild, move: true);

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      _place(constraints, ChildLayoutHelper.dryLayoutChild);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);
}

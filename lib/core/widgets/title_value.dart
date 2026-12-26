import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Un texto y su cifra, lado a lado si caben.
///
/// Si la cifra deja al texto tan angosto que una palabra se partiría
/// ("Electrodomésti / cos"), la cifra baja a su propia línea, entera.
class TitleValue
    extends SlottedMultiChildRenderObjectWidget<Object, RenderBox> {
  const TitleValue({
    required this.body,
    required this.value,
    required this.longestWord,
    super.key,
    this.gap = 12,
    this.spacing = 4,
  });

  final Widget body;
  final Widget value;

  /// Ancho de la palabra más larga del texto.
  final double longestWord;

  /// Aire entre los dos, lado a lado.
  final double gap;

  /// Aire entre los dos, uno debajo del otro.
  final double spacing;

  @override
  Iterable<Object> get slots => const [_Slot.body, _Slot.value];

  @override
  Widget childForSlot(Object slot) => slot == _Slot.body ? body : value;

  @override
  SlottedContainerRenderObjectMixin<Object, RenderBox> createRenderObject(
    BuildContext context,
  ) => _RenderTitleValue(longestWord, gap, spacing);

  @override
  void updateRenderObject(
    BuildContext context,
    SlottedContainerRenderObjectMixin<Object, RenderBox> renderObject,
  ) {
    (renderObject as _RenderTitleValue)
      ..longestWord = longestWord
      ..gap = gap
      ..spacing = spacing;
  }
}

enum _Slot { body, value }

class _RenderTitleValue extends RenderBox
    with SlottedContainerRenderObjectMixin<Object, RenderBox> {
  _RenderTitleValue(this._longestWord, this._gap, this._spacing);

  double get longestWord => _longestWord;
  double _longestWord;
  set longestWord(double v) {
    if (v == _longestWord) return;
    _longestWord = v;
    markNeedsLayout();
  }

  double get gap => _gap;
  double _gap;
  set gap(double v) {
    if (v == _gap) return;
    _gap = v;
    markNeedsLayout();
  }

  double get spacing => _spacing;
  double _spacing;
  set spacing(double v) {
    if (v == _spacing) return;
    _spacing = v;
    markNeedsLayout();
  }

  RenderBox get _body => childForSlot(_Slot.body)!;
  RenderBox get _value => childForSlot(_Slot.value)!;

  bool _fits(double width, double value) =>
      width - _gap - value >= _longestWord;

  /// Mide los dos con [layout] y dice dónde va cada uno.
  ({Size size, Offset body, Offset value}) _measure(
    BoxConstraints constraints,
    Size Function(RenderBox child, BoxConstraints constraints) layout,
  ) {
    final width = constraints.maxWidth;
    final value = layout(_value, BoxConstraints(maxWidth: width));
    if (_fits(width, value.width)) {
      final body = layout(
        _body,
        BoxConstraints.tightFor(width: width - _gap - value.width),
      );
      final height = math.max(body.height, value.height);
      return (
        size: constraints.constrain(Size(width, height)),
        body: Offset(0, (height - body.height) / 2),
        value: Offset(width - value.width, (height - value.height) / 2),
      );
    }
    final body = layout(_body, BoxConstraints.tightFor(width: width));
    return (
      size: constraints.constrain(
        Size(width, body.height + _spacing + value.height),
      ),
      body: Offset.zero,
      value: Offset(0, body.height + _spacing),
    );
  }

  @override
  void performLayout() {
    final m = _measure(constraints, ChildLayoutHelper.layoutChild);
    (_body.parentData! as BoxParentData).offset = m.body;
    (_value.parentData! as BoxParentData).offset = m.value;
    size = m.size;
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      _measure(constraints, ChildLayoutHelper.dryLayoutChild).size;

  @override
  double computeMinIntrinsicWidth(double height) => math.max(
    _body.getMinIntrinsicWidth(height),
    _value.getMinIntrinsicWidth(height),
  );

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _body.getMaxIntrinsicWidth(height) +
      _gap +
      _value.getMaxIntrinsicWidth(height);

  @override
  double computeMinIntrinsicHeight(double width) =>
      computeMaxIntrinsicHeight(width);

  @override
  double computeMaxIntrinsicHeight(double width) {
    final value = math.min(_value.getMaxIntrinsicWidth(double.infinity), width);
    return _fits(width, value)
        ? math.max(
            _body.getMaxIntrinsicHeight(width - _gap - value),
            _value.getMaxIntrinsicHeight(value),
          )
        : _body.getMaxIntrinsicHeight(width) +
              _spacing +
              _value.getMaxIntrinsicHeight(width);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    for (final child in children) {
      context.paintChild(
        child,
        offset + (child.parentData! as BoxParentData).offset,
      );
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (final child in children) {
      final hit = result.addWithPaintOffset(
        offset: (child.parentData! as BoxParentData).offset,
        position: position,
        hitTest: (result, at) => child.hitTest(result, position: at),
      );
      if (hit) return true;
    }
    return false;
  }
}

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// [SliverMainAxisGroup] pone en el mismo punto, el borde de abajo, todo lo que
/// aún no se ve. El tabulador y el lector ordenan por posición y se saltan
/// filas. Aquí cada parte queda donde va, como hace la propia lista.
class OrderedSliverGroup extends SliverMainAxisGroup {
  const OrderedSliverGroup({required super.slivers, super.key});

  @override
  RenderSliverMainAxisGroup createRenderObject(BuildContext context) =>
      _RenderOrderedSliverGroup();
}

class _RenderOrderedSliverGroup extends RenderSliverMainAxisGroup {
  @override
  void performLayout() {
    super.performLayout();
    if (geometry?.scrollOffsetCorrection != null) return;
    var before = 0.0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      final data = child.parentData! as SliverPhysicalParentData;
      final at = before - constraints.scrollOffset;
      if (!child.geometry!.visible && at > data.paintOffset.dy) {
        data.paintOffset = Offset(0, at);
      }
      before += child.geometry!.scrollExtent;
    }
  }
}

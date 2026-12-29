import 'package:flutter/widgets.dart';

/// Con un teclado físico, lo que tiene el foco siempre queda a la vista.
///
/// Flutter solo desplaza hacia el lado en que avanza el tabulador. Si la
/// persona había bajado con el dedo, el foco pasaba por lo que quedó arriba sin
/// que se viera dónde iba, y en iPhone podía quedar detrás de la barra de
/// pestañas.
class FocusInView extends StatefulWidget {
  const FocusInView({required this.child, super.key});

  final Widget child;

  @override
  State<FocusInView> createState() => _FocusInViewState();
}

class _FocusInViewState extends State<FocusInView> {
  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_onFocus);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_onFocus);
    super.dispose();
  }

  void _onFocus() {
    // Con el dedo la lista no se mueve sola.
    if (FocusManager.instance.highlightMode != FocusHighlightMode.traditional) {
      return;
    }
    WidgetsBinding.instance
      ..addPostFrameCallback((_) => _show(FocusManager.instance.primaryFocus))
      ..ensureVisualUpdate();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

void _show(FocusNode? node) {
  final context = node?.context;
  if (context == null || !context.mounted || node is FocusScopeNode) return;
  if (Scrollable.maybeOf(context) == null) return;
  Scrollable.ensureVisible(
    context,
    alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
  );
  // Lo que tapan las barras se mide cuando la lista ya se movió.
  WidgetsBinding.instance
    ..addPostFrameCallback((_) {
      if (context.mounted && _isCovered(context)) {
        Scrollable.ensureVisible(context, alignment: 0.5);
      }
    })
    ..ensureVisualUpdate();
}

/// Si una parte queda detrás de la barra de arriba, la de abajo o el teclado en
/// pantalla. Lo que es más alto que el espacio libre se deja donde quedó.
bool _isCovered(BuildContext context) {
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.hasSize) return false;
  final rect = MatrixUtils.transformRect(
    box.getTransformTo(null),
    Offset.zero & box.size,
  );
  final bars = MediaQuery.paddingOf(context);
  final top = bars.top;
  final bottom =
      MediaQuery.sizeOf(context).height -
      bars.bottom -
      MediaQuery.viewInsetsOf(context).bottom;
  if (rect.height > bottom - top) return false;
  return rect.top < top || rect.bottom > bottom;
}

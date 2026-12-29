import 'package:flutter/widgets.dart';

/// Cuánto margen dejó la pantalla a cada lado del contenido (tabletas, o la
/// cámara en horizontal).
///
/// Lo que se pinta de borde a borde, como el paisaje, lo usa para llegar hasta
/// el borde de verdad aunque el contenido esté centrado.
class PageBleed extends InheritedWidget {
  const PageBleed({required this.insets, required super.child, super.key});

  final EdgeInsets insets;

  static EdgeInsets of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PageBleed>()?.insets ??
      EdgeInsets.zero;

  @override
  bool updateShouldNotify(PageBleed old) => old.insets != insets;
}

import 'package:flutter/material.dart';

import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/pressable.dart';

/// Área táctil de al menos 48 × 48 para controles que se ven más pequeños
/// (chips, segmentos). El [builder] dibuja el control y sabe si está
/// presionado; el foco de teclado se marca con un aro.
class TapTarget extends StatefulWidget {
  const TapTarget({
    required this.onTap,
    required this.builder,
    super.key,
    this.label,
    this.selected,
    this.exclusive = false,
    this.toggled,
  });

  final VoidCallback? onTap;
  final Widget Function(BuildContext context, {required bool pressed}) builder;

  /// Reemplaza el texto del control para el lector de pantalla.
  final String? label;
  final bool? selected;

  /// Pertenece a un grupo donde solo se elige una opción.
  final bool exclusive;

  /// Para filtros que se encienden y apagan.
  final bool? toggled;

  @override
  State<TapTarget> createState() => _TapTargetState();
}

class _TapTargetState extends State<TapTarget> {
  bool _pressed = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final child = w.builder(context, pressed: _pressed);
    return Semantics(
      container: true,
      button: true,
      enabled: w.onTap != null,
      selected: w.selected,
      toggled: w.toggled,
      inMutuallyExclusiveGroup: w.exclusive ? true : null,
      label: w.label,
      child: InkWell(
        onTap: w.onTap,
        highlightColor: Colors.transparent,
        hoverColor: Colors.transparent,
        focusColor: Colors.transparent,
        onHighlightChanged: (v) => setState(() => _pressed = v),
        onFocusChange: (v) => setState(() => _focused = v),
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minWidth: AppSize.touch,
            minHeight: AppSize.touch,
          ),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: PressScale(
              pressed: _pressed,
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: ShapeDecoration(
                  shape: StadiumBorder(
                    side: _focused
                        ? BorderSide(
                            color: context.colors.ink,
                            width: 2,
                            // Deja un respiro entre el control y el aro.
                            strokeAlign: 3,
                          )
                        : BorderSide.none,
                  ),
                ),
                child: w.label == null ? child : ExcludeSemantics(child: child),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

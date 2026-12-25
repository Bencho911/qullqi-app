import 'package:flutter/material.dart';

import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';

/// Encoge un poco lo que está bajo el dedo. Responde al tocar, no al soltar,
/// y no hace nada si se redujo el movimiento.
class PressScale extends StatelessWidget {
  const PressScale({
    required this.pressed,
    required this.child,
    super.key,
    this.scale = 0.97,
  });

  final bool pressed;
  final double scale;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedScale(
    scale: pressed && !AppMotion.reduced(context) ? scale : 1,
    duration: AppMotion.of(context, AppMotion.press),
    curve: AppMotion.enter,
    child: child,
  );
}

/// Base de todo lo redondo que se toca y no es un botón de texto: círculos,
/// cápsulas y tarjetas de objeto.
///
/// Da fondo, forma, respuesta al dedo, foco y el rol de botón para el lector
/// de pantalla. Si se pasa [semanticLabel], reemplaza lo que diga el hijo.
class Pressable extends StatefulWidget {
  const Pressable({
    required this.onTap,
    required this.child,
    super.key,
    this.onLongPress,
    this.color,
    this.shape = const StadiumBorder(),
    this.semanticLabel,
    this.selected,
    this.exclusive = false,
    this.scale = 0.97,
  });

  /// `null` lo deja sin acción (y sin rol de botón).
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Color? color;
  final ShapeBorder shape;
  final String? semanticLabel;

  /// Estado "seleccionado" para el lector. `null` si no aplica.
  final bool? selected;

  /// Pertenece a un grupo donde solo se elige una opción.
  final bool exclusive;
  final double scale;
  final Widget child;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final w = widget;
    return Semantics(
      container: true,
      button: w.onTap != null,
      enabled: w.onTap != null ? true : null,
      selected: w.selected,
      inMutuallyExclusiveGroup: w.exclusive ? true : null,
      label: w.semanticLabel,
      child: PressScale(
        pressed: _pressed,
        scale: w.scale,
        child: Material(
          color: w.color ?? Colors.transparent,
          shape: w.shape,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            customBorder: w.shape,
            onTap: w.onTap,
            onLongPress: w.onLongPress,
            onHighlightChanged: (v) => setState(() => _pressed = v),
            child: w.semanticLabel == null
                ? w.child
                : ExcludeSemantics(child: w.child),
          ),
        ),
      ),
    );
  }
}

/// Botón redondo de solo ícono. Siempre lleva [tooltip]: es lo que lee el
/// lector de pantalla y lo que sale al mantener presionado.
class CircleButton extends StatelessWidget {
  const CircleButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    super.key,
    this.color,
    this.foreground,
    this.size = AppSize.touch,
    this.iconSize = AppSize.icon,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  /// Relleno; por defecto, transparente.
  final Color? color;
  final Color? foreground;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Tooltip(
      message: tooltip,
      excludeFromSemantics: true,
      child: Pressable(
        onTap: onTap,
        color: color,
        shape: const CircleBorder(),
        scale: 0.92,
        semanticLabel: tooltip,
        child: SizedBox.square(
          dimension: size,
          child: Icon(
            icon,
            size: iconSize,
            color: onTap == null ? c.lineStrong : foreground ?? c.ink,
          ),
        ),
      ),
    );
  }
}

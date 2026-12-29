import 'package:flutter/material.dart';

import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/focus_ring.dart';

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

/// Una zona que se toca dentro de una página: una fila, una pestaña, la mitad
/// del suelo.
///
/// Se oscurece en cuanto baja el dedo y se sostiene un instante, para que un
/// toque corto también se vea. Pinta detrás del contenido y no en el `Material`
/// de la pantalla: ese queda debajo del fondo de la página y no se ve. Con el
/// teclado, el foco es un aro.
class RowInk extends StatefulWidget {
  const RowInk({
    required this.onTap,
    required this.child,
    super.key,
    this.shape = const RoundedRectangleBorder(),
    this.tone,
    this.ring,
  });

  /// `null` la deja sin respuesta.
  final VoidCallback? onTap;
  final OutlinedBorder shape;

  /// Color al presionar. Por defecto, el de las filas.
  final Color? tone;

  /// Color del aro de foco. Por defecto, la tinta.
  final Color? ring;
  final Widget child;

  @override
  State<RowInk> createState() => _RowInkState();
}

class _RowInkState extends State<RowInk> with SingleTickerProviderStateMixin {
  late final AnimationController _press = AnimationController(
    vsync: this,
    duration: AppMotion.standard,
  );
  bool _focused = false;

  @override
  void dispose() {
    _press.dispose();
    super.dispose();
  }

  void _down(TapDownDetails _) => _press.value = 1;

  /// Se queda un momento y se va: un toque de 60 ms dura lo suficiente para
  /// verse.
  void _up() => _press.animateBack(0, curve: const Interval(0, 0.5));

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tone = widget.tone ?? c.softPressed.withValues(alpha: 0.7);
    final clear = tone.withValues(alpha: 0);
    return InkWell(
      onTap: widget.onTap,
      onTapDown: widget.onTap == null ? null : _down,
      onTapUp: (_) => _up(),
      onTapCancel: _up,
      onFocusChange: (v) => setState(() => _focused = v),
      customBorder: widget.shape,
      highlightColor: Colors.transparent,
      hoverColor: Colors.transparent,
      focusColor: Colors.transparent,
      child: AnimatedBuilder(
        animation: _press,
        builder: (context, child) => DecoratedBox(
          decoration: ShapeDecoration(
            color: Color.lerp(clear, tone, _press.value),
            shape: widget.shape,
          ),
          child: child,
        ),
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: ShapeDecoration(
            shape: widget.shape.copyWith(
              side: _focused
                  ? focusRing(widget.ring ?? c.ink)
                  : BorderSide.none,
            ),
          ),
          child: widget.child,
        ),
      ),
    );
  }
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
    this.isButton = false,
    this.ring,
    this.scale = 0.97,
  });

  /// `null` lo deja sin acción. Si es un botón ([isButton]), el lector dice que
  /// está deshabilitado; si no, deja de tener rol.
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Color? color;
  final OutlinedBorder shape;
  final String? semanticLabel;

  /// Es un botón aunque ahora no se pueda usar ("Uno menos" cuando ya no se
  /// puede bajar más).
  final bool isButton;

  /// Color del aro de foco. Por defecto, la tinta.
  final Color? ring;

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
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final button = w.isButton || w.onTap != null;
    return Semantics(
      container: true,
      button: button,
      enabled: button ? w.onTap != null : null,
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
            onFocusChange: (v) => setState(() => _focused = v),
            focusColor: Colors.transparent,
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: ShapeDecoration(
                shape: w.shape.copyWith(
                  side: _focused
                      ? focusRing(w.ring ?? context.colors.ink)
                      : BorderSide.none,
                ),
              ),
              child: w.semanticLabel == null
                  ? w.child
                  : ExcludeSemantics(child: w.child),
            ),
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
        isButton: true,
        // Sobre un círculo relleno el aro va del color de su ícono.
        ring: color == null ? null : foreground,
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

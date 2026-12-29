import 'package:flutter/material.dart';

import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/focus_ring.dart';
import 'package:inti/core/widgets/pressable.dart';

enum ButtonKind { primary, secondary, text, danger }

/// Botón: siempre una cápsula. Los textos empiezan por verbo
/// ("Guardar gasto", nunca "OK").
///
/// - Principal: una por pantalla, abajo, al alcance del pulgar.
/// - [AppButton.secondary]: alternativa del mismo peso de decisión.
/// - [AppButton.text]: acción menor o de una sección.
/// - [AppButton.danger]: confirma algo que no se puede deshacer.
///
/// Con [loading] el botón queda ocupado: conserva su color y muestra y anuncia
/// [loadingLabel] ("Guardando…").
class AppButton extends StatefulWidget {
  const AppButton({
    required this.label,
    required this.onPressed,
    super.key,
    this.icon,
    this.loading = false,
    this.loadingLabel = 'Un momento…',
    this.expand = true,
  }) : kind = ButtonKind.primary,
       color = null;

  const AppButton.secondary({
    required this.label,
    required this.onPressed,
    super.key,
    this.icon,
    this.loading = false,
    this.loadingLabel = 'Un momento…',
    this.expand = true,
  }) : kind = ButtonKind.secondary,
       color = null;

  const AppButton.text({
    required this.label,
    required this.onPressed,
    super.key,
    this.icon,
    this.expand = false,
    this.color,
  }) : kind = ButtonKind.text,
       loading = false,
       loadingLabel = '';

  const AppButton.danger({
    required this.label,
    required this.onPressed,
    super.key,
    this.icon,
    this.loading = false,
    this.loadingLabel = 'Un momento…',
    this.expand = true,
  }) : kind = ButtonKind.danger,
       color = null;

  final String label;
  final VoidCallback? onPressed;
  final ButtonKind kind;
  final IconData? icon;
  final bool loading;
  final String loadingLabel;

  /// Ocupa el ancho disponible (por defecto, todos menos el de texto).
  final bool expand;

  /// Color del texto (solo [AppButton.text]; p. ej. borrar).
  final Color? color;

  @override
  State<AppButton> createState() => _AppButtonState();
}

class _AppButtonState extends State<AppButton> {
  final _states = WidgetStatesController();

  @override
  void initState() {
    super.initState();
    _states.addListener(_onState);
  }

  void _onState() {
    // El botón cambia de estado mientras se construye (al deshabilitarse):
    // solo interesa redibujar cuando cambia el toque.
    final pressed = _states.value.contains(WidgetState.pressed);
    if (pressed != _pressed) setState(() => _pressed = pressed);
  }

  bool _pressed = false;

  @override
  void dispose() {
    _states.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final w = widget;
    final onTap = w.loading ? null : w.onPressed;
    final spinner = switch (w.kind) {
      ButtonKind.primary => c.onAction,
      ButtonKind.danger => c.onDanger,
      _ => c.action,
    };
    final child = w.loading
        ? Semantics(
            liveRegion: true,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox.square(
                  dimension: AppSize.iconSm,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.4,
                    color: spinner,
                  ),
                ),
                const SizedBox(width: AppSpace.sm),
                Flexible(child: Text(w.loadingLabel)),
              ],
            ),
          )
        : _Label(label: w.label, icon: w.icon);

    // Ocupado no es lo mismo que deshabilitado: conserva su color.
    ButtonStyle filled(Color background, Color foreground) =>
        FilledButton.styleFrom(
          backgroundColor: background,
          foregroundColor: foreground,
          disabledBackgroundColor: w.loading ? background : null,
          disabledForegroundColor: w.loading ? foreground : null,
        ).copyWith(
          // Con el teclado, el aro va del color del texto: se ve siempre.
          side: WidgetStateProperty.resolveWith(
            (s) =>
                s.contains(WidgetState.focused) ? focusRing(foreground) : null,
          ),
        );

    final button = switch (w.kind) {
      ButtonKind.text => TextButton(
        onPressed: onTap,
        statesController: _states,
        style: w.color == null
            ? null
            : TextButton.styleFrom(foregroundColor: w.color),
        child: child,
      ),
      _ => FilledButton(
        onPressed: onTap,
        statesController: _states,
        style: switch (w.kind) {
          ButtonKind.danger => filled(c.danger, c.onDanger),
          ButtonKind.secondary => filled(c.soft, c.ink),
          _ => filled(c.action, c.onAction),
        },
        child: child,
      ),
    };
    return PressScale(
      pressed: _pressed,
      child: w.expand
          ? SizedBox(width: double.infinity, child: button)
          : button,
    );
  }
}

class _Label extends StatelessWidget {
  const _Label({required this.label, this.icon});

  final String label;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final text = Flexible(
      child: Text(
        label,
        semanticsLabel: Cop.spokenIn(label),
        textAlign: TextAlign.center,
      ),
    );
    return Padding(
      // Con texto grande el botón crece; el aire no se pierde.
      padding: const EdgeInsets.symmetric(vertical: AppSpace.xxs),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: AppSize.iconSm + 2),
            const SizedBox(width: AppSpace.xs),
          ],
          text,
        ],
      ),
    );
  }
}

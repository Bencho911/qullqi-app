import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/focus_ring.dart';

/// Teclado numérico base (montos y PIN): 1–9, una tecla extra abajo a la
/// izquierda, 0 y borrar.
///
/// También se usa con un teclado de verdad (una tableta con teclado, un
/// teléfono con uno Bluetooth): las cifras y "borrar" escriben, y con el
/// tabulador se llega a cada tecla.
class NumberPad extends StatelessWidget {
  const NumberPad({
    required this.label,
    required this.onKey,
    super.key,
    this.bottomLeft,
    this.onClear,
    this.enabled = true,
  });

  /// Nombre del teclado para el lector de pantalla.
  final String label;

  /// Recibe '0'–'9', [bottomLeft] o 'del'. Devuelve `false` si no cambió nada:
  /// borrar sostenido se detiene ahí.
  final bool Function(String key) onKey;

  /// Tecla extra ('000' o la coma de los centavos); `null` la deja vacía.
  final String? bottomLeft;

  /// Borra todo. Con el dedo, mantener presionado borrar quita de a uno; con
  /// lector de pantalla, limpia de una vez.
  final VoidCallback? onClear;
  final bool enabled;

  /// Alto de una tecla: crece con el texto y se compacta en pantallas bajas,
  /// sin bajar del mínimo táctil.
  static double keyHeight(BuildContext context) {
    final scaled = MediaQuery.textScalerOf(context).scale(28) + AppSpace.lg;
    final short = MediaQuery.sizeOf(context).height < 720;
    return scaled.clamp(AppSize.touch, short ? AppSize.touch : 68).toDouble();
  }

  /// Alto total del teclado.
  static double heightOf(BuildContext context) => keyHeight(context) * 4;

  static final RegExp _digit = RegExp(r'^\d$');

  /// Lo que se escribe con un teclado de verdad. Enter y la barra espaciadora
  /// no se tocan: activan lo que tenga el foco.
  KeyEventResult _onHardwareKey(FocusNode _, KeyEvent event) {
    if (!enabled || event is KeyUpEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.backspace) {
      onKey('del');
      return KeyEventResult.handled;
    }
    // Una cifra sostenida no se repite: serían ceros sin querer.
    final typed = event.character;
    if (event is! KeyDownEvent || typed == null) return KeyEventResult.ignored;
    final key = switch (typed) {
      _ when _digit.hasMatch(typed) => typed,
      ',' || '.' when bottomLeft == ',' => ',',
      _ => null,
    };
    if (key == null) return KeyEventResult.ignored;
    onKey(key);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final keys = [
      '1', '2', '3', //
      '4', '5', '6', //
      '7', '8', '9', //
      bottomLeft ?? '', '0', 'del',
    ];
    final height = keyHeight(context);
    return Focus(
      // Con una hoja encima, no: al subir el teclado del teléfono la pantalla
      // de atrás se acomoda, el teclado se arma de nuevo y le quitaría el foco
      // al campo de la hoja. Lo toma al volver.
      autofocus: ModalRoute.isCurrentOf(context) ?? true,
      skipTraversal: true,
      includeSemantics: false,
      onKeyEvent: _onHardwareKey,
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        label: label,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var r = 0; r < keys.length; r += 3)
              Row(
                children: [
                  for (var i = r; i < r + 3; i++)
                    Expanded(
                      child: SizedBox(
                        height: height,
                        child: keys[i].isEmpty
                            ? null
                            : _Key(
                                label: keys[i],
                                onTap: enabled ? () => onKey(keys[i]) : null,
                                onClear: keys[i] == 'del' && enabled
                                    ? onClear
                                    : null,
                              ),
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _Key extends StatefulWidget {
  const _Key({required this.label, required this.onTap, this.onClear});

  final String label;

  /// Devuelve `false` si no cambió nada.
  final bool Function()? onTap;

  /// Borrar todo, para quien usa lector de pantalla.
  final VoidCallback? onClear;

  @override
  State<_Key> createState() => _KeyState();
}

class _KeyState extends State<_Key> with SingleTickerProviderStateMixin {
  /// Cuánto se sostiene "borrar" antes de que siga solo, y cada cuánto.
  static const Duration _hold = Duration(milliseconds: 450);
  static const Duration _every = Duration(milliseconds: 90);

  late final AnimationController _press = AnimationController(
    vsync: this,
    duration: AppMotion.standard,
  );
  Timer? _repeat;
  bool _focused = false;

  bool get _deletes => widget.label == 'del';

  @override
  void didUpdateWidget(_Key old) {
    super.didUpdateWidget(old);
    if (widget.onTap == null) _stop();
  }

  @override
  void dispose() {
    _stop();
    _press.dispose();
    super.dispose();
  }

  void _stop() {
    _repeat?.cancel();
    _repeat = null;
  }

  void _type() {
    final typed = widget.onTap?.call() ?? false;
    if (!typed) _stop();
  }

  void _down(TapDownDetails _) {
    _press.value = 1;
    _stop();
    _type();
    if (!_deletes) return;
    _repeat = Timer(_hold, () {
      _repeat = Timer.periodic(_every, (_) => _type());
    });
  }

  /// También cuando el sistema corta el toque (una llamada, un gesto del
  /// borde): si no, seguiría borrando solo.
  void _release() {
    _stop();
    _press.animateBack(0, curve: const Interval(0, 0.5));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final w = widget;
    final enabled = w.onTap != null;
    return Semantics(
      container: true,
      button: true,
      enabled: enabled,
      label: switch (w.label) {
        'del' when w.onClear != null =>
          'Borrar último dígito. Mantén presionado para borrar todo',
        'del' => 'Borrar último dígito',
        '000' => 'Tres ceros',
        ',' => 'Coma',
        _ => w.label,
      },
      onTap: enabled ? _type : null,
      onLongPress: _deletes ? w.onClear : null,
      excludeSemantics: true,
      child: FocusableActionDetector(
        enabled: enabled,
        includeFocusSemantics: false,
        onShowFocusHighlight: (v) => setState(() => _focused = v),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) => _type(),
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          // Al bajar el dedo, no al soltar: si el pulgar resbala dentro de la
          // tecla, la cifra igual queda escrita.
          onTapDown: enabled ? _down : null,
          onTapUp: (_) => _release(),
          onTapCancel: _release,
          child: Padding(
            padding: const EdgeInsets.all(2),
            child: AnimatedBuilder(
              animation: _press,
              builder: (context, child) => DecoratedBox(
                decoration: ShapeDecoration(
                  color: c.softPressed.withValues(
                    alpha: c.softPressed.a * _press.value,
                  ),
                  shape: StadiumBorder(
                    side: _focused ? focusRing(c.ink) : BorderSide.none,
                  ),
                ),
                child: child,
              ),
              child: Center(
                child: _deletes
                    ? Icon(
                        AppIcons.backspace,
                        color: enabled ? c.ink : c.inkMuted,
                        size: AppSize.iconLg,
                      )
                    // En una pantalla baja la tecla no puede crecer con la
                    // letra: el número se ajusta en vez de cortarse.
                    : FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          w.label,
                          style: AppTypography.title.copyWith(
                            color: enabled ? c.ink : c.inkMuted,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0,
                          ),
                        ),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/security/identity.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/number_pad.dart';

/// Escribir el PIN: puntos, mensaje y teclado. Es el mismo al desbloquear, al
/// confirmar que eres tú y al crearlo o cambiarlo.
///
/// Al completar los dígitos llama a [onCompleted], que devuelve el mensaje de
/// error o `null` si estuvo bien. Mientras se revisa, el teclado espera; si
/// falla, se limpia solo. Para pasar a otro paso (repetir el PIN) se cambia
/// la `key`.
///
/// Con [lead], en un teléfono acostado lo que se lee va a la izquierda y el
/// teclado a la derecha, entero. Girar el teléfono no borra lo escrito.
class PinPad extends StatefulWidget {
  const PinPad({
    required this.onCompleted,
    super.key,
    this.enabled = true,
    this.lead,
    this.message,
    this.hint,
    this.below,
    this.onFilled,
  });

  final Future<String?> Function(String pin) onCompleted;
  final bool enabled;

  /// Para qué se pide, encima de los puntos. En una pantalla lo dice ella.
  final Widget? lead;

  /// Algo que falló fuera de aquí (la huella). Lo reemplaza el error del PIN.
  final String? message;

  /// Un dato que conviene saber mientras no hay error ("Te quedan 2
  /// intentos").
  final String? hint;

  /// Bajo el mensaje (usar huella).
  final Widget? below;

  /// Cuántos dígitos van escritos (nunca cuáles), a medida que se escribe. Si
  /// el PIN estuvo mal vuelve a 0.
  final ValueChanged<int>? onFilled;

  @override
  State<PinPad> createState() => _PinPadState();
}

class _PinPadState extends State<PinPad> {
  /// Ancho del teclado cuando va al lado.
  static const double _besideWidth = 288;

  String _pin = '';
  String? _error;
  bool _busy = false;

  bool _press(String key) {
    if (_busy || !widget.enabled) return false;
    if (key == 'del' && _pin.isEmpty) {
      Haptics.reject();
      return false;
    }
    setState(() {
      _error = null;
      _pin = key == 'del' ? _pin.substring(0, _pin.length - 1) : '$_pin$key';
    });
    widget.onFilled?.call(_pin.length);
    Haptics.select();
    if (_pin.length == pinLength) unawaited(_check());
    return true;
  }

  Future<void> _check() async {
    setState(() => _busy = true);
    // El sexto punto alcanza a llenarse antes de avanzar o de fallar.
    await Future<void>.delayed(AppMotion.fast);
    if (!mounted) return;
    String? error;
    try {
      error = await widget.onCompleted(_pin);
    } on Object {
      // El almacén seguro puede fallar (pasa al restaurar un teléfono): el
      // teclado no se queda esperando para siempre.
      error = 'No pudimos revisar tu PIN. Escríbelo otra vez.';
    }
    if (!mounted) return;
    if (error != null) Haptics.failure();
    setState(() {
      _busy = false;
      _pin = '';
      _error = error;
    });
    if (error != null) widget.onFilled?.call(0);
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final beside = w.lead != null && isShortLandscape(context);
    final error = _error ?? w.message;
    final words = [
      if (w.lead != null) ...[
        SizedBox(width: double.infinity, child: w.lead),
        SizedBox(height: beside ? AppSpace.md : AppSpace.lg),
      ],
      _Dots(filled: _pin.length, error: _error != null, busy: _busy),
      const SizedBox(height: AppSpace.sm),
      _Message(error ?? w.hint, isError: error != null),
      ?w.below,
    ];
    final keys = Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpace.sm),
      child: NumberPad(
        label: 'Teclado del PIN',
        enabled: w.enabled && !_busy,
        onKey: _press,
      ),
    );
    if (!beside) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ...words,
          const SizedBox(height: AppSpace.sm),
          keys,
        ],
      );
    }
    return LayoutBuilder(
      builder: (context, box) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Column(children: words)),
          SizedBox(
            width: math.min(_besideWidth, box.maxWidth / 2),
            child: keys,
          ),
        ],
      ),
    );
  }
}

/// Cuántos dígitos del PIN se escribieron.
class _Dots extends StatelessWidget {
  const _Dots({required this.filled, required this.error, required this.busy});

  final int filled;
  final bool error;
  final bool busy;

  static const double _size = 16;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      liveRegion: true,
      label: busy ? 'Revisando el PIN' : 'PIN: $filled de $pinLength dígitos',
      excludeSemantics: true,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        spacing: AppSpace.md,
        children: [
          for (var i = 0; i < pinLength; i++)
            AnimatedContainer(
              duration: AppMotion.of(context, AppMotion.press),
              width: _size,
              height: _size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: c.action.withValues(alpha: i < filled ? 1 : 0),
                border: Border.all(
                  color: error
                      ? c.danger
                      : i < filled
                      ? c.action
                      : c.lineStrong,
                  width: 2,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Lo que se dice bajo los puntos. Reserva una línea aunque no haya nada, para
/// que los puntos no salten. El teclado nunca se mueve: crece hacia arriba.
class _Message extends StatelessWidget {
  const _Message(this.text, {required this.isError});

  final String? text;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ConstrainedBox(
      constraints: BoxConstraints(
        minHeight: MediaQuery.textScalerOf(context).scale(20),
      ),
      child: Semantics(
        liveRegion: true,
        child: text == null
            ? const SizedBox(width: double.infinity)
            : Padding(
                padding: AppSpace.side,
                child: Text(
                  text!,
                  textAlign: TextAlign.center,
                  style: AppTypography.label.copyWith(
                    color: isError ? c.danger : c.inkMuted,
                  ),
                ),
              ),
      ),
    );
  }
}

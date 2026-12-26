import 'dart:async';

import 'package:flutter/material.dart';

import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/security/identity.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/number_pad.dart';

/// Escribir el PIN: puntos, mensaje de error y teclado.
///
/// Al completar los dígitos llama a [onCompleted], que devuelve el mensaje de
/// error o `null` si estuvo bien. Mientras se revisa, el teclado espera; si
/// falla, se limpia solo. Para pasar a otro paso (repetir el PIN) se cambia
/// la `key`.
class PinEntry extends StatefulWidget {
  const PinEntry({
    required this.onCompleted,
    super.key,
    this.enabled = true,
    this.below,
    this.spread = false,
    this.onFilled,
  });

  final Future<String?> Function(String pin) onCompleted;
  final bool enabled;

  /// Cuántos dígitos van escritos (nunca cuáles), a medida que se escribe. Si
  /// el PIN estuvo mal vuelve a 0.
  final ValueChanged<int>? onFilled;

  /// Entre los puntos y el teclado (usar huella).
  final Widget? below;

  /// Ocupa el alto disponible: puntos arriba, teclado abajo.
  final bool spread;

  @override
  State<PinEntry> createState() => _PinEntryState();
}

class _PinEntryState extends State<PinEntry> {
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
    return Column(
      mainAxisSize: widget.spread ? MainAxisSize.max : MainAxisSize.min,
      children: [
        PinDots(filled: _pin.length, error: _error != null, busy: _busy),
        const SizedBox(height: AppSpace.sm),
        PinError(_error),
        ?widget.below,
        if (widget.spread)
          const Spacer()
        else
          const SizedBox(height: AppSpace.sm),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpace.sm),
          child: NumberPad(
            label: 'Teclado del PIN',
            enabled: widget.enabled && !_busy,
            onKey: _press,
          ),
        ),
      ],
    );
  }
}

/// Cuántos dígitos del PIN se escribieron.
class PinDots extends StatelessWidget {
  const PinDots({
    required this.filled,
    super.key,
    this.error = false,
    this.busy = false,
  });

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
                color: i < filled ? c.action : Colors.transparent,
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

/// Mensaje bajo los puntos ("El PIN no coincide…"). Reserva una línea aunque
/// no haya error, para que el teclado no salte.
class PinError extends StatelessWidget {
  const PinError(this.message, {super.key});

  final String? message;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(
        minHeight: MediaQuery.textScalerOf(context).scale(20),
      ),
      child: Semantics(
        liveRegion: true,
        child: message == null
            ? const SizedBox(width: double.infinity)
            : Padding(
                padding: AppSpace.side,
                child: Text(
                  message!,
                  textAlign: TextAlign.center,
                  style: AppTypography.label.copyWith(
                    color: context.colors.danger,
                  ),
                ),
              ),
      ),
    );
  }
}

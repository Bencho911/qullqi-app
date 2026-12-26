import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/security/identity.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';

/// Pide confirmar la identidad antes de una acción sensible.
///
/// Ofrece huella o Face ID y, como respaldo, el PIN. Con [pinOnly] solo
/// acepta el PIN (montos altos). Devuelve `true` si se confirmó.
Future<bool> confirmIdentity(
  BuildContext context, {
  required String reason,
  bool pinOnly = false,
  String pinOnlyNote = 'Por seguridad, escribe tu PIN de Inti.',
}) async {
  final outcome = await showAppSheet<_Outcome>(
    context,
    title: 'Confirma que eres tú',
    builder: (context) => _ConfirmBody(
      reason: reason,
      pinOnly: pinOnly,
      pinOnlyNote: pinOnlyNote,
    ),
  );
  if (outcome == _Outcome.exhausted && context.mounted) {
    showToast(
      context,
      'El PIN no coincidió $maxPinAttempts veces. No hicimos ningún cambio.',
      kind: ToastKind.failed,
    );
  }
  return outcome == _Outcome.confirmed;
}

/// Cómo se llama el sensor en este teléfono, para seguir un verbo: "Entrar con
/// Face ID", "Usar huella o rostro".
///
/// En iPhone, Touch ID solo lo tienen los que traen botón de inicio, y esos son
/// los únicos que no reservan una franja abajo para el gesto de salir. En iPad
/// no hay cómo saberlo sin preguntar.
String biometricsName(BuildContext context) {
  if (!context.isApple) return 'huella o rostro';
  final view = View.of(context);
  final width = view.physicalSize.shortestSide / view.devicePixelRatio;
  if (width >= 600) return 'Face ID o Touch ID';
  return view.viewPadding.bottom > 0 ? 'Face ID' : 'Touch ID';
}

/// El ícono de ese mismo sensor: un rostro si el teléfono pide el rostro.
IconData biometricsIcon(BuildContext context) =>
    biometricsName(context).startsWith('Face ID')
    ? AppIcons.face
    : AppIcons.fingerprint;

enum _Outcome { confirmed, exhausted }

class _ConfirmBody extends ConsumerStatefulWidget {
  const _ConfirmBody({
    required this.reason,
    required this.pinOnly,
    required this.pinOnlyNote,
  });

  final String reason;
  final bool pinOnly;

  /// Por qué solo se acepta el PIN (lo que lee la persona).
  final String pinOnlyNote;

  @override
  ConsumerState<_ConfirmBody> createState() => _ConfirmBodyState();
}

class _ConfirmBodyState extends ConsumerState<_ConfirmBody> {
  int _failed = 0;
  bool _waiting = false;
  String? _biometricError;

  IdentityVerifier get _verifier => ref.read(identityVerifierProvider);

  void _done(_Outcome outcome) => Navigator.of(context).pop(outcome);

  Future<void> _biometrics() async {
    setState(() {
      _waiting = true;
      _biometricError = null;
    });
    final ok = await _verifier.verifyBiometrics(widget.reason);
    if (!mounted) return;
    if (ok) {
      Haptics.success();
      _done(_Outcome.confirmed);
      return;
    }
    Haptics.reject();
    setState(() {
      _waiting = false;
      _biometricError = 'No te reconocimos. Escribe tu PIN.';
    });
  }

  Future<String?> _checkPin(String pin) async {
    final ok = await _verifier.checkPin(pin);
    if (!mounted) return null;
    if (ok) {
      Haptics.success();
      _done(_Outcome.confirmed);
      return null;
    }
    _failed++;
    final left = maxPinAttempts - _failed;
    if (left <= 0) {
      _done(_Outcome.exhausted);
      return null;
    }
    return left == 1
        ? 'El PIN no coincide. Te queda 1 intento.'
        : 'El PIN no coincide. Te quedan $left intentos.';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final sensor = biometricsName(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: AppSpace.side,
          child: Text(
            widget.pinOnly
                ? '${widget.reason}\n${widget.pinOnlyNote}'
                : widget.reason,
            style: AppTypography.body.copyWith(color: c.inkMuted),
          ),
        ),
        const SizedBox(height: AppSpace.lg),
        PinEntry(
          enabled: !_waiting,
          onCompleted: _checkPin,
          below: widget.pinOnly
              ? null
              : Column(
                  children: [
                    if (_biometricError != null) PinError(_biometricError),
                    AppButton.text(
                      label: _waiting ? 'Confirmando…' : 'Usar $sensor',
                      icon: biometricsIcon(context),
                      onPressed: _waiting ? null : _biometrics,
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}

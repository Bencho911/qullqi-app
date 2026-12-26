import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/security/biometrics_pref.dart';
import 'package:inti/core/security/identity.dart';
import 'package:inti/core/security/pin_attempts.dart';
import 'package:inti/core/security/pin_guard.dart';
import 'package:inti/core/security/pin_pad.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';

/// Pide confirmar la identidad antes de una acción sensible.
///
/// Ofrece la huella o el rostro solo si la persona los tiene encendidos en su
/// perfil: quien los apagó, porque otro tiene su huella en ese teléfono, no los
/// quiere tampoco aquí. Siempre sirve el PIN. Con [pinOnly] solo acepta el PIN
/// (montos altos).
///
/// Devuelve `true` si se confirmó. Los PIN errados cuentan igual que al
/// desbloquear (ver [PinGuard]): al tercero la app queda bloqueada.
Future<bool> confirmIdentity(
  BuildContext context, {
  required String reason,
  bool pinOnly = false,
  String pinOnlyNote = 'Por seguridad, escribe tu PIN de Inti.',
}) async {
  final confirmed = await showAppSheet<bool>(
    context,
    title: 'Confirma que eres tú',
    builder: (context) => _ConfirmBody(
      reason: pinOnly ? '$reason\n$pinOnlyNote' : reason,
      pinOnly: pinOnly,
    ),
  );
  return confirmed ?? false;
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

class _ConfirmBody extends ConsumerStatefulWidget {
  const _ConfirmBody({required this.reason, required this.pinOnly});

  final String reason;
  final bool pinOnly;

  @override
  ConsumerState<_ConfirmBody> createState() => _ConfirmBodyState();
}

class _ConfirmBodyState extends ConsumerState<_ConfirmBody> {
  late bool _offered = !widget.pinOnly && ref.read(biometricsEnabledProvider);
  bool _waiting = false;
  String? _message;

  /// Fija: al fallar ya lo dice el error, y al acertar la hoja se está yendo.
  late final String? _hint = ref.read(pinGuardProvider).warning;

  @override
  void initState() {
    super.initState();
    if (_offered) unawaited(_checkSensor());
  }

  /// La encendió, pero quizá ya no hay lector o borró sus huellas.
  Future<void> _checkSensor() async {
    final ready = await ref.read(identityVerifierProvider).hasBiometrics();
    if (mounted && !ready) setState(() => _offered = false);
  }

  void _confirmed() {
    Haptics.success();
    Navigator.of(context).pop(true);
  }

  Future<void> _biometrics() async {
    final sensor = biometricsName(context);
    setState(() {
      _waiting = true;
      _message = null;
    });
    final result = await ref
        .read(identityVerifierProvider)
        .verifyBiometrics(widget.reason);
    if (!mounted) return;
    if (result.ok) {
      await ref.read(pinAttemptsProvider.notifier).reset();
      if (mounted) _confirmed();
      return;
    }
    final message = result.usePin(sensor);
    if (message != null) Haptics.reject();
    setState(() {
      _waiting = false;
      _message = message;
    });
  }

  Future<String?> _checkPin(String pin) async {
    final guard = ref.read(pinGuardProvider);
    final answer = await guard.check(pin);
    if (!mounted) return null;
    switch (answer) {
      case PinAnswer.right:
        _confirmed();
      case PinAnswer.wrong:
        setState(() => _message = null);
        return guard.wrong;
      case PinAnswer.last:
        // El bloqueo ya tapó la app y dice qué pasó y qué hacer.
        Haptics.failure();
        Navigator.of(context).pop(false);
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return PinPad(
      enabled: !_waiting,
      onCompleted: _checkPin,
      message: _message,
      hint: _hint,
      lead: Padding(
        padding: AppSpace.side,
        child: Text(
          widget.reason,
          semanticsLabel: Cop.spokenIn(widget.reason),
          style: AppTypography.body.copyWith(color: context.colors.inkMuted),
        ),
      ),
      below: !_offered
          ? null
          : AppButton.text(
              label: _waiting
                  ? 'Confirmando…'
                  : 'Usar ${biometricsName(context)}',
              icon: biometricsIcon(context),
              onPressed: _waiting ? null : _biometrics,
            ),
    );
  }
}

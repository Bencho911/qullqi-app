import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inti/core/legacy/legacy.dart';
import 'package:inti/core/security/biometrics_pref.dart';
import 'package:inti/core/security/identity.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';

/// Desbloquear la app: huella o Face ID, o el PIN.
class LockPage extends ConsumerStatefulWidget {
  const LockPage({super.key});

  @override
  ConsumerState<LockPage> createState() => _LockPageState();
}

class _LockPageState extends ConsumerState<LockPage> {
  String _pin = '';
  int _failed = 0;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // Si la persona activó la biometría, se pide al abrir.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ref.read(biometricsEnabledProvider)) {
        unawaited(_biometrics());
      }
    });
  }

  Future<void> _biometrics() async {
    final ok = await ref
        .read(identityVerifierProvider)
        .verifyBiometrics('Desbloquea Inti');
    if (ok && mounted) ref.read(sessionProvider.notifier).unlock();
  }

  Future<void> _key(String k) async {
    if (_busy) return;
    setState(() {
      _error = null;
      if (k == 'del') {
        if (_pin.isNotEmpty) _pin = _pin.substring(0, _pin.length - 1);
      } else if (_pin.length < pinLength) {
        _pin += k;
      }
    });
    if (_pin.length < pinLength) return;
    setState(() => _busy = true);
    final ok = await ref.read(identityVerifierProvider).checkPin(_pin);
    if (!mounted) return;
    if (ok) {
      ref.read(sessionProvider.notifier).unlock();
      return;
    }
    _failed++;
    final left = maxPinAttempts - _failed;
    setState(() {
      _busy = false;
      _pin = '';
      _error = left <= 0
          ? 'Por seguridad, ingresa de nuevo con tu correo.'
          : left == 1
          ? 'PIN incorrecto. Te queda 1 intento.'
          : 'PIN incorrecto. Te quedan $left intentos.';
    });
    if (left <= 0) await _signOut();
  }

  Future<void> _signOut() async {
    await ref.read(identityVerifierProvider).clearPin();
    await ref.read(sessionProvider.notifier).signOut();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final user = ref.watch(currentUserProvider);
    final biometrics = ref.watch(biometricsEnabledProvider);
    return Scaffold(
      body: SafeArea(
        child: KeypadLayout(
          fields: [
            const SizedBox(height: AppSpace.xl),
            const Center(child: IntiMark(size: LegacySize.avatarLg)),
            const SizedBox(height: AppSpace.md),
            Semantics(
              header: true,
              child: Text(
                'Hola, ${user.firstName}',
                textAlign: TextAlign.center,
                style: context.text.headlineSmall,
              ),
            ),
            const SizedBox(height: AppSpace.xs),
            Text(
              'Escribe tu PIN para entrar.',
              textAlign: TextAlign.center,
              style: AppTypography.body.copyWith(color: c.inkMuted),
            ),
            const SizedBox(height: AppSpace.lg),
            PinDots(filled: _pin.length, error: _error != null),
            const SizedBox(height: AppSpace.sm),
            PinError(_error),
            if (biometrics)
              Center(
                child: QButton.text(
                  label: 'Usar huella o Face ID',
                  icon: Icons.fingerprint_rounded,
                  onPressed: _biometrics,
                ),
              ),
          ],
          keypad: NumberPad(
            label: 'Teclado del PIN',
            onKey: _key,
            enabled: !_busy,
          ),
          action: QButton.text(
            label: '¿No eres ${user.firstName}? Cerrar sesión',
            onPressed: _signOut,
          ),
        ),
      ),
    );
  }
}

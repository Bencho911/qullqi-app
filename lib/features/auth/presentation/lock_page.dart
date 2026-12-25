import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/security/biometrics_pref.dart';
import 'package:inti/core/security/confirm_identity.dart';
import 'package:inti/core/security/identity.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/auth/data/access_draft.dart';
import 'package:inti/features/auth/data/pin_attempts.dart';
import 'package:inti/features/auth/presentation/widgets/pin_page.dart';
import 'package:inti/features/profile/presentation/account_actions.dart';

/// Por qué ya no se puede entrar con el PIN.
enum _Out {
  /// No coincidió [maxPinAttempts] veces.
  attempts,

  /// Este teléfono no tiene PIN (se restauró de una copia, por ejemplo).
  noPin,
}

/// Desbloquear Inti: huella, rostro o el PIN.
///
/// No es una ruta (ver `LockGate`): tapa lo que la persona estaba haciendo.
class LockPage extends ConsumerStatefulWidget {
  const LockPage({super.key});

  @override
  ConsumerState<LockPage> createState() => _LockPageState();
}

class _LockPageState extends ConsumerState<LockPage> {
  /// Fija: al cerrar la sesión esta pantalla se desvanece y no debe saludar a
  /// nadie más.
  late final AppUser _user = ref.read(currentUserProvider);
  int _filled = 0;
  bool _waiting = false;
  String? _notRecognized;
  _Out? _out;

  /// Espera a que la app esté al frente para pedir la huella.
  AppLifecycleListener? _resume;

  IdentityVerifier get _identity => ref.read(identityVerifierProvider);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_start()));
  }

  @override
  void dispose() {
    _resume?.dispose();
    super.dispose();
  }

  Future<bool> _hasPin() async {
    try {
      return await _identity.hasPin();
    } on Object {
      // Lo guardado no se puede leer (pasa al restaurar un teléfono).
      return false;
    }
  }

  Future<void> _start() async {
    if (ref.read(pinAttemptsProvider) >= maxPinAttempts) {
      setState(() => _out = _Out.attempts);
      return;
    }
    if (!await _hasPin()) {
      if (mounted) setState(() => _out = _Out.noPin);
      return;
    }
    if (!mounted || !ref.read(biometricsEnabledProvider)) return;
    // Al volver de segundo plano el bloqueo aparece un instante antes de que
    // la app quede activa, y ahí el teléfono rechaza la huella.
    final state = WidgetsBinding.instance.lifecycleState;
    if (state == null || state == AppLifecycleState.resumed) {
      await _useBiometrics();
      return;
    }
    _resume = AppLifecycleListener(
      onResume: () {
        _resume?.dispose();
        _resume = null;
        unawaited(_useBiometrics());
      },
    );
  }

  Future<void> _useBiometrics() async {
    if (_waiting) return;
    setState(() {
      _waiting = true;
      _notRecognized = null;
    });
    final ok = await _identity.verifyBiometrics('Entra a Inti');
    if (!mounted) return;
    if (ok) return _unlock();
    Haptics.reject();
    setState(() {
      _waiting = false;
      _notRecognized = 'No pudimos reconocerte. Escribe tu PIN.';
    });
  }

  void _unlock() {
    unawaited(ref.read(pinAttemptsProvider.notifier).reset());
    ref.read(sessionProvider.notifier).unlock();
  }

  Future<String?> _checkPin(String pin) async {
    final ok = await _identity.checkPin(pin);
    if (!mounted) return null;
    if (ok) {
      Haptics.commit();
      _unlock();
      return null;
    }
    final attempts = ref.read(pinAttemptsProvider.notifier);
    await attempts.fail();
    if (!mounted) return null;
    setState(() => _notRecognized = null);
    final left = maxPinAttempts - ref.read(pinAttemptsProvider);
    if (left <= 0) {
      // El PIN se borra ya y la cuenta de intentos sigue hasta entrar de nuevo:
      // si alguien cierra la app aquí, no gana más.
      await forgetPin(_identity);
      if (mounted) setState(() => _out = _Out.attempts);
      return null;
    }
    return left == 1
        ? 'El PIN no coincide. Te queda 1 intento.'
        : 'El PIN no coincide. Te quedan $left intentos.';
  }

  /// Cierra la sesión en este teléfono y, si se pide, deja abierta la entrada
  /// con el correo ya escrito.
  Future<void> _signOut({bool toSignIn = false}) async {
    final router = ref.read(routerProvider);
    if (toSignIn) ref.read(accessDraftProvider.notifier).keepEmail(_user.email);
    final attempts = ref.read(pinAttemptsProvider.notifier);
    await endSession(_identity, ref.read(sessionProvider.notifier));
    await attempts.reset();
    if (!toSignIn) return;
    router.go(Routes.welcome);
    unawaited(router.push(Routes.signIn));
  }

  Future<void> _askSignOut() async {
    final ok = await confirmDestructive(
      context,
      title: '¿Cerrar sesión?',
      message: signOutMessage,
      confirmLabel: 'Cerrar sesión',
      cancelLabel: 'Seguir en Inti',
    );
    if (ok && mounted) await _signOut();
  }

  Future<void> _forgotPin() async {
    final ok = await confirmDestructive(
      context,
      title: '¿Olvidaste tu PIN?',
      message:
          'Entra con tu correo y tu contraseña, y crea uno nuevo. Tus cuentas, '
          'movimientos y metas siguen guardados.',
      confirmLabel: 'Entrar con mi correo',
      cancelLabel: 'Seguir intentando',
    );
    if (ok && mounted) await _signOut(toSignIn: true);
  }

  @override
  Widget build(BuildContext context) {
    final out = _out;
    if (out != null) {
      return _EnterAgain(out, onEnter: () => _signOut(toSignIn: true));
    }
    final biometrics = ref.watch(biometricsEnabledProvider);
    final failed = ref.watch(pinAttemptsProvider) > 0;
    return PinPage(
      title: 'Hola, ${_user.firstName}',
      message: 'Escribe tu PIN para entrar.',
      filled: _filled,
      // Arriba, lejos del teclado: nadie cierra la sesión por buscar el 0.
      top: Padding(
        padding: const EdgeInsets.only(
          left: AppSpace.gutter,
          right: AppSpace.xs,
          bottom: AppSpace.sm,
        ),
        child: Row(
          children: [
            const IntiMark(onSky: true),
            const Spacer(),
            AppButton.text(label: 'Cerrar sesión', onPressed: _askSignOut),
          ],
        ),
      ),
      entry: PinEntry(
        enabled: !_waiting,
        onCompleted: _checkPin,
        onFilled: (n) => setState(() => _filled = n),
        below: Column(
          children: [
            if (_notRecognized != null) PinError(_notRecognized),
            Wrap(
              alignment: WrapAlignment.center,
              children: [
                if (biometrics)
                  AppButton.text(
                    label: _waiting
                        ? 'Confirmando…'
                        : 'Usar ${biometricsName(context)}',
                    icon: AppIcons.biometrics,
                    onPressed: _waiting ? null : _useBiometrics,
                  ),
                if (failed)
                  AppButton.text(
                    label: 'Olvidé mi PIN',
                    onPressed: _waiting ? null : _forgotPin,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Ya no se puede entrar con el PIN: por qué, qué sigue guardado y qué hacer.
class _EnterAgain extends StatefulWidget {
  const _EnterAgain(this.reason, {required this.onEnter});

  final _Out reason;
  final Future<void> Function() onEnter;

  @override
  State<_EnterAgain> createState() => _EnterAgainState();
}

class _EnterAgainState extends State<_EnterAgain> with BusyAction {
  @override
  Widget build(BuildContext context) {
    return AppPage.sky(
      title: 'Entra con tu correo',
      header: const SizedBox.shrink(),
      footer: ActionBar(
        primary: AppButton(
          label: 'Entrar con mi correo',
          loading: busy,
          loadingLabel: 'Abriendo…',
          onPressed: () => unawaited(
            runBusy(
              widget.onEnter,
              failed: 'No pudimos cerrar esta sesión. Intenta de nuevo.',
            ),
          ),
        ),
      ),
      children: [
        StateView(
          mood: StateMood.error,
          title: 'Entra con tu correo',
          message: switch (widget.reason) {
            _Out.attempts =>
              'El PIN no coincidió $maxPinAttempts veces y, por seguridad, lo '
                  'borramos de este teléfono. Tus cuentas, movimientos y metas '
                  'siguen guardados. Al entrar creas un PIN nuevo.',
            _Out.noPin =>
              'Este teléfono todavía no tiene un PIN de Inti. Tus cuentas, '
                  'movimientos y metas siguen guardados. Al entrar creas uno.',
          },
        ),
      ],
    );
  }
}

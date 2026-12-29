import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/api/server_copy.dart';
import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/security/biometrics_pref.dart';
import 'package:inti/core/security/confirm_identity.dart';
import 'package:inti/core/security/identity.dart';
import 'package:inti/core/security/pin_attempts.dart';
import 'package:inti/core/security/pin_pad.dart';
import 'package:inti/core/security/pin_rules.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/auth/data/access_draft.dart';
import 'package:inti/features/auth/presentation/widgets/access_header.dart';
import 'package:inti/features/auth/presentation/widgets/pin_page.dart';

/// Crear el PIN: escribirlo y repetirlo. Último paso del registro, y también
/// lo primero al entrar en un teléfono nuevo.
class CreatePinPage extends ConsumerStatefulWidget {
  const CreatePinPage({super.key});

  @override
  ConsumerState<CreatePinPage> createState() => _CreatePinPageState();
}

class _CreatePinPageState extends ConsumerState<CreatePinPage> {
  /// Quién está entrando. Fijo: al terminar se borra, y la pantalla que se
  /// desvanece no debe cambiar de cara.
  late final PendingUser? _pending = ref.read(pendingUserProvider);

  /// El PIN escrito la primera vez; `null` mientras se crea.
  String? _first;
  int _filled = 0;

  /// Si quiere entrar con la huella. Se pregunta una sola vez, aunque haya que
  /// reintentar.
  bool? _wantsBiometrics;

  /// Ya creó el PIN y está bajando lo suyo.
  bool _fetching = false;

  bool get _repeating => _first != null;

  void _step(String? first) => setState(() {
    _first = first;
    _filled = 0;
  });

  Future<String?> _completed(String pin) async {
    if (!_repeating) {
      if (easyPin(pin) case final why?) return why;
      _step(pin);
      return null;
    }
    if (pin != _first) {
      return 'No coincide con el primero. Escríbelo otra vez.';
    }
    return await _finish(pin);
  }

  Future<String?> _finish(String pin) async {
    // Al entrar esta pantalla se cierra: lo que sigue ya no pasa por ella.
    final container = ProviderScope.containerOf(context, listen: false);
    final user = _pending?.user;
    if (user == null) {
      // El sistema cerró la app a mitad del registro.
      showToast(
        context,
        'No encontramos tu registro. Empieza de nuevo.',
        kind: ToastKind.failed,
      );
      context.go(Routes.welcome);
      return null;
    }
    final identity = ref.read(identityVerifierProvider);
    try {
      await identity.setPin(pin);
    } on Object {
      return 'Este teléfono no nos dejó guardar tu PIN. Escríbelo otra vez; si '
          'sigue igual, reinícialo y entra con tu correo.';
    }
    // Estrena PIN: los errores del anterior no cuentan.
    await container.read(pinAttemptsProvider.notifier).reset();
    if (!mounted) return null;
    if (_wantsBiometrics == null && await identity.hasBiometrics()) {
      if (!mounted) return null;
      _wantsBiometrics = await _offerBiometrics(identity);
    }
    // Con años de movimientos toma un momento.
    if (mounted && container.read(serverCopyProvider) != null) {
      setState(() => _fetching = true);
    }
    try {
      await container.read(sessionProvider.notifier).open(user);
    } on Object {
      if (mounted) setState(() => _fetching = false);
      return 'No pudimos traer tus datos. Revisa tu internet y escribe el PIN '
          'otra vez.';
    }
    // Después de abrir: entrar borra los ajustes de quien usaba antes este
    // teléfono.
    await container
        .read(biometricsEnabledProvider.notifier)
        .set(enabled: _wantsBiometrics ?? false);
    container.read(pendingUserProvider.notifier).clear();
    Haptics.success();
    return null;
  }

  /// Pregunta si quiere entrar con la huella y, si dice que sí, la comprueba.
  Future<bool> _offerBiometrics(IdentityVerifier identity) async {
    final sensor = biometricsName(context);
    final wants = await showAppSheet<bool>(
      context,
      title: '¿Entrar con $sensor?',
      builder: (sheet) => Padding(
        padding: AppSpace.side,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Es más rápido que escribir el PIN, que sigue sirviendo. Lo '
              'cambias cuando quieras en tu perfil.',
              style: AppTypography.body.copyWith(color: sheet.colors.inkMuted),
            ),
            const SizedBox(height: AppSpace.lg),
            AppButton(
              label: 'Usar $sensor',
              icon: biometricsIcon(context),
              onPressed: () => Navigator.of(sheet).pop(true),
            ),
            const SizedBox(height: AppSpace.xs),
            AppButton.secondary(
              label: 'Ahora no',
              onPressed: () => Navigator.of(sheet).pop(false),
            ),
          ],
        ),
      ),
    );
    if (!(wants ?? false)) return false;
    // Se comprueba ya: así el teléfono pide su permiso aquí y no la próxima
    // vez que se abra la app.
    final result = await identity.verifyBiometrics(
      'Confirma para entrar con $sensor',
    );
    if (!result.ok && mounted) {
      showToast(
        context,
        'No quedó activado. Entras con tu PIN y lo activas en tu perfil.',
        kind: ToastKind.info,
      );
    }
    return result.ok;
  }

  @override
  Widget build(BuildContext context) {
    final signingUp = _pending?.signingUp ?? true;
    return PopScope(
      // Volver desde "repite" lleva a crear otro, no fuera del paso.
      canPop: !_repeating,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _step(null);
      },
      child: PinPage(
        bar: AppBar(backgroundColor: context.colors.sky),
        step: signingUp ? AccessHeader.stepLabel(AccessHeader.steps) : null,
        title: _repeating ? 'Repite tu PIN' : 'Crea tu PIN',
        message: _fetching
            ? 'Estamos trayendo tus datos…'
            : _repeating
            ? 'Escríbelo otra vez para confirmar.'
            : 'Con estos $pinLength dígitos entras a Inti y confirmas cuando '
                  'mueves plata.',
        filled: _filled,
        note: 'Evita fechas y números seguidos, como 123456.',
        entry: PinPad(
          key: ValueKey(_repeating),
          onCompleted: _completed,
          onFilled: (n) => setState(() => _filled = n),
          below: _repeating
              ? AppButton.text(
                  label: 'Crear otro PIN',
                  onPressed: () => _step(null),
                )
              : null,
        ),
      ),
    );
  }
}

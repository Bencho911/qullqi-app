import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/security/biometrics_pref.dart';
import 'package:inti/core/security/confirm_identity.dart';
import 'package:inti/core/security/identity.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/theme/app_icons.dart';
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
  /// El PIN escrito la primera vez; `null` mientras se crea.
  String? _first;
  int _filled = 0;

  bool get _repeating => _first != null;

  void _step(String? first) {
    setState(() {
      _first = first;
      _filled = 0;
    });
    // Los puntos vuelven a cero al cambiar de paso: sin esto parecería que se
    // borró lo escrito.
    final view = View.of(context);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => unawaited(
        SemanticsService.sendAnnouncement(
          view,
          first == null ? 'Crea tu PIN' : 'Ahora repite el PIN',
          TextDirection.ltr,
        ),
      ),
    );
  }

  Future<String?> _completed(String pin) async {
    if (!_repeating) {
      _step(pin);
      return null;
    }
    if (pin != _first) {
      return 'No coincide con el primero. Escríbelo otra vez.';
    }
    return await _finish(pin);
  }

  Future<String?> _finish(String pin) async {
    final pending = ref.read(pendingUserProvider.notifier);
    final session = ref.read(sessionProvider.notifier);
    final user = ref.read(pendingUserProvider)?.user;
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
      return 'No pudimos guardar tu PIN. Escríbelo otra vez.';
    }
    if (!mounted) return null;
    if (await identity.hasBiometrics()) {
      if (!mounted) return null;
      await _offerBiometrics(identity);
    }
    await session.open(user);
    pending.clear();
    Haptics.success();
    return null;
  }

  Future<void> _offerBiometrics(IdentityVerifier identity) async {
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
              icon: AppIcons.biometrics,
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
    // Se comprueba ya: así el teléfono pide su permiso aquí y no la próxima
    // vez que se abra la app.
    final on =
        (wants ?? false) &&
        await identity.verifyBiometrics('Confirma para entrar con $sensor');
    await ref.read(biometricsEnabledProvider.notifier).set(enabled: on);
    if ((wants ?? false) && !on && mounted) {
      showToast(
        context,
        'No pudimos activarlo. Entra con tu PIN y actívalo en tu perfil.',
        kind: ToastKind.failed,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final signingUp = ref.watch(pendingUserProvider)?.signingUp ?? true;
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
        message: _repeating
            ? 'Escríbelo otra vez para confirmar.'
            : 'Con estos $pinLength dígitos entras a Inti y confirmas cuando '
                  'mueves plata.',
        filled: _filled,
        note: 'Evita fechas y números seguidos, como 123456.',
        entry: PinEntry(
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

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/phone/phone_settings.dart';
import 'package:inti/core/security/biometrics_pref.dart';
import 'package:inti/core/security/confirm_identity.dart';
import 'package:inti/core/security/identity.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';

/// Entrar con la huella o el rostro. Si el teléfono no deja, dice por qué y qué
/// hacer, y se queda a la vista hasta que se arregle.
class BiometricsTile extends ConsumerStatefulWidget {
  const BiometricsTile({super.key});

  @override
  ConsumerState<BiometricsTile> createState() => _BiometricsTileState();
}

class _BiometricsTileState extends ConsumerState<BiometricsTile> {
  /// Lo que hay que arreglar en el teléfono.
  BiometricResult? _problem;

  /// Está encendida, pero el teléfono ya no la ofrece (borró sus huellas).
  bool _missing = false;

  /// No se pudieron abrir los ajustes: hay que decir por dónde se llega.
  bool _byHand = false;
  bool _asking = false;

  /// Al volver de los ajustes del teléfono puede que ya esté arreglado.
  late final AppLifecycleListener _lifecycle;

  IdentityVerifier get _identity => ref.read(identityVerifierProvider);
  BiometricsEnabledNotifier get _pref =>
      ref.read(biometricsEnabledProvider.notifier);

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: () => unawaited(_look()));
    unawaited(_look());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _look() async {
    if (_problem == null && !ref.read(biometricsEnabledProvider)) return;
    final ready = await _identity.hasBiometrics();
    if (!mounted) return;
    setState(() {
      _missing = !ready;
      if (ready) _problem = null;
    });
  }

  Future<void> _set(bool on) async {
    if (_asking) return;
    setState(() => _problem = null);
    if (!on) {
      await _pref.set(enabled: false);
      return;
    }
    _asking = true;
    try {
      await _turnOn();
    } finally {
      _asking = false;
    }
  }

  Future<void> _turnOn() async {
    final sensor = biometricsName(context);
    // Primero el PIN: con la app abierta, otra persona que tenga su huella en
    // este teléfono podría encenderla para sí y confirmar con ella.
    if (await _identity.hasBiometrics()) {
      if (!mounted) return;
      final itsMe = await confirmIdentity(
        context,
        reason: 'Para entrar con $sensor.',
        pinOnly: true,
        pinOnlyNote: 'Primero escribe tu PIN de Inti.',
      );
      if (!itsMe || !mounted) return;
    }
    final result = await _identity.verifyBiometrics(
      'Confirma para entrar con $sensor',
    );
    if (!mounted) return;
    switch (result) {
      case BiometricResult.recognized:
        setState(() => _missing = false);
        await _pref.set(enabled: true);
      case BiometricResult.dismissed:
        break;
      case BiometricResult.notRecognized:
        showToast(
          context,
          'No pudimos reconocerte. Sigues entrando con tu PIN.',
          kind: ToastKind.info,
        );
      case BiometricResult.unavailable:
        showToast(
          context,
          'El lector no respondió. Prueba otra vez.',
          kind: ToastKind.info,
        );
      case BiometricResult.noSensor ||
          BiometricResult.notEnrolled ||
          BiometricResult.denied ||
          BiometricResult.lockedOut:
        setState(() => _problem = result);
    }
  }

  Future<void> _openSettings() async {
    final opened = await ref.read(phoneSettingsProvider).open();
    if (!opened && mounted) setState(() => _byHand = true);
  }

  /// Qué pasa y qué hacer. Solo el permiso se arregla en los ajustes de Inti;
  /// lo demás, en los del teléfono, a donde la app no puede llevar.
  (String, String) _explain(BiometricResult problem, String sensor) =>
      switch (problem) {
        BiometricResult.noSensor => (
          'Este teléfono no tiene lector de huella ni de rostro',
          'Sigues entrando con tu PIN.',
        ),
        BiometricResult.denied => (
          'Inti no tiene permiso para usar $sensor',
          _byHand
              ? 'Abre los ajustes del teléfono, busca Inti y permite $sensor. '
                    'Después enciéndelo aquí.'
              : 'Permítelo en los ajustes de Inti y después enciéndelo aquí.',
        ),
        BiometricResult.lockedOut => (
          'Tu teléfono apagó el lector un rato',
          'Fueron varios intentos seguidos. Bloquea el teléfono, '
              'desbloquéalo con su clave y prueba otra vez.',
        ),
        _ => (
          'Aún no has registrado $sensor en el teléfono',
          'Se hace en los ajustes del teléfono, en la parte de seguridad. '
              'Después enciéndelo aquí.',
        ),
      };

  @override
  Widget build(BuildContext context) {
    final sensor = biometricsName(context);
    final on = ref.watch(biometricsEnabledProvider);
    final problem = _problem;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchTile(
          leading: LeadingIcon(biometricsIcon(context)),
          title: 'Entrar con $sensor',
          subtitle: on && _missing
              ? 'Tu teléfono no lo tiene disponible: por ahora entras y '
                    'confirmas con tu PIN.'
              : 'También sirve para confirmar cuando mueves plata.',
          value: on,
          onChanged: (on) => unawaited(_set(on)),
        ),
        if (problem != null)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpace.md),
            // Aparece al tocar el interruptor: el lector lo dice solo.
            child: Semantics(
              liveRegion: true,
              child: InlineNotice(
                tone: MessageTone.warning,
                title: _explain(problem, sensor).$1,
                message: _explain(problem, sensor).$2,
                actionLabel: problem == BiometricResult.denied && !_byHand
                    ? 'Abrir ajustes'
                    : null,
                onAction: () => unawaited(_openSettings()),
              ),
            ),
          ),
      ],
    );
  }
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/security/identity.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/auth/presentation/widgets/pin_page.dart';

enum _Step { current, fresh, repeat }

/// Cambiar el PIN: el de ahora, el nuevo y otra vez el nuevo.
class ChangePinPage extends ConsumerStatefulWidget {
  const ChangePinPage({super.key});

  @override
  ConsumerState<ChangePinPage> createState() => _ChangePinPageState();
}

class _ChangePinPageState extends ConsumerState<ChangePinPage> {
  _Step _step = _Step.current;
  String _fresh = '';
  int _failed = 0;
  int _filled = 0;

  static String _titleOf(_Step step) => switch (step) {
    _Step.current => 'Escribe tu PIN actual',
    _Step.fresh => 'Crea tu PIN nuevo',
    _Step.repeat => 'Repite tu PIN nuevo',
  };

  void _go(_Step step) {
    setState(() {
      _step = step;
      _filled = 0;
    });
    final view = View.of(context);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => unawaited(
        SemanticsService.sendAnnouncement(
          view,
          _titleOf(step),
          TextDirection.ltr,
        ),
      ),
    );
  }

  Future<String?> _completed(String pin) async {
    final identity = ref.read(identityVerifierProvider);
    switch (_step) {
      case _Step.current:
        if (await identity.checkPin(pin)) {
          if (mounted) _go(_Step.fresh);
          return null;
        }
        _failed++;
        final left = maxPinAttempts - _failed;
        if (left > 0) {
          return left == 1
              ? 'El PIN no coincide. Te queda 1 intento.'
              : 'El PIN no coincide. Te quedan $left intentos.';
        }
        _close(
          'El PIN no coincidió $maxPinAttempts veces. No cambiamos nada.',
          ToastKind.failed,
        );
        return null;
      case _Step.fresh:
        _fresh = pin;
        _go(_Step.repeat);
        return null;
      case _Step.repeat:
        if (pin != _fresh) {
          return 'No coincide con el nuevo. Escríbelo otra vez.';
        }
        try {
          await identity.setPin(pin);
        } on Object {
          return 'No pudimos guardarlo. Tu PIN de antes sigue sirviendo.';
        }
        _close('Cambiamos tu PIN', ToastKind.done);
        return null;
    }
  }

  void _close(String message, ToastKind kind) {
    if (!mounted) return;
    showToast(context, message, kind: kind);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return PinPage(
      bar: AppBar(
        backgroundColor: context.colors.sky,
        leading: const CloseButton(),
      ),
      title: _titleOf(_step),
      message: switch (_step) {
        _Step.current => 'Así sabemos que eres tú.',
        _Step.fresh => 'Con estos $pinLength dígitos entras a Inti.',
        _Step.repeat => 'Escríbelo otra vez para confirmar.',
      },
      filled: _filled,
      note: _step == _Step.current
          ? null
          : 'Evita fechas y números seguidos, como 123456.',
      entry: PinEntry(
        key: ValueKey(_step),
        onCompleted: _completed,
        onFilled: (n) => setState(() => _filled = n),
        below: _step == _Step.repeat
            ? AppButton.text(
                label: 'Crear otro PIN',
                onPressed: () => _go(_Step.fresh),
              )
            : null,
      ),
    );
  }
}

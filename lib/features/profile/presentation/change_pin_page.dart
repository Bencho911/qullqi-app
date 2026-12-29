import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/security/identity.dart';
import 'package:inti/core/security/pin_guard.dart';
import 'package:inti/core/security/pin_pad.dart';
import 'package:inti/core/security/pin_rules.dart';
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
  int _filled = 0;

  /// Los intentos que ya venían gastados: se cuentan en toda la app.
  late final String? _hint = ref.read(pinGuardProvider).warning;

  static String _titleOf(_Step step) => switch (step) {
    _Step.current => 'Escribe tu PIN actual',
    _Step.fresh => 'Crea tu PIN nuevo',
    _Step.repeat => 'Repite tu PIN nuevo',
  };

  void _go(_Step step) => setState(() {
    _step = step;
    _filled = 0;
  });

  Future<String?> _completed(String pin) async {
    final identity = ref.read(identityVerifierProvider);
    switch (_step) {
      case _Step.current:
        final guard = ref.read(pinGuardProvider);
        final answer = await guard.check(pin);
        if (!mounted) return null;
        switch (answer) {
          case PinAnswer.right:
            _go(_Step.fresh);
          case PinAnswer.wrong:
            return guard.wrong;
          case PinAnswer.last:
            // El bloqueo ya tapó la app y dice qué pasó y qué hacer.
            Haptics.failure();
            context.finish();
        }
        return null;
      case _Step.fresh:
        if (easyPin(pin) case final why?) return why;
        if (await identity.checkPin(pin)) {
          return 'Ese es el PIN que ya tienes. Prueba con otro.';
        }
        if (!mounted) return null;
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
        if (!mounted) return null;
        showToast(context, 'Cambiamos tu PIN');
        context.finish();
        return null;
    }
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
      entry: PinPad(
        key: ValueKey(_step),
        onCompleted: _completed,
        onFilled: (n) => setState(() => _filled = n),
        hint: _step == _Step.current ? _hint : null,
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

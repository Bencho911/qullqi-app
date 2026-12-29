import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/auth/data/access_draft.dart';
import 'package:inti/features/auth/data/auth_repository.dart';
import 'package:inti/features/auth/presentation/phone_page.dart';
import 'package:inti/features/auth/presentation/validators.dart';
import 'package:inti/features/auth/presentation/widgets/access_header.dart';
import 'package:inti/features/auth/presentation/widgets/code_field.dart';
import 'package:inti/features/profile/domain/app_info.dart';

/// Registro, paso 3: el código que llegó por SMS o al correo. Se envía solo al
/// completar los seis dígitos.
class CodePage extends StatelessWidget {
  const CodePage({required this.phone, super.key});

  /// A dónde se envió. Vacío si se perdió en el camino (el sistema cerró la
  /// app): entonces se vuelve a pedir el celular.
  final String phone;

  @override
  Widget build(BuildContext context) => Validate.phone(phone) == null
      ? _CodeForm(phone: Validate.formatPhone(phone))
      : const PhonePage();
}

class _CodeForm extends ConsumerStatefulWidget {
  const _CodeForm({required this.phone});

  final String phone;

  @override
  ConsumerState<_CodeForm> createState() => _CodeFormState();
}

class _CodeFormState extends ConsumerState<_CodeForm> with BusyAction {
  final _code = TextEditingController();
  final _focus = FocusNode();
  String? _error;
  int _wait = 0;
  Timer? _timer;

  /// Por dónde llegó.
  CodeSent? get _sent => ref.read(authRepositoryProvider).codeSent;

  @override
  void initState() {
    super.initState();
    _startTimer();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _code.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _startTimer() {
    _timer?.cancel();
    _wait = (_sent?.wait ?? const Duration(seconds: 30)).inSeconds;
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      setState(() => _wait--);
      if (_wait <= 0) t.cancel();
    });
  }

  void _onTyped(String code) {
    if (_error != null) setState(() => _error = null);
    if (code.length == CodeField.length) unawaited(_verify());
  }

  Future<void> _verify() async {
    if (_code.text.length != CodeField.length) {
      setState(() => _error = 'Escribe los ${CodeField.length} dígitos.');
      _focus.requestFocus();
      return;
    }
    AuthFailure? rejected;
    AppUser? user;
    final ok = await runBusy(() async {
      try {
        user = await ref.read(authRepositoryProvider).verifyCode(_code.text);
      } on AuthFailure catch (e) {
        rejected = e;
      }
    }, failed: 'No pudimos revisar el código. Intenta de nuevo.');
    if (!mounted || !ok) return;
    if (rejected?.code case AuthFailure.startOver || AuthFailure.hasAccount) {
      return explainNoCode(context, rejected!);
    }
    if (rejected != null) {
      // Se limpia para escribirlo otra vez sin borrar.
      _code.clear();
      setState(() => _error = rejected!.message);
      _focus.requestFocus();
      return;
    }
    // La cuenta ya existe: el teléfono ofrece guardar la contraseña que se
    // escribió en el primer paso.
    TextInput.finishAutofillContext();
    ref.read(pendingUserProvider.notifier).wait(user!, signingUp: true);
    unawaited(context.push(Routes.createPin));
  }

  Future<void> _resend() async {
    AuthFailure? rejected;
    final sent = await runBusy(() async {
      try {
        await ref.read(authRepositoryProvider).sendCode(widget.phone);
      } on AuthFailure catch (e) {
        rejected = e;
      }
    }, failed: 'No pudimos enviar otro código. Intenta de nuevo.');
    if (!sent || !mounted) return;
    if (rejected case final why?) return explainNoCode(context, why);
    setState(_startTimer);
    showToast(context, 'Te enviamos un código nuevo');
  }

  void _fixPhone() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(Routes.signUpPhone);
    }
  }

  /// El correo se escribió dos pasos atrás.
  void _fixEmail() {
    if (context.canPop()) context.pop();
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(Routes.signUp);
    }
  }

  String _where({bool spoken = false}) {
    // Con espacios duros el número no se parte en dos líneas.
    final phone = '+57 ${widget.phone}'.replaceAll(' ', '\u00A0');
    return switch (_sent) {
      CodeSent(channel: CodeChannel.sms) => 'Lo enviamos por SMS al $phone.',
      CodeSent(channel: CodeChannel.email, :final to?) =>
        'Lo enviamos a tu correo, '
            '${spoken ? _said(to) : breakableEmail(to)}. Mira también en '
            'correo no deseado.',
      CodeSent(:final to?) => 'Lo enviamos a ${spoken ? _said(to) : to}.',
      _ => 'Es el que te acabamos de enviar.',
    };
  }

  /// Los puntos que tapan el correo se oirían "viñeta, viñeta".
  static String _said(String to) =>
      to.replaceFirst(RegExp('•+@'), ' y lo que sigue, arroba ');

  @override
  Widget build(BuildContext context) {
    final byEmail = _sent?.channel == CodeChannel.email;
    return AppPage.sky(
      title: 'Crear cuenta',
      header: AccessHeader(
        step: 3,
        title: 'Escribe el código',
        message: _where(),
        spoken: _where(spoken: true),
      ),
      footer: ActionBar(
        primary: AppButton(
          label: 'Confirmar código',
          loading: busy,
          loadingLabel: 'Confirmando…',
          onPressed: _verify,
        ),
      ),
      children: [
        const SizedBox(height: AppSpace.lg),
        CodeField(
          controller: _code,
          focusNode: _focus,
          enabled: !busy,
          error: _error,
          onChanged: _onTyped,
          onSubmitted: (_) => _verify(),
        ),
        const SizedBox(height: AppSpace.sm),
        _Resend(wait: _wait, onResend: busy ? null : _resend),
        Padding(
          padding: const EdgeInsets.only(left: AppSpace.xs),
          child: Align(
            alignment: Alignment.centerLeft,
            child: AppButton.text(
              label: byEmail ? 'Corregir el correo' : 'Corregir el número',
              onPressed: byEmail ? _fixEmail : _fixPhone,
            ),
          ),
        ),
      ],
    );
  }
}

/// Mientras corre el tiempo es un texto que se lee bien, no un botón apagado.
class _Resend extends StatelessWidget {
  const _Resend({required this.wait, required this.onResend});

  final int wait;
  final VoidCallback? onResend;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: AppSize.touch),
      child: Align(
        alignment: Alignment.centerLeft,
        child: wait > 0
            ? Padding(
                padding: AppSpace.side,
                child: Text(
                  '¿No te llegó? Pide otro en $wait s',
                  style: AppTypography.body.copyWith(
                    color: context.colors.inkMuted,
                  ),
                ),
              )
            : Padding(
                padding: const EdgeInsets.only(left: AppSpace.xs),
                child: AppButton.text(
                  label: 'Pedir otro código',
                  onPressed: onResend,
                ),
              ),
      ),
    );
  }
}

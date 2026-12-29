import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/auth/data/access_draft.dart';
import 'package:inti/features/auth/data/auth_repository.dart';
import 'package:inti/features/auth/presentation/validators.dart';
import 'package:inti/features/auth/presentation/widgets/access_fields.dart';
import 'package:inti/features/auth/presentation/widgets/access_header.dart';

/// Por qué no se puede seguir con el código. Si el registro venció, lleva a
/// empezarlo otra vez; si la cuenta ya quedó creada, a entrar. Lo escrito sigue
/// ahí.
void explainNoCode(BuildContext context, AuthFailure why) {
  showToast(context, why.message, kind: ToastKind.failed);
  switch (why.code) {
    case AuthFailure.startOver:
      context.go(Routes.signUp);
    case AuthFailure.hasAccount:
      context.go(Routes.signIn);
  }
}

/// Registro, paso 2: el celular.
class PhonePage extends ConsumerStatefulWidget {
  const PhonePage({super.key});

  @override
  ConsumerState<PhonePage> createState() => _PhonePageState();
}

class _PhonePageState extends ConsumerState<PhonePage> with BusyAction {
  late final _phone = TextEditingController(
    text: ref.read(accessDraftProvider).phone,
  );
  bool _tried = false;

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() => _tried = true);
    if (Validate.phone(_phone.text) != null) return revealErrors(context);
    final phone = Validate.formatPhone(_phone.text);
    AuthFailure? rejected;
    final sent = await runBusy(
      () async {
        try {
          await ref.read(authRepositoryProvider).sendCode(phone);
        } on AuthFailure catch (e) {
          rejected = e;
        }
      },
      failed:
          'No pudimos enviar el código. Revisa el número o intenta de nuevo.',
    );
    if (!sent || !mounted) return;
    if (rejected case final why?) return explainNoCode(context, why);
    unawaited(context.push(Routes.signUpCode, extra: phone));
  }

  @override
  Widget build(BuildContext context) {
    final how = switch (ref.watch(authRepositoryProvider).codeSent?.channel) {
      CodeChannel.sms => ' por SMS',
      CodeChannel.email => ' a tu correo',
      // Lo dice el servidor cuando lo envía.
      CodeChannel.other || null => '',
    };
    return AppPage.sky(
      title: 'Crear cuenta',
      header: AccessHeader(
        step: 2,
        title: 'Tu celular',
        message: 'Te enviamos un código$how para confirmar que eres tú.',
      ),
      footer: ActionBar(
        primary: AppButton(
          label: 'Enviar código',
          loading: busy,
          loadingLabel: 'Enviando…',
          onPressed: _send,
        ),
      ),
      children: [
        const SizedBox(height: AppSpace.lg),
        PhoneField(
          controller: _phone,
          autofocus: true,
          error: _tried ? Validate.phone(_phone.text) : null,
          onChanged: (v) {
            ref.read(accessDraftProvider.notifier).keepPhone(v);
            if (_tried) setState(() {});
          },
          onSubmitted: (_) => _send(),
        ),
      ],
    );
  }
}

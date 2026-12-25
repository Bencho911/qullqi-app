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

/// Registro, paso 2: el celular al que llega el código.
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
    final sent = await runBusy(
      () => ref.read(authRepositoryProvider).sendCode(phone),
      failed:
          'No pudimos enviar el código. Revisa el número o intenta de nuevo.',
    );
    if (!sent || !mounted) return;
    unawaited(context.push(Routes.signUpCode, extra: phone));
  }

  @override
  Widget build(BuildContext context) {
    return AppPage.sky(
      title: 'Crear cuenta',
      header: const AccessHeader(
        step: 2,
        title: 'Tu celular',
        message: 'Te enviamos un código por SMS para confirmar que eres tú.',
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

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/auth/data/access_draft.dart';
import 'package:inti/features/auth/data/auth_repository.dart';
import 'package:inti/features/auth/presentation/validators.dart';
import 'package:inti/features/auth/presentation/widgets/access_header.dart';
import 'package:inti/features/profile/domain/app_info.dart';

/// Recuperar la contraseña con un enlace al correo. Nunca dice si ese correo
/// tiene cuenta.
class ResetPasswordPage extends ConsumerStatefulWidget {
  const ResetPasswordPage({super.key});

  @override
  ConsumerState<ResetPasswordPage> createState() => _ResetPasswordPageState();
}

class _ResetPasswordPageState extends ConsumerState<ResetPasswordPage>
    with BusyAction {
  late final _email = TextEditingController(
    text: ref.read(accessDraftProvider).email,
  );
  bool _tried = false;
  bool _sent = false;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() => _tried = true);
    if (Validate.email(_email.text) != null) return revealErrors(context);
    final sent = await runBusy(
      () => ref
          .read(authRepositoryProvider)
          .sendPasswordReset(_email.text.trim()),
      failed: 'No pudimos enviar el enlace. Intenta de nuevo.',
    );
    if (sent && mounted) setState(() => _sent = true);
  }

  void _back() => context.canPop() ? context.pop() : context.go(Routes.signIn);

  @override
  Widget build(BuildContext context) {
    if (_sent) {
      return AppPage.sky(
        // Otra pantalla, aunque sea la misma ruta: arranca desde arriba.
        key: const ValueKey('sent'),
        title: 'Recupera tu contraseña',
        header: const SizedBox.shrink(),
        footer: ActionBar(
          primary: AppButton(label: 'Volver a entrar', onPressed: _back),
          secondary: AppButton.text(
            label: 'Usar otro correo',
            expand: true,
            onPressed: () => setState(() => _sent = false),
          ),
        ),
        children: [
          StateView(
            mood: StateMood.success,
            title: 'Revisa tu correo',
            message:
                'Si ${breakableEmail(_email.text.trim())} tiene una cuenta de '
                'Inti, te llega un enlace para crear una contraseña nueva. '
                'Mira también en correo no deseado.',
          ),
        ],
      );
    }
    return AppPage.sky(
      title: 'Recupera tu contraseña',
      header: const AccessHeader(
        title: 'Recupera tu contraseña',
        message: 'Te enviamos un enlace al correo para crear una nueva.',
      ),
      footer: ActionBar(
        primary: AppButton(
          label: 'Enviar enlace',
          loading: busy,
          loadingLabel: 'Enviando…',
          onPressed: _send,
        ),
      ),
      children: [
        const SizedBox(height: AppSpace.lg),
        AppField(
          label: 'Correo',
          controller: _email,
          autofocus: true,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.done,
          autofillHints: const [AutofillHints.email],
          error: _tried ? Validate.email(_email.text) : null,
          onChanged: (v) {
            ref.read(accessDraftProvider.notifier).keepEmail(v);
            if (_tried) setState(() {});
          },
          onSubmitted: (_) => _send(),
        ),
      ],
    );
  }
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/security/identity.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/auth/data/access_draft.dart';
import 'package:inti/features/auth/data/auth_repository.dart';
import 'package:inti/features/auth/presentation/validators.dart';
import 'package:inti/features/auth/presentation/widgets/access_fields.dart';
import 'package:inti/features/auth/presentation/widgets/access_header.dart';

/// Entrar con correo y contraseña.
class SignInPage extends ConsumerStatefulWidget {
  const SignInPage({super.key});

  @override
  ConsumerState<SignInPage> createState() => _SignInPageState();
}

class _SignInPageState extends ConsumerState<SignInPage> with BusyAction {
  late final _email = TextEditingController(
    text: ref.read(accessDraftProvider).email,
  );
  final _password = TextEditingController();
  bool _tried = false;

  /// La respuesta del servidor. No dice cuál de los dos está mal: así nadie
  /// averigua qué correos tienen cuenta.
  String? _rejected;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  String? get _passwordError =>
      _rejected ??
      (_tried && _password.text.isEmpty ? 'Escribe tu contraseña.' : null);

  void _onTyped() {
    if (!_tried) return;
    setState(() => _rejected = null);
  }

  /// Al volver de pedir el enlace, la contraseña de antes ya no sirve y su
  /// error haría pensar que el enlace falló. El correo sí se conserva, con lo
  /// que haya corregido allá.
  Future<void> _recover() async {
    await context.push<void>(Routes.resetPassword);
    if (!mounted) return;
    final email = ref.read(accessDraftProvider).email;
    if (email.isNotEmpty) _email.text = email;
    _password.clear();
    setState(() {
      _tried = false;
      _rejected = null;
    });
  }

  Future<void> _signIn() async {
    setState(() {
      _tried = true;
      _rejected = null;
    });
    if (Validate.email(_email.text) != null || _password.text.isEmpty) {
      return revealErrors(context);
    }
    AuthFailure? rejected;
    AppUser? user;
    final ok = await runBusy(
      () async {
        try {
          user = await ref
              .read(authRepositoryProvider)
              .signIn(email: _email.text, password: _password.text);
        } on AuthFailure catch (e) {
          rejected = e;
        }
      },
      failed:
          'No pudimos entrar. Tu contraseña no se revisó: intenta de nuevo.',
    );
    if (!mounted || !ok) return;
    if (rejected != null) {
      setState(() => _rejected = rejected!.message);
      return revealErrors(context);
    }
    // El teléfono ofrece guardar la contraseña solo si sirvió.
    TextInput.finishAutofillContext();
    await _enter(user!);
  }

  /// La contraseña sirvió: entra, o primero crea su PIN en este teléfono.
  Future<void> _enter(AppUser user) async {
    final session = ref.read(sessionProvider.notifier);
    var unreadable = false;
    var entered = false;
    final ok = await runBusy(() async {
      // Un PIN que quedó de otra persona, o de una instalación de antes, no es
      // el suyo: solo cuenta si este teléfono ya era de quien entra.
      if (!session.remembers(user)) return;
      try {
        if (!await ref.read(identityVerifierProvider).hasPin()) return;
      } on Object {
        unreadable = true;
        return;
      }
      await session.open(user);
      entered = true;
    }, failed: 'No pudimos traer tus datos. Revisa tu internet y reintenta.');
    if (!ok || entered || !mounted) return;
    if (unreadable) {
      showToast(
        context,
        'No pudimos leer el PIN que tenías en este teléfono. Crea uno nuevo.',
        kind: ToastKind.info,
      );
    }
    ref.read(pendingUserProvider.notifier).wait(user, signingUp: false);
    unawaited(context.push(Routes.createPin));
  }

  @override
  Widget build(BuildContext context) {
    return AppPage.sky(
      title: 'Entrar a Inti',
      header: const AccessHeader(
        title: 'Hola de nuevo',
        message: 'Entra con el correo de tu cuenta de Inti.',
      ),
      footer: ActionBar(
        primary: AppButton(
          label: 'Entrar',
          loading: busy,
          loadingLabel: 'Entrando…',
          onPressed: _signIn,
        ),
      ),
      children: [
        if (ref.watch(sessionProvider).closedFor != null)
          const Padding(
            padding: EdgeInsets.only(top: AppSpace.md),
            child: InlineNotice(
              live: true,
              title: 'Tu sesión se cerró',
              message:
                  'Pasa si la cierras desde otro teléfono, si cambias tu '
                  'contraseña o si llevas mucho tiempo sin entrar. Entra otra '
                  'vez: tus datos siguen guardados.',
            ),
          ),
        const SizedBox(height: AppSpace.lg),
        AutofillGroup(
          onDisposeAction: AutofillContextAction.cancel,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpace.lg,
            children: [
              AppField(
                label: 'Correo',
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autofillHints: const [
                  AutofillHints.username,
                  AutofillHints.email,
                ],
                error: _tried ? Validate.email(_email.text) : null,
                onChanged: (v) {
                  ref.read(accessDraftProvider.notifier).keepEmail(v);
                  _onTyped();
                },
              ),
              PasswordField(
                label: 'Contraseña',
                controller: _password,
                error: _passwordError,
                onChanged: (_) => _onTyped(),
                onSubmitted: (_) => _signIn(),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.xs),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpace.xs),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            children: [
              AppButton.text(
                label: '¿Olvidaste tu contraseña?',
                onPressed: () => unawaited(_recover()),
              ),
              AppButton.text(
                label: 'Crear cuenta',
                onPressed: () => context.pushReplacement(Routes.signUp),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

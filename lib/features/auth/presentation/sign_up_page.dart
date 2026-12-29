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

/// Registro, paso 1: quién eres, tu contraseña y las autorizaciones.
class SignUpPage extends ConsumerStatefulWidget {
  const SignUpPage({super.key});

  @override
  ConsumerState<SignUpPage> createState() => _SignUpPageState();
}

class _SignUpPageState extends ConsumerState<SignUpPage> with BusyAction {
  /// Lo que ya había escrito, si volvió a la bienvenida y entró otra vez.
  late final AccessDraft _start = ref.read(accessDraftProvider);
  late final _name = TextEditingController(text: _start.name);
  late final _email = TextEditingController(text: _start.email);
  final _password = TextEditingController();
  late bool _business = _start.hasBusiness;
  bool _terms = false;
  bool _data = false;
  bool _tried = false;

  /// El correo que ya tiene cuenta y qué decirle a la persona.
  (String email, String message)? _taken;

  /// El correo que el servidor no entendió, y por qué.
  (String email, String message)? _wrong;

  /// La contraseña que el servidor no aceptó, y por qué.
  (String password, String message)? _weak;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  AccessDraftNotifier get _draft => ref.read(accessDraftProvider.notifier);

  String? get _emailError {
    for (final rejected in [_taken, _wrong]) {
      if (rejected?.$1 == _email.text.trim()) return rejected!.$2;
    }
    return _tried ? Validate.email(_email.text) : null;
  }

  String? get _passwordError {
    final weak = _weak;
    if (weak != null && weak.$1 == _password.text) return weak.$2;
    return _tried ? Validate.password(_password.text) : null;
  }

  bool get _valid =>
      Validate.name(_name.text) == null &&
      Validate.email(_email.text) == null &&
      Validate.password(_password.text) == null &&
      _terms &&
      _data;

  /// Los errores se corrigen a medida que se escribe.
  void _onTyped() {
    if (_tried || _taken != null) setState(() {});
  }

  Future<void> _continue() async {
    setState(() {
      _tried = true;
      _taken = null;
    });
    if (!_valid) return revealErrors(context);
    final email = _email.text.trim();
    AuthFailure? rejected;
    final ok = await runBusy(
      () async {
        try {
          await ref
              .read(authRepositoryProvider)
              .startSignUp(
                fullName: _name.text,
                email: email,
                password: _password.text,
                hasBusiness: _business,
              );
        } on AuthFailure catch (e) {
          rejected = e;
        }
      },
      failed:
          'No pudimos crear tu cuenta. Lo que escribiste sigue aquí: intenta '
          'de nuevo.',
    );
    if (!mounted || !ok) return;
    if (rejected case final why?) {
      switch (why.code) {
        case null || AuthFailure.hasAccount:
          setState(() => _taken = (email, why.message));
        case 'bad_email':
          setState(() => _wrong = (email, why.message));
        case 'weak_password':
          setState(() => _weak = (_password.text, why.message));
        default:
          return showToast(context, why.message, kind: ToastKind.failed);
      }
      return revealErrors(context);
    }
    // Sin esperar: el botón de esta pantalla no se queda girando debajo.
    unawaited(context.push(Routes.signUpPhone));
  }

  void _toSignIn() => context.pushReplacement(Routes.signIn);

  @override
  Widget build(BuildContext context) {
    return AppPage.sky(
      title: 'Crear cuenta',
      header: const AccessHeader(
        step: 1,
        title: 'Cuéntanos de ti',
        message: 'Con esto creamos tu cuenta de Inti.',
      ),
      footer: ActionBar(
        primary: AppButton(
          label: 'Continuar',
          loading: busy,
          loadingLabel: 'Revisando tus datos…',
          onPressed: _continue,
        ),
      ),
      children: [
        const SizedBox(height: AppSpace.lg),
        AutofillGroup(
          // La contraseña se ofrece guardar cuando la cuenta queda creada (ver
          // `CodePage`). Si no termina el registro, no se guarda.
          onDisposeAction: AutofillContextAction.cancel,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpace.lg,
            children: [
              AppField(
                label: 'Nombre y apellido',
                controller: _name,
                keyboardType: TextInputType.name,
                textInputAction: TextInputAction.next,
                textCapitalization: TextCapitalization.words,
                autofillHints: const [AutofillHints.name],
                error: _tried ? Validate.name(_name.text) : null,
                onChanged: (v) {
                  _draft.keepName(v);
                  _onTyped();
                },
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppField(
                    label: 'Correo',
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    // Con este correo se entra: así queda junto a la
                    // contraseña que guarda el teléfono.
                    autofillHints: const [
                      AutofillHints.username,
                      AutofillHints.email,
                    ],
                    error: _emailError,
                    onChanged: (v) {
                      _draft.keepEmail(v);
                      _onTyped();
                    },
                  ),
                  if (_taken != null)
                    Padding(
                      padding: const EdgeInsets.only(left: AppSpace.xs),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: AppButton.text(
                          label: 'Entrar con este correo',
                          onPressed: _toSignIn,
                        ),
                      ),
                    ),
                ],
              ),
              PasswordField(
                label: 'Crea una contraseña',
                controller: _password,
                isNew: true,
                error: _passwordError,
                onChanged: (_) => _onTyped(),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.md),
        SwitchTile(
          title: 'También tengo negocio o soy independiente',
          subtitle: 'Separamos tu plata personal de la del negocio.',
          value: _business,
          onChanged: (on) {
            _draft.keepBusiness(on: on);
            setState(() => _business = on);
          },
        ),
        const RowDivider(withLeading: false),
        CheckTile(
          label: 'Acepto los términos y condiciones de Inti.',
          value: _terms,
          error: _tried && !_terms
              ? 'Acepta los términos para continuar.'
              : null,
          onChanged: (v) => setState(() => _terms = v),
        ),
        CheckTile(
          label:
              'Autorizo el tratamiento de mis datos personales (Ley 1581, '
              'Habeas Data).',
          value: _data,
          error: _tried && !_data
              ? 'Sin esta autorización no podemos crear tu cuenta.'
              : null,
          onChanged: (v) => setState(() => _data = v),
        ),
        const SizedBox(height: AppSpace.xs),
        Center(
          child: AppButton.text(label: 'Ya tengo cuenta', onPressed: _toSignIn),
        ),
      ],
    );
  }
}

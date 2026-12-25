import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/session/session.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/auth/presentation/validators.dart';
import 'package:inti/features/auth/presentation/widgets/access_fields.dart';
import 'package:inti/features/profile/domain/app_info.dart';

/// Cambiar nombre y celular. El correo es la llave de la cuenta: se cambia con
/// ayuda, para que nadie se la lleve.
class EditProfilePage extends ConsumerStatefulWidget {
  const EditProfilePage({super.key});

  @override
  ConsumerState<EditProfilePage> createState() => _EditProfilePageState();
}

class _EditProfilePageState extends ConsumerState<EditProfilePage>
    with BusyAction {
  late final AppUser _user = ref.read(currentUserProvider);
  late final _name = TextEditingController(text: _user.fullName);
  late final _phone = TextEditingController(
    text: Validate.formatPhone(_user.phone),
  );
  bool _tried = false;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  bool get _changed =>
      _name.text.trim() != _user.fullName ||
      Validate.phoneDigits(_phone.text) != Validate.phoneDigits(_user.phone);

  Future<void> _save() async {
    setState(() => _tried = true);
    if (Validate.name(_name.text) != null ||
        Validate.phone(_phone.text) != null) {
      return revealErrors(context);
    }
    final saved = await runBusy(
      () => ref
          .read(sessionProvider.notifier)
          .update(
            _user.copyWith(
              fullName: _name.text.trim(),
              phone: '+57 ${Validate.formatPhone(_phone.text)}',
            ),
          ),
      failed: 'No pudimos guardar tus datos. Lo que escribiste sigue aquí.',
    );
    if (!saved || !mounted) return;
    showToast(context, 'Guardamos tus datos');
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return DiscardGuard(
      dirty: !busy && _changed,
      title: '¿Descartar los cambios?',
      confirmLabel: 'Descartar cambios',
      message: 'Tu nombre y tu celular quedan como estaban.',
      child: AppPage(
        title: 'Nombre y celular',
        modal: true,
        footer: ActionBar(
          primary: AppButton(
            label: 'Guardar datos',
            loading: busy,
            loadingLabel: 'Guardando…',
            onPressed: _save,
          ),
        ),
        children: [
          const SizedBox(height: AppSpace.xs),
          AppField(
            label: 'Nombre y apellido',
            controller: _name,
            keyboardType: TextInputType.name,
            textInputAction: TextInputAction.next,
            textCapitalization: TextCapitalization.words,
            autofillHints: const [AutofillHints.name],
            error: _tried ? Validate.name(_name.text) : null,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: AppSpace.lg),
          PhoneField(
            controller: _phone,
            error: _tried ? Validate.phone(_phone.text) : null,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _save(),
          ),
          const SizedBox(height: AppSpace.xl),
          // Se lee entero aunque sea largo, y no parece algo que se escribe.
          MergeSemantics(
            child: Padding(
              padding: AppSpace.side,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Correo',
                    style: AppTypography.label.copyWith(color: c.inkMuted),
                  ),
                  Text(
                    breakableEmail(_user.email),
                    semanticsLabel: _user.email,
                    style: AppTypography.strong.copyWith(color: c.ink),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpace.xs),
          const TrustNote(
            'Con él entras a Inti. Para cambiarlo escríbenos a $supportEmail.',
          ),
        ],
      ),
    );
  }
}

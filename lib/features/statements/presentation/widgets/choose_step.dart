import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/statements/domain/statement.dart';
import 'package:inti/features/transactions/presentation/widgets/account_choice.dart';

/// La cuenta y el archivo, con lo que hace falta saber para no fallar. Si el
/// PDF tiene clave, se escribe aquí mismo.
class ChooseStep extends ConsumerWidget {
  const ChooseStep({
    required this.accounts,
    required this.account,
    required this.missing,
    required this.problem,
    required this.locked,
    required this.password,
    required this.rejected,
    required this.askedPassword,
    required this.onAccount,
    required this.onFile,
    required this.onUnlock,
    required this.onRetry,
    super.key,
  });

  final AsyncValue<List<Account>> accounts;
  final Account? account;

  /// Se intentó seguir sin elegir la cuenta.
  final bool missing;
  final StatementProblem? problem;

  /// El PDF que pide su clave; `null` si ninguno.
  final StatementFile? locked;
  final TextEditingController password;

  /// La clave que no abrió: al corregirla, el error se va.
  final String? rejected;

  /// Se intentó abrir sin escribir la clave.
  final bool askedPassword;
  final VoidCallback onAccount;
  final VoidCallback onFile;
  final VoidCallback onUnlock;

  /// Volver a intentar con el mismo archivo.
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = problem;
    final file = locked;
    return AppPage(
      title: 'Importar extracto',
      subtitle: file == null
          ? 'Trae lo que pasó antes de conectar el banco, o lo de una cuenta '
                'que llevas a mano.'
          : 'Tu PDF tiene clave. Escríbela para abrirlo.',
      modal: true,
      footer: ActionBar(
        primary: file == null
            ? AppButton(
                label: 'Elegir archivo',
                icon: AppIcons.import,
                onPressed: onFile,
              )
            : AppButton(label: 'Abrir extracto', onPressed: onUnlock),
        secondary: file == null
            ? null
            : AppButton.text(
                label: 'Elegir otro archivo',
                expand: true,
                onPressed: onFile,
              ),
      ),
      children: [
        if (file != null)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpace.md),
            child: _PasswordField(
              controller: password,
              rejected: p == StatementProblem.wrongPassword ? rejected : null,
              missing: askedPassword,
              onSubmitted: onUnlock,
            ),
          )
        else if (p != null)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpace.md),
            child: Semantics(
              liveRegion: true,
              child: InlineNotice(
                tone: MessageTone.danger,
                title: p.title,
                message: p.message,
                actionLabel: onRetry == null ? null : 'Reintentar',
                onAction: onRetry,
              ),
            ),
          ),
        AsyncView(
          value: accounts,
          what: 'tus cuentas',
          section: true,
          onRetry: () => ref.invalidate(accountsProvider),
          loading: const SkeletonRows(count: 1),
          builder: (_) => AccountChoice(
            label: '¿De qué cuenta es?',
            account: account,
            error: missing ? 'Elige a qué cuenta pertenece el extracto.' : null,
            onTap: onAccount,
          ),
        ),
        // Con el archivo ya elegido, solo falta su clave.
        if (file == null)
          const Section(
            title: 'Qué archivo sirve',
            children: [
              RowGroup(
                children: [
                  RowTile(
                    leading: LeadingIcon(AppIcons.summary),
                    title: 'PDF',
                    subtitle:
                        'El extracto del mes. Si tiene clave, te la pedimos',
                  ),
                  RowTile(
                    leading: LeadingIcon(AppIcons.table),
                    title: 'Excel o CSV',
                    subtitle: 'La lista de movimientos que descargas del banco',
                  ),
                ],
              ),
              SectionNote(
                'Hasta 10 MB. Lo encuentras en la página o la app de tu banco, '
                'en Extractos o en Movimientos.',
              ),
            ],
          ),
        const SizedBox(height: AppSpace.sm),
        const TrustNote(
          'Solo leemos los movimientos. El archivo no se guarda.',
        ),
      ],
    );
  }
}

/// La clave del PDF. Casi siempre es la cédula, pero hay bancos que le suman
/// letras: el teclado abre en números y deja pasar a ellas.
class _PasswordField extends StatefulWidget {
  const _PasswordField({
    required this.controller,
    required this.rejected,
    required this.missing,
    required this.onSubmitted,
  });

  final TextEditingController controller;
  final String? rejected;
  final bool missing;
  final VoidCallback onSubmitted;

  @override
  State<_PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<_PasswordField> {
  bool _visible = false;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) => AppField(
      label: 'Clave del PDF',
      controller: widget.controller,
      autofocus: true,
      obscureText: !_visible,
      // En iPhone, números con acceso a las letras; en Android, el teclado de
      // las claves, que trae los números en la primera fila.
      keyboardType: context.isApple
          ? const TextInputType.numberWithOptions(signed: true)
          : TextInputType.visiblePassword,
      textInputAction: TextInputAction.done,
      help:
          'Suele ser tu cédula. La usamos solo para abrirlo y no la guardamos.',
      error: widget.controller.text.trim().isEmpty && widget.missing
          ? 'Escribe la clave para abrirlo.'
          : widget.controller.text.trim() == widget.rejected
          ? '${StatementProblem.wrongPassword.title}. '
                '${StatementProblem.wrongPassword.message}'
          : null,
      suffix: CircleButton(
        icon: _visible ? AppIcons.hide : AppIcons.show,
        tooltip: _visible ? 'Ocultar la clave' : 'Mostrar la clave',
        onTap: () => setState(() => _visible = !_visible),
      ),
      onSubmitted: (_) => widget.onSubmitted(),
    ),
  );
}

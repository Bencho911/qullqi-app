import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/auth/presentation/validators.dart';

/// Contraseña que se puede ver. Con [isNew] dice qué le falta mientras se
/// escribe.
class PasswordField extends StatefulWidget {
  const PasswordField({
    required this.label,
    required this.controller,
    super.key,
    this.error,
    this.isNew = false,
    this.onChanged,
    this.onSubmitted,
  });

  final String label;
  final TextEditingController controller;
  final String? error;

  /// Se está creando (el teléfono puede sugerir una y guardarla).
  final bool isNew;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _visible = false;

  @override
  Widget build(BuildContext context) {
    final w = widget;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppField(
          label: w.label,
          controller: w.controller,
          error: w.error,
          obscureText: !_visible,
          keyboardType: TextInputType.visiblePassword,
          textInputAction: TextInputAction.done,
          autofillHints: [
            if (w.isNew) AutofillHints.newPassword else AutofillHints.password,
          ],
          suffix: CircleButton(
            icon: _visible ? AppIcons.hide : AppIcons.show,
            tooltip: _visible ? 'Ocultar contraseña' : 'Mostrar contraseña',
            onTap: () => setState(() => _visible = !_visible),
          ),
          onChanged: w.onChanged,
          onSubmitted: w.onSubmitted,
        ),
        // Un error ya dice qué falta.
        if (w.isNew && w.error == null)
          ValueListenableBuilder(
            valueListenable: w.controller,
            builder: (context, value, _) => _PasswordHints(value.text),
          ),
      ],
    );
  }
}

/// Lo único obligatorio es el largo; lo demás es un consejo.
class _PasswordHints extends StatelessWidget {
  const _PasswordHints(this.password);

  final String password;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final long = Validate.password(password) == null;
    final strength = PasswordStrength.of(password);
    return Padding(
      padding: AppSpace.side.copyWith(top: AppSpace.xs),
      child: Semantics(
        container: true,
        // Se anuncia al cumplirse, no con cada tecla.
        liveRegion: true,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (long) ...[
              ExcludeSemantics(
                child: Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(
                    AppIcons.success,
                    size: AppSize.iconSm,
                    color: c.income,
                  ),
                ),
              ),
              const SizedBox(width: AppSpace.xs - 2),
            ],
            Expanded(
              child: Text(
                !long
                    ? 'Mínimo ${Validate.minPassword} caracteres.'
                    : switch (strength) {
                        PasswordStrength.strong => 'Contraseña fuerte.',
                        PasswordStrength.fair =>
                          'Contraseña aceptable. Más larga o con un símbolo '
                              'queda fuerte.',
                        PasswordStrength.weak =>
                          'Contraseña débil. Mezcla mayúsculas, números y un '
                              'símbolo.',
                      },
                style: AppTypography.small.copyWith(color: c.inkMuted),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Celular colombiano: se agrupa mientras se escribe y acepta que lo peguen
/// con el 57.
class PhoneField extends StatelessWidget {
  const PhoneField({
    required this.controller,
    super.key,
    this.error,
    this.help,
    this.autofocus = false,
    this.textInputAction = TextInputAction.done,
    this.onChanged,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String? error;
  final String? help;
  final bool autofocus;
  final TextInputAction textInputAction;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) => AppField(
    label: 'Celular',
    controller: controller,
    prefix: '+57',
    hint: '310 555 0142',
    help: help,
    error: error,
    autofocus: autofocus,
    keyboardType: TextInputType.phone,
    textInputAction: textInputAction,
    autofillHints: const [AutofillHints.telephoneNumberNational],
    inputFormatters: const [PhoneInputFormatter()],
    onChanged: onChanged,
    onSubmitted: onSubmitted,
  );
}

/// "3105550142" → "310 555 0142" mientras se escribe, con el cursor donde iba.
class PhoneInputFormatter extends TextInputFormatter {
  const PhoneInputFormatter();

  static int _count(String s) => s.replaceAll(RegExp(r'\D'), '').length;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    var digits = Validate.phoneDigits(newValue.text);
    if (digits.length > 10) {
      // Una cifra de más no corre las que ya estaban; algo pegado se recorta.
      if (_count(oldValue.text) == 10) return oldValue;
      digits = digits.substring(0, 10);
    }
    final text = Validate.formatPhone(digits);
    final end = newValue.selection.end;
    var after = end < 0 ? 0 : _count(newValue.text.substring(end));
    var offset = text.length;
    while (after > 0 && offset > 0) {
      offset--;
      if (text[offset] != ' ') after--;
    }
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: offset),
    );
  }
}

/// El código que llega por SMS: seis casillas sobre un solo campo.
///
/// El campo de verdad está encima y no se dibuja: así pegar, el autollenado
/// del teléfono y borrar funcionan como siempre, y el lector de pantalla
/// encuentra un campo, no seis.
class CodeField extends StatefulWidget {
  const CodeField({
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    super.key,
    this.error,
    this.enabled = true,
    this.onSubmitted,
  });

  /// Dígitos del código.
  static const int length = 6;

  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;
  final ValueChanged<String>? onSubmitted;
  final String? error;

  /// `false` mientras se revisa: se ve lo escrito, pero no cambia.
  final bool enabled;

  @override
  State<CodeField> createState() => _CodeFieldState();
}

class _CodeFieldState extends State<CodeField> {
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final w = widget;
    return Padding(
      padding: AppSpace.side,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ExcludeSemantics(
            child: Text(
              'Código de ${CodeField.length} dígitos',
              style: AppTypography.label.copyWith(
                color: w.error == null ? c.inkMuted : c.danger,
              ),
            ),
          ),
          Stack(
            children: [
              ExcludeSemantics(
                child: ListenableBuilder(
                  listenable: Listenable.merge([w.controller, w.focusNode]),
                  builder: (context, _) => Row(
                    spacing: AppSpace.xs,
                    children: [
                      for (var i = 0; i < CodeField.length; i++)
                        Expanded(
                          child: _Slot(
                            digit: i < w.controller.text.length
                                ? w.controller.text[i]
                                : null,
                            active:
                                w.focusNode.hasFocus &&
                                i ==
                                    w.controller.text.length.clamp(
                                      0,
                                      CodeField.length - 1,
                                    ),
                            error: w.error != null,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Positioned.fill(
                child: Semantics(
                  label: 'Código de ${CodeField.length} dígitos',
                  child: TextField(
                    controller: w.controller,
                    focusNode: w.focusNode,
                    autofocus: true,
                    readOnly: !w.enabled,
                    expands: true,
                    maxLines: null,
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.done,
                    autofillHints: const [AutofillHints.oneTimeCode],
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(CodeField.length),
                    ],
                    showCursor: false,
                    // Se lee en las casillas.
                    style: AppTypography.figure.copyWith(
                      color: c.ink.withValues(alpha: 0),
                    ),
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      isCollapsed: true,
                    ),
                    onChanged: w.onChanged,
                    onSubmitted: w.onSubmitted,
                  ),
                ),
              ),
            ],
          ),
          FieldMessage(error: w.error),
        ],
      ),
    );
  }
}

/// Una casilla: la cifra sobre su línea, como cualquier campo de Inti.
class _Slot extends StatelessWidget {
  const _Slot({required this.active, required this.error, this.digit});

  final String? digit;

  /// Donde cae la próxima cifra.
  final bool active;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return AnimatedContainer(
      duration: AppMotion.of(context, AppMotion.press),
      constraints: const BoxConstraints(minHeight: AppSize.button),
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(vertical: AppSpace.xxs),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: error
                ? c.danger
                : active
                ? c.action
                : c.lineStrong,
            width: active ? 2.5 : 1.5,
          ),
        ),
      ),
      child: Text(
        digit ?? '',
        style: AppTypography.figure.copyWith(color: c.ink),
      ),
    );
  }
}

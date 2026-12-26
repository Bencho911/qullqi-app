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
          // Un solo nodo para el lector: el globo del botón mete otro en la
          // mitad, y al desplazar el formulario quedaba uno vacío.
          suffix: MergeSemantics(
            child: CircleButton(
              icon: _visible ? AppIcons.hide : AppIcons.show,
              tooltip: _visible ? 'Ocultar contraseña' : 'Mostrar contraseña',
              onTap: () => setState(() => _visible = !_visible),
            ),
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
///
/// Se ve entero mientras se escribe. Un campo de una línea esconde el comienzo
/// de lo que no cabe, y un número a medias no se puede revisar: con letra muy
/// grande en una pantalla angosta, baja lo justo.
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

  static const String _prefix = '+57';
  static const String _example = '310 555 0142';

  /// La escala de letra con la que el número completo cabe en [room].
  static TextScaler _fitted(BuildContext context, double room) {
    final scaler = MediaQuery.textScalerOf(context);
    final painter = TextPainter(
      text: const TextSpan(
        text: '$_prefix $_example',
        style: AppTypography.heading,
      ),
      textDirection: Directionality.of(context),
      textScaler: scaler,
    )..layout();
    // Un poco más, para el cursor.
    final fit = room / (painter.width + AppSpace.xs);
    painter.dispose();
    return fit >= 1 ? scaler : TextScaler.linear(scaler.scale(10) / 10 * fit);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: _fitted(context, box.maxWidth - AppSpace.side.horizontal),
      ),
      child: AppField(
        label: 'Celular',
        controller: controller,
        prefix: _prefix,
        hint: _example,
        help: help,
        error: error,
        autofocus: autofocus,
        keyboardType: TextInputType.phone,
        textInputAction: textInputAction,
        autofillHints: const [AutofillHints.telephoneNumberNational],
        inputFormatters: const [PhoneInputFormatter()],
        onChanged: onChanged,
        onSubmitted: onSubmitted,
      ),
    ),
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

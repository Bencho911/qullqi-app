import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/pressable.dart';

/// Campo de texto: la pregunta arriba y la respuesta grande sobre una línea.
///
/// La etiqueta va siempre visible (no desaparece al escribir) y baja de línea
/// si es larga. El error se escribe debajo, con ícono, y se anuncia.
class AppField extends StatelessWidget {
  const AppField({
    required this.label,
    super.key,
    this.controller,
    this.focusNode,
    this.hint,
    this.help,
    this.error,
    this.prefix,
    this.suffix,
    this.keyboardType,
    this.textInputAction,
    this.textCapitalization = TextCapitalization.none,
    this.autofillHints,
    this.inputFormatters,
    this.maxLength,
    this.obscureText = false,
    this.autofocus = false,
    this.enabled = true,
    this.multiline = false,
    this.onChanged,
    this.onSubmitted,
    this.padding = AppSpace.side,
  });

  /// "¿Para qué ahorras?", "Correo".
  final String label;
  final TextEditingController? controller;
  final FocusNode? focusNode;

  /// Ejemplo de respuesta ("Ej. viaje a Cartagena").
  final String? hint;

  /// Qué se espera o para qué se usa. Lo reemplaza [error].
  final String? help;
  final String? error;

  /// Texto fijo antes de la respuesta ("+57", r"$").
  final String? prefix;
  final Widget? suffix;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final TextCapitalization textCapitalization;
  final Iterable<String>? autofillHints;
  final List<TextInputFormatter>? inputFormatters;

  /// Límite de caracteres. El contador solo aparece cerca del final.
  final int? maxLength;
  final bool obscureText;
  final bool autofocus;
  final bool enabled;

  /// Texto libre de varias líneas (una nota).
  final bool multiline;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final style = (multiline ? AppTypography.body : AppTypography.heading)
        .copyWith(
          color: enabled ? c.ink : c.inkMuted,
          fontWeight: multiline ? null : FontWeight.w600,
        );
    return Padding(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Etiqueta y campo son una sola cosa para el lector de pantalla.
          MergeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  label,
                  // "Celular, +57". El signo pesos ya lo dice la pregunta.
                  semanticsLabel: prefix == null || prefix == r'$'
                      ? null
                      : '$label, $prefix',
                  style: AppTypography.label.copyWith(
                    color: error == null ? c.inkMuted : c.danger,
                  ),
                ),
                TextField(
                  controller: controller,
                  focusNode: focusNode,
                  keyboardType: multiline
                      ? TextInputType.multiline
                      : keyboardType,
                  textInputAction: textInputAction,
                  textCapitalization: textCapitalization,
                  autofillHints: autofillHints,
                  inputFormatters: inputFormatters,
                  maxLength: maxLength,
                  buildCounter: _counter,
                  obscureText: obscureText,
                  autofocus: autofocus,
                  enabled: enabled,
                  minLines: 1,
                  maxLines: multiline ? 4 : 1,
                  onChanged: onChanged,
                  onSubmitted: onSubmitted,
                  // Al enfocar, deja ver también la ayuda y el error.
                  scrollPadding: const EdgeInsets.all(AppSpace.xxl * 2),
                  style: style,
                  decoration: InputDecoration(
                    hintText: hint,
                    hintStyle: style.copyWith(
                      color: c.inkMuted,
                      fontWeight: FontWeight.w400,
                    ),
                    // El color de error sin repetir el mensaje.
                    error: error == null ? null : const SizedBox.shrink(),
                    // Como ícono y no como `prefixText`: así el "$" se ve
                    // siempre, y no solo al enfocar. Tampoco entra y sale del
                    // árbol del lector, que dentro de `MergeSemantics` falla.
                    prefixIcon: prefix == null
                        ? null
                        : ExcludeSemantics(
                            child: Text(
                              prefix!,
                              style: style.copyWith(color: c.inkMuted),
                            ),
                          ),
                    prefixIconConstraints: const BoxConstraints(),
                    suffixIcon: suffix,
                    suffixIconConstraints: const BoxConstraints(
                      minWidth: AppSize.touch,
                      minHeight: AppSize.touch,
                    ),
                  ),
                ),
              ],
            ),
          ),
          FieldMessage(help: help, error: error),
        ],
      ),
    );
  }

  static Widget? _counter(
    BuildContext context, {
    required int currentLength,
    required int? maxLength,
    required bool isFocused,
  }) {
    if (maxLength == null || currentLength < maxLength * 0.8) return null;
    return Text(
      '$currentLength de $maxLength',
      semanticsLabel: 'Llevas $currentLength de $maxLength caracteres',
      style: AppTypography.small.copyWith(color: context.colors.inkMuted),
    );
  }
}

/// Línea bajo un campo: la ayuda o, si algo está mal, cómo arreglarlo.
class FieldMessage extends StatelessWidget {
  const FieldMessage({super.key, this.help, this.error, this.warning});

  final String? help;

  /// Impide seguir.
  final String? error;

  /// Conviene saberlo, pero deja seguir.
  final String? warning;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final (text, color, icon) = error != null
        ? (error!, c.danger, AppIcons.error)
        : warning != null
        ? (warning!, c.warning, AppIcons.info)
        : (help, c.inkMuted, null);
    return AnimatedSize(
      // Con duración cero termina mientras se está midiendo y Flutter lo
      // rechaza: sin movimiento dura un instante.
      duration: AppMotion.reduced(context)
          ? const Duration(microseconds: 1)
          : AppMotion.fast,
      curve: AppMotion.enter,
      alignment: Alignment.topCenter,
      child: text == null
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.only(top: AppSpace.xs),
              child: Semantics(
                liveRegion: icon != null,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (icon != null) ...[
                      ExcludeSemantics(
                        child: Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: Icon(icon, size: AppSize.iconSm, color: color),
                        ),
                      ),
                      const SizedBox(width: AppSpace.xs - 2),
                    ],
                    Expanded(
                      child: Text(
                        text,
                        style:
                            (icon == null
                                    ? AppTypography.small
                                    : AppTypography.label)
                                .copyWith(color: color),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}

/// Pone los puntos de miles mientras se escribe y deja el cursor donde iba.
class CopInputFormatter extends TextInputFormatter {
  const CopInputFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    var digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    digits = digits.replaceFirst(RegExp('^0+(?=.)'), '');
    if (digits.length > AmountInput.maxDigits) return oldValue;
    if (digits.isEmpty) return TextEditingValue.empty;
    final text = Cop.format(int.parse(digits)).substring(1);
    // Cuántas cifras quedaban a la derecha del cursor.
    final end = newValue.selection.end;
    final after = end < 0
        ? 0
        : newValue.text.substring(end).replaceAll(RegExp(r'\D'), '').length;
    var offset = text.length;
    for (var left = after; left > 0 && offset > 0; offset--) {
      if (text[offset - 1] != '.') left--;
    }
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: offset),
    );
  }
}

/// Campo de plata: teclado numérico, signo pesos y puntos de miles al
/// escribir.
class MoneyField extends StatefulWidget {
  const MoneyField({
    required this.label,
    required this.onChanged,
    super.key,
    this.initial,
    this.hint = '0',
    this.help,
    this.error,
    this.autofocus = false,
    this.focusNode,
    this.textInputAction,
    this.onSubmitted,
    this.padding = AppSpace.side,
  });

  final String label;

  /// Monto con el que empieza. Cambiarlo después no pisa lo que se escribe.
  final int? initial;

  /// El monto en pesos; `null` si el campo está vacío.
  final ValueChanged<int?> onChanged;
  final String? hint;
  final String? help;
  final String? error;
  final bool autofocus;
  final FocusNode? focusNode;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;
  final EdgeInsets padding;

  @override
  State<MoneyField> createState() => _MoneyFieldState();
}

class _MoneyFieldState extends State<MoneyField> {
  late final TextEditingController _c = TextEditingController(
    text: widget.initial == null || widget.initial == 0
        ? ''
        : Cop.format(widget.initial!).substring(1),
  );

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppField(
    label: widget.label,
    controller: _c,
    focusNode: widget.focusNode,
    hint: widget.hint,
    help: widget.help,
    error: widget.error,
    prefix: r'$',
    keyboardType: TextInputType.number,
    textInputAction: widget.textInputAction,
    inputFormatters: const [CopInputFormatter()],
    autofocus: widget.autofocus,
    onSubmitted: widget.onSubmitted,
    onChanged: (t) =>
        widget.onChanged(t.isEmpty ? null : int.parse(t.replaceAll('.', ''))),
    padding: widget.padding,
  );
}

/// Buscador: cápsula con su botón de borrar.
class SearchField extends StatefulWidget {
  const SearchField({
    required this.hint,
    required this.onChanged,
    super.key,
    this.value = '',
    this.autofocus = false,
    this.onSky = false,
  });

  /// Qué se puede buscar ("Comercio, categoría o cuenta").
  final String hint;
  final ValueChanged<String> onChanged;

  /// Texto actual; si cambia desde fuera (quitar filtros), se actualiza.
  final String value;
  final bool autofocus;
  final bool onSky;

  @override
  State<SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<SearchField> {
  late final TextEditingController _c = TextEditingController(
    text: widget.value,
  );

  @override
  void didUpdateWidget(SearchField old) {
    super.didUpdateWidget(old);
    if (widget.value != old.value && widget.value != _c.text) {
      _c.text = widget.value;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    OutlineInputBorder border([Color? color]) => OutlineInputBorder(
      borderRadius: AppRadius.pill,
      borderSide: color == null
          ? BorderSide.none
          : BorderSide(color: color, width: 2),
    );
    return TextField(
      controller: _c,
      autofocus: widget.autofocus,
      onChanged: (q) {
        setState(() {});
        widget.onChanged(q);
      },
      textInputAction: TextInputAction.search,
      style: AppTypography.body.copyWith(color: c.ink),
      decoration: InputDecoration(
        isDense: true,
        filled: true,
        fillColor: widget.onSky ? c.skySoft : c.soft,
        hintText: widget.hint,
        hintStyle: AppTypography.body.copyWith(
          color: widget.onSky ? c.onSkyMuted : c.inkMuted,
        ),
        contentPadding: const EdgeInsets.symmetric(vertical: AppSpace.sm + 1),
        border: border(),
        enabledBorder: border(),
        focusedBorder: border(c.action),
        prefixIcon: Icon(
          AppIcons.search,
          size: AppSize.icon - 2,
          color: widget.onSky ? c.onSkyMuted : c.inkMuted,
        ),
        suffixIcon: _c.text.isEmpty
            ? null
            : CircleButton(
                icon: AppIcons.close,
                iconSize: AppSize.iconSm,
                tooltip: 'Borrar búsqueda',
                onTap: () {
                  _c.clear();
                  setState(() {});
                  widget.onChanged('');
                },
              ),
      ),
    );
  }
}

/// Campo que abre una lista para elegir (una cuenta, una categoría): muestra
/// lo elegido y se toca entero.
class PickField extends StatelessWidget {
  const PickField({
    required this.label,
    required this.value,
    required this.onTap,
    super.key,
    this.leading,
    this.detail,
    this.placeholder = false,
    this.error,
    this.warning,
    this.semanticValue,
    this.padding = AppSpace.side,
  });

  /// "Pagaste con", "Hacia".
  final String label;
  final String value;

  /// Dato de lo elegido (el saldo de la cuenta).
  final String? detail;
  final Widget? leading;

  /// `true` mientras no se ha elegido nada.
  final bool placeholder;
  final VoidCallback? onTap;
  final String? error;
  final String? warning;

  /// Lo que oye el lector en lugar de [value] y [detail].
  final String? semanticValue;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final message = error != null || warning != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          container: true,
          button: true,
          enabled: onTap != null,
          label:
              '$label: ${semanticValue ?? [value, ?detail].join(', ')}. '
              'Cambiar',
          child: InkWell(
            onTap: onTap,
            child: ExcludeSemantics(
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: AppSize.row),
                child: Padding(
                  padding: padding.copyWith(
                    top: AppSpace.xs,
                    bottom: AppSpace.xs,
                  ),
                  child: Row(
                    children: [
                      if (leading != null) ...[
                        leading!,
                        const SizedBox(width: AppSpace.sm),
                      ],
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              label,
                              style: AppTypography.small.copyWith(
                                color: c.inkMuted,
                              ),
                            ),
                            Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              spacing: AppSpace.sm,
                              children: [
                                Text(
                                  value,
                                  style: AppTypography.strong.copyWith(
                                    color: placeholder ? c.inkMuted : c.ink,
                                  ),
                                ),
                                if (detail != null)
                                  Text(
                                    detail!,
                                    style: AppTypography.amount.copyWith(
                                      color: c.inkMuted,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: AppSpace.xs),
                      Icon(
                        AppIcons.pick,
                        size: AppSize.iconSm,
                        color: c.inkMuted,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        if (message)
          Padding(
            padding: padding,
            child: FieldMessage(error: error, warning: warning),
          ),
      ],
    );
  }
}

/// Título de un bloque dentro de un formulario ("¿De quién es?").
class FieldLabel extends StatelessWidget {
  const FieldLabel(this.text, {super.key, this.padding = AppSpace.side});

  final String text;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Padding(
    padding: padding.copyWith(bottom: AppSpace.xxs),
    child: Text(
      text,
      style: AppTypography.label.copyWith(color: context.colors.inkMuted),
    ),
  );
}

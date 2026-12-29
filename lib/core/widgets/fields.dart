import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/page.dart' show TitleText;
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
          // Etiqueta y campo son una sola cosa para el lector de pantalla. El
          // botón del campo (mostrar la contraseña) va aparte: si se uniera, no
          // habría cómo tocarlo.
          ExcludeSemantics(
            child: Text(
              label,
              style: AppTypography.label.copyWith(
                color: error == null ? c.inkMuted : c.danger,
              ),
            ),
          ),
          Semantics(
            // "Celular, +57". El signo pesos ya lo dice la pregunta.
            label: prefix == null || prefix == r'$' ? label : '$label, $prefix',
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              keyboardType: multiline ? TextInputType.multiline : keyboardType,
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
              // Al enfocar, deja ver su pregunta arriba y la ayuda o el error
              // abajo. Arriba, solo lo que mide, y acostado también abajo: con
              // más, Flutter lo respeta y el campo queda fuera de la vista.
              scrollPadding: EdgeInsets.only(
                top: MediaQuery.textScalerOf(context).scale(20) + AppSpace.md,
                bottom: isShortLandscape(context)
                    ? AppSpace.xl
                    : AppSpace.xxl * 2,
              ),
              style: style,
              decoration: InputDecoration(
                hintText: hint,
                hintMaxLines: isLargeText(context) ? 3 : 2,
                hintStyle: style.copyWith(
                  color: c.inkMuted,
                  fontWeight: FontWeight.w400,
                ),
                // El color de error sin repetir el mensaje.
                error: error == null ? null : const SizedBox.shrink(),
                // Como ícono y no como `prefixText`: así el "$" se ve siempre,
                // y no solo al enfocar, y no es una parada más del lector.
                prefixIcon: prefix == null
                    ? null
                    : ExcludeSemantics(
                        child: Text(
                          prefix == r'$' ? prefix! : '$prefix ',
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
    final message = text == null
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
                      semanticsLabel: Cop.spokenIn(text),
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
          );
    // Con duración cero, `AnimatedSize` se vuelve a medir mientras se mide y
    // Flutter lo rechaza: sin movimiento, el mensaje cambia y ya.
    if (AppMotion.reduced(context)) return message;
    return AnimatedSize(
      duration: AppMotion.fast,
      curve: AppMotion.enter,
      alignment: Alignment.topCenter,
      child: message,
    );
  }
}

/// Pone los puntos de miles mientras se escribe y deja el cursor donde iba.
///
/// Los centavos van después de una coma y se quedan ahí: borrarla multiplicaría
/// el monto por cien. Un monto pegado se entiende como lo muestran los bancos:
/// "1.234.567,00", "1,234,567.00" y "1234567.00" son lo mismo.
class CopInputFormatter extends TextInputFormatter {
  const CopInputFormatter({this.withCents = false});

  /// Se escriben centavos: el punto vale como coma. En un iPhone configurado en
  /// inglés, el teclado de números no trae otra; sin esto, "300.50" serían
  /// treinta mil. Los puntos de miles los pone el campo.
  final bool withCents;

  static final RegExp _pastedCents = RegExp(r'[.,](\d{1,2})$');

  static String _digits(String s) => s.replaceAll(RegExp(r'\D'), '');

  /// Lo escrito, con el punto que se acaba de teclear cambiado por una coma.
  static String _dotAsComma(String before, TextEditingValue now) {
    final text = now.text;
    final at = now.selection.end - 1;
    if (at < 0 || text[at] != '.') return text;
    if (text.replaceRange(at, at + 1, '') != before) return text;
    return text.replaceRange(at, at + 1, ',');
  }

  /// Lo pegado y lo que lo rodea, sin los puntos de miles que ya había: los
  /// puso el campo, y ninguno puede pasar por la coma de los centavos.
  static String _withoutOwnDots(TextEditingValue before, String now) {
    if (!before.selection.isValid) return now;
    final left = before.selection.textBefore(before.text);
    final right = before.selection.textAfter(before.text);
    if (now.length < left.length + right.length ||
        !now.startsWith(left) ||
        !now.endsWith(right)) {
      return now;
    }
    final pasted = now.substring(left.length, now.length - right.length);
    return left.replaceAll('.', '') + pasted + right.replaceAll('.', '');
  }

  /// Borrar un punto de miles borra la cifra de antes: el punto lo pone el
  /// campo, así que solo volvería a salir y la tecla parecería dañada.
  static TextEditingValue _pastDot(
    TextEditingValue before,
    TextEditingValue now,
  ) {
    final at = now.selection.end;
    if (at < 1 || !before.selection.isCollapsed) return now;
    if (before.selection.end != at + 1 || before.text[at] != '.') return now;
    if (before.text.replaceRange(at, at + 1, '') != now.text) return now;
    return TextEditingValue(
      text: now.text.replaceRange(at - 1, at, ''),
      selection: TextSelection.collapsed(offset: at - 1),
    );
  }

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue typedValue,
  ) {
    final newValue = _pastDot(oldValue, typedValue);
    final raw = withCents
        ? _dotAsComma(oldValue.text, newValue)
        : newValue.text;
    var whole = raw;
    String? cents;
    // Escribir y borrar cambian de a un carácter; pegar, varios. Lo que estaba
    // seleccionado se reemplaza: no cuenta.
    final replaced = oldValue.selection.isValid
        ? oldValue.selection.end - oldValue.selection.start
        : 0;
    // Después de la coma van centavos, también si se pegan.
    final inCents =
        oldValue.selection.isValid &&
        oldValue.selection.textBefore(oldValue.text).contains(',');
    if (!inCents && raw.length - (oldValue.text.length - replaced) > 1) {
      final typed = _withoutOwnDots(
        oldValue,
        raw,
      ).replaceAll(RegExp('[^0-9.,]'), '');
      final match = _pastedCents.firstMatch(typed);
      whole = match == null ? typed : typed.substring(0, match.start);
      cents = match?.group(1);
      if (int.parse(cents ?? '0') == 0) cents = null;
    } else if (raw.indexOf(',') case final at when at >= 0) {
      whole = raw.substring(0, at);
      cents = _digits(raw.substring(at + 1));
      if (cents.length > AmountInput.maxCents) return oldValue;
    }
    var digits = _digits(whole).replaceFirst(RegExp('^0+(?=.)'), '');
    if (digits.length > AmountInput.maxDigits) return oldValue;
    if (digits.isEmpty) {
      if (cents == null) return TextEditingValue.empty;
      digits = '0';
    }
    final text = [Cop.format(int.parse(digits)).substring(1), ?cents].join(',');
    // Cuántas cifras (o la coma) quedaban a la derecha del cursor.
    final end = newValue.selection.end;
    final after = end < 0
        ? 0
        : raw.substring(end).replaceAll(RegExp('[^0-9,]'), '').length;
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
    this.prefix = r'$',
    this.onExact,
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

  /// Monto con el que empieza; con centavos si hay [onExact]. Cambiarlo después
  /// no pisa lo que se escribe.
  final num? initial;

  /// Signo de la moneda; para una cuenta en dólares, "USD".
  final String prefix;

  /// El monto escrito, sin centavos; `null` si el campo está vacío.
  final ValueChanged<int?> onChanged;

  /// El monto con sus centavos, para las monedas que los usan. Con esto el
  /// teclado del teléfono trae la coma.
  final ValueChanged<double?>? onExact;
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
    text: _written(widget.initial ?? 0),
  );

  bool get _cents => widget.onExact != null;

  /// 1250000 -> "1.250.000"; 300.5 -> "300,50".
  String _written(num amount) {
    if (amount == 0) return '';
    if (!_cents) return AmountInput.shown('${amount.truncate()}');
    final digits = amount.toStringAsFixed(AmountInput.maxCents);
    return AmountInput.shown(
      digits.replaceFirst(RegExp(r'\.0+$'), '').replaceAll('.', ','),
    );
  }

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
    prefix: widget.prefix,
    keyboardType: TextInputType.numberWithOptions(decimal: _cents),
    textInputAction: widget.textInputAction,
    inputFormatters: [CopInputFormatter(withCents: _cents)],
    autofocus: widget.autofocus,
    onSubmitted: widget.onSubmitted,
    onChanged: (t) {
      final digits = t.replaceAll('.', '');
      widget.onChanged(t.isEmpty ? null : AmountInput.value(digits));
      widget.onExact?.call(t.isEmpty ? null : AmountInput.exact(digits));
    },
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
    final field = TextField(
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
        hintMaxLines: isLargeText(context) ? 3 : 1,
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
    // La pista desaparece al escribir: sin esto el lector solo diría "net", sin
    // decir que es el buscador.
    return Semantics(label: 'Buscar: ${widget.hint}', child: field);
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

  /// "Pagaste con: Bancolombia. Cambiar", "¿Quién te debe? Falta".
  String get _spoken {
    final text = semanticValue ?? [value, ?detail].join(', ');
    final question = label.endsWith('?') ? '$label ' : '$label: ';
    final said = '$question${Cop.spokenIn(text) ?? text}';
    return placeholder ? said : '$said. Cambiar';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final message = error != null || warning != null;
    final detailStyle = AppTypography.amount.copyWith(
      color: c.inkMuted,
      fontWeight: FontWeight.w600,
    );
    // Con letra grande, al lado del ícono "−$350.000" o una palabra larga se
    // partirían: el dato va debajo, con todo el ancho.
    final below = detail != null && isLargeText(context);
    final row = Row(
      children: [
        if (leading != null) ...[leading!, const SizedBox(width: AppSpace.sm)],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: AppTypography.small.copyWith(color: c.inkMuted),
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
                  if (detail != null && !below)
                    Text(detail!, style: detailStyle),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: AppSpace.xs),
        Icon(AppIcons.pick, size: AppSize.iconSm, color: c.inkMuted),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          container: true,
          button: true,
          enabled: onTap != null,
          label: _spoken,
          child: RowInk(
            onTap: onTap,
            child: ExcludeSemantics(
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: AppSize.row),
                child: Padding(
                  padding: padding.copyWith(
                    top: AppSpace.xs,
                    bottom: AppSpace.xs,
                  ),
                  child: !below
                      ? row
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: AppSpace.xxs,
                          children: [
                            row,
                            TitleText(detail!, style: detailStyle),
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
///
/// El grupo de opciones de abajo lleva la misma pregunta en su `label`, así que
/// el lector la oye ahí, una sola vez. Con [spoken] la dice también aquí: para
/// lo que no es un grupo.
class FieldLabel extends StatelessWidget {
  const FieldLabel(
    this.text, {
    super.key,
    this.padding = AppSpace.side,
    this.spoken = false,
  });

  final String text;
  final EdgeInsets padding;
  final bool spoken;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    excluding: !spoken,
    child: Padding(
      padding: padding.copyWith(bottom: AppSpace.xxs),
      child: Text(
        text,
        style: AppTypography.label.copyWith(color: context.colors.inkMuted),
      ),
    ),
  );
}

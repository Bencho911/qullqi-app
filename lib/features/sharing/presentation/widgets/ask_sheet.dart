import 'package:flutter/material.dart';

import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/presentation/widgets/form_sheet.dart';
import 'package:inti/features/sharing/domain/sharing.dart';
import 'package:inti/features/sharing/presentation/widgets/sheet_parts.dart';

/// Pide un dato corto en una hoja. En una pantalla de monto el teclado del
/// sistema no puede compartir sitio con el de los números.
///
/// Lo escrito vale apenas se escribe ([onChanged]): cerrar la hoja de
/// cualquier forma no lo pierde. Devuelve `true` si se terminó con el botón, el
/// teclado o una sugerencia, para lo que sí necesita una confirmación. En ese
/// caso, [discard] pregunta antes de cerrar con algo escrito.
Future<bool> askInSheet(
  BuildContext context, {
  required String title,
  required String label,
  required String value,
  required ValueChanged<String> onChanged,
  required String done,
  String? hint,
  List<String> suggestions = const [],
  TextCapitalization capitalization = TextCapitalization.sentences,
  String? Function(String value)? validate,
  String? Function(String value)? help,
  ({String title, String message, String confirm})? discard,
}) async {
  final action = SheetAction(done);
  final confirmed = await showFormSheet<bool>(
    context,
    title: title,
    action: action,
    guarded: discard != null,
    builder: (_) => _AskForm(
      action: action,
      label: label,
      value: value,
      onChanged: onChanged,
      hint: hint,
      suggestions: suggestions,
      capitalization: capitalization,
      validate: validate,
      help: help,
      discard: discard,
    ),
  );
  return confirmed ?? false;
}

class _AskForm extends StatefulWidget {
  const _AskForm({
    required this.action,
    required this.label,
    required this.value,
    required this.onChanged,
    required this.hint,
    required this.suggestions,
    required this.capitalization,
    required this.validate,
    required this.help,
    required this.discard,
  });

  final SheetAction action;
  final String label;
  final String value;
  final ValueChanged<String> onChanged;
  final String? hint;
  final List<String> suggestions;
  final TextCapitalization capitalization;

  /// Por qué lo escrito no sirve.
  final String? Function(String value)? validate;

  /// Qué va a pasar con lo escrito, si conviene saberlo antes de seguir.
  final String? Function(String value)? help;
  final ({String title, String message, String confirm})? discard;

  @override
  State<_AskForm> createState() => _AskFormState();
}

class _AskFormState extends State<_AskForm> {
  late final _text = TextEditingController(text: widget.value);
  String? _error;

  @override
  void initState() {
    super.initState();
    widget.action.onPressed = _finish;
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _changed(String value) {
    setState(() => _error = null);
    widget.onChanged(value.trim());
  }

  void _finish() {
    final error = widget.validate?.call(_text.text.trim());
    if (error == null) {
      closeWith(context, true);
    } else {
      setState(() => _error = error);
      revealErrors(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final typed = _text.text.trim();
    // Al reabrirla con algo ya elegido se ven todas, no solo la elegida.
    final all = sameName(typed, widget.value);
    final suggestions = widget.suggestions
        .where((s) => all || nameKey(s).contains(nameKey(typed)))
        .take(8)
        .toList();
    final form = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppField(
          label: widget.label,
          hint: widget.hint,
          controller: _text,
          autofocus: true,
          maxLength: 40,
          textCapitalization: widget.capitalization,
          textInputAction: TextInputAction.done,
          help: widget.help?.call(typed),
          error: _error,
          onChanged: _changed,
          onSubmitted: (_) => _finish(),
        ),
        if (suggestions.isNotEmpty)
          Padding(
            padding: AppSpace.side.copyWith(top: AppSpace.xs),
            child: Wrap(
              spacing: AppSpace.xs,
              runSpacing: isLargeText(context) ? AppSpace.xs : 0,
              children: [
                for (final s in suggestions)
                  AppChip(
                    label: s,
                    selected: sameName(s, typed),
                    onTap: () {
                      Haptics.select();
                      widget.onChanged(s);
                      closeWith(context, true);
                    },
                  ),
              ],
            ),
          ),
      ],
    );
    final discard = widget.discard;
    if (discard == null) return form;
    return DiscardGuard(
      dirty: typed.isNotEmpty,
      title: discard.title,
      message: discard.message,
      confirmLabel: discard.confirm,
      child: form,
    );
  }
}

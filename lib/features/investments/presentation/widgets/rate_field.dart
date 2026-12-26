import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';

/// Lo que paga un CDT al año. Se escribe como lo dice el banco: "9,8".
class RateField extends StatelessWidget {
  const RateField({
    required this.controller,
    required this.onChanged,
    super.key,
    this.focusNode,
    this.error,
  });

  final TextEditingController controller;
  final VoidCallback onChanged;
  final FocusNode? focusNode;
  final String? error;

  @override
  Widget build(BuildContext context) => AppField(
    label: '¿Qué porcentaje te paga al año? (opcional)',
    controller: controller,
    focusNode: focusNode,
    hint: '9,8',
    suffix: const _PercentSign(),
    error: error,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    textInputAction: TextInputAction.done,
    inputFormatters: [
      FilteringTextInputFormatter.allow(RegExp('[0-9.,]')),
      LengthLimitingTextInputFormatter(5),
    ],
    onChanged: (_) => onChanged(),
  );
}

/// La tasa escrita como fracción (9,8 -> 0.098); `null` si no hay o no se
/// entiende.
double? rateFrom(String text) {
  final v = double.tryParse(text.trim().replaceAll(',', '.'));
  return v == null || v <= 0 || v > 100 ? null : v / 100;
}

/// Cómo se escribe una tasa: 0.098 -> "9,8".
String rateText(double? rate) {
  if (rate == null) return '';
  final text = (rate * 100).toStringAsFixed(2).replaceAll('.', ',');
  return text.replaceFirst(RegExp(r',?0+$'), '');
}

/// Qué tiene de malo lo escrito, si algo. Vacío está bien: es opcional.
String? rateError(String text) =>
    text.trim().isNotEmpty && rateFrom(text) == null
    ? 'Escribe un porcentaje entre 0 y 100, como 9,8.'
    : null;

/// La pregunta ya dice "porcentaje": el signo es solo para la vista.
class _PercentSign extends StatelessWidget {
  const _PercentSign();

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Center(
      widthFactor: 1,
      heightFactor: 1,
      child: Text(
        '%',
        style: AppTypography.heading.copyWith(color: context.colors.inkMuted),
      ),
    ),
  );
}

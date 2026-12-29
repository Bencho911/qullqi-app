import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/business/presentation/widgets/client_field.dart'
    show conceptLength, isName;
import 'package:inti/features/sales/domain/sales.dart';

/// Un producto o servicio mientras se escribe.
class LineDraft {
  final name = TextEditingController();
  final nameFocus = FocusNode();
  final valueFocus = FocusNode();
  int quantity = 1;

  /// Valor de cada uno, antes de IVA.
  int price = 0;

  int get amount => price * quantity;

  bool get isBlank => name.text.trim().isEmpty && price == 0 && quantity == 1;
  bool get isComplete => isName(name.text) && price > 0;

  QuoteLine toLine() => QuoteLine(
    description: name.text.trim(),
    amount: amount,
    quantity: quantity,
  );

  void dispose() {
    name.dispose();
    nameFocus.dispose();
    valueFocus.dispose();
  }
}

/// Un producto o servicio de la cotización: qué es, cuántos y cuánto vale.
class QuoteLineFields extends StatelessWidget {
  const QuoteLineFields({
    required this.line,
    required this.position,
    required this.showErrors,
    required this.onChanged,
    super.key,
    this.onRemove,
    this.autofocus = false,
  });

  final LineDraft line;

  /// 1, 2, 3…
  final int position;
  final bool showErrors;
  final VoidCallback onChanged;

  /// `null` si es el único: siempre queda al menos uno.
  final VoidCallback? onRemove;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final l = line;
    final title = onRemove == null
        ? 'Producto o servicio'
        : 'Producto o servicio $position';
    final quantity = _Quantity(
      value: l.quantity,
      onChanged: (q) {
        l.quantity = q;
        onChanged();
      },
    );
    final price = MoneyField(
      label: l.quantity == 1 ? 'Valor' : 'Valor de cada uno',
      // Con la letra grande cambia de lugar y se arma otra vez.
      initial: l.price,
      focusNode: l.valueFocus,
      textInputAction: TextInputAction.done,
      padding: EdgeInsets.zero,
      error: showErrors && l.price <= 0 ? 'Escribe cuánto vale.' : null,
      onChanged: (v) {
        l.price = v ?? 0;
        onChanged();
      },
    );
    return Padding(
      padding: AppSpace.side,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: AppField(
                  label: title,
                  hint: 'Ej. Diseño de marca',
                  controller: l.name,
                  focusNode: l.nameFocus,
                  autofocus: autofocus,
                  maxLength: conceptLength,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.next,
                  padding: EdgeInsets.zero,
                  error: showErrors && !isName(l.name.text)
                      ? 'Escribe qué es.'
                      : null,
                  onChanged: (_) => onChanged(),
                  // La cantidad casi siempre es una: se pasa directo al valor.
                  onSubmitted: (_) => l.valueFocus.requestFocus(),
                ),
              ),
              if (onRemove != null)
                Padding(
                  // Al lado de lo escrito, no de la etiqueta.
                  padding: EdgeInsets.only(
                    top: MediaQuery.textScalerOf(context).scale(AppSpace.md),
                  ),
                  child: CircleButton(
                    icon: AppIcons.close,
                    iconSize: AppSize.iconSm,
                    foreground: c.inkMuted,
                    tooltip: 'Quitar producto o servicio $position',
                    onTap: onRemove,
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpace.md),
          if (isLargeText(context)) ...[
            quantity,
            const SizedBox(height: AppSpace.md),
            price,
          ] else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                quantity,
                const SizedBox(width: AppSpace.lg),
                Expanded(child: price),
              ],
            ),
          if (l.quantity > 1 && l.price > 0)
            FieldMessage(
              help:
                  '${l.quantity} por ${Cop.format(l.price)} son '
                  '${Cop.format(l.amount)}.',
            ),
        ],
      ),
    );
  }
}

/// Cuántos: se suma y se resta con un toque, o se escribe si son muchos.
class _Quantity extends StatefulWidget {
  const _Quantity({required this.value, required this.onChanged});

  final int value;
  final ValueChanged<int> onChanged;

  @override
  State<_Quantity> createState() => _QuantityState();
}

class _QuantityState extends State<_Quantity> {
  static const int _max = 9999;

  late final _c = TextEditingController(text: '${widget.value}');
  late final _focus = FocusNode()..addListener(_settle);

  @override
  void dispose() {
    _focus.dispose();
    _c.dispose();
    super.dispose();
  }

  /// Vacío o en cero vale uno: al salir del campo se ve lo que cuenta.
  void _settle() {
    if (!_focus.hasFocus) _c.text = '${widget.value}';
  }

  void _step(int by) {
    Haptics.select();
    final next = widget.value + by;
    _c.text = '$next';
    widget.onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const FieldLabel('Cantidad', padding: EdgeInsets.zero),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleButton(
              icon: AppIcons.remove,
              iconSize: AppSize.iconSm,
              color: c.soft,
              tooltip: 'Uno menos',
              onTap: widget.value > 1 ? () => _step(-1) : null,
            ),
            SizedBox(
              width: MediaQuery.textScalerOf(context).scale(AppSpace.xxl),
              child: Semantics(
                label: 'Cantidad',
                child: TextField(
                  controller: _c,
                  focusNode: _focus,
                  textAlign: TextAlign.center,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter('$_max'.length),
                  ],
                  style: AppTypography.heading.copyWith(
                    color: c.ink,
                    fontWeight: FontWeight.w600,
                  ),
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                  ),
                  // Se escribe encima de lo que había, sin borrar primero.
                  onTap: () => _c.selection = TextSelection(
                    baseOffset: 0,
                    extentOffset: _c.text.length,
                  ),
                  onChanged: (t) =>
                      widget.onChanged((int.tryParse(t) ?? 1).clamp(1, _max)),
                ),
              ),
            ),
            CircleButton(
              icon: AppIcons.add,
              iconSize: AppSize.iconSm,
              color: c.soft,
              tooltip: 'Uno más',
              onTap: widget.value < _max ? () => _step(1) : null,
            ),
          ],
        ),
      ],
    );
  }
}

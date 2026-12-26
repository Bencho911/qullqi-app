import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';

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
  /// Con el teclado abierto en un teléfono pequeño, el mensaje queda debajo del
  /// borde: la lista lo sigue mientras se despliega. Primero el mensaje y luego
  /// el código, que es donde se escribe.
  bool _follow(SizeChangedLayoutNotification _) {
    if (widget.error == null) return true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      for (final edge in const [
        ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      ]) {
        Scrollable.ensureVisible(context, alignmentPolicy: edge);
      }
    });
    return true;
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<SizeChangedLayoutNotification>(
        onNotification: _follow,
        child: SizeChangedLayoutNotifier(child: _block(context)),
      );

  Widget _block(BuildContext context) {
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
                    // Como los demás campos: deja ver su pregunta arriba y el
                    // mensaje abajo.
                    scrollPadding: EdgeInsets.only(
                      top:
                          MediaQuery.textScalerOf(context).scale(20) +
                          AppSpace.md,
                      bottom: AppSpace.xxl * 2,
                    ),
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

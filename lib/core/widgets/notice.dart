import 'package:flutter/material.dart';

import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/app_button.dart';

enum MessageTone { info, success, warning, danger }

/// Aviso dentro de una pantalla: qué pasa, por qué importa y qué hacer.
/// Banda de esquinas rectas: se lee; lo que se toca es su botón.
class InlineNotice extends StatelessWidget {
  const InlineNotice({
    required this.title,
    super.key,
    this.message,
    this.tone = MessageTone.info,
    this.icon,
    this.actionLabel,
    this.busyLabel,
    this.onAction,
    this.secondaryLabel,
    this.onSecondary,
    this.margin = AppSpace.side,
    this.live = false,
  });

  final String title;
  final String? message;
  final MessageTone tone;

  /// Por defecto, el del tono.
  final IconData? icon;
  final String? actionLabel;

  /// Mientras la acción está en curso ("Cargando…"): la reemplaza y no se
  /// puede tocar.
  final String? busyLabel;
  final VoidCallback? onAction;

  /// La otra salida ("Fueron dos compras"), debajo de la principal.
  final String? secondaryLabel;
  final VoidCallback? onSecondary;
  final EdgeInsets margin;

  /// Aparece por algo que hizo la persona: el lector de pantalla lo dice solo.
  /// Envolverlo en una región viva no sirve, porque su texto va en otro nodo.
  final bool live;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final (bg, fg, defaultIcon) = switch (tone) {
      MessageTone.info => (c.soft, c.ink, AppIcons.info),
      MessageTone.success => (c.incomeSoft, c.income, AppIcons.success),
      MessageTone.warning => (c.warningSoft, c.warning, AppIcons.warning),
      MessageTone.danger => (c.dangerSoft, c.dangerInk, AppIcons.error),
    };
    final mark = ExcludeSemantics(child: Icon(icon ?? defaultIcon, color: fg));
    Widget button(String label, VoidCallback? onPressed) => Transform.translate(
      // Alinea el texto del botón con el mensaje.
      offset: const Offset(-AppSpace.sm, 0),
      child: AppButton.text(label: label, onPressed: onPressed, color: fg),
    );
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          semanticsLabel: Cop.spokenIn(title),
          style: AppTypography.strong.copyWith(color: fg),
        ),
        if (message != null)
          Text(
            message!,
            semanticsLabel: Cop.spokenIn(message!),
            style: AppTypography.small.copyWith(color: c.ink),
          ),
        if (actionLabel != null)
          Semantics(
            liveRegion: busyLabel != null,
            child: button(
              busyLabel ?? actionLabel!,
              busyLabel == null ? onAction : null,
            ),
          ),
        if (secondaryLabel != null) button(secondaryLabel!, onSecondary),
      ],
    );
    return Padding(
      padding: margin,
      child: Semantics(
        container: true,
        liveRegion: live,
        child: ColoredBox(
          color: bg,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              AppSpace.md,
              AppSpace.md,
              AppSpace.md,
              actionLabel == null ? AppSpace.md : AppSpace.xxs,
            ),
            // Con letra grande el ícono va arriba: a un lado le quitaría a las
            // palabras el ancho que necesitan.
            child: isLargeText(context)
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: mark,
                      ),
                      const SizedBox(height: AppSpace.xs),
                      words,
                    ],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      mark,
                      const SizedBox(width: AppSpace.sm),
                      Expanded(child: words),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

/// Nota de confianza al pie ("Nunca guardamos tus claves…").
class TrustNote extends StatelessWidget {
  const TrustNote(
    this.text, {
    super.key,
    this.icon = AppIcons.lock,
    this.padding = AppSpace.side,
  });

  final String text;
  final IconData icon;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(icon, size: AppSize.iconSm, color: c.inkMuted),
            ),
          ),
          const SizedBox(width: AppSpace.xs),
          Expanded(
            child: Text(
              text,
              semanticsLabel: Cop.spokenIn(text),
              style: AppTypography.small.copyWith(color: c.inkMuted),
            ),
          ),
        ],
      ),
    );
  }
}

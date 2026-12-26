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
    this.margin = AppSpace.side,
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
  final EdgeInsets margin;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final (bg, fg, defaultIcon) = switch (tone) {
      MessageTone.info => (c.soft, c.ink, AppIcons.info),
      MessageTone.success => (c.incomeSoft, c.income, AppIcons.success),
      MessageTone.warning => (c.warningSoft, c.warning, AppIcons.warning),
      MessageTone.danger => (c.dangerSoft, c.dangerInk, AppIcons.error),
    };
    return Padding(
      padding: margin,
      child: Semantics(
        container: true,
        child: ColoredBox(
          color: bg,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              AppSpace.md,
              AppSpace.md,
              AppSpace.md,
              actionLabel == null ? AppSpace.md : AppSpace.xxs,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ExcludeSemantics(child: Icon(icon ?? defaultIcon, color: fg)),
                const SizedBox(width: AppSpace.sm),
                Expanded(
                  child: Column(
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
                        Transform.translate(
                          // Alinea el texto del botón con el mensaje.
                          offset: const Offset(-AppSpace.sm, 0),
                          child: Semantics(
                            liveRegion: busyLabel != null,
                            child: AppButton.text(
                              label: busyLabel ?? actionLabel!,
                              onPressed: busyLabel == null ? onAction : null,
                              color: fg,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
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
              style: AppTypography.small.copyWith(color: c.inkMuted),
            ),
          ),
        ],
      ),
    );
  }
}

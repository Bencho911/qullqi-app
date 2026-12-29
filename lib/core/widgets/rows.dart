import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_colors.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/page.dart';
import 'package:inti/core/widgets/pressable.dart';
import 'package:inti/core/widgets/title_value.dart';

/// Ícono en un círculo, al inicio de una fila.
class LeadingIcon extends StatelessWidget {
  const LeadingIcon(
    this.icon, {
    super.key,
    this.tint,
    this.size = AppSize.leading,
  });

  final IconData icon;

  /// Color de categoría o de estado; por defecto, neutro.
  final Tint? tint;
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = tint ?? Tint(context.colors.ink, context.colors.soft);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: t.fill, shape: BoxShape.circle),
        alignment: Alignment.center,
        child: Icon(icon, size: size * 0.48, color: t.ink),
      ),
    );
  }
}

/// Iniciales de una persona o de una entidad, en un círculo.
class LeadingText extends StatelessWidget {
  const LeadingText(
    this.text, {
    super.key,
    this.tint,
    this.size = AppSize.leading,
  });

  final String text;
  final Tint? tint;
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = tint ?? Tint(context.colors.ink, context.colors.soft);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: t.fill, shape: BoxShape.circle),
        alignment: Alignment.center,
        child: Text(
          text,
          maxLines: 1,
          // Es un dibujo, no un texto: el nombre completo va al lado.
          textScaler: TextScaler.noScaling,
          style: AppTypography.label.copyWith(
            color: t.ink,
            fontSize: size * 0.33,
            height: 1,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

/// Fila estándar de Inti: qué es, a la izquierda; cuánto o a dónde, a la
/// derecha. Va de borde a borde: el margen lateral lo pone la fila, así el
/// toque se ve en todo el ancho.
///
/// Con texto grande, [value] baja bajo el título y nada se parte.
class RowTile extends StatelessWidget {
  const RowTile({
    required this.title,
    super.key,
    this.leading,
    this.subtitle,
    this.subtitleColor,
    this.tags = const [],
    this.value,
    this.trailing,
    this.onTap,
    this.showChevron,
    this.actions = false,
    this.semanticLabel,
    this.titleMaxLines = 2,
    this.enabled = true,
    this.selected,
    this.padding = AppSpace.side,
  });

  final Widget? leading;
  final String title;
  final String? subtitle;

  /// Solo para decir un estado ("Venció hace 3 días").
  final Color? subtitleColor;

  /// Etiquetas de estado bajo el detalle.
  final List<Widget> tags;

  /// Monto o dato a la derecha.
  final Widget? value;

  /// Control al final: interruptor, botón, marca de elegido.
  final Widget? trailing;
  final VoidCallback? onTap;

  /// Por defecto, solo cuando la fila lleva a otra pantalla y no muestra un
  /// monto.
  final bool? showChevron;

  /// Tocarla abre una hoja de opciones en vez de otra pantalla: se marca con
  /// "⋯" para que se sepa antes de tocar.
  final bool actions;

  /// Frase completa para el lector de pantalla. Sin ella, lee título,
  /// detalle y valor en ese orden.
  final String? semanticLabel;
  final int titleMaxLines;

  /// `false` la atenúa y le quita la acción ("Muy pronto").
  final bool enabled;

  /// Para listas donde se elige una fila.
  final bool? selected;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final large = isLargeText(context);
    final tap = enabled ? onTap : null;
    final chevron = !actions && (showChevron ?? (tap != null && value == null));
    final titleStyle = AppTypography.strong.copyWith(
      color: enabled ? c.ink : c.inkMuted,
    );
    final subtitleStyle = AppTypography.small.copyWith(
      color: subtitleColor ?? c.inkMuted,
      fontWeight: subtitleColor == null ? null : FontWeight.w600,
    );

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (large)
          TitleText(title, style: titleStyle)
        else
          Text(
            title,
            semanticsLabel: Cop.spokenIn(title),
            maxLines: titleMaxLines,
            overflow: TextOverflow.ellipsis,
            style: titleStyle,
          ),
        if (subtitle != null)
          Text(
            subtitle!,
            semanticsLabel: Cop.spokenIn(subtitle!),
            style: subtitleStyle,
          ),
        if (tags.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: AppSpace.xxs),
            child: Wrap(
              spacing: AppSpace.xxs + 2,
              runSpacing: AppSpace.xxs,
              children: tags,
            ),
          ),
        if (large && value != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpace.xxs),
            // Una cifra nunca se parte: si no cabe, se ajusta entera.
            child: FittedBox(fit: BoxFit.scaleDown, child: value),
          ),
      ],
    );

    final content = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: AppSize.row),
      child: Padding(
        padding: padding.copyWith(
          top: AppSpace.sm - 2,
          bottom: AppSpace.sm - 2,
        ),
        child: Row(
          crossAxisAlignment: large
              ? CrossAxisAlignment.start
              : CrossAxisAlignment.center,
          children: [
            if (leading != null) ...[
              leading!,
              const SizedBox(width: AppSpace.sm),
            ],
            Expanded(
              child: large || value == null
                  ? body
                  // Un monto largo en un teléfono angosto baja de línea antes
                  // de partir el nombre.
                  : TitleValue(
                      body: body,
                      value: value!,
                      // El detalle también trae montos y fechas que no se
                      // parten.
                      longestWord: math.max(
                        longestWord(context, title, titleStyle),
                        subtitle == null
                            ? 0
                            : longestWord(context, subtitle!, subtitleStyle),
                      ),
                    ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: AppSpace.sm),
              trailing!,
            ],
            if (actions) ...[
              const SizedBox(width: AppSpace.xs),
              ExcludeSemantics(child: Icon(AppIcons.more, color: c.inkMuted)),
            ],
            if (chevron) ...[
              const SizedBox(width: AppSpace.xs),
              ExcludeSemantics(
                child: Icon(
                  AppIcons.next,
                  size: AppSize.iconSm,
                  color: c.inkMuted,
                ),
              ),
            ],
          ],
        ),
      ),
    );

    // Nombre, rol y acción van en un solo nodo: si quedan separados, el control
    // por botones y por voz no puede tocar la fila.
    final node = Semantics(
      container: true,
      button: tap == null ? null : true,
      enabled: onTap == null ? null : enabled,
      selected: selected,
      inMutuallyExclusiveGroup: selected == null ? null : true,
      label: semanticLabel,
      hint: actions && tap != null ? 'Abre las opciones' : null,
      child: RowInk(
        onTap: tap,
        child: semanticLabel == null
            ? content
            : ExcludeSemantics(child: content),
      ),
    );
    return semanticLabel == null ? MergeSemantics(child: node) : node;
  }
}

/// Separador entre filas: arranca donde empieza el texto.
class RowDivider extends StatelessWidget {
  const RowDivider({super.key, this.withLeading = true});

  final bool withLeading;

  @override
  Widget build(BuildContext context) => Divider(
    indent: withLeading
        ? AppSpace.gutter + AppSize.leading + AppSpace.sm
        : AppSpace.gutter,
    endIndent: AppSpace.gutter,
  );
}

/// Filas una debajo de otra con su separador.
class RowGroup extends StatelessWidget {
  const RowGroup({required this.children, super.key, this.withLeading = true});

  final List<Widget> children;

  /// `false` cuando las filas no llevan ícono al inicio.
  final bool withLeading;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (i, child) in children.indexed) ...[
        if (i > 0) RowDivider(withLeading: withLeading),
        child,
      ],
    ],
  );
}

/// Interruptor con su explicación. Toda la fila lo cambia.
class SwitchTile extends StatelessWidget {
  const SwitchTile({
    required this.title,
    required this.value,
    required this.onChanged,
    super.key,
    this.subtitle,
    this.leading,
    this.padding = AppSpace.side,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final bool value;

  /// `null` lo deja deshabilitado (el porqué va en [subtitle]).
  final ValueChanged<bool>? onChanged;
  final EdgeInsets padding;

  void _toggle() {
    Haptics.select();
    onChanged!(!value);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final night = Theme.of(context).brightness == Brightness.dark;
    return MergeSemantics(
      child: RowInk(
        onTap: onChanged == null ? null : _toggle,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppSize.row),
          child: Padding(
            padding: padding.copyWith(top: AppSpace.sm, bottom: AppSpace.sm),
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
                      TitleText(
                        title,
                        style: AppTypography.strong.copyWith(
                          color: onChanged == null ? c.inkMuted : c.ink,
                        ),
                      ),
                      if (subtitle != null)
                        TitleText(
                          subtitle!,
                          style: AppTypography.small.copyWith(
                            color: c.inkMuted,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpace.md),
                ExcludeFocus(
                  child: Switch.adaptive(
                    value: value,
                    // El mismo color de acción en las dos plataformas.
                    activeTrackColor: c.action,
                    activeThumbColor: c.onAction,
                    // De noche el riel encendido es claro: apagado va oscuro,
                    // con la perilla clara, y no parece encendido.
                    inactiveThumbColor: !context.isApple
                        ? null
                        : night
                        ? c.inkMuted
                        : c.page,
                    inactiveTrackColor: !context.isApple
                        ? null
                        : night
                        ? c.softPressed
                        : c.lineStrong,
                    onChanged: onChanged == null ? null : (_) => _toggle(),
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

/// Casilla de aceptación (términos, autorizaciones).
class CheckTile extends StatelessWidget {
  const CheckTile({
    required this.label,
    required this.value,
    required this.onChanged,
    super.key,
    this.error,
    this.padding = AppSpace.side,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  /// Por qué hace falta marcarla, si se intentó seguir sin hacerlo.
  final String? error;
  final EdgeInsets padding;

  /// Aire que la casilla trae a cada lado (mide 22 y ocupa 48).
  static const double _boxInset = (AppSize.touch - AppSize.icon) / 2;

  void _toggle() {
    Haptics.select();
    onChanged(!value);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return MergeSemantics(
      child: RowInk(
        onTap: _toggle,
        child: Padding(
          // El cuadro queda en el margen, como los campos de arriba.
          padding: padding.copyWith(
            left: math.max(0, padding.left - _boxInset),
            top: AppSpace.xxs,
            bottom: AppSpace.xxs,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CheckMark(value: value, error: error != null),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpace.sm),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        semanticsLabel: Cop.spokenIn(label),
                        style: AppTypography.small.copyWith(color: c.ink),
                      ),
                      if (error != null)
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            error!,
                            style: AppTypography.label.copyWith(
                              color: c.danger,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// La marca de una casilla: cuadrada en Android, redonda en iPhone, como las de
/// cada sistema. La fila que la lleva es la que se toca.
class CheckMark extends StatelessWidget {
  const CheckMark({required this.value, super.key, this.error = false});

  final bool value;

  /// Hace falta marcarla para seguir.
  final bool error;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final side = value
        ? BorderSide.none
        : BorderSide(color: error ? c.danger : c.lineStrong, width: 1.5);
    return Semantics(
      checked: value,
      child: SizedBox.square(
        dimension: AppSize.touch,
        child: Center(
          child: AnimatedContainer(
            duration: AppMotion.of(context, AppMotion.fast),
            width: AppSize.icon,
            height: AppSize.icon,
            decoration: ShapeDecoration(
              color: value ? c.action : c.action.withValues(alpha: 0),
              shape: context.isApple
                  ? CircleBorder(side: side)
                  : RoundedRectangleBorder(
                      side: side,
                      borderRadius: const BorderRadius.all(Radius.circular(6)),
                    ),
            ),
            child: value
                ? Icon(AppIcons.check, size: 16, color: c.onAction)
                : null,
          ),
        ),
      ),
    );
  }
}

/// Dato de un resumen: etiqueta y valor en la misma línea si caben; si no, el
/// valor baja completo. Una cifra nunca se parte.
class FactRow extends StatelessWidget {
  const FactRow(
    this.label,
    this.value, {
    super.key,
    this.emphasis = false,
    this.valueColor,
    this.padding = AppSpace.side,
  }) : spokenValue = null;

  /// Dato en pesos: el lector de pantalla dice "menos 85.400 pesos".
  FactRow.money(
    this.label,
    int pesos, {
    super.key,
    bool signed = false,
    this.emphasis = false,
    this.valueColor,
    this.padding = AppSpace.side,
  }) : value = Cop.format(pesos, signed: signed),
       spokenValue = Cop.spoken(pesos);

  final String label;
  final String value;
  final String? spokenValue;

  /// El total de la cuenta.
  final bool emphasis;
  final Color? valueColor;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final data = Text(
      value,
      semanticsLabel: spokenValue ?? Cop.spokenIn(value),
      style: AppTypography.amount.copyWith(
        color: valueColor ?? c.ink,
        fontWeight: emphasis ? FontWeight.w700 : FontWeight.w600,
        fontSize: emphasis ? 18 : null,
      ),
    );
    return MergeSemantics(
      child: Padding(
        padding: padding.copyWith(
          top: AppSpace.sm - 1,
          bottom: AppSpace.sm - 1,
        ),
        child: SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpace.md,
            children: [
              Text(
                label,
                style: emphasis
                    ? AppTypography.strong.copyWith(color: c.ink)
                    : AppTypography.body.copyWith(color: c.inkMuted),
              ),
              // Un monto más ancho que la pantalla se ajusta entero; un texto
              // baja de línea.
              if (spokenValue == null)
                data
              else
                FittedBox(fit: BoxFit.scaleDown, child: data),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lista de datos con separadores. La última puede ser el total.
class FactList extends StatelessWidget {
  const FactList({required this.children, super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) =>
      RowGroup(withLeading: false, children: children);
}

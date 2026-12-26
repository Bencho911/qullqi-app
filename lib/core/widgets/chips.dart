import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/tap_target.dart';

/// Una opción de un grupo de chips o de un selector.
@immutable
class Choice<T> {
  const Choice(this.value, this.label, {this.icon});

  final T value;
  final String label;
  final IconData? icon;
}

/// Cápsula que se toca. Elegida: rellena con el color de acción.
class AppChip extends StatelessWidget {
  const AppChip({
    required this.label,
    required this.onTap,
    super.key,
    this.icon,
    this.trailingIcon,
    this.selected = false,
    this.exclusive = false,
    this.semanticLabel,
    this.onSky = false,
  });

  final String label;
  final VoidCallback? onTap;
  final IconData? icon;

  /// Para chips que abren algo ("Octubre ⌄").
  final IconData? trailingIcon;
  final bool selected;
  final bool exclusive;
  final String? semanticLabel;

  /// Sobre el cielo el relleno cambia para no perderse.
  final bool onSky;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final fg = selected ? c.onAction : c.ink;
    return TapTarget(
      onTap: onTap,
      label: semanticLabel,
      selected: selected,
      exclusive: exclusive,
      builder: (context, {required pressed}) => AnimatedContainer(
        duration: AppMotion.of(context, AppMotion.fast),
        curve: AppMotion.enter,
        constraints: const BoxConstraints(minHeight: AppSize.chip),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.md,
          vertical: AppSpace.xs,
        ),
        decoration: BoxDecoration(
          color: selected
              ? c.action
              : pressed
              ? c.softPressed
              : onSky
              ? c.skySoft
              : c.soft,
          borderRadius: AppRadius.pill,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: AppSize.iconSm, color: fg),
              const SizedBox(width: AppSpace.xs),
            ],
            Flexible(
              child: Text(
                label,
                semanticsLabel: Cop.spokenIn(label),
                style: AppTypography.label.copyWith(color: fg),
              ),
            ),
            if (trailingIcon != null) ...[
              const SizedBox(width: AppSpace.xxs),
              Icon(trailingIcon, size: AppSize.iconSm, color: fg),
            ],
          ],
        ),
      ),
    );
  }
}

/// Aire entre filas de chips. El área táctil ya lo trae, salvo con texto
/// grande: ahí el chip la llena y las filas quedarían pegadas.
double _runSpacing(BuildContext context) =>
    isLargeText(context) ? AppSpace.xs : 0;

/// Grupo de chips donde se elige una sola opción.
///
/// Con [scroll] va en una fila que se desliza (hasta el borde de la pantalla) y
/// deja a la vista la elegida; sin él, baja de línea. [trailing] agrega algo al
/// final ("Más").
class ChoiceChips<T> extends StatelessWidget {
  const ChoiceChips({
    required this.options,
    required this.selected,
    required this.onSelected,
    super.key,
    this.label,
    this.scroll = false,
    this.padding = AppSpace.side,
    this.trailing,
    this.onSky = false,
  });

  final List<Choice<T>> options;
  final T? selected;
  final ValueChanged<T> onSelected;

  /// Nombre del grupo para el lector de pantalla.
  final String? label;
  final bool scroll;
  final EdgeInsets padding;
  final Widget? trailing;
  final bool onSky;

  @override
  Widget build(BuildContext context) {
    final chips = [
      for (final o in options)
        AppChip(
          label: o.label,
          icon: o.icon,
          selected: o.value == selected,
          exclusive: true,
          onSky: onSky,
          onTap: () {
            if (o.value == selected) return;
            Haptics.select();
            onSelected(o.value);
          },
        ),
      ?trailing,
    ];
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: label,
      child: scroll
          ? _ChipStrip(
              selected: options.indexWhere((o) => o.value == selected),
              padding: padding,
              children: chips,
            )
          : Padding(
              padding: padding,
              child: Wrap(
                spacing: AppSpace.xs,
                runSpacing: _runSpacing(context),
                children: chips,
              ),
            ),
    );
  }
}

/// Fila de chips que se desliza. La elegida queda en el centro: así se ve que
/// hay más a los dos lados, y nunca queda elegida una que no se ve.
class _ChipStrip extends StatefulWidget {
  const _ChipStrip({
    required this.selected,
    required this.padding,
    required this.children,
  });

  /// Posición de la elegida; -1 si no hay.
  final int selected;
  final EdgeInsets padding;
  final List<Widget> children;

  @override
  State<_ChipStrip> createState() => _ChipStripState();
}

class _ChipStripState extends State<_ChipStrip> {
  final ScrollController _scroll = ScrollController();
  final GlobalKey _row = GlobalKey();

  @override
  void initState() {
    super.initState();
    _center(animate: false);
  }

  @override
  void didUpdateWidget(_ChipStrip old) {
    super.didUpdateWidget(old);
    if (old.selected != widget.selected) _center(animate: true);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _center({required bool animate}) {
    if (widget.selected < 0) return;
    // Hay que esperar a que la fila tenga medidas.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final row = _row.currentContext?.findRenderObject();
      if (row is! RenderFlex || widget.selected >= row.childCount) return;
      final chip = row.getChildrenAsList()[widget.selected];
      // Solo se mueve esta fila; la pantalla se queda donde está.
      final offset = RenderAbstractViewport.of(chip)
          .getOffsetToReveal(chip, 0.5)
          .offset
          .clamp(0.0, _scroll.position.maxScrollExtent);
      if (animate && !AppMotion.reduced(context)) {
        _scroll.animateTo(
          offset,
          duration: AppMotion.standard,
          curve: AppMotion.enter,
        );
      } else {
        _scroll.jumpTo(offset);
      }
    });
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    controller: _scroll,
    scrollDirection: Axis.horizontal,
    padding: widget.padding,
    child: Row(key: _row, spacing: AppSpace.xs, children: widget.children),
  );
}

/// Grupo de chips donde se pueden elegir varias opciones.
class MultiChips<T> extends StatelessWidget {
  const MultiChips({
    required this.options,
    required this.selected,
    required this.onChanged,
    super.key,
    this.label,
    this.padding = AppSpace.side,
  });

  final List<Choice<T>> options;
  final Set<T> selected;
  final ValueChanged<Set<T>> onChanged;
  final String? label;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: label,
      child: Padding(
        padding: padding,
        child: Wrap(
          spacing: AppSpace.xs,
          runSpacing: _runSpacing(context),
          children: [
            for (final o in options)
              AppChip(
                label: o.label,
                // Además del color, una marca: se pueden elegir varias.
                icon: selected.contains(o.value) ? AppIcons.check : o.icon,
                selected: selected.contains(o.value),
                onTap: () {
                  Haptics.select();
                  final next = {...selected};
                  if (!next.remove(o.value)) next.add(o.value);
                  onChanged(next);
                },
              ),
          ],
        ),
      ),
    );
  }
}

/// Selector de 2 o 3 opciones cortas que siempre están a la vista. Un
/// indicador se desliza bajo la elegida.
///
/// Los segmentos son iguales; si una etiqueta no cabe en el suyo, cada uno
/// toma lo que pide su texto. Y si ni así caben (texto grande, pantalla muy
/// angosta), las opciones se apilan en vez de encogerse.
class Segmented<T> extends StatelessWidget {
  const Segmented({
    required this.options,
    required this.selected,
    required this.onSelected,
    super.key,
    this.label,
    this.onSky = false,
    this.dense = false,
  });

  final List<Choice<T>> options;
  final T selected;
  final ValueChanged<T> onSelected;
  final String? label;
  final bool onSky;

  /// En la barra de título: se dibuja más bajo que su área táctil, para no
  /// quedar pegado al borde de la pantalla.
  final bool dense;

  static const double _inset = AppSpace.xxs;

  /// Ancho de cada segmento en una fila, o `null` si no caben.
  List<double>? _widths(BuildContext context, double width) {
    final scaler = MediaQuery.textScalerOf(context);
    final room = width - _inset * 2;
    final needed = [
      for (final o in options)
        () {
          final painter = TextPainter(
            text: TextSpan(text: o.label, style: AppTypography.label),
            textDirection: TextDirection.ltr,
            textScaler: scaler,
            maxLines: 1,
          )..layout();
          final icon = o.icon == null ? 0 : AppSize.iconSm + AppSpace.xs;
          final w = painter.width.ceilToDouble() + icon + AppSpace.md;
          painter.dispose();
          return w;
        }(),
    ];
    final equal = room / options.length;
    if (needed.every((w) => w <= equal)) {
      return List.filled(options.length, equal);
    }
    final spare = room - needed.fold<double>(0, (s, w) => s + w);
    if (spare < 0) return null;
    return [for (final w in needed) w + spare / options.length];
  }

  void _pick(T value) {
    if (value == selected) return;
    Haptics.select();
    onSelected(value);
  }

  Widget _segment(BuildContext context, Choice<T> o) {
    final c = context.colors;
    final on = o.value == selected;
    final color = on ? c.onAction : c.ink;
    return TapTarget(
      onTap: () => _pick(o.value),
      selected: on,
      exclusive: true,
      builder: (context, {required pressed}) => Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.xs,
          vertical: AppSpace.xs,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (o.icon != null) ...[
              Icon(o.icon, size: AppSize.iconSm, color: color),
              const SizedBox(width: AppSpace.xs),
            ],
            Flexible(
              child: AnimatedDefaultTextStyle(
                duration: AppMotion.of(context, AppMotion.fast),
                style: AppTypography.label.copyWith(color: color),
                child: Text(o.label, textAlign: TextAlign.center),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final track = onSky ? c.skySoft : c.soft;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: label,
      child: LayoutBuilder(
        builder: (context, box) {
          final index = options.indexWhere((o) => o.value == selected);
          final widths = _widths(context, box.maxWidth);
          final fits = widths != null;
          final n = options.length;
          // El control mide lo mismo que su área táctil: la pastilla lleva su
          // aire por dentro.
          final air = dense && fits ? AppSpace.xxs : 0.0;
          return CustomPaint(
            painter: _TrackPainter(
              color: track,
              air: air,
              radius: fits ? null : AppRadius.object,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: _inset),
              child: Stack(
                children: [
                  if (index >= 0 && fits)
                    AnimatedPositioned(
                      duration: AppMotion.of(context, AppMotion.standard),
                      curve: AppMotion.enter,
                      top: air + (dense ? 3 : _inset),
                      bottom: air + (dense ? 3 : _inset),
                      left: widths.take(index).fold<double>(0, (s, w) => s + w),
                      width: widths[index],
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: c.action,
                          borderRadius: AppRadius.pill,
                        ),
                      ),
                    ),
                  if (index >= 0 && !fits)
                    Positioned.fill(
                      child: AnimatedAlign(
                        duration: AppMotion.of(context, AppMotion.standard),
                        curve: AppMotion.enter,
                        alignment: Alignment(
                          0,
                          n == 1 ? 0 : index / (n - 1) * 2 - 1,
                        ),
                        child: FractionallySizedBox(
                          widthFactor: 1,
                          heightFactor: 1 / n,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: _inset,
                            ),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: c.action,
                                borderRadius: BorderRadius.circular(
                                  AppRadius.object - _inset,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (fits)
                    Row(
                      children: [
                        for (final (i, o) in options.indexed)
                          SizedBox(
                            width: widths[i],
                            child: _segment(context, o),
                          ),
                      ],
                    )
                  else
                    Column(
                      children: [
                        for (final o in options)
                          SizedBox(
                            width: double.infinity,
                            child: _segment(context, o),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// El fondo del [Segmented]: una cápsula o, apilado, un rectángulo redondo.
class _TrackPainter extends CustomPainter {
  const _TrackPainter({required this.color, required this.air, this.radius});

  final Color color;

  /// Lo que deja libre arriba y abajo de su área táctil.
  final double air;
  final double? radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTRB(0, air, size.width, size.height - air);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        rect,
        Radius.circular(radius ?? rect.shortestSide / 2),
      ),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_TrackPainter old) =>
      old.color != color || old.air != air || old.radius != radius;
}

enum TagTone { neutral, info, success, warning, danger, transfer, business }

/// Estado corto ("Vencida", "Negocio"). Se lee, no se toca: por eso tiene
/// esquinas rectas, al revés que los chips. Siempre lleva texto.
class Tag extends StatelessWidget {
  const Tag(this.label, {super.key, this.tone = TagTone.neutral, this.icon});

  final String label;
  final TagTone tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final (bg, fg) = switch (tone) {
      TagTone.neutral => (c.soft, c.inkMuted),
      TagTone.info => (c.soft, c.ink),
      TagTone.success => (c.incomeSoft, c.income),
      TagTone.warning => (c.warningSoft, c.warning),
      TagTone.danger => (c.dangerSoft, c.dangerInk),
      TagTone.transfer => (c.transferSoft, c.transfer),
      TagTone.business => (c.businessSoft, c.business),
    };
    return ColoredBox(
      color: bg,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 14, color: fg),
              const SizedBox(width: AppSpace.xxs),
            ],
            Flexible(
              child: Text(
                label,
                style: AppTypography.micro.copyWith(color: fg, fontSize: 13),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

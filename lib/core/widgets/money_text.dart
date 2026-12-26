import 'package:flutter/material.dart';

import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/pressable.dart';

/// Monto en pesos con cifras tabulares.
///
/// Cuando el valor cambia, cuenta desde el anterior (no desde cero al montar:
/// un número que "arranca" en cero cada vez que se abre la pantalla genera
/// desconfianza). El lector de pantalla oye el valor final completo.
class MoneyText extends StatefulWidget {
  const MoneyText(
    this.value, {
    super.key,
    this.style,
    this.color,
    this.signed = false,
    this.animate = true,
  });

  final int value;

  /// Por defecto, el de un monto en una fila.
  final TextStyle? style;
  final Color? color;

  /// Antepone "+" a los valores positivos.
  final bool signed;
  final bool animate;

  @override
  State<MoneyText> createState() => _MoneyTextState();
}

class _MoneyTextState extends State<MoneyText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: AppMotion.count,
  );
  late int _from = widget.value;

  @override
  void didUpdateWidget(MoneyText old) {
    super.didUpdateWidget(old);
    if (old.value == widget.value) return;
    _from = _shown(old.value);
    if (widget.animate && !AppMotion.reduced(context)) {
      _c.forward(from: 0);
    } else {
      _c.value = 1;
    }
  }

  int _shown(int target) {
    if (!_c.isAnimating) return target;
    final t = AppMotion.enter.transform(_c.value);
    return (_from + (target - _from) * t).round();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = (widget.style ?? AppTypography.amount).copyWith(
      color: widget.color ?? widget.style?.color ?? context.colors.ink,
      fontFeatures: AppTypography.tabular,
    );
    return Semantics(
      label: Cop.spoken(widget.value),
      excludeSemantics: true,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) => Text(
          Cop.format(_shown(widget.value), signed: widget.signed),
          maxLines: 1,
          softWrap: false,
          style: style,
        ),
      ),
    );
  }
}

/// La cifra de la pantalla: qué es, cuánto y qué significa.
///
/// El monto usa todo el ancho que tenga: si no cabe (cifras de cientos de
/// millones o texto muy grande) se ajusta, porque una cifra partida en dos
/// líneas se lee mal.
///
/// Si cambia con la pantalla abierta (otro mes, otra vista), el lector la dice
/// sin que haya que ir a buscarla.
class Figure extends StatefulWidget {
  const Figure({
    required this.label,
    required this.value,
    super.key,
    this.caption,
    this.captionColor,
    this.onInfo,
    this.infoLabel = 'Cómo lo calculamos',
    this.trailing,
    this.signed = false,
    this.short = false,
    this.animate = true,
    this.style = AppTypography.display,
    this.padding = AppSpace.side,
  });

  final String label;
  final int value;

  /// Frase corta que explica el número.
  final String? caption;
  final Color? captionColor;

  /// Abre la explicación del cálculo.
  final VoidCallback? onInfo;
  final String infoLabel;

  /// Controles que cambian de qué es la cifra (el mes anterior y el
  /// siguiente). Van en la línea del nombre, pegados al margen derecho.
  final Widget? trailing;
  final bool signed;

  /// Falta plata o se pasó de un tope: nombre y cifra en rojo, con un ícono.
  /// Sin signo menos: el nombre ya lo dice ("Te faltan $120.000").
  final bool short;
  final bool animate;
  final TextStyle style;
  final EdgeInsets padding;

  @override
  State<Figure> createState() => _FigureState();
}

class _FigureState extends State<Figure> {
  /// Cambió con la pantalla abierta.
  bool _changed = false;

  String get _spoken {
    final w = widget;
    return '${Cop.spokenIn(w.label) ?? w.label}: ${Cop.spoken(w.value)}';
  }

  void _remember() {
    final store = context.getInheritedWidgetOfExactType<FigureMemory>()?.store;
    if (store?.changes(_spoken) ?? false) _changed = true;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _remember();
  }

  @override
  void didUpdateWidget(Figure old) {
    super.didUpdateWidget(old);
    _remember();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final w = widget;
    final Figure(:label, :value, :caption, :trailing, :onInfo) = w;
    final ink = w.short ? c.danger : c.ink;
    final name = Row(
      children: [
        if (w.short) ...[
          ExcludeSemantics(
            child: Icon(AppIcons.warning, size: AppSize.iconSm, color: ink),
          ),
          const SizedBox(width: AppSpace.xs),
        ],
        Flexible(
          child: Text(
            label,
            semanticsLabel: Cop.spokenIn(label),
            style: AppTypography.strong.copyWith(color: ink),
          ),
        ),
        if (onInfo != null)
          CircleButton(
            icon: AppIcons.info,
            iconSize: AppSize.iconSm + 2,
            foreground: c.onSkyMuted,
            tooltip: w.infoLabel,
            onTap: onInfo,
          ),
      ],
    );
    return Padding(
      padding: w.padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: onInfo == null ? AppSpace.xl : AppSize.touch,
            ),
            child: trailing == null
                ? name
                : Row(
                    children: [
                      Expanded(child: name),
                      // El botón trae su aire: su ícono queda en el margen.
                      Transform.translate(
                        offset: const Offset(AppSpace.sm, 0),
                        child: trailing,
                      ),
                    ],
                  ),
          ),
          Semantics(
            liveRegion: _changed ? true : null,
            label: _changed ? _spoken : null,
            excludeSemantics: _changed,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: MoneyText(
                value,
                signed: w.signed,
                animate: w.animate,
                style: w.style,
                color: ink,
              ),
            ),
          ),
          if (caption != null)
            Padding(
              padding: const EdgeInsets.only(top: AppSpace.xxs),
              child: Text(
                caption,
                semanticsLabel: Cop.spokenIn(caption),
                style: AppTypography.body.copyWith(
                  color: w.captionColor ?? c.onSkyMuted,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Recuerda la última cifra del encabezado de una página, aunque el encabezado
/// se arme de nuevo (al cambiar de vista es otro).
class FigureStore {
  String? _last;

  /// Anota [spoken] y dice si es distinta de la anterior. La primera no cuenta:
  /// al abrir, el lector ya dice el nombre de la pantalla.
  bool changes(String spoken) {
    final before = _last;
    _last = spoken;
    return before != null && before != spoken;
  }
}

/// Le pasa a [Figure] la memoria de su página.
class FigureMemory extends InheritedWidget {
  const FigureMemory({required this.store, required super.child, super.key});

  final FigureStore store;

  @override
  bool updateShouldNotify(FigureMemory old) => false;
}

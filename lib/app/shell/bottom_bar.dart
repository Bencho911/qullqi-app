import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';

/// Destino de la barra inferior.
@immutable
class BarDestination {
  const BarDestination({
    required this.label,
    required this.icon,
    required this.selectedIcon,
  });

  final String label;
  final IconData icon;

  /// El mismo dibujo con trazo más grueso.
  final IconData selectedIcon;
}

/// Barra de pestañas con el botón de registrar. La pestaña abierta se marca
/// como todo lo elegido: con relleno.
///
/// - Android: de borde a borde, con el "+" al centro.
/// - iOS: cápsula flotante translúcida y el "+" en su propio círculo, como en
///   las apps del sistema. El contenido pasa por debajo.
class AppBottomBar extends StatelessWidget {
  const AppBottomBar({
    required this.destinations,
    required this.selectedIndex,
    required this.onSelect,
    required this.onAdd,
    super.key,
  }) : assert(destinations.length == 4, 'La barra tiene 4 pestañas');

  final List<BarDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final VoidCallback onAdd;

  void _select(int i) {
    if (i != selectedIndex) Haptics.select();
    onSelect(i);
  }

  @override
  Widget build(BuildContext context) {
    final tabs = [
      for (final (i, d) in destinations.indexed)
        _Tab(
          destination: d,
          selected: i == selectedIndex,
          position: 'pestaña ${i + 1} de ${destinations.length}',
          onTap: () => _select(i),
        ),
    ];
    final add = _AddButton(onTap: onAdd);
    return context.isApple
        ? _AppleBar(tabs: tabs, add: add)
        : _AndroidBar(tabs: tabs, add: add);
  }
}

/// La misma barra, de pie, para tabletas y teléfonos en horizontal: ahí lo que
/// falta es alto. El "+" va arriba.
class AppSideBar extends StatelessWidget {
  const AppSideBar({
    required this.destinations,
    required this.selectedIndex,
    required this.onSelect,
    required this.onAdd,
    super.key,
    this.behindKeyboard = 0,
  });

  final List<BarDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final VoidCallback onAdd;

  /// Cuánto le tapa el teclado. No se encoge con él: con el teléfono acostado
  /// sus pestañas quedarían aplastadas.
  final double behindKeyboard;

  static const double width = 92;

  /// Desde este ancho, o en una pantalla baja, la barra va al lado.
  static bool fits(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= 700 || isShortLandscape(context);

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.page,
        border: Border(right: BorderSide(color: c.line)),
      ),
      child: SafeArea(
        right: false,
        child: LayoutBuilder(
          builder: (context, box) {
            const top = AppSize.button + AppSpace.md;
            final height = box.maxHeight + behindKeyboard;
            final slot = math
                .min(76, (height - top) / destinations.length)
                .toDouble();
            return SizedBox(
              width: width,
              child: OverflowBox(
                alignment: Alignment.topCenter,
                maxHeight: height,
                child: Column(
                  children: [
                    const SizedBox(height: AppSpace.xs),
                    _AddButton(onTap: onAdd, size: AppSize.button),
                    const SizedBox(height: AppSpace.xs),
                    for (final (i, d) in destinations.indexed)
                      SizedBox(
                        width: width,
                        height: slot,
                        child: _Tab(
                          destination: d,
                          selected: i == selectedIndex,
                          position:
                              'pestaña ${i + 1} de ${destinations.length}',
                          onTap: () {
                            if (i != selectedIndex) Haptics.select();
                            onSelect(i);
                          },
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Alto de la barra sin el área segura.
const double _barHeight = 64;

class _AndroidBar extends StatelessWidget {
  const _AndroidBar({required this.tabs, required this.add});

  final List<Widget> tabs;
  final Widget add;

  static const double _addSlot = 72;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.page,
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: _barHeight,
          child: Row(
            children: [
              Expanded(child: tabs[0]),
              Expanded(child: tabs[1]),
              SizedBox(
                width: _addSlot,
                child: Center(child: add),
              ),
              Expanded(child: tabs[2]),
              Expanded(child: tabs[3]),
            ],
          ),
        ),
      ),
    );
  }
}

class _AppleBar extends StatelessWidget {
  const _AppleBar({required this.tabs, required this.add});

  final List<Widget> tabs;
  final Widget add;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final safe = MediaQuery.paddingOf(context).bottom;
    // Un iPhone con el zoom de pantalla: el margen se lo ceden los nombres.
    final margin = MediaQuery.sizeOf(context).width < 350
        ? AppSpace.xs
        : AppSpace.md;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        margin,
        AppSpace.xs,
        margin,
        // El indicador de inicio ya deja aire.
        safe > AppSpace.xs ? safe - AppSpace.xs : AppSpace.sm,
      ),
      child: Row(
        children: [
          Expanded(
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: AppRadius.pill,
                boxShadow: [
                  BoxShadow(
                    color: c.shadow,
                    blurRadius: 24,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: AppRadius.pill,
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: c.surface.withValues(alpha: 0.82),
                      borderRadius: AppRadius.pill,
                      border: Border.all(
                        color: c.surface.withValues(alpha: 0.9),
                        width: 0.5,
                      ),
                    ),
                    child: SizedBox(
                      height: _barHeight,
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpace.xxs),
                        child: Row(
                          children: [for (final t in tabs) Expanded(child: t)],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: AppSpace.xs),
          add,
        ],
      ),
    );
  }
}

/// Una pestaña. La abierta lleva el ícono sobre un relleno, y su nombre en
/// tinta plena: se ve de reojo y no depende del color.
class _Tab extends StatelessWidget {
  const _Tab({
    required this.destination,
    required this.selected,
    required this.position,
    required this.onTap,
  });

  static const Size _mark = Size(56, 30);

  final BarDestination destination;
  final bool selected;
  final String position;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final color = selected ? c.ink : c.inkMuted;
    // Las etiquetas crecen hasta donde caben; para leerlas más grandes, basta
    // con mantener presionada la pestaña.
    final scale = MediaQuery.textScalerOf(context).scale(10) / 10;
    return Tooltip(
      message: destination.label,
      excludeFromSemantics: true,
      preferBelow: false,
      child: Semantics(
        container: true,
        button: true,
        selected: selected,
        label: '${destination.label}, $position',
        child: RowInk(
          onTap: onTap,
          shape: const StadiumBorder(),
          child: ExcludeSemantics(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AnimatedContainer(
                  duration: AppMotion.of(context, AppMotion.fast),
                  curve: AppMotion.enter,
                  width: _mark.width,
                  height: _mark.height,
                  decoration: BoxDecoration(
                    color: selected ? c.action : c.action.withValues(alpha: 0),
                    borderRadius: AppRadius.pill,
                  ),
                  child: Icon(
                    selected ? destination.selectedIcon : destination.icon,
                    color: selected ? c.onAction : color,
                    size: AppSize.icon,
                  ),
                ),
                const SizedBox(height: 2),
                // En un iPhone con zoom los nombres no caben a su tamaño: se
                // ajustan en vez de montarse uno sobre otro.
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    destination.label,
                    maxLines: 1,
                    softWrap: false,
                    textScaler: TextScaler.linear(scale.clamp(1, 1.12)),
                    style: AppTypography.micro.copyWith(
                      color: color,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                      // Un poco más angosta: "Movimientos" cabe a su tamaño en
                      // vez de encogerse.
                      fontVariations: const [FontVariation('wdth', 90)],
                    ),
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

class _AddButton extends StatelessWidget {
  const _AddButton({required this.onTap, this.size});

  final VoidCallback onTap;
  final double? size;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return CircleButton(
      icon: AppIcons.add,
      iconSize: 28,
      size: size ?? (context.isApple ? _barHeight : AppSize.button),
      tooltip: 'Registrar o mover plata',
      color: c.action,
      foreground: c.onAction,
      onTap: () {
        Haptics.commit();
        onTap();
      },
    );
  }
}

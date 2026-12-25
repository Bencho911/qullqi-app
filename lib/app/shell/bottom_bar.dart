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

/// Barra de pestañas con el botón de registrar.
///
/// - Android: de borde a borde, con el "+" al centro. Un sol pequeño se asoma
///   sobre la línea y viaja a la pestaña activa: marca dónde estás.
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
        ? _AppleBar(selectedIndex: selectedIndex, tabs: tabs, add: add)
        : _AndroidBar(selectedIndex: selectedIndex, tabs: tabs, add: add);
  }
}

/// La misma barra, de pie, para tabletas y teléfonos en horizontal: ahí lo que
/// falta es alto. El "+" va arriba y el sol se asoma sobre la línea del borde.
class AppSideBar extends StatelessWidget {
  const AppSideBar({
    required this.destinations,
    required this.selectedIndex,
    required this.onSelect,
    required this.onAdd,
    super.key,
  });

  final List<BarDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final VoidCallback onAdd;

  static const double width = 92;
  static const double _sun = 7;

  /// Desde este ancho, o en una pantalla baja, la barra va al lado.
  static bool fits(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return size.width >= 700 || (size.width > size.height && size.height < 480);
  }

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
            final slot = math
                .min(76, (box.maxHeight - top) / destinations.length)
                .toDouble();
            return SizedBox(
              width: width,
              child: Stack(
                children: [
                  AnimatedPositioned(
                    duration: AppMotion.of(context, AppMotion.standard),
                    curve: AppMotion.enter,
                    right: 0,
                    top: top + slot * (selectedIndex + 0.5) - _sun,
                    width: _sun,
                    height: _sun * 2,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: c.sun,
                        borderRadius: const BorderRadius.horizontal(
                          left: Radius.circular(_sun),
                        ),
                      ),
                    ),
                  ),
                  Column(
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
                ],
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
  const _AndroidBar({
    required this.selectedIndex,
    required this.tabs,
    required this.add,
  });

  final int selectedIndex;
  final List<Widget> tabs;
  final Widget add;

  static const double _addSlot = 72;
  static const double _sun = 7;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ColoredBox(
      color: c.page,
      child: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, box) {
            final slot = (box.maxWidth - _addSlot) / 4;
            final x =
                slot * (selectedIndex + 0.5) +
                (selectedIndex > 1 ? _addSlot : 0);
            return Stack(
              children: [
                // La línea de arriba es el horizonte.
                Positioned(
                  left: 0,
                  right: 0,
                  top: _sun,
                  child: ColoredBox(
                    color: c.line,
                    child: const SizedBox(height: 1),
                  ),
                ),
                AnimatedPositioned(
                  duration: AppMotion.of(context, AppMotion.standard),
                  curve: AppMotion.enter,
                  left: x - _sun,
                  top: 0,
                  width: _sun * 2,
                  height: _sun,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: c.sun,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(_sun),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: _sun + 1),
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
              ],
            );
          },
        ),
      ),
    );
  }
}

class _AppleBar extends StatelessWidget {
  const _AppleBar({
    required this.selectedIndex,
    required this.tabs,
    required this.add,
  });

  final int selectedIndex;
  final List<Widget> tabs;
  final Widget add;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final safe = MediaQuery.paddingOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpace.md,
        AppSpace.xs,
        AppSpace.md,
        // El indicador de inicio ya deja aire.
        safe > 0 ? safe - AppSpace.xs : AppSpace.sm,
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
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: AnimatedAlign(
                                duration: AppMotion.of(
                                  context,
                                  AppMotion.standard,
                                ),
                                curve: AppMotion.enter,
                                alignment: Alignment(
                                  selectedIndex / (tabs.length - 1) * 2 - 1,
                                  0,
                                ),
                                child: FractionallySizedBox(
                                  widthFactor: 1 / tabs.length,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: c.softPressed.withValues(
                                        alpha: 0.8,
                                      ),
                                      borderRadius: AppRadius.pill,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            Row(
                              children: [
                                for (final t in tabs) Expanded(child: t),
                              ],
                            ),
                          ],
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

class _Tab extends StatelessWidget {
  const _Tab({
    required this.destination,
    required this.selected,
    required this.position,
    required this.onTap,
  });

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
        child: InkResponse(
          onTap: onTap,
          radius: 40,
          child: ExcludeSemantics(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  selected ? destination.selectedIcon : destination.icon,
                  color: color,
                  size: AppSize.icon + 1,
                ),
                const SizedBox(height: 3),
                Text(
                  destination.label,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.visible,
                  textScaler: TextScaler.linear(scale.clamp(1, 1.12)),
                  style: AppTypography.micro.copyWith(
                    color: color,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                    // Un poco más angosta: "Movimientos" cabe a su tamaño en
                    // vez de encogerse.
                    fontVariations: const [FontVariation('wdth', 90)],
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

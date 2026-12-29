import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/theme/app_colors.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/theme/theme_mode.dart';
import 'package:inti/core/widgets/widgets.dart';

const List<Choice<ThemeMode>> _modes = [
  Choice(ThemeMode.system, 'Automática'),
  Choice(ThemeMode.light, 'Día', icon: AppIcons.light),
  Choice(ThemeMode.dark, 'Noche', icon: AppIcons.dark),
];

/// Elegir entre día y noche viendo cómo queda: el mismo paisaje con cada luz.
class AppearancePicker extends ConsumerWidget {
  const AppearancePicker({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final mode = ref.watch(themeModeProvider);
    void pick(ThemeMode m) {
      if (m == mode) return;
      Haptics.select();
      unawaited(ref.read(themeModeProvider.notifier).select(m));
    }

    return Padding(
      padding: AppSpace.side.copyWith(top: AppSpace.sm, bottom: AppSpace.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Apariencia',
            style: AppTypography.strong.copyWith(color: c.ink),
          ),
          Text(
            'Automática sigue el tema de tu teléfono.',
            style: AppTypography.small.copyWith(color: c.inkMuted),
          ),
          const SizedBox(height: AppSpace.sm),
          // Con texto grande las muestras no caben una al lado de otra.
          if (isLargeText(context))
            Segmented(
              options: _modes,
              selected: mode,
              onSelected: (m) =>
                  unawaited(ref.read(themeModeProvider.notifier).select(m)),
            )
          else
            Row(
              // En 320 puntos, "Automática" necesita ese aire.
              spacing: AppSpace.xs,
              children: [
                for (final m in _modes)
                  Expanded(
                    child: _Sample(
                      choice: m,
                      selected: m.value == mode,
                      onTap: () => pick(m.value),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _Sample extends StatelessWidget {
  const _Sample({
    required this.choice,
    required this.selected,
    required this.onTap,
  });

  final Choice<ThemeMode> choice;
  final bool selected;
  final VoidCallback onTap;

  static const double _height = 68;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Pressable(
      onTap: onTap,
      semanticLabel: choice.label,
      selected: selected,
      exclusive: true,
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.objectAll),
      child: Column(
        children: [
          DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: AppRadius.objectAll,
              border: Border.all(
                color: selected ? c.action : c.line,
                width: selected ? 3 : 1,
              ),
            ),
            child: ClipRRect(
              borderRadius: AppRadius.objectAll,
              child: CustomPaint(
                size: const Size(double.infinity, _height),
                painter: _SamplePainter(choice.value),
              ),
            ),
          ),
          const SizedBox(height: AppSpace.xs),
          AnimatedContainer(
            duration: AppMotion.of(context, AppMotion.fast),
            // Un nombre corto no la vuelve un círculo.
            constraints: const BoxConstraints(minWidth: AppSpace.xxl),
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.xxs + 2,
              vertical: AppSpace.xxs,
            ),
            decoration: BoxDecoration(
              color: c.action.withValues(alpha: selected ? 1 : 0),
              borderRadius: AppRadius.pill,
            ),
            child: Align(
              widthFactor: 1,
              heightFactor: 1,
              // Con la letra un poco más grande o en negrita baja lo justo:
              // nunca se corta.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  choice.label,
                  maxLines: 1,
                  softWrap: false,
                  style: AppTypography.label.copyWith(
                    color: selected ? c.onAction : c.ink,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// El paisaje de día, de noche o mitad y mitad.
class _SamplePainter extends CustomPainter {
  const _SamplePainter(this.mode);

  final ThemeMode mode;

  void _paint(Canvas canvas, Size size, AppColors c) {
    canvas.drawRect(Offset.zero & size, Paint()..color = c.sky);
    LandscapePainter(
      LandscapeScene(
        sun: c.sun,
        sunX: 0.72,
        sunLevel: 0.46,
        sunRadius: size.height * 0.15,
        ground: c.ground,
        groundLevel: 0.24,
        terraces: [
          Terrace(reach: 0.26, top: 0.6, bottom: 0.42, color: c.terraces[1]),
          Terrace(reach: 0.46, top: 0.42, bottom: 0.24, color: c.terraces[0]),
        ],
      ),
    ).paint(canvas, size);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (mode != ThemeMode.dark) _paint(canvas, size, AppColors.light);
    if (mode == ThemeMode.light) return;
    canvas.save();
    if (mode == ThemeMode.system) {
      canvas.clipRect(
        Rect.fromLTRB(size.width / 2, 0, size.width, size.height),
      );
    }
    _paint(canvas, size, AppColors.dark);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SamplePainter old) => old.mode != mode;
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/scope/scope_provider.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';

/// Elige qué parte de tu plata ves: Todo, Personal o Negocio.
///
/// Va en la barra de cada pestaña. Si las tres opciones no caben (pantalla
/// angosta o texto grande) queda una sola cápsula que abre la lista.
class ScopeSwitcher extends StatelessWidget {
  const ScopeSwitcher({
    required this.value,
    required this.onChanged,
    super.key,
    this.compact = false,
  });

  final Scope value;
  final ValueChanged<Scope> onChanged;

  /// Siempre en una sola cápsula, aunque las tres quepan.
  final bool compact;

  /// Con 14, las tres ya no caben en un iPhone de 375 al alinear la primera con
  /// el margen de la página.
  static const EdgeInsets _pad = EdgeInsets.symmetric(horizontal: 13);

  static bool _fits(BuildContext context, double width) {
    final scaler = MediaQuery.textScalerOf(context);
    var total = 0.0;
    for (final s in Scope.values) {
      final painter = TextPainter(
        text: TextSpan(text: s.label, style: AppTypography.strong),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      total += painter.width + _pad.horizontal;
      painter.dispose();
    }
    return total <= width;
  }

  void _pick(Scope s) {
    if (s == value) return;
    Haptics.select();
    onChanged(s);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return LayoutBuilder(
      builder: (context, box) {
        if (compact || !_fits(context, box.maxWidth)) {
          return Align(
            alignment: AlignmentDirectional.centerStart,
            child: ScopeChip(value: value, onChanged: onChanged),
          );
        }
        return Semantics(
          container: true,
          explicitChildNodes: true,
          label: 'Qué parte de tu plata ves',
          child: Row(
            children: [
              for (final s in Scope.values)
                TapTarget(
                  onTap: () => _pick(s),
                  selected: s == value,
                  exclusive: true,
                  builder: (context, {required pressed}) => AnimatedContainer(
                    duration: AppMotion.of(context, AppMotion.fast),
                    curve: AppMotion.enter,
                    height: AppSize.chip,
                    padding: _pad,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: s == value
                          ? c.action
                          : pressed
                          ? c.skySoft
                          : c.skySoft.withValues(alpha: 0),
                      borderRadius: AppRadius.pill,
                    ),
                    child: Text(
                      s.label,
                      maxLines: 1,
                      style: AppTypography.strong.copyWith(
                        color: s == value ? c.onAction : c.onSkyMuted,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// La vista activa como cápsula ("Todo ⌄"): dice qué se está viendo y deja
/// cambiarlo.
class ScopeChip extends StatelessWidget {
  const ScopeChip({
    required this.value,
    required this.onChanged,
    super.key,
    this.onSky = true,
  });

  final Scope value;
  final ValueChanged<Scope> onChanged;
  final bool onSky;

  @override
  Widget build(BuildContext context) => AppChip(
    label: value.label,
    trailingIcon: AppIcons.expand,
    onSky: onSky,
    semanticLabel: 'Ves: ${value.label}. Cambiar',
    onTap: () async {
      final picked = await pickFromSheet<Scope>(
        context,
        title: '¿Qué quieres ver?',
        selected: value,
        options: const [
          PickOption(
            value: Scope.all,
            title: 'Todo',
            subtitle: 'Tu plata y la del negocio, juntas',
          ),
          PickOption(
            value: Scope.personal,
            title: 'Personal',
            subtitle: 'Solo lo tuyo',
          ),
          PickOption(
            value: Scope.business,
            title: 'Negocio',
            subtitle: 'Solo lo del negocio',
          ),
        ],
      );
      if (picked != null && picked != value) onChanged(picked);
    },
  );
}

/// [ScopeChip] conectado, para la barra de toda pantalla cuyas cifras
/// dependen de la vista: sin esto se lee una cifra parcial creyendo que es el
/// total. Sin negocio no aparece.
class ScopeAction extends ConsumerWidget {
  const ScopeAction({super.key, this.onSky = true});

  final bool onSky;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(currentUserProvider).hasBusiness) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(right: AppSpace.xs),
      child: ScopeChip(
        value: ref.watch(scopeProvider),
        onSky: onSky,
        onChanged: (s) => unawaited(ref.read(scopeProvider.notifier).select(s)),
      ),
    );
  }
}

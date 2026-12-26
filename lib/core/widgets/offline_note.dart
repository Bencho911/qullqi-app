import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/net/connection.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';

/// Pone "Sin internet" encima de lo que va fijo al pie ([child]: la barra de
/// pestañas o los botones). No tapa nada: el contenido termina antes, los
/// avisos breves salen encima y lo guardado sigue a la vista.
///
/// Va en `bottomNavigationBar`. Con internet devuelve [child] tal cual, o
/// `null` si no hay, para que la página conserve su margen de abajo.
Widget? withOfflineNote(WidgetRef ref, {Widget? child}) =>
    ref.watch(onlineProvider) ? child : _OfflineFooter(child: child);

class _OfflineFooter extends StatelessWidget {
  const _OfflineFooter({this.child});

  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final note = Semantics(
      liveRegion: true,
      container: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.gutter,
          vertical: AppSpace.xs,
        ),
        child: Row(
          children: [
            ExcludeSemantics(
              child: Icon(
                AppIcons.offline,
                size: AppSize.iconSm,
                color: c.page,
              ),
            ),
            const SizedBox(width: AppSpace.xs),
            Expanded(
              child: Text(
                'Sin internet. Ves lo último que guardamos.',
                style: AppTypography.label.copyWith(color: c.page),
              ),
            ),
          ],
        ),
      ),
    );
    // Llega hasta abajo: la barra flotante de iPhone queda sobre la franja.
    return ColoredBox(
      color: c.ink,
      child: SafeArea(
        top: false,
        bottom: child == null,
        child: Column(mainAxisSize: MainAxisSize.min, children: [note, ?child]),
      ),
    );
  }
}

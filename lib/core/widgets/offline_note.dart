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
  Widget build(BuildContext context) => ColoredBox(
    // Llega hasta abajo: la barra flotante de iPhone queda sobre la franja.
    color: context.colors.ink,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // La cámara corre solo la nota. Lo que va debajo llega a los lados de
        // la pantalla y cuida su propio margen.
        SafeArea(top: false, bottom: child == null, child: const _Note()),
        ?child,
      ],
    ),
  );
}

/// La frase completa si cabe en un renglón; si no, una más corta. Con la letra
/// grande ocupaba tres y tapaba la cifra de la pantalla.
class _Note extends StatelessWidget {
  const _Note();

  static const String _full = 'Sin internet. Ves lo último que guardamos.';
  static const String _short = 'Sin internet. Ves lo guardado.';

  static bool _fits(BuildContext context, double width) {
    final bold = MediaQuery.boldTextOf(context);
    final painter = TextPainter(
      text: TextSpan(
        text: _full,
        style: bold
            ? AppTypography.label.copyWith(fontWeight: FontWeight.bold)
            : AppTypography.label,
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout(maxWidth: width);
    final fits = !painter.didExceedMaxLines;
    painter.dispose();
    return fits;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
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
              child: LayoutBuilder(
                builder: (context, box) => Text(
                  _fits(context, box.maxWidth) ? _full : _short,
                  // Al lector no le falta espacio.
                  semanticsLabel: _full,
                  style: AppTypography.label.copyWith(color: c.page),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

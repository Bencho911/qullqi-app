import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/app_button.dart';
import 'package:inti/core/widgets/pressable.dart';
import 'package:inti/core/widgets/rows.dart';

/// Abre una hoja inferior con título.
///
/// Se cierra arrastrando, tocando fuera, con la X o con el atrás del sistema.
/// En Android nace del borde inferior; en iOS flota separada del borde y
/// sigue la curva de la pantalla.
///
/// El contenido va de borde a borde: las filas traen su propio margen y el
/// texto suelto usa `AppSpace.side`. [footer] queda fijo abajo, a la vista
/// aunque el contenido se desplace ("Ver 12 movimientos").
Future<T?> showAppSheet<T>(
  BuildContext context, {
  required String title,
  required WidgetBuilder builder,
  WidgetBuilder? footer,
}) {
  final floating = context.isApple;
  return showModalBottomSheet<T>(
    context: context,
    // Encima de todo, incluida la barra de pestañas: mientras la hoja está
    // abierta nada de atrás se puede tocar.
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: floating ? Colors.transparent : null,
    elevation: 0,
    sheetAnimationStyle: AppMotion.reduced(context)
        ? AnimationStyle.noAnimation
        : const AnimationStyle(
            duration: Duration(milliseconds: 340),
            reverseDuration: Duration(milliseconds: 220),
            curve: AppMotion.enter,
          ),
    builder: (context) => _SheetFrame(
      title: title,
      floating: floating,
      footer: footer?.call(context),
      child: builder(context),
    ),
  );
}

class _SheetFrame extends StatelessWidget {
  const _SheetFrame({
    required this.title,
    required this.floating,
    required this.child,
    this.footer,
  });

  final String title;
  final bool floating;
  final Widget child;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final safe = MediaQuery.paddingOf(context).bottom;
    // Lo último de la hoja deja libre el teclado y los gestos del sistema.
    final bottom =
        AppSpace.md + keyboard + (floating ? 0 : math.max(safe, AppSpace.xs));
    final content = Semantics(
      scopesRoute: true,
      namesRoute: true,
      label: Cop.spokenIn(title) ?? title,
      explicitChildNodes: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ExcludeSemantics(
            child: Center(
              child: Container(
                margin: const EdgeInsets.only(top: AppSpace.xs),
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: c.softPressed,
                  borderRadius: AppRadius.pill,
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.gutter,
              AppSpace.xxs,
              AppSpace.xs,
              AppSpace.xxs,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      title,
                      semanticsLabel: Cop.spokenIn(title),
                      style: AppTypography.heading.copyWith(color: c.ink),
                    ),
                  ),
                ),
                CircleButton(
                  icon: AppIcons.close,
                  tooltip: 'Cerrar',
                  onTap: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
          // Siempre desplazable: con texto grande o pantallas bajas, el
          // contenido nunca se corta.
          Flexible(
            child: SingleChildScrollView(
              padding: EdgeInsets.only(
                bottom: footer == null ? bottom : AppSpace.md,
              ),
              child: child,
            ),
          ),
          if (footer != null)
            Padding(
              padding: EdgeInsets.fromLTRB(
                AppSpace.gutter,
                AppSpace.sm,
                AppSpace.gutter,
                bottom,
              ),
              child: footer,
            ),
        ],
      ),
    );
    if (!floating) return content;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpace.xs,
        0,
        AppSpace.xs,
        // Con el teclado abierto la hoja se apoya en él.
        keyboard > 0 ? 0 : math.max(AppSpace.xs, safe - AppSpace.sm),
      ),
      child: Material(
        color: c.surface,
        shape: const RoundedSuperellipseBorder(
          borderRadius: AppRadius.floatingSheetAll,
        ),
        clipBehavior: Clip.antiAlias,
        child: content,
      ),
    );
  }
}

/// Confirma algo que no se puede deshacer. El botón nombra lo que se va a
/// perder ("Eliminar Éxito Chapinero"). Devuelve `true` si se confirma;
/// cerrar la hoja es no.
Future<bool> confirmDestructive(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  String cancelLabel = 'Mejor no',
}) async {
  final ok = await showAppSheet<bool>(
    context,
    title: title,
    builder: (context) => Padding(
      padding: AppSpace.side,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            message,
            semanticsLabel: Cop.spokenIn(message),
            style: AppTypography.body.copyWith(color: context.colors.inkMuted),
          ),
          const SizedBox(height: AppSpace.lg),
          AppButton.danger(
            label: confirmLabel,
            onPressed: () {
              Haptics.commit();
              Navigator.of(context).pop(true);
            },
          ),
          const SizedBox(height: AppSpace.xs),
          AppButton.secondary(
            label: cancelLabel,
            onPressed: () => Navigator.of(context).pop(false),
          ),
        ],
      ),
    ),
  );
  return ok ?? false;
}

/// Opción de una lista de selección.
@immutable
class PickOption<T> {
  const PickOption({
    required this.value,
    required this.title,
    this.subtitle,
    this.trailing,
    this.leading,
  });

  final T value;
  final String title;
  final String? subtitle;

  /// Dato a la derecha (el saldo de una cuenta).
  final String? trailing;
  final Widget? leading;
}

/// Hoja con una lista de opciones de selección única. Devuelve la elegida, o
/// `null` si se cerró sin elegir. [footer] agrega algo que no es una opción al
/// final ("Agregar una cuenta").
Future<T?> pickFromSheet<T>(
  BuildContext context, {
  required String title,
  required List<PickOption<T>> options,
  T? selected,
  Widget? footer,
}) {
  return showAppSheet<T>(
    context,
    title: title,
    builder: (context) {
      final c = context.colors;
      return RowGroup(
        withLeading: options.any((o) => o.leading != null),
        children: [
          for (final o in options)
            RowTile(
              leading: o.leading,
              title: o.title,
              subtitle: o.subtitle,
              value: o.trailing == null
                  ? null
                  : Text(
                      o.trailing!,
                      style: AppTypography.amount.copyWith(color: c.ink),
                    ),
              selected: o.value == selected,
              showChevron: false,
              // El espacio de la marca se reserva: las cifras alinean.
              trailing: SizedBox(
                width: AppSize.icon,
                child: o.value == selected
                    ? Icon(AppIcons.check, color: c.action)
                    : null,
              ),
              onTap: () {
                Haptics.select();
                Navigator.of(context).pop(o.value);
              },
            ),
          ?footer,
        ],
      );
    },
  );
}

/// Protege un formulario: si hay algo escrito, cerrar (o "atrás") pregunta
/// antes de descartarlo.
class DiscardGuard extends StatelessWidget {
  const DiscardGuard({
    required this.dirty,
    required this.title,
    required this.confirmLabel,
    required this.child,
    super.key,
    this.message = 'No se guarda nada de lo que escribiste.',
  });

  /// Si hay algo que se perdería (y no se está guardando).
  final bool dirty;

  /// "¿Descartar esta meta?".
  final String title;

  /// "Descartar meta".
  final String confirmLabel;
  final String message;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final nav = Navigator.of(context);
        final ok = await confirmDestructive(
          context,
          title: title,
          message: message,
          confirmLabel: confirmLabel,
          cancelLabel: 'Seguir editando',
        );
        if (ok) nav.pop();
      },
      child: child,
    );
  }
}

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/app_button.dart';
import 'package:inti/core/widgets/busy.dart';
import 'package:inti/core/widgets/failure_in_sheet.dart';
import 'package:inti/core/widgets/page.dart';
import 'package:inti/core/widgets/pressable.dart';
import 'package:inti/core/widgets/rows.dart';

/// Cuánto esperan los toques cuando algo se abre o se cierra encima de la
/// pantalla (ver [withoutDoubleTap]). Las pruebas la ponen en cero.
final sheetArrivalProvider = Provider<Duration>(
  (_) => const Duration(milliseconds: 400),
);

/// Abre una hoja inferior con título.
///
/// Se cierra arrastrando, tocando fuera, con la X o con el atrás del sistema.
/// En Android nace del borde inferior; en iOS flota separada del borde y
/// sigue la curva de la pantalla.
///
/// El contenido va de borde a borde: las filas traen su propio margen y el
/// texto suelto usa `AppSpace.side`. [footer] queda fijo abajo, a la vista
/// aunque el contenido se desplace ("Ver 12 movimientos") o se abra el teclado.
/// Con el teclado abierto en un teléfono acostado, o con la letra muy grande en
/// uno pequeño, no caben el campo y él: manda el campo, y el pie va al final
/// del contenido.
///
/// [guarded] es para una hoja donde se escribe algo que se confirma con su
/// botón: no se cierra arrastrando, que es un gesto que no pregunta. Su
/// contenido lleva un [DiscardGuard].
Future<T?> showAppSheet<T>(
  BuildContext context, {
  required String title,
  required WidgetBuilder builder,
  WidgetBuilder? footer,
  bool guarded = false,
}) {
  final floating = context.isApple;
  return withoutDoubleTap(
    context,
    () => showModalBottomSheet<T>(
      context: context,
      enableDrag: !guarded,
      // El nombre que Flutter le pone al fondo oscuro ("Lámina") no dice nada.
      barrierLabel: 'Cerrar',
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
    ),
  );
}

/// Abre algo encima de la pantalla con [open]. Apenas se abre, y apenas se
/// cierra, ningún toque llega a nada por un instante: ni a lo que se abre, ni
/// al fondo que lo cierra, ni a la pantalla que queda atrás al elegir. El
/// segundo de un doble toque era para lo mismo que el primero.
Future<T?> withoutDoubleTap<T>(
  BuildContext context,
  Future<T?> Function() open,
) async {
  final overlay = Navigator.of(context, rootNavigator: true).overlay!;
  final wait = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(sheetArrivalProvider);
  void hold() {
    if (wait == Duration.zero || !overlay.mounted) return;
    final shield = OverlayEntry(builder: (_) => const AbsorbPointer());
    overlay.insert(shield);
    Timer(
      wait,
      () => shield
        ..remove()
        ..dispose(),
    );
  }

  final answer = open();
  hold();
  final result = await answer;
  hold();
  return result;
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

  /// Si sobre el teclado caben el título, un campo con su mensaje y el pie.
  /// Crecen con la letra.
  static bool _hasRoom(BuildContext context, double keyboard) =>
      keyboard == 0 ||
      MediaQuery.sizeOf(context).height - keyboard >=
          140 + MediaQuery.textScalerOf(context).scale(160);

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final safe = MediaQuery.paddingOf(context).bottom;
    final fixed = footer != null && _hasRoom(context, keyboard);
    // Lo último de la hoja deja libres los gestos del sistema.
    final bottom =
        AppSpace.md +
        (floating || keyboard > 0 ? 0 : math.max(safe, AppSpace.xs));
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
                    child: TitleText(
                      title,
                      style: AppTypography.heading.copyWith(color: c.ink),
                    ),
                  ),
                ),
                CircleButton(
                  icon: AppIcons.close,
                  tooltip: 'Cerrar',
                  onTap: () => Navigator.of(context).maybePop(),
                ),
              ],
            ),
          ),
          const FailureInSheet(),
          // Siempre desplazable: con texto grande o pantallas bajas, el
          // contenido nunca se corta.
          Flexible(
            child: SingleChildScrollView(
              padding: EdgeInsets.only(bottom: fixed ? AppSpace.md : bottom),
              child: footer == null
                  ? child
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        child,
                        if (!fixed)
                          Padding(
                            padding: AppSpace.side.copyWith(top: AppSpace.lg),
                            child: footer,
                          ),
                      ],
                    ),
            ),
          ),
          if (fixed)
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
    // La hoja se encoge sobre el teclado, en vez de sumar su alto al final: así
    // lo que se escribe siempre queda a la vista.
    if (!floating) {
      return Padding(
        padding: EdgeInsets.only(bottom: keyboard),
        child: TapToHideKeyboard(child: content),
      );
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpace.xs,
        0,
        AppSpace.xs,
        // Con el teclado abierto la hoja se apoya en él.
        keyboard > 0 ? keyboard : math.max(AppSpace.xs, safe - AppSpace.sm),
      ),
      child: Material(
        color: c.surface,
        shape: const RoundedSuperellipseBorder(
          borderRadius: AppRadius.floatingSheetAll,
        ),
        clipBehavior: Clip.antiAlias,
        child: TapToHideKeyboard(child: content),
      ),
    );
  }
}

/// Confirma algo que no se puede deshacer. El botón nombra lo que se va a
/// perder ("Eliminar Éxito Chapinero"). Devuelve `true` si se confirma;
/// cerrar la hoja es no.
///
/// [vibrates] es para lo que no termina en un aviso breve (descartar, cerrar
/// sesión): el aviso ya vibra, y una acción lleva una sola vibración.
Future<bool> confirmDestructive(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  String cancelLabel = 'Mejor no',
  bool vibrates = false,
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
              if (vibrates) Haptics.commit();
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
/// antes de descartarlo. Mientras se guarda no se puede salir: lo que está en
/// camino terminaría en una pantalla que ya no existe.
class DiscardGuard extends StatefulWidget {
  const DiscardGuard({
    required this.dirty,
    required this.title,
    required this.confirmLabel,
    required this.child,
    super.key,
    this.busy = false,
    this.message = 'No se guarda nada de lo que escribiste.',
  });

  /// Si hay algo que se perdería.
  final bool dirty;

  /// Se está guardando (ver `BusyAction.busy`): "atrás" espera.
  final bool busy;

  /// Si en alguna pantalla hay algo a medio escribir. Lo mira quien abre algo
  /// desde fuera de la app (un aviso, un atajo) antes de quitar lo que hay
  /// encima.
  static bool get anyDirty =>
      _DiscardGuardState._open.any((s) => s.widget.dirty || s.widget.busy);

  /// Le pregunta a la persona por lo que tiene a medias. `true` si no hay nada
  /// o si acepta perderlo.
  static Future<bool> askAll() async {
    for (final s in _DiscardGuardState._open.toList().reversed) {
      if (s.widget.busy || (s.widget.dirty && !await s._ask())) return false;
    }
    return true;
  }

  /// "¿Descartar esta meta?".
  final String title;

  /// "Descartar meta".
  final String confirmLabel;
  final String message;
  final Widget child;

  @override
  State<DiscardGuard> createState() => _DiscardGuardState();
}

class _DiscardGuardState extends State<DiscardGuard> {
  static final List<_DiscardGuardState> _open = [];

  @override
  void initState() {
    super.initState();
    _open.add(this);
  }

  @override
  void dispose() {
    _open.remove(this);
    super.dispose();
  }

  Future<bool> _ask() async {
    if (!mounted) return true;
    return await confirmDestructive(
      context,
      title: widget.title,
      message: widget.message,
      confirmLabel: widget.confirmLabel,
      cancelLabel: 'Seguir editando',
      vibrates: true,
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !widget.dirty && !widget.busy,
    onPopInvokedWithResult: (didPop, _) async {
      if (didPop) return;
      if (widget.busy) {
        Haptics.reject();
        return;
      }
      if (await _ask() && context.mounted) context.leave();
    },
    child: widget.child,
  );
}

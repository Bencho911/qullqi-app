import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/app/shell/app_shell.dart';
import 'package:inti/app/shell/scope_switcher.dart';
import 'package:inti/core/scope/scope_provider.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/notifications/data/notices.dart';

/// Estructura de toda pestaña: una barra de una sola línea (vista, avisos y
/// perfil), la cifra sobre el cielo y el contenido debajo.
class TabPage extends ConsumerStatefulWidget {
  const TabPage({
    required this.title,
    required this.header,
    super.key,
    this.children = const [],
    this.slivers = const [],
    this.onRefresh,
    this.compactScope = false,
  });

  /// Nombre de la pestaña. Se ve en la barra cuando no hay selector de vista
  /// (personas sin negocio); si no, solo lo lee el lector de pantalla.
  final String title;

  /// Lo que va sobre el cielo.
  final Widget header;
  final List<Widget> children;
  final List<Widget> slivers;

  /// Deslizar hacia abajo para actualizar.
  final Future<void> Function()? onRefresh;

  /// La vista en una sola cápsula ("Todo ⌄"). Para la pestaña que ya trae su
  /// propio selector debajo: dos filas de opciones rellenas compiten.
  final bool compactScope;

  @override
  ConsumerState<TabPage> createState() => _TabPageState();
}

class _TabPageState extends ConsumerState<TabPage> {
  void _toTop() {
    final scroll = PrimaryScrollController.maybeOf(context);
    if (scroll == null || !scroll.hasClients) return;
    if (AppMotion.reduced(context)) {
      scroll.jumpTo(0);
    } else {
      scroll.animateTo(0, duration: AppMotion.reveal, curve: AppMotion.enter);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(tabReselectedProvider, (_, _) {
      // Solo la pestaña que está a la vista.
      if (TickerMode.valuesOf(context).enabled) _toTop();
    });
    final hasBusiness = ref.watch(currentUserProvider).hasBusiness;
    final c = context.colors;
    return AppPage.sky(
      title: widget.title,
      onRefresh: widget.onRefresh,
      // La franja de "Sin internet" ya va en el marco de las pestañas.
      offlineNote: false,
      bar: Row(
        children: [
          const SizedBox(width: AppSpace.gutter),
          Expanded(
            child: hasBusiness
                ? Semantics(
                    container: true,
                    header: true,
                    namesRoute: true,
                    label: widget.title,
                    explicitChildNodes: true,
                    child: ScopeSwitcher(
                      value: ref.watch(scopeProvider),
                      compact: widget.compactScope,
                      onChanged: (s) =>
                          unawaited(ref.read(scopeProvider.notifier).select(s)),
                    ),
                  )
                : Semantics(
                    header: true,
                    namesRoute: true,
                    child: Text(
                      widget.title,
                      style: AppTypography.heading.copyWith(color: c.ink),
                    ),
                  ),
          ),
          const _NoticesButton(),
          const _ProfileButton(),
          const SizedBox(width: AppSpace.sm),
        ],
      ),
      header: widget.header,
      slivers: widget.slivers,
      children: widget.children,
    );
  }
}

class _NoticesButton extends ConsumerWidget {
  const _NoticesButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pending = ref.watch(pendingNoticesCountProvider);
    return Badge(
      isLabelVisible: pending > 0,
      offset: const Offset(-6, 4),
      label: ExcludeSemantics(
        child: Text(
          pending > 9 ? '9+' : '$pending',
          // Como en los íconos nativos, el número no crece con el texto: el
          // lector de pantalla lo dice completo.
          textScaler: TextScaler.noScaling,
        ),
      ),
      child: CircleButton(
        icon: AppIcons.bell,
        tooltip: switch (pending) {
          0 => 'Avisos',
          1 => 'Avisos, 1 por resolver',
          _ => 'Avisos, $pending por resolver',
        },
        onTap: () => context.push(Routes.notifications),
      ),
    );
  }
}

class _ProfileButton extends ConsumerWidget {
  const _ProfileButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    final c = context.colors;
    return Tooltip(
      message: 'Tu perfil',
      excludeFromSemantics: true,
      child: Pressable(
        onTap: () => context.push(Routes.profile),
        shape: const CircleBorder(),
        semanticLabel: 'Tu perfil',
        child: SizedBox.square(
          dimension: AppSize.touch,
          child: Center(
            child: Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: c.skySoft,
                shape: BoxShape.circle,
              ),
              child: Text(
                user.initials,
                textScaler: TextScaler.noScaling,
                style: AppTypography.label.copyWith(
                  color: c.ink,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

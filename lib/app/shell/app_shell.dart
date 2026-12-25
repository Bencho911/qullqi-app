import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/shell/add_sheet.dart';
import 'package:inti/app/shell/bottom_bar.dart';
import 'package:inti/core/net/connection.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';

const _destinations = [
  BarDestination(
    label: 'Inicio',
    icon: AppIcons.home,
    selectedIcon: AppIcons.homeActive,
  ),
  BarDestination(
    label: 'Movimientos',
    icon: AppIcons.transactions,
    selectedIcon: AppIcons.transactionsActive,
  ),
  BarDestination(
    label: 'Planes',
    icon: AppIcons.planning,
    selectedIcon: AppIcons.planningActive,
  ),
  BarDestination(
    label: 'Cuentas',
    icon: AppIcons.accounts,
    selectedIcon: AppIcons.accountsActive,
  ),
];

/// Cuenta las veces que se tocó la pestaña que ya estaba abierta: la página
/// lo escucha para volver al inicio de su lista.
final tabReselectedProvider = NotifierProvider<TabReselectedNotifier, int>(
  TabReselectedNotifier.new,
);

class TabReselectedNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void ping() => state++;
}

/// Marco de las pestañas: contenido y barra, abajo en el teléfono y al lado en
/// tabletas y en horizontal.
///
/// - Cada pestaña conserva su lista y su historial, y se ve al instante: se
///   cambia decenas de veces al día, cualquier fundido sería demora.
/// - Tocar la pestaña activa sube al inicio de la lista.
/// - En Android, "atrás" desde otra pestaña vuelve a Inicio antes de salir.
class AppShell extends ConsumerWidget {
  const AppShell({
    required this.navigationShell,
    required this.children,
    super.key,
  });

  final StatefulNavigationShell navigationShell;
  final List<Widget> children;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final index = navigationShell.currentIndex;

    void select(int i) {
      if (i == index) ref.read(tabReselectedProvider.notifier).ping();
      navigationShell.goBranch(i, initialLocation: i == index);
    }

    void add() => showAddSheet(context, ref);

    final side = AppSideBar.fits(context);
    final pages = IndexedStack(
      index: index,
      sizing: StackFit.expand,
      children: [
        for (final (i, child) in children.indexed)
          // Las pestañas ocultas no reciben foco ni gastan batería.
          ExcludeFocus(
            excluding: i != index,
            child: TickerMode(enabled: i == index, child: child),
          ),
      ],
    );

    return PopScope(
      canPop: index == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) select(0);
      },
      child: Scaffold(
        // En iOS la barra flota y el contenido pasa por debajo.
        extendBody: context.isApple && !side,
        body: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (side)
              AppSideBar(
                destinations: _destinations,
                selectedIndex: index,
                onSelect: select,
                onAdd: add,
              ),
            Expanded(
              child: MediaQuery.removePadding(
                context: context,
                removeLeft: side,
                child: Column(
                  children: [
                    Expanded(child: pages),
                    if (!ref.watch(onlineProvider)) _OfflineNote(side: side),
                  ],
                ),
              ),
            ),
          ],
        ),
        bottomNavigationBar: side
            ? null
            : AppBottomBar(
                destinations: _destinations,
                selectedIndex: index,
                onSelect: select,
                onAdd: add,
              ),
      ),
    );
  }
}

/// Franja discreta sobre la barra mientras no hay internet. No tapa nada: lo
/// guardado sigue a la vista.
class _OfflineNote extends StatelessWidget {
  const _OfflineNote({required this.side});

  /// Con la barra al lado, la franja llega hasta el borde de abajo.
  final bool side;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      liveRegion: true,
      container: true,
      child: ColoredBox(
        color: c.ink,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            AppSpace.gutter,
            AppSpace.xs,
            AppSpace.gutter,
            AppSpace.xs +
                (context.isApple || side
                    ? MediaQuery.paddingOf(context).bottom
                    : 0),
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
      ),
    );
  }
}

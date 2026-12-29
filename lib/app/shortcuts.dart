import 'dart:async';

import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/widgets/widgets.dart';

/// Clave en las preferencias donde Siri y la app Atajos anotan qué abrir.
const String pendingShortcutKey = 'pending_route';

/// Atajos de la app: los que salen al mantener presionado el ícono, los de la
/// app Atajos y Siri, y los que abren los widgets.
///
/// Todos comparten un identificador corto y un enlace
/// `inti:///atajo/<id>` que abre la pantalla correspondiente.
abstract final class AppShortcuts {
  static const addExpense = 'registrar-gasto';
  static const addIncome = 'registrar-ingreso';
  static const moveMoney = 'mover-plata';
  static const scanReceipt = 'escanear-factura';
  static const importStatement = 'importar-extracto';
  static const available = 'disponible';
  static const payments = 'pagos';
  static const notices = 'avisos';

  /// Los que salen al mantener presionado el ícono (iOS muestra hasta 4).
  static const List<({String id, String title})> quickActions = [
    (id: addExpense, title: 'Registrar gasto'),
    (id: moveMoney, title: 'Mover plata'),
    (id: scanReceipt, title: 'Escanear factura'),
    (id: available, title: 'Ver lo disponible para gastar'),
  ];

  /// La pantalla a la que lleva cada atajo; `null` si no existe.
  static String? routeFor(String id) => switch (id) {
    addExpense => Routes.addExpense,
    addIncome => Routes.addIncome,
    moveMoney => Routes.moveMoney,
    scanReceipt => Routes.scanReceipt,
    importStatement => Routes.importStatement,
    available => Routes.home,
    payments => Routes.payments,
    notices => Routes.notifications,
    _ => null,
  };

  /// Enlace que abre el atajo desde fuera de la app (widgets, Atajos).
  static String linkFor(String id) => 'inti:///atajo/$id';

  /// La pantalla de un enlace: la del atajo o la que nombra la dirección.
  static String routeOf(Uri link) => switch (link.pathSegments) {
    ['atajo', final id] => routeFor(id) ?? Routes.home,
    _ => Uri(
      path: link.path.isEmpty ? Routes.home : link.path,
      query: link.hasQuery ? link.query : null,
    ).toString(),
  };
}

/// Abre [route] desde fuera de la pantalla actual (una notificación, un atajo,
/// un widget).
///
/// Las pestañas se abren; lo demás se apila encima, sin borrar lo que la
/// persona tenía a medias: al cerrarlo vuelve a donde estaba. Ir a una pestaña
/// sí quita lo que hay encima, así que si hay algo escrito primero pregunta.
Future<void> openFromOutside(GoRouter router, String route) async {
  // Un enlace que no existe deja al router sin pantalla de la cual partir.
  final lost = router.routerDelegate.currentConfiguration.isError;
  if (Routes.isTab(route)) {
    if (await DiscardGuard.askAll()) router.go(route);
    return;
  }
  if (lost) router.go(Routes.home);
  // Ya es la que se está viendo.
  if (!lost && router.state.uri.toString() == route) return;
  unawaited(router.push<void>(route));
}

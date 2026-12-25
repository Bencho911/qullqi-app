import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'package:inti/core/theme/app_tokens.dart';

/// Une las dos formas en que un teléfono pide menos movimiento: la de Android
/// ("quitar animaciones") y la de iOS ("reducir movimiento"), que Flutter
/// entrega por separado. Debajo de este widget basta con
/// `AppMotion.reduced(context)`.
class MotionScope extends StatefulWidget {
  const MotionScope({required this.child, super.key});

  final Widget child;

  @override
  State<MotionScope> createState() => _MotionScopeState();
}

class _MotionScopeState extends State<MotionScope> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAccessibilityFeatures() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final data = MediaQuery.of(context);
    final reduced = View.of(context)
        .platformDispatcher
        .accessibilityFeatures
        .reduceMotion;
    return MediaQuery(
      data: data.copyWith(disableAnimations: data.disableAnimations || reduced),
      child: widget.child,
    );
  }
}

/// Transición entre pantallas: la de cada sistema (con su gesto de volver),
/// y un fundido corto si se pidió reducir el movimiento.
class AppPageTransitionsBuilder extends PageTransitionsBuilder {
  const AppPageTransitionsBuilder(this._platform);

  /// La del sistema.
  final PageTransitionsBuilder _platform;

  @override
  Duration get transitionDuration => _platform.transitionDuration;

  @override
  Duration get reverseTransitionDuration => _platform.reverseTransitionDuration;

  @override
  DelegatedTransitionBuilder? get delegatedTransition {
    final base = _platform.delegatedTransition;
    if (base == null) return null;
    return (context, animation, secondary, allowSnapshotting, child) =>
        AppMotion.reduced(context)
        ? child
        : base(context, animation, secondary, allowSnapshotting, child);
  }

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (AppMotion.reduced(context)) {
      return FadeTransition(
        opacity: animation,
        // En iPhone el gesto de volver deslizando sigue ahí: la pantalla se
        // desvanece en vez de correrse.
        child: _platform is CupertinoPageTransitionsBuilder
            ? CupertinoRouteTransitionMixin.buildPageTransitions<T>(
                route,
                context,
                kAlwaysCompleteAnimation,
                kAlwaysDismissedAnimation,
                child,
              )
            : child,
      );
    }
    // Una tarea que se abre encima sube desde abajo.
    if (route.fullscreenDialog &&
        _platform is! CupertinoPageTransitionsBuilder) {
      return SlideTransition(
        position: animation.drive(
          Tween(
            begin: const Offset(0, 0.12),
            end: Offset.zero,
          ).chain(CurveTween(curve: AppMotion.enter)),
        ),
        child: FadeTransition(opacity: animation, child: child),
      );
    }
    return _platform.buildTransitions(
      route,
      context,
      animation,
      secondaryAnimation,
      child,
    );
  }
}

/// Pantalla normal, apilada sobre la anterior.
Page<void> stackedPage(LocalKey key, Widget child) =>
    MaterialPage<void>(key: key, child: child);

/// Pantalla que se abre como tarea y se cierra con X. En iOS es una hoja
/// apilada que también se cierra arrastrando; en Android sube desde abajo.
///
/// Al abrirse retira el aviso breve que hubiera: era de lo anterior y taparía
/// las teclas o los campos.
class TaskPage extends Page<void> {
  TaskPage({required Widget child, super.key}) : child = _FreshStart(child);

  final Widget child;

  @override
  Route<void> createRoute(BuildContext context) =>
      context.isApple && !AppMotion.reduced(context)
      ? _TaskSheetRoute(page: this)
      : _TaskRoute(page: this);
}

class _FreshStart extends StatefulWidget {
  const _FreshStart(this.child);

  final Widget child;

  @override
  State<_FreshStart> createState() => _FreshStartState();
}

class _FreshStartState extends State<_FreshStart> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ScaffoldMessenger.maybeOf(context)?.clearSnackBars();
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _TaskRoute extends MaterialPageRoute<void> {
  _TaskRoute({required TaskPage page})
    : super(
        settings: page,
        fullscreenDialog: true,
        builder: (context) =>
            (ModalRoute.of(context)!.settings as TaskPage).child,
      );
}

class _TaskSheetRoute extends CupertinoSheetRoute<void> {
  _TaskSheetRoute({required TaskPage page})
    : super(
        settings: page,
        scrollableBuilder: (context, controller) => PrimaryScrollController(
          controller: controller,
          child: (ModalRoute.of(context)!.settings as TaskPage).child,
        ),
      );

  /// Si hay algo escrito la hoja no se arrastra: la X pregunta antes de
  /// descartarlo.
  @override
  bool get enableDrag => popDisposition == RoutePopDisposition.pop;
}

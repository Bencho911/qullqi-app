import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/page.dart' show hideKeyboard;
import 'package:inti/core/widgets/toast.dart' show clearToast;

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
      return _RiseTransition(animation: animation, child: child);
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

/// Sube un poco y queda opaca casi de una vez; al cerrar, baja desde el primer
/// cuadro y se desvanece al final. Las dos cosas juntas no dejan una pantalla
/// fantasma encima de la otra.
class _RiseTransition extends StatefulWidget {
  const _RiseTransition({required this.animation, required this.child});

  final Animation<double> animation;
  final Widget child;

  @override
  State<_RiseTransition> createState() => _RiseTransitionState();
}

class _RiseTransitionState extends State<_RiseTransition> {
  late CurvedAnimation _rise = _curve();

  // Si se cierra a mitad de abrirse sigue por la misma curva, sin saltos.
  CurvedAnimation _curve() => CurvedAnimation(
    parent: widget.animation,
    curve: AppMotion.enter,
    reverseCurve: AppMotion.enter.flipped,
  );

  @override
  void didUpdateWidget(_RiseTransition old) {
    super.didUpdateWidget(old);
    if (old.animation == widget.animation) return;
    _rise.dispose();
    _rise = _curve();
  }

  @override
  void dispose() {
    _rise.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SlideTransition(
    position: _rise.drive(
      Tween(begin: const Offset(0, 0.12), end: Offset.zero),
    ),
    child: FadeTransition(
      opacity: widget.animation.drive(
        CurveTween(curve: const Interval(0, 0.35)),
      ),
      child: widget.child,
    ),
  );
}

/// El teclado del teléfono solo acomoda la pantalla que está al frente.
///
/// Con una hoja encima, es de ella. La de atrás se volvía a armar en cada
/// cuadro mientras subía: no se ve, le quita fluidez a la hoja y, si algo suyo
/// pide el foco, se lo quita al campo donde se está escribiendo.
class FrontKeyboard extends StatelessWidget {
  const FrontKeyboard({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final data = MediaQuery.of(context);
    final front = ModalRoute.isCurrentOf(context) ?? true;
    return MediaQuery(
      data: front
          ? data
          : data.copyWith(
              viewInsets: data.viewInsets.copyWith(bottom: 0),
              padding: data.padding.copyWith(bottom: data.viewPadding.bottom),
            ),
      child: child,
    );
  }
}

/// Pantalla normal, apilada sobre la anterior.
Page<void> stackedPage(LocalKey key, Widget child) => MaterialPage<void>(
  key: key,
  child: FrontKeyboard(child: child),
);

/// Pantalla que se abre como tarea y se cierra con X. En iOS es una hoja
/// apilada que también se cierra arrastrando; en Android sube desde abajo.
///
/// Al abrirse retira el aviso breve que hubiera: era de lo anterior y taparía
/// las teclas o los campos.
class TaskPage extends Page<void> {
  TaskPage({required Widget child, super.key})
    : child = _FreshStart(FrontKeyboard(child: child));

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
      if (mounted) clearToast(context);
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

  @override
  Duration get transitionDuration => AppMotion.task;

  /// Salir es responder: más rápido que entrar.
  @override
  Duration get reverseTransitionDuration => AppMotion.taskOut;
}

class _TaskSheetRoute extends CupertinoSheetRoute<void> {
  _TaskSheetRoute({required TaskPage page})
    : super(
        settings: page,
        // Sin el controlador que ofrece la hoja: con él, bajar rápido para ver
        // el comienzo del formulario la cerraba y borraba lo escrito.
        scrollableBuilder: (context, _) => Semantics(
          // La hoja del sistema no le dice al lector que es otra pantalla.
          scopesRoute: true,
          explicitChildNodes: true,
          child: _PullToClose(
            child: (ModalRoute.of(context)!.settings as TaskPage).child,
          ),
        ),
      );

  /// El arrastre del sistema cierra sin preguntar: lo reemplaza
  /// [_PullToClose].
  @override
  bool get enableDrag => false;
}

/// Cerrar la hoja arrastrándola de la barra. Pasa por el mismo camino que la X:
/// si hay algo escrito pregunta, y si está guardando no hace nada.
class _PullToClose extends StatefulWidget {
  const _PullToClose({required this.child});

  final Widget child;

  @override
  State<_PullToClose> createState() => _PullToCloseState();
}

class _PullToCloseState extends State<_PullToClose>
    with SingleTickerProviderStateMixin {
  /// Cuánto hay que bajar, o qué tan rápido, para que cuente como cerrar.
  static const double _enough = 96;
  static const double _flick = 700;

  late final AnimationController _pull = AnimationController.unbounded(
    vsync: this,
  );

  @override
  void dispose() {
    _pull.dispose();
    super.dispose();
  }

  void _drag(DragUpdateDetails d) =>
      _pull.value = math.max(0, _pull.value + d.delta.dy);

  Future<void> _release(double velocity) async {
    final closes = _pull.value > _enough || velocity > _flick;
    if (closes) {
      hideKeyboard();
      Navigator.of(context).maybePop();
    }
    // Vuelve a su sitio mientras sale o mientras se pregunta.
    await _pull.animateWith(
      SpringSimulation(AppMotion.settle, _pull.value, 0, 0),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bar = MediaQuery.paddingOf(context).top + kToolbarHeight;
    return Stack(
      fit: StackFit.expand,
      children: [
        AnimatedBuilder(
          animation: _pull,
          builder: (context, child) =>
              Transform.translate(offset: Offset(0, _pull.value), child: child),
          child: widget.child,
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: bar,
          child: GestureDetector(
            // Deja pasar los toques a la X y a lo que haya en la barra.
            behavior: HitTestBehavior.translucent,
            excludeFromSemantics: true,
            onVerticalDragUpdate: _drag,
            onVerticalDragEnd: (d) =>
                unawaited(_release(d.velocity.pixelsPerSecond.dy)),
            onVerticalDragCancel: () => unawaited(_release(0)),
          ),
        ),
      ],
    );
  }
}

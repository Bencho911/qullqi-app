import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/auth/presentation/widgets/story_landscape.dart';

/// Una idea de la bienvenida: lo que se ve en el paisaje, dicho corto.
class _Idea {
  const _Idea(this.title, this.text);

  /// Partido donde suena bien, como en un cartel.
  final String title;
  final String text;

  String get inOneLine => title.replaceAll('\n', ' ');
}

const _ideas = [
  _Idea('Toda tu plata,\njunta', 'Efectivo, billeteras, bancos y tarjetas.'),
  _Idea(
    'Lo que sí\npuedes gastar',
    'Restamos lo que viene. Lo que queda es tuyo.',
  ),
  _Idea('Tu negocio,\npor aparte', 'Facturas, pagos e IVA, sin revolver.'),
];

/// Bienvenida: Inti contado con un paisaje que se recorre deslizando. El
/// titular dice la idea y el dibujo la explica; crear cuenta y entrar siempre
/// están a la vista.
class WelcomePage extends StatefulWidget {
  const WelcomePage({super.key});

  @override
  State<WelcomePage> createState() => _WelcomePageState();
}

class _WelcomePageState extends State<WelcomePage>
    with TickerProviderStateMixin {
  /// Por dónde va la persona en el paisaje: 0, 1 o 2 en reposo.
  late final AnimationController _at = AnimationController.unbounded(
    vsync: this,
  )..addListener(_onMove);

  /// Entrada: una sola vez, al llegar.
  late final AnimationController _reveal = AnimationController(
    vsync: this,
    duration: AppMotion.reveal,
  );
  int _idea = 0;

  /// Cuánto se ha arrastrado, para decidir al soltar.
  double _dragged = 0;

  static final int _last = _ideas.length - 1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_reveal.isCompleted || _reveal.isAnimating) return;
    if (AppMotion.reduced(context)) {
      _reveal.value = 1;
    } else {
      _reveal.forward();
    }
  }

  @override
  void dispose() {
    _at.dispose();
    _reveal.dispose();
    super.dispose();
  }

  void _onMove() {
    final now = _at.value.round().clamp(0, _last);
    if (now == _idea) return;
    Haptics.select();
    setState(() => _idea = now);
  }

  void _go(int idea, {double velocity = 0}) {
    final to = idea.clamp(0, _last).toDouble();
    // Sin movimiento, el paisaje cambia de una vez.
    if (AppMotion.reduced(context)) {
      _at.value = to;
      return;
    }
    _at.animateWith(
      SpringSimulation(AppMotion.settle, _at.value, to, velocity),
    );
  }

  void _drag(double dx, double width) {
    _dragged += dx;
    if (AppMotion.reduced(context)) return;
    final past = _at.value < 0 || _at.value > _last;
    // En los extremos el paisaje se resiste.
    _at.value -= dx / width * (past ? 0.3 : 1);
  }

  void _release(double velocity, double width) {
    final speed = -velocity / width;
    final far = _dragged.abs() > width * 0.2;
    final forward = speed.abs() > 0.6 ? speed > 0 : _dragged < 0;
    final from = AppMotion.reduced(context)
        ? _idea
        : (forward ? _at.value.floor() : _at.value.ceil());
    _go(
      speed.abs() > 0.6 || far ? from + (forward ? 1 : -1) : _at.value.round(),
      velocity: speed,
    );
    _dragged = 0;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final brightness = Theme.of(context).brightness;
    final short = MediaQuery.sizeOf(context).height < AppSize.shortScreen;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      // Los botones del sistema quedan sobre la tierra, al revés que el cielo.
      value: AppTheme.overlay(brightness).copyWith(
        systemNavigationBarIconBrightness: brightness == Brightness.light
            ? Brightness.light
            : Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: c.sky,
        bottomNavigationBar: _Soil(
          idea: _idea,
          short: short,
          onNext: () => _go(_idea == _last ? 0 : _idea + 1),
        ),
        body: LayoutBuilder(
          builder: (context, box) => GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: (_) => _dragged = 0,
            onHorizontalDragUpdate: (d) => _drag(d.delta.dx, box.maxWidth),
            onHorizontalDragEnd: (d) =>
                _release(d.primaryVelocity ?? 0, box.maxWidth),
            onHorizontalDragCancel: () => _go(_idea),
            child: _Sky(at: _at, reveal: _reveal, idea: _idea, box: box),
          ),
        ),
      ),
    );
  }
}

/// Lo que va sobre la tierra: la marca, la idea y el paisaje.
class _Sky extends StatelessWidget {
  const _Sky({
    required this.at,
    required this.reveal,
    required this.idea,
    required this.box,
  });

  final Animation<double> at;
  final Animation<double> reveal;
  final int idea;
  final BoxConstraints box;

  /// Menos que esto y el paisaje no se entiende.
  static const double _minLandscape = 96;

  @override
  Widget build(BuildContext context) {
    final safe = MediaQuery.paddingOf(context);
    final large = isLargeText(context);
    // En tabletas el texto va en la columna del centro; en un teléfono acostado
    // arranca donde los botones de abajo.
    final spare = box.maxHeight < 360
        ? 0
        : math.max(0, (box.maxWidth - AppSize.contentMax) / 2);
    final side = EdgeInsets.only(
      left: math.max(safe.left, spare) + AppSpace.gutter,
      right: math.max(safe.right, spare) + AppSpace.gutter,
    );
    // El titular se lee como un cartel cuando hay lugar.
    final poster = !large && box.maxHeight >= 360;
    final style = !poster
        ? AppTypography.title
        : box.maxWidth >= 360 && box.maxHeight >= 560
        ? AppTypography.display
        : AppTypography.figure;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(height: safe.top + AppSpace.md),
        Padding(
          padding: side,
          child: const Align(
            alignment: Alignment.centerLeft,
            child: IntiLockup(),
          ),
        ),
        ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: math.max(0, box.maxHeight - _minLandscape - 72),
          ),
          child: SingleChildScrollView(
            padding: side.copyWith(top: AppSpace.lg, bottom: AppSpace.md),
            child: _Story(at: at, idea: idea, style: style, poster: poster),
          ),
        ),
        Expanded(
          child: StoryLandscape(
            at: at,
            reveal: reveal,
            margin: side.left,
            signs: !large,
          ),
        ),
      ],
    );
  }
}

/// Los tres textos ocupan el mismo lugar: uno se va mientras llega el otro, y
/// el paisaje no salta si uno tiene más líneas.
class _Story extends StatelessWidget {
  const _Story({
    required this.at,
    required this.idea,
    required this.style,
    required this.poster,
  });

  final Animation<double> at;
  final int idea;
  final TextStyle style;

  /// Con lugar de sobra el titular parte donde suena bien; si no, donde quepa.
  final bool poster;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Stack(
      children: [
        for (final (i, it) in _ideas.indexed)
          AnimatedBuilder(
            animation: at,
            builder: (context, child) {
              final away = (at.value.clamp(0, _ideas.length - 1) - i).abs();
              return Opacity(
                opacity: (1 - away * 2).clamp(0, 1).toDouble(),
                child: child,
              );
            },
            child: ExcludeSemantics(
              excluding: i != idea,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    container: true,
                    header: true,
                    liveRegion: true,
                    label: 'Idea ${i + 1} de ${_ideas.length}. ${it.inOneLine}',
                    excludeSemantics: true,
                    child: Text(
                      poster ? it.title : it.inOneLine,
                      style: style.copyWith(color: c.ink),
                    ),
                  ),
                  const SizedBox(height: AppSpace.xs),
                  Text(
                    it.text,
                    style: AppTypography.body.copyWith(color: c.onSkyMuted),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// La tierra: dónde va el recorrido y las dos formas de empezar.
class _Soil extends StatelessWidget {
  const _Soil({required this.idea, required this.short, required this.onNext});

  final int idea;

  /// Pantalla baja (horizontal): todo en una fila.
  final bool short;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final last = idea == _ideas.length - 1;
    final steps = Row(
      mainAxisSize: short ? MainAxisSize.min : MainAxisSize.max,
      children: [
        for (var i = 0; i < _ideas.length; i++)
          AnimatedContainer(
            duration: AppMotion.of(context, AppMotion.fast),
            margin: const EdgeInsets.only(right: AppSpace.xxs + 2),
            width: AppSpace.lg,
            height: AppSpace.xxs,
            color: c.onGround.withValues(alpha: i == idea ? 1 : 0.3),
          ),
        if (!short) const Spacer(),
        // El dibujo del botón queda alineado con el borde de los de abajo.
        Transform.translate(
          offset: Offset(short ? 0 : (AppSize.touch - AppSize.icon) / 2, 0),
          child: CircleButton(
            icon: last ? AppIcons.undo : AppIcons.next,
            tooltip: last ? 'Volver a la primera idea' : 'Siguiente idea',
            foreground: c.onGround,
            onTap: onNext,
          ),
        ),
      ],
    );
    final create = AppButton.secondary(
      label: 'Crear cuenta',
      expand: !short,
      onPressed: () => unawaited(context.push(Routes.signUp)),
    );
    final enter = AppButton.text(
      label: 'Ya tengo cuenta',
      color: c.onGround,
      expand: !short,
      onPressed: () => unawaited(context.push(Routes.signIn)),
    );
    return ColoredBox(
      color: c.ground,
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: AppSpace.sm),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: short ? double.infinity : AppSize.contentMax,
            ),
            child: Padding(
              padding: AppSpace.side,
              child: short
                  ? Row(
                      children: [
                        steps,
                        const Spacer(),
                        enter,
                        const SizedBox(width: AppSpace.sm),
                        create,
                      ],
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        steps,
                        const SizedBox(height: AppSpace.xs),
                        create,
                        const SizedBox(height: AppSpace.xxs),
                        enter,
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

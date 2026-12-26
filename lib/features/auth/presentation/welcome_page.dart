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

/// La primera es lo que solo hace Inti: quien no pase de ahí ya sabe para qué
/// sirve.
const _ideas = [
  _Idea(
    'Lo que sí\npuedes gastar',
    'Tu plata menos lo que vence en 30 días. Lo que queda es tuyo.',
  ),
  _Idea('Toda tu plata,\njunta', 'Efectivo, billeteras, bancos y tarjetas.'),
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
    final size = MediaQuery.sizeOf(context);
    final short = size.height < AppSize.shortScreen;
    // Media pantalla, o acostado con letra grande: en una fila no caben el
    // avance y los dos botones. El avance sube al lado del logo.
    final room = size.width - MediaQuery.paddingOf(context).horizontal;
    final tight =
        short && room < 480 * MediaQuery.textScalerOf(context).scale(10) / 10;
    final last = _idea == _last;
    Widget steps(Color color) => _Steps(
      idea: _idea,
      color: color,
      // En el pie ocupa todo el ancho, con el botón al final.
      spread: !short,
      onNext: () => _go(last ? 0 : _idea + 1),
    );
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
          steps: tight ? null : steps(c.onGround),
          short: short,
        ),
        // El titular cambia con cada idea: el nombre de la pantalla, no.
        body: Semantics(
          namesRoute: true,
          explicitChildNodes: true,
          label: 'Bienvenida a Inti',
          child: LayoutBuilder(
            builder: (context, box) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart: (_) => _dragged = 0,
              onHorizontalDragUpdate: (d) => _drag(d.delta.dx, box.maxWidth),
              onHorizontalDragEnd: (d) =>
                  _release(d.primaryVelocity ?? 0, box.maxWidth),
              onHorizontalDragCancel: () => _go(_idea),
              child: _Sky(
                at: _at,
                reveal: _reveal,
                idea: _idea,
                box: box,
                steps: tight ? steps(c.ink) : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Por cuál idea vas y el botón para pasar a la siguiente: no todo el mundo
/// puede deslizar.
class _Steps extends StatelessWidget {
  const _Steps({
    required this.idea,
    required this.color,
    required this.spread,
    required this.onNext,
  });

  final int idea;
  final Color color;
  final bool spread;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final last = idea == _ideas.length - 1;
    return Row(
      mainAxisSize: spread ? MainAxisSize.max : MainAxisSize.min,
      children: [
        for (var i = 0; i < _ideas.length; i++)
          AnimatedContainer(
            duration: AppMotion.of(context, AppMotion.fast),
            margin: const EdgeInsets.only(right: AppSpace.xxs + 2),
            width: AppSpace.lg,
            height: AppSpace.xxs,
            color: color.withValues(alpha: i == idea ? 1 : 0.3),
          ),
        if (spread) const Spacer(),
        // El dibujo del botón queda alineado con el borde de los de abajo.
        Transform.translate(
          offset: Offset(spread ? (AppSize.touch - AppSize.icon) / 2 : 0, 0),
          child: CircleButton(
            icon: last ? AppIcons.undo : AppIcons.next,
            tooltip: last ? 'Volver a la primera idea' : 'Siguiente idea',
            foreground: color,
            onTap: onNext,
          ),
        ),
      ],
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
    this.steps,
  });

  final Animation<double> at;
  final Animation<double> reveal;
  final int idea;
  final BoxConstraints box;

  /// El avance, cuando abajo no cabe.
  final Widget? steps;

  /// Menos que esto y el paisaje no se entiende.
  static const double _minLandscape = 96;

  /// La letra con la que cada renglón de los titulares cabe entero: "puedes
  /// gastar" no se parte en dos. La misma para los tres.
  static TextStyle _fitted(BuildContext context, TextStyle style, double room) {
    var widest = 1.0;
    for (final idea in _ideas) {
      final painter = TextPainter(
        text: TextSpan(text: idea.title, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      widest = math.max(widest, painter.width);
      painter.dispose();
    }
    final fit = room / widest;
    return fit >= 1
        ? style
        : style.copyWith(fontSize: style.fontSize! * fit * 0.98);
  }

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
        : _fitted(
            context,
            box.maxWidth >= 360 && box.maxHeight >= 560
                ? AppTypography.display
                : AppTypography.figure,
            box.maxWidth - side.horizontal,
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(height: safe.top + AppSpace.md),
        Padding(
          padding: side,
          child: Row(children: [const IntiLockup(), const Spacer(), ?steps]),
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
  const _Soil({required this.steps, required this.short});

  /// `null` cuando va arriba: los botones se reparten el ancho.
  final Widget? steps;

  /// Pantalla baja (horizontal, dividida): todo en una fila.
  final bool short;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final inRow = short && steps != null;
    final create = AppButton.secondary(
      label: 'Crear cuenta',
      expand: !inRow,
      onPressed: () => unawaited(context.push(Routes.signUp)),
    );
    final enter = AppButton.text(
      label: 'Ya tengo cuenta',
      color: c.onGround,
      expand: !inRow,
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
              child: inRow
                  ? Row(
                      children: [
                        steps!,
                        const Spacer(),
                        enter,
                        const SizedBox(width: AppSpace.sm),
                        create,
                      ],
                    )
                  : short
                  ? Row(
                      spacing: AppSpace.sm,
                      children: [
                        Expanded(child: enter),
                        Expanded(child: create),
                      ],
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ?steps,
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

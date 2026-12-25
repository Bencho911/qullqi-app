import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/share/share_service.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/sharing/domain/sharing.dart';
import 'package:inti/features/sharing/domain/wording.dart';

/// Completaron una meta: cada persona es un escalón, el que faltaba termina de
/// subir y el sol se queda arriba.
///
/// Pasa una sola vez, al completarla. Tocar el dibujo lo termina de una, y con
/// movimiento reducido aparece ya completo: lo que se ve al final es lo mismo.
class SharedGoalCelebration extends ConsumerStatefulWidget {
  const SharedGoalCelebration({
    required this.before,
    required this.after,
    super.key,
  });

  /// La meta justo antes y justo después de lo último que se separó.
  final SharedGoal before;
  final SharedGoal after;

  @override
  ConsumerState<SharedGoalCelebration> createState() =>
      _SharedGoalCelebrationState();
}

class _SharedGoalCelebrationState extends ConsumerState<SharedGoalCelebration>
    with TickerProviderStateMixin {
  /// Lo que faltaba del último escalón.
  late final AnimationController _climb = AnimationController(
    vsync: this,
    duration: AppMotion.reveal,
  );

  /// El sol: un resorte con rebote leve, de 0 (donde iba) a 1 (arriba).
  late final AnimationController _sun = AnimationController.unbounded(
    vsync: this,
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    Haptics.success();
    if (AppMotion.reduced(context)) {
      _finish();
      return;
    }
    _climb.forward();
    _sun.animateWith(
      SpringSimulation(AppMotion.celebrate, 0, 1, 0, snapToEnd: true),
    );
  }

  void _finish() {
    _climb.value = 1;
    _sun
      ..stop()
      ..value = 1;
  }

  @override
  void dispose() {
    _climb.dispose();
    _sun.dispose();
    super.dispose();
  }

  /// "en 6 meses": cuánto tomó, como lo dirían ellos.
  static String? _took(SharedGoal g, DateTime now) {
    final first = g.contributions
        .map((c) => c.date)
        .reduce((a, b) => a.isBefore(b) ? a : b);
    final days = daysBetween(first, now);
    if (days < 1) return null;
    if (days < 30) return days == 1 ? 'en 1 día' : 'en $days días';
    return 'en ${Dates.span((days / 30.4).round())}';
  }

  static String _summary(SharedGoal g, DateTime now) {
    final who = 'Entre ${namesOf(g.members)}';
    final took = _took(g, now);
    return '$who separaron ${Cop.format(g.saved)}'
        '${took == null ? '' : ' $took'}.';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final g = widget.after;
    final others = [
      for (final m in g.members)
        if (!m.isMe) m,
    ];
    final art = GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTap: _finish,
      child: _Sunrise(
        before: widget.before,
        after: g,
        climb: _climb,
        sun: _sun,
      ),
    );
    final words = Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.gutter,
        AppSpace.lg,
        AppSpace.gutter,
        AppSpace.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            liveRegion: true,
            child: TitleText(
              'Completaron ${g.name}',
              style: AppTypography.figure.copyWith(color: c.ink),
            ),
          ),
          const SizedBox(height: AppSpace.xs),
          Text(
            _summary(g, ref.watch(nowProvider)),
            style: AppTypography.body.copyWith(color: c.inkMuted),
          ),
        ],
      ),
    );
    final actions = ActionBar(
      primary: AppButton(
        label: 'Ver la meta',
        onPressed: () => Navigator.of(context).pop(),
      ),
      // Nadie más ve la meta en su teléfono: la noticia hay que darla.
      secondary: AppButton.text(
        label: others.length == 1
            ? 'Contarle a ${others.single.name}'
            : 'Contarles',
        icon: AppIcons.share,
        expand: true,
        onPressed: () => unawaited(
          shareText(
            context,
            ref,
            '¡Completamos ${g.name}! Entre todos separamos '
            '${Cop.format(g.saved)}.',
            copied: 'Copiamos la noticia',
          ),
        ),
      ),
    );

    final size = MediaQuery.sizeOf(context);
    // En horizontal el amanecer va al lado: arriba no cabría.
    if (size.height < 480 && size.width > size.height) {
      return Scaffold(
        backgroundColor: c.page,
        body: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: art),
            Expanded(
              child: SafeArea(
                left: false,
                bottom: false,
                child: Column(
                  children: [
                    Expanded(child: SingleChildScrollView(child: words)),
                    actions,
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }
    return Scaffold(
      backgroundColor: c.page,
      body: Column(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                // El dibujo toma lo que dejan las palabras; si la letra es muy
                // grande, todo se desliza.
                final text = MediaQuery.textScalerOf(context).scale(134);
                final height = math.max(
                  math.min(box.maxHeight * 0.45, 260),
                  box.maxHeight - text - AppSpace.xxl,
                );
                return SingleChildScrollView(
                  child: Column(
                    children: [
                      SizedBox(height: height.toDouble(), child: art),
                      ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: AppSize.contentMax,
                        ),
                        child: words,
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          actions,
        ],
      ),
    );
  }
}

/// El amanecer: un escalón por persona y el sol que sube con su luz.
class _Sunrise extends StatelessWidget {
  const _Sunrise({
    required this.before,
    required this.after,
    required this.climb,
    required this.sun,
  });

  final SharedGoal before;
  final SharedGoal after;
  final Animation<double> climb;
  final Animation<double> sun;

  static const double _sunX = 0.66;

  /// Lo que ha puesto cada quien, de abajo hacia arriba. Quien la completó va
  /// encima: su escalón es el que termina de subir.
  List<int> get _steps {
    final by = after.byMember;
    final last = after.contributions.first.personId;
    final rest = [
      for (final e in by.entries)
        if (e.key != last && e.value > 0) e.value,
    ]..sort((a, b) => b.compareTo(a));
    return [...rest, by[last] ?? 0];
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final steps = _steps;
    return ExcludeSemantics(
      child: ColoredBox(
        color: c.sky,
        child: LayoutBuilder(
          builder: (context, box) {
            final safe = MediaQuery.paddingOf(context).top;
            final height = box.maxHeight;
            final radius = (height * 0.12).clamp(24.0, 56.0);
            // Arriba, el cielo donde se queda el sol; abajo, los escalones.
            final headroom = safe + (height - safe) * 0.52;
            final plot = height - headroom;
            final high = safe + radius * 2;
            // Altura final del sol, en la escala de los escalones.
            final top = 1 + (headroom - high) / plot;
            return AnimatedBuilder(
              animation: Listenable.merge([climb, sun]),
              builder: (context, _) {
                final t = AppMotion.enter.transform(climb.value);
                final level = before.ratio + (1 - before.ratio) * t;
                final sunLevel =
                    before.ratio + (top - before.ratio) * sun.value;
                return Stack(
                  children: [
                    CustomPaint(
                      size: Size(box.maxWidth, height),
                      painter: _LightPainter(
                        center: Offset(
                          box.maxWidth * _sunX,
                          headroom + plot * (1 - sunLevel),
                        ),
                        radius: radius,
                        // La luz se abre a medida que sube.
                        open: sun.value.clamp(0, 1.2),
                        // Sobre el fondo y no sobre el cielo: naranja con azul
                        // da un gris sucio.
                        near: Color.lerp(c.page, c.sun, 0.32)!,
                        far: Color.lerp(c.page, c.sun, 0.12)!,
                      ),
                    ),
                    // El dibujo va reflejado: los escalones suben hacia la
                    // derecha, como en las metas propias.
                    Transform.flip(
                      flipX: true,
                      child: CustomPaint(
                        size: Size(box.maxWidth, height),
                        painter: LandscapePainter(
                          LandscapeScene(
                            sun: c.sun,
                            sunX: 1 - _sunX,
                            sunLevel: sunLevel,
                            sunRadius: radius,
                            headroom: headroom,
                            terraces: _terraces(steps, level, c.terraces),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }

  List<Terrace> _terraces(List<int> steps, double level, List<Color> colors) {
    final total = steps.fold<int>(0, (sum, v) => sum + v);
    final out = <Terrace>[];
    var from = 0.0;
    for (final (i, amount) in steps.indexed) {
      if (from >= level) break;
      final to = math.min(from + amount / total, level);
      out.add(
        Terrace(
          reach: 1 - 0.62 * i / steps.length,
          top: to,
          bottom: from,
          color: colors[i % colors.length],
        ),
      );
      from = to;
    }
    return out;
  }
}

/// La luz alrededor del sol: dos discos planos, como el resto del dibujo.
class _LightPainter extends CustomPainter {
  _LightPainter({
    required this.center,
    required this.radius,
    required this.open,
    required this.near,
    required this.far,
  });

  final Offset center;
  final double radius;

  /// De 0 (sin luz) a 1 (abierta del todo).
  final double open;
  final Color near;
  final Color far;
  final Paint _paint = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    for (final (reach, color) in [(3.4, far), (2.0, near)]) {
      canvas.drawCircle(
        center,
        radius * (1 + (reach - 1) * open),
        _paint..color = color.withValues(alpha: open.clamp(0, 1)),
      );
    }
  }

  @override
  bool shouldRepaint(_LightPainter old) =>
      old.center != center ||
      old.radius != radius ||
      old.open != open ||
      old.near != near ||
      old.far != far;
}

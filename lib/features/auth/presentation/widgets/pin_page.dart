import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show OrdinalSortKey;
import 'package:flutter/services.dart';

import 'package:inti/core/security/identity.dart';
import 'package:inti/core/theme/app_colors.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';

/// Marco de las pantallas de PIN: qué se pide, sobre el cielo, y el teclado
/// abajo, al alcance del pulgar.
///
/// El sol sube con cada dígito y se esconde si el PIN no era. En horizontal el
/// cielo va a la izquierda y el teclado a la derecha.
class PinPage extends StatelessWidget {
  const PinPage({
    required this.title,
    required this.message,
    required this.filled,
    required this.entry,
    super.key,
    this.step,
    this.bar,
    this.top,
    this.note,
  });

  /// "Paso 4 de 4", cuando es parte del registro.
  final String? step;
  final String title;
  final String message;

  /// Cuántos dígitos van escritos (ver [PinEntry.onFilled]).
  final int filled;

  /// [PinEntry].
  final Widget entry;

  /// Barra con volver o cerrar. Sin ella, [top] ocupa su lugar.
  final PreferredSizeWidget? bar;
  final Widget? top;

  /// Consejo bajo el teclado.
  final String? note;

  /// Pantalla tan baja que el teclado solo cabe al lado.
  static const double _short = 480;

  /// Ancho del teclado cuando no ocupa toda la pantalla.
  static const double _padWidth = 360;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final size = MediaQuery.sizeOf(context);
    final safe = MediaQuery.paddingOf(context);
    final beside = size.height < _short && size.width > size.height;

    final sky = ColoredBox(
      color: c.sky,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (bar == null) SizedBox(height: safe.top),
          Padding(
            padding: EdgeInsets.only(
              left: beside ? safe.left : _spare(size.width),
              right: beside ? 0 : _spare(size.width),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // El lector dice primero qué se pide; lo de arriba, después.
                if (top != null)
                  Semantics(
                    container: true,
                    explicitChildNodes: true,
                    sortKey: const OrdinalSortKey(1),
                    child: top,
                  ),
                Semantics(
                  container: true,
                  explicitChildNodes: true,
                  sortKey: const OrdinalSortKey(0),
                  child: _Heading(
                    step: step,
                    title: title,
                    message: message,
                    namesScreen: bar == null,
                  ),
                ),
              ],
            ),
          ),
          Expanded(child: _Sunrise(filled: filled)),
        ],
      ),
    );

    final pad = Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _padWidth + AppSpace.xxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: AppSpace.lg),
            entry,
            if (note != null)
              Padding(
                padding: AppSpace.side.copyWith(top: AppSpace.xs),
                child: Text(
                  note!,
                  textAlign: TextAlign.center,
                  style: AppTypography.small.copyWith(color: c.inkMuted),
                ),
              ),
            SizedBox(height: math.max(safe.bottom, AppSpace.sm)),
          ],
        ),
      ),
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      // Sin barra superior nadie más dice de qué color van la hora y la
      // batería.
      value: AppTheme.overlay(Theme.of(context).brightness),
      child: Scaffold(
        appBar: bar,
        body: beside
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: _FillOrScroll(child: sky)),
                  SizedBox(
                    width: math.min(size.width * 0.46, _padWidth) + safe.right,
                    child: SingleChildScrollView(
                      padding: EdgeInsets.only(right: safe.right),
                      child: pad,
                    ),
                  ),
                ],
              )
            // Con texto muy grande o pantallas muy bajas, todo se desplaza.
            : _FillOrScroll(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: sky),
                    pad,
                  ],
                ),
              ),
      ),
    );
  }

  static double _spare(double width) =>
      math.max(0, (width - AppSize.contentMax) / 2);
}

/// Ocupa el alto disponible y, si el contenido no cabe, se desplaza.
class _FillOrScroll extends StatelessWidget {
  const _FillOrScroll({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => CustomScrollView(
    physics: const ClampingScrollPhysics(),
    slivers: [SliverFillRemaining(hasScrollBody: false, child: child)],
  );
}

class _Heading extends StatelessWidget {
  const _Heading({
    required this.title,
    required this.message,
    required this.namesScreen,
    this.step,
  });

  final String? step;
  final String title;
  final String message;

  /// Sin barra, este título es lo que el lector dice al aparecer la pantalla.
  final bool namesScreen;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.gutter,
        AppSpace.xs,
        AppSpace.gutter,
        AppSpace.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (step != null)
            Text(
              step!,
              style: AppTypography.label.copyWith(color: c.onSkyMuted),
            ),
          Semantics(
            header: true,
            namesRoute: namesScreen ? true : null,
            child: Text(
              title,
              style: AppTypography.title.copyWith(color: c.ink),
            ),
          ),
          const SizedBox(height: AppSpace.xxs),
          Text(
            message,
            style: AppTypography.body.copyWith(color: c.onSkyMuted),
          ),
        ],
      ),
    );
  }
}

/// El paisaje del PIN: el sol asoma y sube con cada dígito.
class _Sunrise extends StatelessWidget {
  const _Sunrise({required this.filled});

  final int filled;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ExcludeSemantics(
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: 0.22 + 0.5 * filled / pinLength),
        duration: AppMotion.of(context, AppMotion.standard),
        curve: AppMotion.enter,
        builder: (context, level, child) =>
            CustomPaint(painter: _SunrisePainter(c, level), child: child),
        child: const SizedBox.expand(),
      ),
    );
  }
}

/// El alto depende de lo que sobre en la pantalla: el sol se ajusta a él y, si
/// no cabe entero, no sale.
class _SunrisePainter extends CustomPainter {
  const _SunrisePainter(this.colors, this.level);

  final AppColors colors;
  final double level;

  static const double _enough = 64;
  static const double _ground = 0.12;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.height < _enough) return;
    final c = colors;
    Terrace step(double reach, double bottom, Color color) =>
        Terrace(reach: reach, top: bottom + 0.16, bottom: bottom, color: color);
    LandscapePainter(
      LandscapeScene(
        sun: c.sun,
        sunX: 0.74,
        sunLevel: level,
        sunRadius: math.min(size.height * 0.14, size.width * 0.085),
        ground: c.ground,
        groundLevel: _ground,
        terraces: [
          step(0.2, _ground + 0.32, c.terraces[2]),
          step(0.38, _ground + 0.16, c.terraces[1]),
          step(0.56, _ground, c.terraces[0]),
        ],
      ),
    ).paint(canvas, size);
  }

  @override
  bool shouldRepaint(_SunrisePainter old) =>
      old.level != level || old.colors != colors;
}

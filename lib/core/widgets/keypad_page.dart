import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/busy.dart';
import 'package:inti/core/widgets/keypad.dart';
import 'package:inti/core/widgets/landscape.dart';
import 'package:inti/core/widgets/number_pad.dart';
import 'package:inti/core/widgets/page.dart';
import 'package:inti/core/widgets/page_bleed.dart';
import 'package:inti/core/widgets/step_switcher.dart';

/// Pantalla de monto: la cifra arriba sobre el cielo, los datos en el medio y
/// el teclado y el botón fijos abajo.
///
/// Al abrirla se ven la cifra, el teclado completo y el botón. Si no queda
/// lugar para los datos (un nombre largo, texto muy grande), la cifra se
/// desliza con ellos y el teclado se queda; mientras no se ve, sale en la
/// barra. Solo en una pantalla muy baja se desliza todo. En horizontal, la
/// cifra y los datos van a la izquierda y el teclado a la derecha.
class KeypadPage extends StatefulWidget {
  const KeypadPage({
    required this.title,
    required this.amount,
    required this.fields,
    required this.keypad,
    required this.action,
    super.key,
    this.titleWidget,
    this.belowAmount,
  });

  /// Cómo se llama la pantalla: lo dice el lector al abrirla, también cuando
  /// [titleWidget] ocupa su lugar.
  final String title;

  /// En lugar del título (elegir gasto o ingreso).
  final Widget? titleWidget;

  /// [AmountDisplay].
  final Widget amount;

  /// Bajo la cifra, todavía sobre el cielo (los billetes).
  final Widget? belowAmount;
  final List<Widget> fields;
  final Widget keypad;

  /// Botón principal ("Registrar gasto", "Revisar").
  final Widget action;

  @override
  State<KeypadPage> createState() => _KeypadPageState();
}

class _KeypadPageState extends State<KeypadPage> {
  /// Menos que esto y los datos no se alcanzan a leer.
  static const double _minFields = 104;

  /// En una tableta, los datos no se separan del teclado más que esto: lo que
  /// sobra se lo lleva el cielo.
  static const double _maxFields = 340;

  /// La cifra se fue con los datos: la barra dice cuánto va.
  bool _amountHidden = false;

  void _onScrolled(double offset, double skyHeight) {
    final hidden = offset > skyHeight * 0.6;
    if (hidden != _amountHidden) setState(() => _amountHidden = hidden);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final w = widget;
    final scaler = MediaQuery.textScalerOf(context);
    Widget sky({double extra = 0}) => BleedBox(
      color: c.sky,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(height: extra),
          w.amount,
          if (w.belowAmount != null)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpace.md),
              child: w.belowAmount,
            ),
        ],
      ),
    );
    final pad = Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpace.sm),
      child: w.keypad,
    );
    // En su propio lugar del marco: los avisos breves salen encima y nunca lo
    // tapan.
    final cta = AboveKeyboard(
      child: SafeArea(
        top: false,
        left: false,
        right: false,
        child: LayoutBuilder(
          builder: (context, box) => Padding(
            padding: contentGutter(context, box.maxWidth),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.gutter,
                AppSpace.xs,
                AppSpace.gutter,
                AppSpace.sm,
              ),
              child: w.action,
            ),
          ),
        ),
      ),
    );
    final size = MediaQuery.sizeOf(context);
    final amount = w.amount;
    final hiddenAmount = _amountHidden && amount is AmountDisplay
        ? amount.text
        : null;
    final bar = AppBar(
      backgroundColor: c.sky,
      leading: CloseButton(onPressed: () => unawaited(context.close())),
      centerTitle: w.titleWidget != null || context.isApple,
      title: Semantics(
        namesRoute: true,
        header: true,
        liveRegion: StepScope.of(context) ? true : null,
        label: w.title,
        explicitChildNodes: true,
        child: hiddenAmount != null
            ? ExcludeSemantics(child: Text(hiddenAmount, maxLines: 1))
            : w.titleWidget ??
                  ExcludeSemantics(child: Text(w.title, maxLines: 2)),
      ),
    );
    // Tan baja que el teclado solo cabe al lado.
    if (isShortLandscape(context)) {
      final safe = MediaQuery.paddingOf(context);
      return Scaffold(
        appBar: bar,
        bottomNavigationBar: cta,
        body: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              // La cámara corre los datos, pero el cielo llega al borde.
              child: PageBleed(
                insets: EdgeInsets.only(left: safe.left),
                // A la derecha está el teclado, no el borde del teléfono: con
                // el margen de la cámara, la barra de desplazamiento quedaba
                // encima de los datos y se llevaba los toques.
                child: MediaQuery.removePadding(
                  context: context,
                  removeRight: true,
                  child: _FieldList(
                    padding: EdgeInsets.only(left: safe.left),
                    onScrolled: (offset) =>
                        _onScrolled(offset, AppSize.button * 2),
                    children: [
                      sky(),
                      const SizedBox(height: AppSpace.xs),
                      ...w.fields,
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.only(right: safe.right),
              child: SizedBox(
                width: math.min(size.width * 0.42, 340),
                child: SingleChildScrollView(child: pad),
              ),
            ),
          ],
        ),
      );
    }
    return Scaffold(
      appBar: bar,
      bottomNavigationBar: cta,
      body: SafeArea(
        top: false,
        bottom: false,
        child: LayoutBuilder(
          builder: (context, box) {
            // En tabletas el contenido no se estira; el cielo sí.
            final gutter = EdgeInsets.symmetric(
              horizontal: math.max(0, (box.maxWidth - AppSize.contentMax) / 2),
            );

            // Lo que deja el teclado para el cielo y los datos.
            final rest = box.maxHeight - NumberPad.heightOf(context);
            final below = w.belowAmount == null
                ? 0.0
                : AppSize.touch + AppSpace.md;
            final figure =
                scaler.scale(22) +
                AmountDisplay.figureHeight(context) +
                AppSpace.md +
                below;
            // Un nombre largo o la letra grande hacen crecer el cielo. Si ya
            // no deja ver los datos, se desliza con ellos.
            final skyHeight = switch (amount) {
              final AmountDisplay a =>
                a.heightIn(context, box.maxWidth - gutter.horizontal) + below,
              _ => figure,
            };
            final fixedSky = rest - skyHeight >= _minFields;
            final spare = box.maxWidth > AppSize.contentMax
                ? math.max(0, rest - skyHeight - _maxFields).toDouble()
                : 0.0;
            return PageBleed(
              insets: gutter,
              // El teclado se queda abajo mientras deje ver la cifra.
              child: rest >= figure + AppSize.touch
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (fixedSky)
                          Padding(
                            padding: gutter,
                            child: sky(extra: spare),
                          ),
                        Expanded(
                          child: _FieldList(
                            padding: gutter.copyWith(
                              top: fixedSky ? AppSpace.xs : 0,
                            ),
                            onScrolled: (offset) =>
                                _onScrolled(fixedSky ? 0 : offset, skyHeight),
                            children: [
                              if (!fixedSky) ...[
                                sky(),
                                const SizedBox(height: AppSpace.xs),
                              ],
                              ...w.fields,
                            ],
                          ),
                        ),
                        Padding(padding: gutter, child: pad),
                      ],
                    )
                  : _FieldList(
                      padding: gutter,
                      onScrolled: (offset) => _onScrolled(offset, skyHeight),
                      children: [
                        sky(),
                        pad,
                        const SizedBox(height: AppSpace.xs),
                        ...w.fields,
                      ],
                    ),
            );
          },
        ),
      ),
    );
  }
}

/// Los datos entre la cifra y el teclado. En un teléfono pequeño caben dos
/// filas justas y nada decía que abajo siguen la categoría y la fecha: si hay
/// más, una línea lo separa del teclado y la barra de desplazamiento queda a la
/// vista.
class _FieldList extends StatefulWidget {
  const _FieldList({
    required this.padding,
    required this.children,
    required this.onScrolled,
  });

  final EdgeInsets padding;
  final List<Widget> children;
  final ValueChanged<double> onScrolled;

  @override
  State<_FieldList> createState() => _FieldListState();
}

class _FieldListState extends State<_FieldList> {
  final ScrollController _scroll = ScrollController();
  bool _overflows = false;
  bool _more = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  bool _measure(ScrollMetrics m, int depth) {
    // Las filas de chips también se desplazan, pero hacia el lado.
    if (depth != 0 || m.axis != Axis.vertical) return false;
    widget.onScrolled(m.pixels);
    final overflows = m.maxScrollExtent > AppSpace.xs;
    final more = m.extentAfter > AppSpace.xs;
    if (overflows != _overflows || more != _more) {
      setState(() {
        _overflows = overflows;
        _more = more;
      });
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    // Solo los datos: si envolviera también el teclado, cada tecla esperaría a
    // saber de quién es el toque antes de escribir.
    return TapToHideKeyboard(
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: (n) => _measure(n.metrics, n.depth),
        child: NotificationListener<ScrollUpdateNotification>(
          onNotification: (n) => _measure(n.metrics, n.depth),
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              border: Border(
                bottom: _more
                    ? BorderSide(color: context.colors.line)
                    : BorderSide.none,
              ),
            ),
            child: Scrollbar(
              controller: _scroll,
              thumbVisibility: _overflows,
              thickness: AppSpace.xxs,
              child: ListView(
                controller: _scroll,
                padding: widget.padding,
                children: widget.children,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

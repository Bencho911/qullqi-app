import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/busy.dart';
import 'package:inti/core/widgets/failure_in_sheet.dart';
import 'package:inti/core/widgets/keypad.dart';
import 'package:inti/core/widgets/landscape.dart';
import 'package:inti/core/widgets/number_pad.dart';
import 'package:inti/core/widgets/offline_note.dart';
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
///
/// Sin internet lo dice en la franja del pie. Lo que no se pudo hacer sale
/// debajo de los datos y no en el aviso breve, que se va solo. El aviso de lo
/// que se hizo antes puede llegar con ella abierta: sale encima del teclado y
/// no sobre sus teclas. Si ahí no cabe, espera a que se cierre.
class KeypadPage extends ConsumerStatefulWidget {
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
  ConsumerState<KeypadPage> createState() => _KeypadPageState();
}

class _KeypadPageState extends ConsumerState<KeypadPage> {
  /// Menos que esto y los datos no se alcanzan a leer.
  static const double _minFields = 104;

  /// Lo que puede medir un aviso breve con su botón, con la letra normal.
  static const double _maxToast = 170;

  /// En una tableta, los datos no se separan del teclado más que esto: lo que
  /// sobra se lo lleva el cielo.
  static const double _maxFields = 340;

  /// La cifra se fue con los datos: la barra dice cuánto va.
  bool _amountHidden = false;

  /// La falla sigue a la vista aunque se gire el teléfono.
  GlobalKey _failure = GlobalKey();

  static String? _digitsOf(KeypadPage page) => switch (page.keypad) {
    AmountKeypad(:final digits) => digits,
    _ => null,
  };

  @override
  void didUpdateWidget(KeypadPage old) {
    super.didUpdateWidget(old);
    // Con el lector o un teclado de verdad no hay un toque que quite la falla:
    // corregir el monto también dice que ya se leyó.
    if (_digitsOf(old) != _digitsOf(widget)) _failure = GlobalKey();
  }

  /// Los datos se movieron, con la cifra encima: mide [sky] y termina en [end].
  /// Se pierde de vista por arriba o, si un aviso deja poco lugar, por abajo.
  void _onScrolled(ScrollMetrics m, {required double sky, double end = 0}) {
    final hidden = m.pixels > sky * 0.6 || m.viewportDimension < end;
    if (hidden != _amountHidden) setState(() => _amountHidden = hidden);
  }

  /// [child] y debajo, si algo falló, qué no se pudo.
  ///
  /// Se quita al volver a tocar, así que nadie puede deslizarlo para leer el
  /// resto: con la letra muy grande, se ajusta entero al lugar que hay.
  Widget _withFailure(
    Widget child, {
    required bool crowded,
    EdgeInsets padding = EdgeInsets.zero,
  }) => LayoutBuilder(
    builder: (context, box) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, room) => Offstage(
              // La mitad de un control parece dañada: si no cabe uno, es
              // mejor nada por un momento. El lector sí llega a todos.
              offstage:
                  room.maxHeight < AppSize.touch &&
                  !MediaQuery.accessibleNavigationOf(context),
              child: child,
            ),
          ),
        ),
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: box.maxHeight),
          child: Padding(
            padding: padding,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: SizedBox(
                width: math.max(0, box.maxWidth - padding.horizontal),
                child: FailureInSheet(key: _failure, crowded: crowded),
              ),
            ),
          ),
        ),
      ],
    ),
  );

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
      child: ColoredBox(
        color: c.page,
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
      final padWidth = math.min(size.width * 0.42, 340).toDouble();
      final end = amount is AmountDisplay
          ? amount.figureEnd(context, size.width - padWidth - safe.horizontal)
          : 0.0;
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
                  // Lo de abajo ya lo cuida el pie.
                  removeBottom: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: _withFailure(
                          crowded: true,
                          padding: EdgeInsets.only(left: safe.left),
                          _FieldList(
                            padding: EdgeInsets.only(left: safe.left),
                            onScrolled: (m) => _onScrolled(
                              m,
                              sky: AppSize.button * 2,
                              end: end,
                            ),
                            children: [
                              sky(),
                              const SizedBox(height: AppSpace.xs),
                              ...w.fields,
                            ],
                          ),
                        ),
                      ),
                      // Con los datos y no sobre el botón: ahí le quitaría la
                      // última fila al teclado.
                      ?withOfflineNote(ref),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.only(right: safe.right),
              child: SizedBox(
                width: padWidth,
                child: SingleChildScrollView(child: pad),
              ),
            ),
          ],
        ),
      );
    }
    final toast = _maxToast * scaler.scale(1);
    return Scaffold(
      appBar: bar,
      bottomNavigationBar: withOfflineNote(ref, child: cta),
      // El aviso breve sale encima de lo que flota. Esto no se ve ni se toca:
      // le guarda su lugar al teclado.
      floatingActionButton: SizedBox(
        width: 1,
        height: NumberPad.heightOf(context),
      ),
      floatingActionButtonLocation: _OnKeypad(toast),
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
            final crowded = !_OnKeypad.fits(
              rest,
              above: MediaQuery.paddingOf(context).top + kToolbarHeight,
              toast: toast,
            );
            final below = w.belowAmount == null
                ? 0.0
                : AppSize.touch + AppSpace.md;
            // Un nombre largo o la letra grande hacen crecer el cielo. Si ya
            // no deja ver los datos, se desliza con ellos.
            final (skyHeight, end) = switch (amount) {
              final AmountDisplay a => (
                a.heightIn(context, box.maxWidth - gutter.horizontal) + below,
                a.figureEnd(context, box.maxWidth - gutter.horizontal),
              ),
              _ => (
                scaler.scale(22) +
                    AmountDisplay.figureHeight(context) +
                    AppSpace.md +
                    below,
                0.0,
              ),
            };
            return PageBleed(
              insets: gutter,
              // El teclado se queda abajo mientras se lea algo encima: si es la
              // pregunta y no la cifra, la barra dice cuánto va.
              child: rest >= _minFields
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: _withFailure(
                            crowded: crowded,
                            padding: gutter,
                            LayoutBuilder(
                              builder: (context, top) => _skyAndFields(
                                sky: sky,
                                skyHeight: skyHeight,
                                end: end,
                                // Con una falla a la vista queda menos.
                                room: top.maxHeight,
                                wide: box.maxWidth > AppSize.contentMax,
                                gutter: gutter,
                              ),
                            ),
                          ),
                        ),
                        Padding(padding: gutter, child: pad),
                      ],
                    )
                  : _withFailure(
                      crowded: crowded,
                      padding: gutter,
                      _FieldList(
                        padding: gutter,
                        onScrolled: (m) => _onScrolled(m, sky: skyHeight),
                        children: [
                          sky(),
                          pad,
                          const SizedBox(height: AppSpace.xs),
                          ...w.fields,
                        ],
                      ),
                    ),
            );
          },
        ),
      ),
    );
  }

  /// Lo que va sobre el teclado, en [room] de alto: la cifra fija y los datos
  /// debajo o, si no alcanzan a verse, todo junto.
  Widget _skyAndFields({
    required Widget Function({double extra}) sky,
    required double skyHeight,
    required double end,
    required double room,
    required bool wide,
    required EdgeInsets gutter,
  }) {
    final fixed = room - skyHeight >= _minFields;
    final spare = wide
        ? math.max(0, room - skyHeight - _maxFields).toDouble()
        : 0.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (fixed)
          Padding(
            padding: gutter,
            child: sky(extra: spare),
          ),
        Expanded(
          child: _FieldList(
            padding: gutter.copyWith(top: fixed ? AppSpace.xs : 0),
            onScrolled: (m) => fixed
                ? _onScrolled(m, sky: double.infinity)
                : _onScrolled(m, sky: skyHeight, end: end),
            children: [
              if (!fixed) ...[sky(), const SizedBox(height: AppSpace.xs)],
              ...widget.fields,
            ],
          ),
        ),
      ],
    );
  }
}

/// Donde está el teclado. Si encima no cabe un aviso de [toast] de alto (letra
/// al doble en un teléfono pequeño, o el teclado se desliza con los datos), al
/// pie, como en las demás pantallas.
@immutable
class _OnKeypad extends FloatingActionButtonLocation {
  const _OnKeypad(this.toast);

  final double toast;

  /// Si caben los datos y un aviso de [toast] de alto en lo que deja el
  /// teclado: [rest], con [above] de barra encima.
  static bool fits(
    double rest, {
    required double above,
    required double toast,
  }) => rest >= _KeypadPageState._minFields && above + rest >= toast;

  @override
  Offset getOffset(ScaffoldPrelayoutGeometry g) {
    final top = g.contentBottom - g.floatingActionButtonSize.height;
    final roomy = fits(top - g.contentTop, above: g.contentTop, toast: toast);
    return Offset(0, roomy ? top : g.contentBottom);
  }

  @override
  bool operator ==(Object other) => other is _OnKeypad && other.toast == toast;

  @override
  int get hashCode => toast.hashCode;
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
  final ValueChanged<ScrollMetrics> onScrolled;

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
    widget.onScrolled(m);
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

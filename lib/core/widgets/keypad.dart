import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/theme/palette.dart';
import 'package:inti/core/widgets/fields.dart';
import 'package:inti/core/widgets/landscape.dart';
import 'package:inti/core/widgets/page.dart';
import 'package:inti/core/widgets/page_bleed.dart';
import 'package:inti/core/widgets/pressable.dart';

/// Monto que se está escribiendo, sobre el cielo. El sol es el cursor: marca
/// dónde vas.
class AmountDisplay extends StatelessWidget {
  const AmountDisplay({
    required this.label,
    required this.digits,
    super.key,
    this.error,
    this.warning,
    this.note,
  });

  /// "¿Cuánto gastaste?".
  final String label;

  /// Lo escrito, sin formato.
  final String digits;

  /// Impide seguir ("Escribe cuánto fue").
  final String? error;

  /// Conviene saberlo, pero deja seguir.
  final String? warning;

  /// Dato de apoyo mientras no hay error ("Tienes $3.200.000").
  final String? note;

  /// Cuánto alto pide en [width]: la pregunta puede llevar un nombre largo.
  double heightIn(BuildContext context, double width) {
    final scaler = MediaQuery.textScalerOf(context);
    double heightOf(String text, TextStyle style, double width) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: Directionality.of(context),
        textScaler: scaler,
      )..layout(maxWidth: math.max(0, width));
      final height = painter.height;
      painter.dispose();
      return height;
    }

    final room = width - AppSpace.side.horizontal;
    final message = error ?? warning ?? note;
    return heightOf(label, AppTypography.strong, room) +
        scaler.scale(56) +
        AppSpace.md +
        (message == null
            ? 0
            : AppSpace.xs +
                  // Un error lleva su ícono al lado.
                  heightOf(message, AppTypography.label, room - AppSpace.lg));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final value = AmountInput.value(digits);
    final empty = digits.isEmpty;
    return Padding(
      padding: AppSpace.side.copyWith(bottom: AppSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppTypography.strong.copyWith(color: c.ink)),
          // El lector anuncia el monto completo cada vez que cambia.
          Semantics(
            liveRegion: true,
            label: empty ? 'Sin monto' : Cop.spoken(value),
            excludeSemantics: true,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Row(
                children: [
                  Text(
                    Cop.format(value),
                    style: AppTypography.display.copyWith(
                      color: empty ? c.onSkyMuted : c.ink,
                    ),
                  ),
                  const SizedBox(width: AppSpace.xxs + 2),
                  Container(width: 4, height: 40, color: c.sun),
                ],
              ),
            ),
          ),
          FieldMessage(help: note, error: error, warning: warning),
        ],
      ),
    );
  }
}

/// Teclado de montos: siempre a la vista en las pantallas de plata, para no
/// abrir y cerrar el del sistema.
class AmountKeypad extends StatefulWidget {
  const AmountKeypad({
    required this.digits,
    required this.onChanged,
    super.key,
  });

  final String digits;
  final ValueChanged<String> onChanged;

  @override
  State<AmountKeypad> createState() => _AmountKeypadState();
}

class _AmountKeypadState extends State<AmountKeypad> {
  /// Lo escrito hasta ahora mismo. Dos teclas seguidas pueden caer antes de
  /// que la pantalla se vuelva a dibujar: sin esto, 5 y 3 darían "3".
  late String _digits = widget.digits;

  @override
  void didUpdateWidget(AmountKeypad old) {
    super.didUpdateWidget(old);
    _digits = widget.digits;
  }

  void _press(String key) {
    final next = AmountInput.press(_digits, key);
    if (next == _digits) {
      Haptics.reject();
      return;
    }
    Haptics.select();
    _digits = next;
    widget.onChanged(next);
  }

  @override
  Widget build(BuildContext context) => NumberPad(
    label: 'Teclado numérico',
    bottomLeft: '000',
    onKey: _press,
    onClear: () {
      Haptics.commit();
      _digits = '';
      widget.onChanged('');
    },
  );
}

/// Teclado numérico base (montos y PIN): 1–9, una tecla extra abajo a la
/// izquierda, 0 y borrar.
class NumberPad extends StatelessWidget {
  const NumberPad({
    required this.label,
    required this.onKey,
    super.key,
    this.bottomLeft,
    this.onClear,
    this.enabled = true,
  });

  /// Nombre del teclado para el lector de pantalla.
  final String label;

  /// Recibe '0'–'9', [bottomLeft] o 'del'.
  final ValueChanged<String> onKey;

  /// Tecla extra (p. ej. '000'); `null` la deja vacía.
  final String? bottomLeft;

  /// Borra todo. Con el dedo, mantener presionado borrar quita de a uno; con
  /// lector de pantalla, limpia de una vez.
  final VoidCallback? onClear;
  final bool enabled;

  /// Alto de una tecla: crece con el texto y se compacta en pantallas bajas,
  /// sin bajar del mínimo táctil.
  static double keyHeight(BuildContext context) {
    final scaled = MediaQuery.textScalerOf(context).scale(28) + AppSpace.lg;
    final short = MediaQuery.sizeOf(context).height < 720;
    return scaled.clamp(AppSize.touch, short ? AppSize.touch : 68).toDouble();
  }

  /// Alto total del teclado.
  static double heightOf(BuildContext context) => keyHeight(context) * 4;

  @override
  Widget build(BuildContext context) {
    final keys = [
      '1', '2', '3', //
      '4', '5', '6', //
      '7', '8', '9', //
      bottomLeft ?? '', '0', 'del',
    ];
    final height = keyHeight(context);
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: label,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var r = 0; r < keys.length; r += 3)
            Row(
              children: [
                for (var i = r; i < r + 3; i++)
                  Expanded(
                    child: SizedBox(
                      height: height,
                      child: keys[i].isEmpty
                          ? null
                          : _Key(
                              label: keys[i],
                              onTap: enabled ? () => onKey(keys[i]) : null,
                              onClear: keys[i] == 'del' && enabled
                                  ? onClear
                                  : null,
                            ),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _Key extends StatefulWidget {
  const _Key({required this.label, required this.onTap, this.onClear});

  final String label;
  final VoidCallback? onTap;

  /// Borrar todo, para quien usa lector de pantalla.
  final VoidCallback? onClear;

  @override
  State<_Key> createState() => _KeyState();
}

class _KeyState extends State<_Key> {
  bool _pressed = false;
  Timer? _repeat;

  void _set({required bool pressed}) {
    if (mounted && _pressed != pressed) setState(() => _pressed = pressed);
  }

  @override
  void dispose() {
    _repeat?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final w = widget;
    final isDelete = w.label == 'del';
    return Semantics(
      container: true,
      button: true,
      enabled: w.onTap != null,
      label: switch (w.label) {
        'del' when w.onClear != null =>
          'Borrar último dígito. Mantén presionado para borrar todo',
        'del' => 'Borrar último dígito',
        '000' => 'Tres ceros',
        _ => w.label,
      },
      onTap: w.onTap,
      onLongPress: isDelete ? w.onClear : null,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        // Al bajar el dedo, no al soltar: si el pulgar resbala dentro de la
        // tecla, la cifra igual queda escrita.
        onTapDown: w.onTap == null
            ? null
            : (_) {
                _set(pressed: true);
                w.onTap!();
              },
        onTapUp: (_) => _set(pressed: false),
        onTapCancel: () => _set(pressed: false),
        onLongPressStart: !isDelete || w.onTap == null
            ? null
            : (_) {
                _set(pressed: true);
                _repeat = Timer.periodic(
                  const Duration(milliseconds: 90),
                  (_) => w.onTap?.call(),
                );
              },
        onLongPressEnd: !isDelete
            ? null
            : (_) {
                _repeat?.cancel();
                _set(pressed: false);
              },
        child: Center(
          child: AnimatedContainer(
            duration: AppMotion.of(context, AppMotion.press),
            width: double.infinity,
            height: double.infinity,
            margin: const EdgeInsets.all(2),
            decoration: ShapeDecoration(
              color: _pressed
                  ? c.softPressed
                  : c.softPressed.withValues(alpha: 0),
              shape: const StadiumBorder(),
            ),
            alignment: Alignment.center,
            child: isDelete
                ? Icon(AppIcons.backspace, color: c.ink, size: AppSize.iconLg)
                // En una pantalla baja la tecla no puede crecer con la letra:
                // el número se ajusta en vez de cortarse.
                : FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      w.label,
                      style: AppTypography.title.copyWith(
                        color: w.onTap == null ? c.inkMuted : c.ink,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0,
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// Un billete colombiano: en Colombia el color dice cuánto vale antes de leer
/// el número.
@immutable
class Banknote {
  const Banknote(this.value, this.color);

  /// En pesos.
  final int value;
  final Color color;

  static const List<Banknote> all = [
    Banknote(2000, Palette.billete2),
    Banknote(5000, Palette.billete5),
    Banknote(10000, Palette.billete10),
    Banknote(20000, Palette.billete20),
    Banknote(50000, Palette.billete50),
    Banknote(100000, Palette.billete100),
  ];
}

/// Suma billetes de un toque: la forma más rápida de anotar lo que se pagó
/// en efectivo.
class BanknoteBar extends StatelessWidget {
  const BanknoteBar({
    required this.onAdd,
    super.key,
    this.padding = AppSpace.side,
  });

  /// Recibe el valor del billete tocado.
  final ValueChanged<int> onAdd;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(10) / 10;
    final notes = [
      for (final b in Banknote.all)
        _BanknoteKey(
          note: b,
          onTap: () {
            Haptics.select();
            onAdd(b.value);
          },
        ),
    ];
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: 'Sumar billetes',
      child: LayoutBuilder(
        builder: (context, box) {
          // Si no caben los seis, la fila se desliza en vez de apretarse.
          final slot = (box.maxWidth - padding.horizontal - 5 * 6) / 6;
          if (slot >= 46 * scale) {
            return Padding(
              padding: padding,
              child: Row(
                spacing: 6,
                children: [for (final b in notes) Expanded(child: b)],
              ),
            );
          }
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: padding,
            child: Row(
              spacing: 6,
              children: [
                for (final b in notes) SizedBox(width: 56 * scale, child: b),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _BanknoteKey extends StatelessWidget {
  const _BanknoteKey({required this.note, required this.onTap});

  final Banknote note;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      color: note.color,
      // Un billete se sostiene: esquina curva leve, no cápsula.
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(10)),
      ),
      semanticLabel: 'Sumar ${Cop.spoken(note.value)}',
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppSize.touch),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              '${note.value ~/ 1000}',
              style: AppTypography.amount.copyWith(
                color: Palette.white,
                height: 1.1,
              ),
            ),
            Text(
              'mil',
              style: AppTypography.micro.copyWith(
                color: Palette.white,
                height: 1.1,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Pantalla de monto: la cifra arriba sobre el cielo, los datos en el medio y
/// el teclado y el botón fijos abajo.
///
/// Al abrirla se ven la cifra, el teclado completo y el botón. Si no queda
/// lugar para los datos (un nombre largo, texto muy grande), la cifra se
/// desliza con ellos y el teclado se queda; solo en una pantalla muy baja se
/// desliza todo. En horizontal, la cifra y los datos van a la izquierda y el
/// teclado a la derecha.
class KeypadPage extends StatelessWidget {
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

  final String title;

  /// En lugar del título (elegir gasto o ingreso).
  final Widget? titleWidget;

  /// [AmountDisplay].
  final Widget amount;

  /// Bajo la cifra, todavía sobre el cielo (los billetes).
  final Widget? belowAmount;
  final List<Widget> fields;
  final Widget keypad;

  /// Botón principal ("Guardar gasto", "Revisar").
  final Widget action;

  /// Menos que esto y los datos no se alcanzan a leer.
  static const double _minFields = 104;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final scaler = MediaQuery.textScalerOf(context);
    final sky = BleedBox(
      color: c.sky,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          amount,
          if (belowAmount != null)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpace.md),
              child: belowAmount,
            ),
        ],
      ),
    );
    final pad = Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpace.sm),
      child: keypad,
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
              child: action,
            ),
          ),
        ),
      ),
    );
    final size = MediaQuery.sizeOf(context);
    final bar = AppBar(
      backgroundColor: c.sky,
      leading: const CloseButton(),
      centerTitle: titleWidget != null || context.isApple,
      title: titleWidget ?? Text(title, maxLines: 2),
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
                child: ListView(
                  padding: EdgeInsets.only(left: safe.left),
                  children: [
                    sky,
                    const SizedBox(height: AppSpace.xs),
                    ...fields,
                  ],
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
      body: TapToHideKeyboard(
        child: SafeArea(
          top: false,
          bottom: false,
          child: LayoutBuilder(
            builder: (context, box) {
              // En tabletas el contenido no se estira; el cielo sí.
              final gutter = EdgeInsets.symmetric(
                horizontal: math.max(
                  0,
                  (box.maxWidth - AppSize.contentMax) / 2,
                ),
              );

              // Lo que deja el teclado para el cielo y los datos.
              final rest = box.maxHeight - NumberPad.heightOf(context);
              final below = belowAmount == null
                  ? 0
                  : AppSize.touch + AppSpace.md;
              final figure =
                  scaler.scale(22) +
                  math.min(scaler.scale(56), 84) +
                  AppSpace.lg +
                  below;
              // Un nombre largo o la letra grande hacen crecer el cielo. Si ya
              // no deja ver los datos, se desliza con ellos.
              final skyHeight = switch (amount) {
                final AmountDisplay a =>
                  a.heightIn(context, box.maxWidth - gutter.horizontal) + below,
                _ => figure,
              };
              final fixedSky = rest - skyHeight >= _minFields;
              return PageBleed(
                insets: gutter,
                // El teclado se queda abajo mientras deje ver la cifra.
                child: rest >= figure + AppSize.touch
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (fixedSky) Padding(padding: gutter, child: sky),
                          Expanded(
                            child: _FieldList(
                              padding: gutter.copyWith(
                                top: fixedSky ? AppSpace.xs : 0,
                              ),
                              children: [
                                if (!fixedSky) ...[
                                  sky,
                                  const SizedBox(height: AppSpace.xs),
                                ],
                                ...fields,
                              ],
                            ),
                          ),
                          Padding(padding: gutter, child: pad),
                        ],
                      )
                    : ListView(
                        padding: gutter,
                        children: [
                          sky,
                          pad,
                          const SizedBox(height: AppSpace.xs),
                          ...fields,
                        ],
                      ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Los datos entre la cifra y el teclado. En un teléfono pequeño caben dos
/// filas justas y nada decía que abajo siguen la categoría y la fecha: si hay
/// más, lo último se desvanece y la barra de desplazamiento queda a la vista.
class _FieldList extends StatefulWidget {
  const _FieldList({required this.padding, required this.children});

  final EdgeInsets padding;
  final List<Widget> children;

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
    final page = context.colors.page;
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (n) => _measure(n.metrics, n.depth),
      child: NotificationListener<ScrollUpdateNotification>(
        onNotification: (n) => _measure(n.metrics, n.depth),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Scrollbar(
              controller: _scroll,
              thumbVisibility: _overflows,
              thickness: AppSpace.xxs,
              child: ListView(
                controller: _scroll,
                padding: widget.padding,
                children: widget.children,
              ),
            ),
            if (_more)
              Align(
                alignment: Alignment.bottomCenter,
                child: IgnorePointer(
                  child: Container(
                    height: AppSpace.xl,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [page.withValues(alpha: 0), page],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

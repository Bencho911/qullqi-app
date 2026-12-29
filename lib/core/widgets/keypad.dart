import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/money/currency.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/theme/palette.dart';
import 'package:inti/core/widgets/fields.dart';
import 'package:inti/core/widgets/number_pad.dart';
import 'package:inti/core/widgets/pressable.dart';

/// Monto que se está escribiendo, sobre el cielo. El sol es el cursor: marca
/// dónde vas.
class AmountDisplay extends StatelessWidget {
  const AmountDisplay({
    required this.label,
    required this.digits,
    super.key,
    this.currency = Currency.cop,
    this.error,
    this.warning,
    this.note,
  });

  /// "¿Cuánto gastaste?".
  final String label;

  /// Lo escrito, sin formato.
  final String digits;

  /// En qué moneda se escribe: una cuenta en dólares se lleva en dólares.
  final Currency currency;

  /// Impide seguir ("Escribe cuánto fue").
  final String? error;

  /// Conviene saberlo, pero deja seguir.
  final String? warning;

  /// Dato de apoyo mientras no hay error ("Tienes $3.200.000").
  final String? note;

  /// La cifra como se ve: "$85.400", "USD 20,50".
  String get text => currency.isHome
      ? Cop.format(AmountInput.value(digits))
      : '${currency.code} ${AmountInput.shown(digits)}';

  String get _spoken => digits.isEmpty
      ? 'Sin monto'
      : currency.isHome
      ? Cop.spoken(AmountInput.value(digits))
      : '${AmountInput.shown(digits)} ${currency.label.toLowerCase()}';

  /// La cifra ya mide 56 puntos: con la letra del sistema al doble taparía los
  /// datos de abajo, así que crece solo un poco. La pregunta sí crece toda.
  static TextScaler _figureScaler(BuildContext context) => TextScaler.linear(
    math.min(MediaQuery.textScalerOf(context).scale(10) / 10, 1.2),
  );

  /// Cuánto mide la cifra sola.
  static double figureHeight(BuildContext context) =>
      _figureScaler(context).scale(56);

  static double _heightOf(
    BuildContext context,
    String text,
    TextStyle style,
    double width,
  ) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: math.max(0, width));
    final height = painter.height;
    painter.dispose();
    return height;
  }

  /// Hasta dónde baja la cifra en [width]: encima va la pregunta, que puede
  /// llevar un nombre largo.
  double figureEnd(BuildContext context, double width) =>
      _heightOf(
        context,
        label,
        AppTypography.strong,
        width - AppSpace.side.horizontal,
      ) +
      figureHeight(context);

  /// Cuánto alto pide en [width].
  double heightIn(BuildContext context, double width) {
    final message = error ?? warning ?? note;
    return figureEnd(context, width) +
        AppSpace.md +
        (message == null
            ? 0
            : AppSpace.xs +
                  _heightOf(
                    context,
                    message,
                    AppTypography.label,
                    // Un error lleva su ícono al lado.
                    width - AppSpace.side.horizontal - AppSpace.lg,
                  ));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: AppSpace.side.copyWith(bottom: AppSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            semanticsLabel: Cop.spokenIn(label),
            style: AppTypography.strong.copyWith(color: c.ink),
          ),
          // El lector anuncia el monto completo cada vez que cambia.
          Semantics(
            liveRegion: true,
            label: _spoken,
            excludeSemantics: true,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Row(
                children: [
                  Text(
                    text,
                    textScaler: _figureScaler(context),
                    style: AppTypography.display.copyWith(
                      color: digits.isEmpty ? c.onSkyMuted : c.ink,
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
    this.currency = Currency.cop,
  });

  final String digits;
  final ValueChanged<String> onChanged;

  /// Los pesos se escriben de a miles; las demás monedas, con centavos.
  final Currency currency;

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

  bool _press(String key) {
    final next = AmountInput.press(_digits, key);
    if (next == _digits) {
      Haptics.reject();
      return false;
    }
    Haptics.select();
    _digits = next;
    widget.onChanged(next);
    return true;
  }

  @override
  Widget build(BuildContext context) => NumberPad(
    label: 'Teclado numérico',
    bottomLeft: widget.currency.isHome ? '000' : ',',
    onKey: _press,
    onClear: () {
      Haptics.commit();
      _digits = '';
      widget.onChanged('');
    },
  );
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

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/notice.dart';

/// Dice dentro de una hoja, o de una pantalla de monto, lo que no se pudo hacer
/// con ella al frente. El aviso breve sale en la pantalla de atrás: con la hoja
/// encima, ni se ve ni se oye; y sobre un teclado de números lo taparía.
class FailureInSheet extends StatefulWidget {
  const FailureInSheet({super.key, this.crowded = false});

  /// En esta pantalla no hay dónde poner el aviso breve sin tapar algo que se
  /// está tocando (un teclado de números hasta el borde).
  final bool crowded;

  static final List<_FailureInSheetState> _open = [];

  /// Lo dice en la hoja que está al frente, con su salida si la tiene
  /// ("Deshacer"). `false` si no hay ninguna.
  static bool tell(
    String message, {
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    final sheet = _open
        .where((s) => ModalRoute.of(s.context)?.isCurrent ?? false)
        .lastOrNull;
    sheet?._say(message, actionLabel, onAction);
    return sheet != null;
  }

  /// Lo que está al frente y no deja mostrar el aviso breve, si hay: una hoja,
  /// que lo tapa, o una pantalla [crowded]. Las demás pantallas de monto lo
  /// muestran ellas mismas.
  static ModalRoute<void>? get covering => _open
      .map((s) => (ModalRoute.of(s.context), s.widget.crowded))
      .where((s) => (s.$1?.isCurrent ?? false) && (s.$1 is PopupRoute || s.$2))
      .lastOrNull
      ?.$1;

  @override
  State<FailureInSheet> createState() => _FailureInSheetState();
}

class _FailureInSheetState extends State<FailureInSheet> {
  String? _message;
  String? _actionLabel;
  VoidCallback? _onAction;

  /// Cuántas van. La misma falla otra vez es un nodo nuevo, y el lector la
  /// repite.
  int _count = 0;

  void _say(String message, String? actionLabel, VoidCallback? onAction) =>
      setState(() {
        _message = message;
        _actionLabel = actionLabel;
        _onAction = onAction;
        _count++;
      });

  void _act() {
    final onAction = _onAction;
    setState(() => _message = null);
    onAction?.call();
  }

  /// La que estaba a la vista al poner el dedo.
  int? _read;

  /// Al volver a tocar ya se leyó: se quita, y deja libre lo que se va a
  /// corregir. Es al levantar el dedo: al ponerlo, lo que hay debajo se
  /// acomodaría a mitad del toque y el toque se perdería.
  void _onPointer(PointerEvent event) {
    if (event is PointerDownEvent) {
      _read = _isReadBy(event) ? _count : null;
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      // Una que salió con este mismo toque se queda.
      if (_read == _count) setState(() => _message = null);
      _read = null;
    }
  }

  bool _isReadBy(PointerDownEvent event) {
    // Con la app bloqueada está tapada: todavía nadie la ha leído.
    if (_message == null || !TickerMode.valuesOf(context).enabled) return false;
    if (_onAction == null) return true;
    // Su botón sí se alcanza a tocar.
    final box = context.findRenderObject()! as RenderBox;
    final at = box.globalToLocal(event.position);
    return !(Offset.zero & box.size).contains(at);
  }

  @override
  void initState() {
    super.initState();
    FailureInSheet._open.add(this);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
  }

  @override
  void dispose() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    FailureInSheet._open.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _message == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(bottom: AppSpace.sm),
          child: InlineNotice(
            key: ValueKey(_count),
            title: _message!,
            tone: MessageTone.danger,
            live: true,
            actionLabel: _actionLabel,
            onAction: _onAction == null ? null : _act,
          ),
        );
}

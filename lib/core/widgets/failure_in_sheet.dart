import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/notice.dart';

/// Dice dentro de una hoja lo que no se pudo hacer con ella abierta. El aviso
/// breve sale en la pantalla de atrás: con la hoja encima, ni se ve ni se oye.
class FailureInSheet extends StatefulWidget {
  const FailureInSheet({super.key});

  static final List<_FailureInSheetState> _open = [];

  /// Lo dice en la hoja que está al frente. `false` si no hay ninguna.
  static bool tell(String message) {
    final sheet = _open
        .where((s) => ModalRoute.of(s.context)?.isCurrent ?? false)
        .lastOrNull;
    sheet?._say(message);
    return sheet != null;
  }

  @override
  State<FailureInSheet> createState() => _FailureInSheetState();
}

class _FailureInSheetState extends State<FailureInSheet> {
  String? _message;

  /// Cuántas van. La misma falla otra vez es un nodo nuevo, y el lector la
  /// repite.
  int _count = 0;

  void _say(String message) => setState(() {
    _message = message;
    _count++;
  });

  /// Al volver a tocar ya se leyó: se quita, y deja libre lo que se va a
  /// corregir.
  void _onPointer(PointerEvent event) {
    if (event is! PointerDownEvent || _message == null) return;
    setState(() => _message = null);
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
          ),
        );
}

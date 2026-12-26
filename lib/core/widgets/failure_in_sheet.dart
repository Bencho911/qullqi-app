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

  void _say(String message) => setState(() => _message = message);

  @override
  void initState() {
    super.initState();
    FailureInSheet._open.add(this);
  }

  @override
  void dispose() {
    FailureInSheet._open.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _message == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(bottom: AppSpace.sm),
          child: InlineNotice(
            title: _message!,
            tone: MessageTone.danger,
            live: true,
          ),
        );
}

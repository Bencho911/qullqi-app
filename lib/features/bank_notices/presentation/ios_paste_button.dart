import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// El botón «Pegar» de iPhone, para el aviso del banco que faltó: pega sin que
/// el teléfono pregunte. Con `Clipboard.getData` iOS pregunta cada vez.
///
/// Lo dibuja iOS (`ios/Runner/BankNotices/PasteButton.swift`): el texto, el
/// color y el tamaño de la letra son los del teléfono. En Android no ocupa
/// lugar, porque ahí pegar no pregunta. Solo entrega el texto; guardarlo es
/// aparte.
class IosPasteButton extends StatefulWidget {
  const IosPasteButton({required this.onPasted, super.key});

  final ValueChanged<String> onPasted;

  @override
  State<IosPasteButton> createState() => _IosPasteButtonState();
}

class _IosPasteButtonState extends State<IosPasteButton> {
  static const _view = 'co.inti.app/pegar';

  MethodChannel? _channel;

  void _listen(int id) {
    _channel = MethodChannel('$_view/$id')
      ..setMethodCallHandler((call) async {
        final text = call.arguments;
        if (call.method == 'pegado' && text is String && mounted) {
          widget.onPasted(text);
        }
      });
  }

  @override
  void dispose() {
    _channel?.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (defaultTargetPlatform != TargetPlatform.iOS) {
      return const SizedBox.shrink();
    }
    return SizedBox(
      height: 48,
      child: UiKitView(viewType: _view, onPlatformViewCreated: _listen),
    );
  }
}

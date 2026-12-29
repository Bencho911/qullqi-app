import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inti/core/widgets/toast.dart';
import 'package:share_plus/share_plus.dart';

/// Saca un texto o un archivo de la app. Es una interfaz para poder probar
/// sin abrir la hoja del sistema.
abstract interface class ShareService {
  /// Abre la hoja de compartir del teléfono. Devuelve `false` si no hay una:
  /// entonces el texto queda copiado.
  Future<bool> text(String text, {String? subject, Rect? origin});

  /// Comparte [content] como archivo [name]. Mismo resultado que [text].
  Future<bool> file(
    String content, {
    required String name,
    required String mimeType,
    Rect? origin,
  });
}

/// Hoja de compartir de iOS y Android: WhatsApp, correo, guardar en archivos.
class DeviceShare implements ShareService {
  const DeviceShare();

  @override
  Future<bool> text(String text, {String? subject, Rect? origin}) async {
    await SharePlus.instance.share(
      ShareParams(text: text, subject: subject, sharePositionOrigin: origin),
    );
    return true;
  }

  @override
  Future<bool> file(
    String content, {
    required String name,
    required String mimeType,
    Rect? origin,
  }) async {
    await SharePlus.instance.share(
      ShareParams(
        files: [
          XFile.fromData(
            // Con marca de UTF-8, Excel abre bien las tildes de un CSV.
            utf8.encode(mimeType == 'text/csv' ? '\uFEFF$content' : content),
            mimeType: mimeType,
          ),
        ],
        fileNameOverrides: [name],
        subject: name,
        sharePositionOrigin: origin,
      ),
    );
    return true;
  }
}

/// Sin hoja del sistema (pruebas, escritorio): copia.
class CopyInstead implements ShareService {
  const CopyInstead();

  @override
  Future<bool> text(String text, {String? subject, Rect? origin}) async {
    await Clipboard.setData(ClipboardData(text: text));
    return false;
  }

  @override
  Future<bool> file(
    String content, {
    required String name,
    required String mimeType,
    Rect? origin,
  }) => text(content);
}

final shareServiceProvider = Provider<ShareService>(
  (ref) => const CopyInstead(),
);

/// En iPad la hoja sale del botón que la abrió.
Rect? _originOf(BuildContext context) {
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.hasSize) return null;
  return box.localToGlobal(Offset.zero) & box.size;
}

/// Comparte [text]. Si el teléfono no tiene hoja de compartir, queda copiado y
/// se avisa con [copied] ("Copiamos el enlace"). Devuelve `false` si no se
/// pudo, y ya lo dijo.
Future<bool> shareText(
  BuildContext context,
  WidgetRef ref,
  String text, {
  required String copied,
  String? subject,
}) async {
  final share = ref.read(shareServiceProvider);
  try {
    final shown = await share.text(
      text,
      subject: subject,
      origin: _originOf(context),
    );
    if (!shown && context.mounted) showToast(context, copied);
    return true;
  } on Object {
    if (context.mounted) {
      showToast(
        context,
        'No pudimos abrir las opciones para compartir. Intenta de nuevo.',
        kind: ToastKind.failed,
      );
    }
    return false;
  }
}

/// Comparte un archivo (un CSV para el contador, una copia de tus datos).
Future<void> shareFile(
  BuildContext context,
  WidgetRef ref,
  String content, {
  required String name,
  required String mimeType,
  required String copied,
}) async {
  final share = ref.read(shareServiceProvider);
  try {
    final shown = await share.file(
      content,
      name: name,
      mimeType: mimeType,
      origin: _originOf(context),
    );
    if (!shown && context.mounted) showToast(context, copied);
  } on Object {
    if (!context.mounted) return;
    showToast(
      context,
      'No pudimos preparar el archivo. Intenta de nuevo.',
      kind: ToastKind.failed,
    );
  }
}

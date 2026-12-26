import 'dart:async';

import 'package:flutter/widgets.dart';

import 'package:inti/core/widgets/widgets.dart';

/// Confirma algo que ya pasó y ofrece deshacerlo. Si deshacer falla, [failed]
/// dice en qué quedó.
void showUndoable(
  BuildContext context,
  String message, {
  required Future<void> Function() undo,
  required String failed,
}) => showToast(
  context,
  message,
  actionLabel: 'Deshacer',
  onAction: () => unawaited(runOrExplain(context, undo, failed: failed)),
);

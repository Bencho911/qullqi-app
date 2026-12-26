import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/notifications/data/dismissed_notices.dart';
import 'package:inti/features/notifications/domain/notice.dart';

/// Da por visto un aviso que no se va solo, y deja deshacerlo.
Future<void> dismissNotice(
  BuildContext context,
  WidgetRef ref, {
  required String id,
  required NoticeDismissal how,
}) async {
  final dismissed = ref.read(dismissedNoticesProvider.notifier);
  await changeAndTell(
    context,
    () => dismissed.add(id),
    done: how.done,
    undo: () => dismissed.remove(id),
    undone: how.undone,
    failed: 'No pudimos guardarlo. El aviso sigue aquí.',
  );
}

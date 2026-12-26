import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/storage/stored_set.dart';

/// Avisos que la persona dio por resueltos sin que cambiara nada en sus datos:
/// "fueron dos compras", "ya sé que vence" (ver `NoticeDismissal`).
///
/// Vale en toda la app: el movimiento deja de preguntar y el teléfono deja de
/// recordarlo.
final dismissedNoticesProvider =
    NotifierProvider<DismissedNoticesNotifier, Set<String>>(
      DismissedNoticesNotifier.new,
    );

class DismissedNoticesNotifier extends StoredSet {
  DismissedNoticesNotifier() : super('notices_dismissed');
}

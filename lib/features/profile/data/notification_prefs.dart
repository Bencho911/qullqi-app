import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/storage/prefs.dart';
import 'package:inti/features/notifications/domain/notice.dart';

export 'package:inti/features/notifications/domain/notice.dart' show NoticeKind;

/// Avisos encendidos. Por defecto todos; se recuerda en el teléfono.
/// Los avisos de seguridad no se pueden apagar.
final noticePrefsProvider =
    NotifierProvider<NoticePrefsNotifier, Set<NoticeKind>>(
      NoticePrefsNotifier.new,
    );

/// Los tipos de aviso que aplican: sin negocio, los de facturas no existen.
List<NoticeKind> noticeKindsFor({required bool hasBusiness}) => [
  for (final k in NoticeKind.values)
    if (hasBusiness || (k != NoticeKind.invoices && k != NoticeKind.reconcile))
      k,
];

class NoticePrefsNotifier extends Notifier<Set<NoticeKind>> {
  static const _key = 'notices_off';

  @override
  Set<NoticeKind> build() {
    final off =
        ref.read(sharedPreferencesProvider).getStringList(_key) ?? const [];
    return NoticeKind.values.where((k) => !off.contains(k.name)).toSet();
  }

  Future<void> toggle(NoticeKind kind, {required bool on}) async {
    state = on ? {...state, kind} : ({...state}..remove(kind));
    await ref.read(sharedPreferencesProvider).setStringList(_key, [
      for (final k in NoticeKind.values)
        if (!state.contains(k)) k.name,
    ]);
  }
}

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/api/server_copy.dart';
import 'package:inti/core/data/one_step.dart';
import 'package:inti/core/storage/prefs.dart';
import 'package:inti/features/notifications/domain/notice.dart';

export 'package:inti/features/notifications/domain/notice.dart' show NoticeKind;

/// Avisos encendidos. Por defecto todos. Los que apaga siguen a la persona a
/// otro teléfono. Los avisos de seguridad no se pueden apagar.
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

  ServerCopy? get _copy => ref.read(serverCopyProvider);

  /// Lo que falta por guardar, en el orden en que se tocó.
  final InLine _line = InLine();
  int _saving = 0;

  @override
  Set<NoticeKind> build() {
    if (_copy case final copy?) {
      ref.onDispose(
        copy.listen(ServerList.settings, () {
          // Lo que se acaba de tocar es más nuevo que lo que va llegando.
          if (_saving == 0) state = _saved();
        }),
      );
    }
    return _saved();
  }

  /// Los nombres de los apagados.
  List<String> _off() => switch (_copy) {
    final copy? =>
      (copy.only(ServerList.settings)?['noticesOff'] as List? ?? const [])
          .cast<String>(),
    null => ref.read(sharedPreferencesProvider).getStringList(_key) ?? const [],
  };

  Set<NoticeKind> _saved() {
    final off = _off();
    return NoticeKind.values.where((k) => !off.contains(k.name)).toSet();
  }

  /// Se ve de una vez. Falla, y vuelve a como estaba, si no se pudo guardar.
  Future<void> toggle(NoticeKind kind, {required bool on}) async {
    state = on ? {...state, kind} : ({...state}..remove(kind));
    List<String> off() => [
      // Los de una versión más nueva de Inti, en otro teléfono, se respetan.
      ..._off().where((k) => !NoticeKind.values.asNameMap().containsKey(k)),
      for (final k in NoticeKind.values)
        if (!state.contains(k)) k.name,
    ];
    final copy = _copy;
    if (copy == null) {
      await ref.read(sharedPreferencesProvider).setStringList(_key, off());
      return;
    }
    _saving++;
    try {
      await _line.run(
        () => copy.change('PATCH', '/me/settings', body: {'noticesOff': off()}),
      );
    } finally {
      if (--_saving == 0 && ref.mounted) state = _saved();
    }
  }
}

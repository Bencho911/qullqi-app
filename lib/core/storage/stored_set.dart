import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/api/server_copy.dart';
import 'package:inti/core/storage/prefs.dart';

/// Un conjunto de claves que se recuerda: lo que la persona ya respondió (un
/// aviso, un cobro, un pago) y no hay que volver a preguntarle.
///
/// Con el servidor, las respuestas siguen a la persona a otro teléfono: primero
/// quedan allá y después aquí. Así, si no se pudieron guardar, la pantalla
/// puede decir "el aviso sigue aquí" y es cierto.
abstract class StoredSet extends Notifier<Set<String>> {
  StoredSet(this.storageKey, {this.keep = 100});

  /// Con qué nombre se guarda.
  final String storageKey;

  /// Cuántas se conservan en el teléfono. Las más viejas sobran: hablan de algo
  /// que ya pasó.
  final int keep;

  /// Las que guarda el servidor, con el nombre que tienen allá.
  static const _answers = {
    'notices_dismissed': 'notice',
    'recurring_dismissed': 'recurring',
    'reconcile_dismissed': 'deposit',
  };

  String? get _kind => _answers[storageKey];

  ServerCopy? get _copy => _kind == null ? null : ref.read(serverCopyProvider);

  @override
  Set<String> build() {
    final copy = _copy;
    if (copy == null) {
      return {
        ...?ref.read(sharedPreferencesProvider).getStringList(storageKey),
      };
    }
    Set<String> answered() => {
      for (final a in copy.all(ServerList.answers, (j) => j))
        if (a['kind'] == _kind) a['key']! as String,
    };
    ref.onDispose(copy.listen(ServerList.answers, () => state = answered()));
    return answered();
  }

  Future<void> add(String key) => addAll([key]);

  Future<void> addAll(Iterable<String> keys) => _change(add: {...keys});

  Future<void> remove(String key) => removeWhere((k) => k == key);

  Future<void> removeWhere(bool Function(String key) gone) =>
      _change(remove: {...state.where(gone)});

  Future<void> _change({
    Set<String> add = const {},
    Set<String> remove = const {},
  }) async {
    if (_copy case final copy?) {
      if (add.isEmpty && remove.isEmpty) return;
      await copy.change(
        'POST',
        '/answers',
        body: {
          'kind': _kind,
          'add': [...add],
          'remove': [...remove],
        },
      );
      return;
    }
    final next = [
      for (final k in state)
        if (!add.contains(k) && !remove.contains(k)) k,
      ...add,
    ];
    final kept = next.length > keep ? next.sublist(next.length - keep) : next;
    state = kept.toSet();
    await ref.read(sharedPreferencesProvider).setStringList(storageKey, kept);
  }
}

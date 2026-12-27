import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/storage/prefs.dart';

/// Un conjunto de claves que se recuerda en el teléfono: lo que la persona ya
/// respondió (un aviso, un cobro, un pago) y no hay que volver a preguntarle.
abstract class StoredSet extends Notifier<Set<String>> {
  StoredSet(this.storageKey, {this.keep = 100});

  /// Con qué nombre se guarda.
  final String storageKey;

  /// Cuántas se conservan. Las más viejas sobran: hablan de algo que ya pasó.
  final int keep;

  @override
  Set<String> build() =>
      (ref.read(sharedPreferencesProvider).getStringList(storageKey) ??
              const [])
          .toSet();

  Future<void> add(String key) => _save([
    for (final k in state)
      if (k != key) k,
    key,
  ]);

  Future<void> addAll(Iterable<String> keys) => _save([
    for (final k in state)
      if (!keys.contains(k)) k,
    ...keys,
  ]);

  Future<void> remove(String key) => removeWhere((k) => k == key);

  Future<void> removeWhere(bool Function(String key) gone) => _save([
    for (final k in state)
      if (!gone(k)) k,
  ]);

  Future<void> _save(List<String> next) async {
    final kept = next.length > keep ? next.sublist(next.length - keep) : next;
    state = kept.toSet();
    await ref.read(sharedPreferencesProvider).setStringList(storageKey, kept);
  }
}

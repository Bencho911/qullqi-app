import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/api/server_copy.dart';
import 'package:inti/core/storage/prefs.dart';
import 'package:inti/features/taxes/domain/tax_calendar.dart';

/// Documento con el que se arma el calendario.
///
/// El número completo se queda en el teléfono donde se escribió. A la cuenta
/// solo suben el tipo y los dos últimos números, que son los que deciden las
/// fechas: así no se pierden al cambiar de teléfono.
final taxDocumentProvider = NotifierProvider<TaxDocumentNotifier, TaxDocument?>(
  TaxDocumentNotifier.new,
);

class TaxDocumentNotifier extends Notifier<TaxDocument?> {
  static const _key = 'tax_document';

  ServerCopy? get _copy => ref.read(serverCopyProvider);

  @override
  TaxDocument? build() {
    final copy = _copy;
    if (copy == null) return _onThisPhone();
    ref.onDispose(
      copy.listen(ServerList.settings, () => state = _onAccount(copy)),
    );
    return _onAccount(copy);
  }

  /// Manda el de la cuenta, que pudo cambiar en otro teléfono. Si es el mismo
  /// de aquí, se conoce completo.
  TaxDocument? _onAccount(ServerCopy copy) {
    final saved = copy.only(ServerList.settings)?['taxDocument'];
    if (saved is! Json) return null;
    final known = TaxDocument(
      type: saved.pick(
        'type',
        TaxDocumentType.values.asNameMap(),
        orElse: TaxDocumentType.cedula,
      ),
      number: saved['last2']! as String,
    );
    final here = _onThisPhone();
    return here != null &&
            here.type == known.type &&
            here.lastTwo == known.lastTwo
        ? here
        : known;
  }

  Future<void> _tellAccount(TaxDocument? doc) async {
    await _copy?.change(
      'PATCH',
      '/me/settings',
      body: {
        'taxDocument': doc == null
            ? null
            : {'type': doc.type.name, 'last2': doc.lastTwo},
      },
    );
  }

  TaxDocument? _onThisPhone() {
    final raw = ref.read(sharedPreferencesProvider).getString(_key);
    if (raw == null) return null;
    try {
      final doc = TaxDocument.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      return doc.isValid ? doc : null;
    } on Object {
      return null;
    }
  }

  Future<void> save(TaxDocument doc) async {
    if (_copy != null) await _tellAccount(doc);
    state = doc;
    // De otro teléfono solo se saben los dos últimos: ya están en la cuenta.
    if (!doc.isValid) return;
    await ref
        .read(sharedPreferencesProvider)
        .setString(_key, jsonEncode(doc.toJson()));
  }

  Future<void> clear() async {
    if (_copy != null) await _tellAccount(null);
    state = null;
    await ref.read(sharedPreferencesProvider).remove(_key);
  }
}

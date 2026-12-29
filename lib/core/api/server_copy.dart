import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/api/api_client.dart';
import 'package:inti/core/api/api_exception.dart';
import 'package:inti/core/api/copy_store.dart';
import 'package:inti/core/api/json.dart';
import 'package:inti/core/data/one_step.dart';

export 'package:inti/core/api/api_exception.dart';
export 'package:inti/core/api/json.dart';

/// Las listas de una persona en el servidor, con el nombre que tienen allá.
enum ServerList {
  user,
  settings,
  accounts,
  transactions,
  commitments,
  cycles,
  rules,
  answers,
  invoices,
  bills,
  quotes,
  invoiceTemplates,
  budgets,
  goals,
  investments,
  groups,
  groupExpenses,
  settlements,
  debts,
  sharedGoals,
  notices,
  capture,
}

/// Lo que se sabe de la persona, o `null` si la app corre con la demostración.
final serverCopyProvider = Provider<ServerCopy?>((ref) {
  final api = ref.watch(apiClientProvider);
  return api == null ? null : ServerCopy(api, ref.watch(copyStoreProvider));
});

/// Lo que hay en el servidor de una persona, como lo tiene este teléfono.
///
/// Todos los repositorios leen de aquí y piden aquí sus cambios:
///
/// ```dart
/// Stream<List<Budget>> watch() =>
///     copy.watch(ServerList.budgets, budgetFromServer);
///
/// Future<void> deleteBudget(String id) =>
///     copy.change('DELETE', '/budgets/$id');
/// ```
///
/// Un cambio toca varias listas (pagar una factura mueve la factura, el
/// movimiento y la cuenta). Llega junto, se aplica junto y solo después se
/// avisa: nadie ve un ingreso sin su factura pagada.
///
/// Queda guardada en el teléfono: sin internet se ve lo último.
class ServerCopy {
  ServerCopy(this._api, this._store);

  final ApiClient _api;
  final CopyStore _store;

  /// De quién es. `null` si no hay nadie.
  String? _owner;
  var _lists = _Lists();

  /// Desde dónde seguir pidiendo.
  String? _cursor;

  /// Ya llegó todo alguna vez. Antes no se muestra nada: con la mitad de los
  /// movimientos, el disponible sería falso.
  bool _whole = false;

  /// Por qué no se pudo actualizar la última vez.
  (Object, StackTrace)? _failure;

  /// Las páginas de una descarga que no ha terminado. Si se corta, sigue donde
  /// iba.
  _Download? _download;

  Future<void>? _running;
  Future<void>? _next;

  /// Sube cada vez que se olvida todo: lo que venía en camino era de otra
  /// persona.
  int _era = 0;

  final _watchers = <ServerList, Set<_Watcher>>{};

  /// Las listas que alguien ya vio (ver [_welcome]).
  final _shown = <ServerList>{};

  /// El archivo, de a uno: guardar y borrar no se cruzan.
  final InLine _file = InLine();
  bool _toSave = false;

  // ------------------------------------------------------------------- Leer

  /// Si ya se puede mostrar.
  bool get whole => _whole;

  /// [list] ahora y cada vez que cambie, en el orden en que se creó.
  ///
  /// [read] arma cada objeto. Uno que no se pueda leer se salta: un dato raro
  /// no deja a la persona sin sus movimientos.
  ///
  /// Si no se pudo actualizar, emite lo último y después la falla, sin
  /// cerrarse: la app conserva lo que se veía y lo dice.
  Stream<List<T>> watch<T extends Object>(
    ServerList list,
    T Function(Json item) read,
  ) {
    // Lo que no cambió no se arma otra vez: con miles de movimientos se siente.
    final made = Expando<T>();
    late final _Watcher me;
    late final StreamController<List<T>> out;
    out = StreamController(
      // Todas las listas avisan en el mismo momento: ninguna pantalla alcanza a
      // ver una sin la otra.
      sync: true,
      onListen: () {
        (_watchers[list] ??= {}).add(me);
        _welcome(list, me);
      },
      onResume: () => me.resume(),
      onCancel: () => _watchers[list]?.remove(me),
    );
    me = _Watcher(
      isPaused: () => out.isPaused,
      show: () {
        if (_whole) {
          _shown.add(list);
          out.add(all(list, read, made: made));
        }
        if (_failure case (final e, final s)?) out.addError(e, s);
      },
      fail: () => out.addError(_failure!.$1, _failure!.$2),
    );
    return out.stream;
  }

  /// Lo que hay en [list] en este momento.
  List<T> all<T extends Object>(
    ServerList list,
    T Function(Json item) read, {
    Expando<T>? made,
  }) => [
    for (final item in _lists.of(list.name))
      ?made?[item] ?? _read(list, item, read, made),
  ];

  static T? _read<T extends Object>(
    ServerList list,
    Json item,
    T Function(Json item) read,
    Expando<T>? made,
  ) {
    try {
      final one = read(item);
      made?[item] = one;
      return one;
    } on Object catch (e) {
      debugPrint('No se entendió algo de ${list.name}: ${e.runtimeType}');
      return null;
    }
  }

  /// Uno de [list], como llegó, o `null` si no está.
  Json? find(ServerList list, String id) => _lists.find(list.name, id);

  /// Lo que hay uno solo por persona: `user`, `settings` y `capture`.
  Json? only(ServerList list) => find(list, _Lists.only);

  /// Llama a [heard] cada vez que cambia [list]. Devuelve cómo dejar de oír.
  void Function() listen(ServerList list, void Function() heard) {
    final me = _Watcher(show: heard, fail: () {}, isPaused: () => false);
    (_watchers[list] ??= {}).add(me);
    return () => _watchers[list]?.remove(me);
  }

  /// Qué se le muestra a quien apenas llega.
  void _welcome(ServerList list, _Watcher me) {
    if (_whole && _failure == null) return me.show();
    if (_owner == null) return; // Cuando entre alguien, se le avisa.
    // La primera vez que se mira una lista, lo último que se supo es mejor que
    // una pantalla vacía. Si ya se había visto, es que se está reintentando: se
    // espera cómo sale, para poder decirlo.
    if (_whole && !_shown.contains(list)) me.show();
    (_running ?? refresh()).ignore();
  }

  void _tell([Set<String>? names]) {
    for (final MapEntry(key: list, value: watchers) in _watchers.entries) {
      if (names != null && !names.contains(list.name)) continue;
      for (final w in [...watchers]) {
        w.tell();
      }
    }
  }

  // ------------------------------------------------------------- Actualizar

  /// Pide lo que cambió. Falla si no se pudo.
  ///
  /// Va al abrir la app, al volver a ella, al deslizar para actualizar, después
  /// de un envío que no se sabe si quedó, y cuando el lector de avisos entregó
  /// algo.
  Future<void> refresh() {
    if (_owner == null) return Future.value();
    final running = _running;
    if (running == null) return _start();
    // La que va en camino pudo salir antes de lo que se quiere ver. Otra más
    // alcanza para todos los que pidan mientras tanto.
    final era = _era;
    return _next ??= running.then((_) {}, onError: (_) {}).then((_) {
      if (era != _era) return null;
      _next = null;
      return _running ?? _start();
    })..ignore();
  }

  Future<void> _start() {
    late final Future<void> pull;
    pull = _pull().whenComplete(() {
      if (identical(_running, pull)) _running = null;
    })..ignore();
    return _running = pull;
  }

  Future<void> _pull() async {
    final era = _era;
    try {
      for (var more = true; more;) {
        final download = _download ??= _Download(_cursor);
        final Json page;
        try {
          final answer = await _api.get(
            '/changes',
            query: {'limit': '1000', 'after': ?download.cursor},
          );
          page = answer! as Json;
        } on ApiException catch (e) {
          if (e.code != 'bad_cursor' || download.cursor == null) rethrow;
          if (era != _era) return;
          // Ya no se sabe desde dónde seguir: se baja todo otra vez.
          _download = _Download(null, fresh: true);
          continue;
        }
        if (era != _era) return;
        more = download.add(page);
      }
      _land(_download!);
    } on Object catch (e, s) {
      if (era == _era) {
        _failure = (e, s);
        for (final w in [for (final all in _watchers.values) ...all]) {
          w.tellFailure();
        }
      }
      rethrow;
    }
  }

  /// Llegó la última página: ahora sí se aplica todo.
  void _land(_Download done) {
    // Quien esperaba, o vio una falla, tiene que saber que ya está.
    final everyone = !_whole || done.fresh || _failure != null;
    if (done.fresh) _lists = _Lists();
    final touched = {for (final page in done.pages) ..._lists.apply(page)};
    final moved = _cursor != done.cursor;
    _cursor = done.cursor;
    _download = null;
    _whole = true;
    _failure = null;
    _tell(everyone ? null : touched);
    if (moved || touched.isNotEmpty) _save();
  }

  // ----------------------------------------------------------------- Cambiar

  /// Pide un cambio y deja a la vista lo que respondió. Devuelve su `result`:
  /// `createdId`, `alreadyDone`, `reopened`…
  ///
  /// [key] es el número del envío (ver `RequestKey`). Al terminar, lo que se
  /// creó ya está en su lista: se puede abrir su detalle.
  ///
  /// Lanza `ApiException` si no quedó y `TimeoutException` si no se sabe.
  Future<Json> change(
    String method,
    String path, {
    Object? body,
    String? key,
  }) async {
    final era = _era;
    final Json answer;
    try {
      final sent = await _api.send(method, path, body: body, key: key);
      answer = sent! as Json;
    } on TimeoutException {
      // Pudo quedar: se mira, para que la pantalla muestre lo que hay.
      refresh().ignore();
      rethrow;
    } on ApiException catch (e) {
      // Lo que se veía ya no es lo que hay: otro teléfono lo cambió.
      if (e.status == 404 || e.status == 409) refresh().ignore();
      rethrow;
    }
    if (era == _era) {
      if (answer['more'] == true) {
        // Cambió tanto que no cabe en la respuesta. Ya quedó, aunque no se
        // alcance a ver.
        await refresh().onError((_, _) {});
      } else {
        _download?.pages.add(answer);
        final touched = _lists.apply(answer);
        if (_whole) _tell(touched);
        if (touched.isNotEmpty) _save();
      }
    }
    return answer['result'] as Json? ?? const {};
  }

  // ----------------------------------------------------------- Entrar y salir

  /// Deja lista la copia de [owner]: la que está en memoria, la del teléfono o
  /// ninguna. Lo que hubiera de otra persona se borra.
  Future<void> open(String owner) => _file.run(() async {
    if (_owner == owner) return;
    _clear();
    final era = _era;
    Json? saved;
    try {
      saved = await _store.read();
      if (saved != null && saved['owner'] != owner) {
        saved = null;
        await _store.delete();
      }
    } on Object catch (e) {
      debugPrint('No se pudo leer la copia: ${e.runtimeType}');
    }
    if (era != _era) return;
    _owner = owner;
    if (saved == null) return;
    _cursor = saved['cursor'] as String?;
    _lists = _Lists.fromJson(saved['lists']! as Json);
    _whole = true;
    _tell();
  });

  /// Olvida todo, en la memoria y en el teléfono.
  Future<void> forget() {
    _clear();
    return _file.run(_store.delete);
  }

  void _clear() {
    _era++;
    _owner = null;
    _lists = _Lists();
    _cursor = null;
    _whole = false;
    _failure = null;
    _download = null;
    _running = null;
    _next = null;
    _shown.clear();
  }

  void _save() {
    // La que está en la fila va a guardar lo que haya en ese momento.
    if (_toSave) return;
    _toSave = true;
    unawaited(
      _file.run(() async {
        _toSave = false;
        final owner = _owner;
        if (owner == null || !_whole) return;
        try {
          await _store.write({
            'owner': owner,
            'cursor': _cursor,
            'lists': _lists.toJson(),
          });
        } on Object catch (e) {
          // Sigue en la memoria. La próxima vez que cambie algo, se intenta.
          debugPrint('No se pudo guardar la copia: ${e.runtimeType}');
        }
      }),
    );
  }
}

/// Alguien que mira una lista.
class _Watcher {
  _Watcher({required this.show, required this.fail, required this.isPaused});

  /// Muestra lo que hay y, si no se pudo actualizar, lo dice.
  final void Function() show;

  /// Solo dice que no se pudo: lo que hay ya lo tiene.
  final void Function() fail;

  /// Nadie lo está viendo (la app está bloqueada). Al volver se le muestra, una
  /// sola vez, lo que haya entonces.
  final bool Function() isPaused;
  bool _missed = false;

  void tell() => isPaused() ? _missed = true : show();

  void tellFailure() => isPaused() ? _missed = true : fail();

  void resume() {
    if (!_missed) return;
    _missed = false;
    show();
  }
}

/// Una descarga por páginas.
class _Download {
  _Download(this.cursor, {this.fresh = false});

  String? cursor;

  /// Lo que se tenía ya no sirve: se empieza de nuevo con lo que llegue.
  bool fresh;
  final pages = <Json>[];

  /// Devuelve si faltan páginas.
  bool add(Json page) {
    if (page['reset'] == true) {
      fresh = true;
      pages.clear();
    }
    pages.add(page);
    final before = cursor;
    cursor = page['cursor'] as String?;
    return page['more'] == true && cursor != before;
  }
}

/// Un objeto y el turno en que llegó. Sin valor, salió de su lista.
class _Item {
  const _Item(this.seq, this.value);

  final int seq;
  final Json? value;
}

/// Todas las listas, como llegan. También las que esta versión de la app no
/// conoce: cuando la siguiente las use, ya van a estar.
class _Lists {
  _Lists();

  _Lists.fromJson(Json json) {
    for (final MapEntry(key: list, :value) in json.entries) {
      _all[list] = {
        for (final MapEntry(key: ref, :value) in (value! as Json).entries)
          if (value case [final int seq, final Json item])
            ref: _Item(seq, item),
      };
    }
  }

  /// El id de lo que hay uno solo por persona.
  static const only = 'me';
  static const _single = {'user', 'settings', 'capture'};

  final _all = <String, Map<String, _Item>>{};

  /// Los de [list], en el orden en que se crearon.
  List<Json> of(String list) {
    final items = [
      for (final i in _all[list]?.values ?? const <_Item>[]) ?i.value,
    ];
    if (items.isEmpty || items.first['order'] is! num) return items;
    num order(Json i) => i['order'] as num? ?? 0;
    return items..sort((a, b) => order(a).compareTo(order(b)));
  }

  Json? find(String list, String ref) => _all[list]?[ref]?.value;

  /// Pone lo que trae [package], y dice qué listas cambiaron.
  Set<String> apply(Json package) {
    final seq = package['seq']! as int;
    final touched = <String>{};
    for (final MapEntry(key: list, :value) in package.entries) {
      if (value is! List) continue;
      for (final item in value.whereType<Json>()) {
        final ref = _single.contains(list) ? only : item['id'];
        if (ref is String && _put(list, ref, _Item(seq, item))) {
          touched.add(list);
        }
      }
    }
    if (package['removed'] case final Json removed) {
      for (final MapEntry(key: list, value: refs) in removed.entries) {
        if (refs is! List) continue;
        for (final ref in refs.whereType<String>()) {
          if (_put(list, ref, _Item(seq, null))) touched.add(list);
        }
      }
    }
    return touched;
  }

  /// Una respuesta que se demoró puede llegar después de otra más nueva: no la
  /// pisa, ni revive lo que ya se borró.
  bool _put(String list, String ref, _Item item) {
    final items = _all[list] ??= {};
    final before = items[ref];
    if (before != null && before.seq > item.seq) return false;
    items[ref] = item;
    return before?.value != null || item.value != null;
  }

  Json toJson() => {
    for (final MapEntry(key: list, value: items) in _all.entries)
      list: {
        for (final MapEntry(key: ref, value: item) in items.entries)
          if (item.value != null) ref: [item.seq, item.value],
      },
  };
}

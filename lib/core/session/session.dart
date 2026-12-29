import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inti/core/api/api_client.dart';
import 'package:inti/core/api/api_config.dart';
import 'package:inti/core/api/server_copy.dart';
import 'package:inti/core/format/phone.dart';
import 'package:inti/core/session/forget_person.dart';
import 'package:inti/core/session/profile_repository.dart';
import 'package:inti/core/storage/prefs.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persona con sesión iniciada.
@immutable
class AppUser {
  const AppUser({
    required this.fullName,
    required this.email,
    required this.phone,
    required this.hasBusiness,
    this.id = '',
  });

  factory AppUser.fromJson(Map<String, Object?> j) => AppUser(
    id: j['id'] as String? ?? '',
    fullName: j['fullName']! as String,
    email: j['email']! as String,
    phone: j['phone']! as String,
    hasBusiness: j['hasBusiness']! as bool,
  );

  /// Como llega del servidor, que del celular solo guarda los diez dígitos.
  factory AppUser.fromServer(Json j) => AppUser(
    id: j['id']! as String,
    fullName: j['fullName']! as String,
    email: j['email']! as String,
    phone: switch (j['phone']) {
      final String digits when digits.isNotEmpty =>
        '+57 ${formatPhone(digits)}',
      _ => '',
    },
    hasBusiness: j['hasBusiness'] == true,
  );

  /// Con qué la conoce el servidor. Vacío en la demostración. A diferencia del
  /// correo, nunca es de otra persona.
  final String id;
  final String fullName;
  final String email;
  final String phone;

  /// Si es independiente o tiene negocio. Sin negocio la app es solo
  /// personal y no muestra el selector de vista.
  final bool hasBusiness;

  String get firstName => fullName.split(' ').first;

  /// Las de sus dos primeros nombres. Un emoji no es una inicial.
  String get initials => RegExp(
    r'(?<!\S)[\p{L}\p{N}]',
    unicode: true,
  ).allMatches(fullName).take(2).map((m) => m[0]!.toUpperCase()).join();

  AppUser copyWith({String? fullName, String? phone, bool? hasBusiness}) =>
      AppUser(
        id: id,
        fullName: fullName ?? this.fullName,
        email: email,
        phone: phone ?? this.phone,
        hasBusiness: hasBusiness ?? this.hasBusiness,
      );

  Map<String, Object?> toJson() => {
    if (id.isNotEmpty) 'id': id,
    'fullName': fullName,
    'email': email,
    'phone': phone,
    'hasBusiness': hasBusiness,
  };
}

enum SessionStatus {
  /// Sin sesión: bienvenida, registro o ingreso.
  signedOut,

  /// Con sesión, pero hay que desbloquear con huella o PIN.
  locked,

  /// Dentro de la app.
  unlocked,
}

@immutable
class SessionState {
  const SessionState(this.status, [this.user]) : closedFor = null;

  /// Afuera, porque el servidor ya no recibe la sesión de [closedFor].
  const SessionState.closed(this.closedFor)
    : status = SessionStatus.signedOut,
      user = null;

  final SessionStatus status;
  final AppUser? user;

  /// El correo de quien tenía la sesión, si no la cerró aquí: la cerró desde
  /// otro teléfono, cambió su contraseña o llevaba mucho sin entrar. Hay que
  /// decírselo.
  final String? closedFor;
}

/// Si al abrir la app con sesión se pide desbloquear. Las pruebas lo
/// apagan para empezar dentro de la app.
final lockOnStartProvider = Provider<bool>((ref) => true);

/// Sesión de la persona. Se recuerda en el teléfono; con lo que se firman los
/// pedidos al servidor está aparte, cifrado (ver `ApiClient`).
final sessionProvider = NotifierProvider<SessionNotifier, SessionState>(
  SessionNotifier.new,
);

class SessionNotifier extends Notifier<SessionState> {
  static const _key = 'session_user';

  /// De quién es lo que guarda este teléfono, aunque ya haya salido.
  static const _ownerKey = 'last_person';

  SharedPreferences get _prefs => ref.read(sharedPreferencesProvider);

  /// Alcanza para saber si vuelve la misma persona, sin dejar su correo escrito
  /// en un teléfono del que ya salió.
  static String _markOf(AppUser user) => sha256
      .convert(
        utf8.encode(
          user.id.isEmpty ? user.email.trim().toLowerCase() : user.id,
        ),
      )
      .toString();

  @override
  SessionState build() {
    _checkOrigin();
    final user = _saved();
    final api = ref.read(apiClientProvider);
    if (api != null) {
      final copy = ref.read(serverCopyProvider)!;
      api.onClosed = _closedElsewhere;
      ref.onDispose(copy.listen(ServerList.user, _follow));
      unawaited(_wake(api, copy, user));
    }
    if (user == null) return const SessionState(SessionStatus.signedOut);
    return SessionState(
      ref.read(lockOnStartProvider)
          ? SessionStatus.locked
          : SessionStatus.unlocked,
      user,
    );
  }

  AppUser? _saved() {
    final raw = _prefs.getString(_key);
    if (raw == null) return null;
    try {
      return AppUser.fromJson((jsonDecode(raw) as Map).cast<String, Object?>());
    } on Object {
      return null;
    }
  }

  /// Lo que quedó de la demostración, o de otro servidor, no es de quien entre
  /// aquí: ni sus reglas, ni lo que respondió, ni su PIN. Se borra una vez.
  void _checkOrigin() {
    final origin = ref.read(apiBaseUrlProvider)?.toString();
    if (_prefs.getString(dataOriginKey) == origin) return;
    unawaited(erasePerson(_prefs));
    unawaited(
      origin == null
          ? _prefs.remove(dataOriginKey)
          : _prefs.setString(dataOriginKey, origin),
    );
  }

  /// Al abrir la app con el servidor: la copia de la persona y lo que cambió.
  Future<void> _wake(ApiClient api, ServerCopy copy, AppUser? user) async {
    if (user == null) {
      // Una sesión sin nadie adentro: cerró la app antes de crear su PIN, o el
      // iPhone la conservó al desinstalar Inti.
      await api.signOut();
      return;
    }
    try {
      if (!await api.signedIn) return await _closedElsewhere();
    } on ApiException {
      // El almacén seguro no respondió. Eso no quiere decir que no la tenga.
    }
    await copy.open(user.id);
    catchUp();
  }

  /// Pide lo que cambió en el servidor y le dice lo que quedó pendiente. Va al
  /// abrir la app, al volver a ella y cuando vuelve el internet.
  void catchUp() {
    final api = ref.read(apiClientProvider);
    if (api == null) return;
    api.tellSignOuts().ignore();
    if (state.user != null) ref.read(serverCopyProvider)?.refresh().ignore();
  }

  /// Su nombre, su celular o su negocio cambiaron, quizá en otro teléfono.
  void _follow() {
    final json = ref.read(serverCopyProvider)?.only(ServerList.user);
    final before = state.user;
    if (json == null || before == null) return;
    final now = AppUser.fromServer(json);
    if (mapEquals(now.toJson(), before.toJson())) return;
    unawaited(_prefs.setString(_key, jsonEncode(now.toJson())));
    state = SessionState(state.status, now);
  }

  /// Si lo que guarda este teléfono es de [user].
  bool remembers(AppUser user) => _prefs.getString(_ownerKey) == _markOf(user);

  /// Entra a la app con [user].
  ///
  /// Quien vuelve encuentra lo suyo. Si lo que hay en este teléfono es de otra
  /// persona, o no se sabe de quién, primero se borra; si no se pudo
  /// reemplazar, falla y no entra nadie.
  Future<void> open(AppUser user) async {
    final known = remembers(user);
    if (!known) await forgetPerson(ref.container);
    await _fetch(user);
    if (!known) {
      await replaceMemory(ref.container);
      await _prefs.setString(_ownerKey, _markOf(user));
    }
    await _prefs.setString(_key, jsonEncode(user.toJson()));
    state = SessionState(SessionStatus.unlocked, user);
  }

  /// Espera a tener lo de [user] en el servidor. Quien vuelve y ya tiene su
  /// copia no espera: la ve, y lo nuevo llega enseguida.
  Future<void> _fetch(AppUser user) async {
    final copy = ref.read(serverCopyProvider);
    if (copy == null) return;
    await copy.open(user.id);
    final fresh = copy.refresh();
    if (copy.whole) return fresh.ignore();
    try {
      await fresh;
    } on TimeoutException {
      // Solo se estaba leyendo: aquí no hay nada que pudiera quedar guardado.
      throw const ApiException.offline();
    }
  }

  /// Guarda cambios de la persona (nombre, celular, negocio).
  Future<void> update(AppUser user) async {
    if (state.user == null) return;
    final saved = await ref.read(profileRepositoryProvider).save(user);
    if (state.user == null) return;
    await _prefs.setString(_key, jsonEncode(saved.toJson()));
    state = SessionState(state.status, saved);
  }

  /// Bloquea (al volver de segundo plano).
  void lock() {
    if (state.status == SessionStatus.unlocked) {
      state = SessionState(SessionStatus.locked, state.user);
    }
  }

  void unlock() {
    if (state.user != null) {
      state = SessionState(SessionStatus.unlocked, state.user);
    }
  }

  /// Sale de la app. Lo que la persona tenía en este teléfono se queda, a su
  /// nombre: es suyo si vuelve, y se borra antes de que entre otra (ver
  /// [open]). Sin sesión no se leen los avisos de sus bancos.
  Future<void> signOut() async {
    final user = state.user;
    if (user != null) await _prefs.setString(_ownerKey, _markOf(user));
    await _prefs.remove(_key);
    // Antes que la sesión: apagar el lector intenta una última entrega. Si no
    // se pudo, igual sale: `forgetPerson` lo apaga antes de que entre otra.
    try {
      await ref.read(stopReadingProvider)();
    } on Object {
      // El servidor anula su credencial al cerrar la sesión.
    }
    await ref.read(apiClientProvider)?.signOut();
    state = const SessionState(SessionStatus.signedOut);
  }

  /// El servidor ya no recibe esta sesión. La copia se borra: pudo cerrarla
  /// desde otro teléfono porque perdió este. Si vuelve, se baja otra vez.
  Future<void> _closedElsewhere() async {
    final user = state.user;
    if (user == null) return;
    await _prefs.setString(_ownerKey, _markOf(user));
    await _prefs.remove(_key);
    state = SessionState.closed(user.email);
    await ref.read(serverCopyProvider)?.forget();
  }
}

/// Persona con sesión. Fuera de la sesión no se usa (el router lo impide).
final currentUserProvider = Provider<AppUser>(
  (ref) =>
      ref.watch(sessionProvider).user ??
      const AppUser(
        fullName: 'Invitado',
        email: '',
        phone: '',
        hasBusiness: false,
      ),
);

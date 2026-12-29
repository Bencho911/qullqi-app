import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inti/core/session/forget_person.dart';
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
  });

  factory AppUser.fromJson(Map<String, Object?> j) => AppUser(
    fullName: j['fullName']! as String,
    email: j['email']! as String,
    phone: j['phone']! as String,
    hasBusiness: j['hasBusiness']! as bool,
  );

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
        fullName: fullName ?? this.fullName,
        email: email,
        phone: phone ?? this.phone,
        hasBusiness: hasBusiness ?? this.hasBusiness,
      );

  Map<String, Object?> toJson() => {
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
  const SessionState(this.status, [this.user]);

  final SessionStatus status;
  final AppUser? user;
}

/// Si al abrir la app con sesión se pide desbloquear. Las pruebas lo
/// apagan para empezar dentro de la app.
final lockOnStartProvider = Provider<bool>((ref) => true);

/// Sesión de la persona. Se recuerda en el teléfono; el token real del
/// backend irá en el almacenamiento cifrado.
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
  static String _markOf(String email) =>
      sha256.convert(utf8.encode(email.trim().toLowerCase())).toString();

  @override
  SessionState build() {
    final raw = _prefs.getString(_key);
    if (raw == null) return const SessionState(SessionStatus.signedOut);
    try {
      final user = AppUser.fromJson(
        (jsonDecode(raw) as Map).cast<String, Object?>(),
      );
      return SessionState(
        ref.read(lockOnStartProvider)
            ? SessionStatus.locked
            : SessionStatus.unlocked,
        user,
      );
    } on Object {
      return const SessionState(SessionStatus.signedOut);
    }
  }

  /// Si lo que guarda este teléfono es de quien tiene ese correo.
  bool remembers(String email) => _prefs.getString(_ownerKey) == _markOf(email);

  /// Entra a la app con [user].
  ///
  /// Quien vuelve encuentra lo suyo. Si lo que hay en este teléfono es de otra
  /// persona, o no se sabe de quién, primero se borra; si no se pudo
  /// reemplazar, falla y no entra nadie.
  Future<void> open(AppUser user) async {
    if (!remembers(user.email)) {
      await forgetPerson(ref.container);
      await replaceMemory(ref.container);
      await _prefs.setString(_ownerKey, _markOf(user.email));
    }
    await _prefs.setString(_key, jsonEncode(user.toJson()));
    state = SessionState(SessionStatus.unlocked, user);
  }

  /// Guarda cambios de la persona (nombre, celular, negocio).
  Future<void> update(AppUser user) async {
    if (state.user == null) return;
    await _prefs.setString(_key, jsonEncode(user.toJson()));
    state = SessionState(state.status, user);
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
    if (user != null) await _prefs.setString(_ownerKey, _markOf(user.email));
    await _prefs.remove(_key);
    state = const SessionState(SessionStatus.signedOut);
    await ref.read(stopReadingProvider)();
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

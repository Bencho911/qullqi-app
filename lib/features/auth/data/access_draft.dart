import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/session/session.dart';

/// Lo que la persona lleva escrito para entrar o registrarse.
///
/// Vive en memoria: volver a la bienvenida o pasar de "Crear cuenta" a "Ya
/// tengo cuenta" no obliga a escribirlo otra vez. La contraseña no se guarda
/// aquí.
@immutable
class AccessDraft {
  const AccessDraft({
    this.name = '',
    this.email = '',
    this.phone = '',
    this.hasBusiness = false,
  });

  final String name;
  final String email;
  final String phone;
  final bool hasBusiness;

  AccessDraft copyWith({
    String? name,
    String? email,
    String? phone,
    bool? hasBusiness,
  }) => AccessDraft(
    name: name ?? this.name,
    email: email ?? this.email,
    phone: phone ?? this.phone,
    hasBusiness: hasBusiness ?? this.hasBusiness,
  );
}

final accessDraftProvider = NotifierProvider<AccessDraftNotifier, AccessDraft>(
  AccessDraftNotifier.new,
);

class AccessDraftNotifier extends Notifier<AccessDraft> {
  @override
  AccessDraft build() {
    // Ya entró: lo escrito no hace falta.
    ref.listen(sessionProvider.select((s) => s.status), (_, status) {
      if (status == SessionStatus.unlocked) state = const AccessDraft();
    });
    return const AccessDraft();
  }

  void keepName(String name) => state = state.copyWith(name: name);
  void keepEmail(String email) => state = state.copyWith(email: email.trim());
  void keepPhone(String phone) => state = state.copyWith(phone: phone);
  void keepBusiness({required bool on}) =>
      state = state.copyWith(hasBusiness: on);
}

/// Persona ya verificada que aún no crea su PIN.
@immutable
class PendingUser {
  const PendingUser(this.user, {required this.signingUp});

  final AppUser user;

  /// Se está registrando; si no, entró en un teléfono nuevo.
  final bool signingUp;
}

final pendingUserProvider = NotifierProvider<PendingUserNotifier, PendingUser?>(
  PendingUserNotifier.new,
);

class PendingUserNotifier extends Notifier<PendingUser?> {
  @override
  PendingUser? build() => null;

  void wait(AppUser user, {required bool signingUp}) =>
      state = PendingUser(user, signingUp: signingUp);

  void clear() => state = null;
}

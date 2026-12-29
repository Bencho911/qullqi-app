import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/api/server_copy.dart';
import 'package:inti/core/format/phone.dart';
import 'package:inti/core/session/session.dart';

/// Los datos de la persona: su nombre, su celular y si tiene negocio.
abstract interface class ProfileRepository {
  /// Los guarda y devuelve cómo quedaron.
  Future<AppUser> save(AppUser user);
}

final profileRepositoryProvider = Provider<ProfileRepository>((ref) {
  final copy = ref.watch(serverCopyProvider);
  return copy == null
      ? const PhoneProfileRepository()
      : ApiProfileRepository(copy);
});

/// En la demostración solo viven en el teléfono, que los guarda
/// `SessionNotifier`.
class PhoneProfileRepository implements ProfileRepository {
  const PhoneProfileRepository();

  @override
  Future<AppUser> save(AppUser user) async => user;
}

class ApiProfileRepository implements ProfileRepository {
  const ApiProfileRepository(this.copy);

  final ServerCopy copy;

  @override
  Future<AppUser> save(AppUser user) async {
    final before = copy.only(ServerList.user) ?? const {};
    final now = {
      'fullName': user.fullName,
      'phone': phoneDigits(user.phone),
      'hasBusiness': user.hasBusiness,
    };
    // Solo lo que cambió: lo demás pudo cambiarlo en otro teléfono.
    final changed = {
      for (final MapEntry(:key, :value) in now.entries)
        if (before[key] != value) key: value,
    };
    if (changed.isEmpty) return user;
    await copy.change('PATCH', '/me', body: changed);
    return AppUser.fromServer(copy.only(ServerList.user)!);
  }
}

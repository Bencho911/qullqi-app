import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/api/api_client.dart';
import 'package:inti/core/data/latency.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/features/auth/data/access_draft.dart';
import 'package:inti/features/auth/data/api_auth_repository.dart';
import 'package:inti/features/auth/data/this_phone.dart';

/// Algo salió mal al registrarse o entrar; el mensaje es para la persona.
class AuthFailure implements Exception {
  const AuthFailure(this.message, {this.code});

  final String message;

  /// Qué pasó, para saber dónde decirlo. Son los del servidor.
  final String? code;

  /// El registro ya no sirve: hay que empezar otra vez.
  static const startOver = 'sign_up_expired';

  /// Ese correo ya tiene cuenta: puede entrar con él.
  static const hasAccount = 'email_taken';

  @override
  String toString() => message;
}

/// Por dónde le llega a la persona el código del registro.
enum CodeChannel { sms, email, other }

@immutable
class CodeSent {
  const CodeSent(
    this.channel, {
    this.to,
    this.wait = const Duration(seconds: 30),
  });

  final CodeChannel channel;

  /// A dónde, sin mostrarlo entero: "a••@correo.co". `null` si es al celular
  /// que escribió.
  final String? to;

  /// Cuánto hay que esperar para pedir otro.
  final Duration wait;
}

/// Cuentas de Inti en el backend. La app solo depende de esta interfaz.
abstract interface class AuthRepository {
  /// Empieza el registro. Lanza [AuthFailure] si el correo ya existe.
  Future<void> startSignUp({
    required String fullName,
    required String email,
    required String password,
    required bool hasBusiness,
  });

  /// Guarda el celular (10 dígitos, empieza por 3) y envía el código. Lanza
  /// [AuthFailure] si el servidor explica por qué no.
  Future<void> sendCode(String phone);

  /// Por dónde llega el código. `null` si todavía no se sabe: lo dice el
  /// servidor al enviarlo.
  CodeSent? get codeSent;

  /// Lo que llevaba escrito quien se quedó esperando el código, si el teléfono
  /// cerró Inti mientras lo buscaba.
  Future<AccessDraft?> waitingSignUp();

  /// Verifica el código y crea la cuenta. Lanza [AuthFailure] si no es.
  Future<AppUser> verifyCode(String code);

  /// Entra con correo y contraseña.
  Future<AppUser> signIn({required String email, required String password});

  /// Envía el enlace para crear una contraseña nueva.
  Future<void> sendPasswordReset(String email);

  /// Elimina la cuenta de Inti con todo lo que guarda.
  Future<void> deleteAccount();
}

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  final api = ref.watch(apiClientProvider);
  return api == null
      ? MockAuthRepository(latency: ref.watch(mockLatencyProvider))
      : ApiAuthRepository(
          api: api,
          phone: ref.watch(thisPhoneProvider),
          storage: ref.watch(secureStorageProvider),
        );
});

/// Simulación con reglas de prueba:
/// - El código SMS correcto es 123456.
/// - La contraseña "error1234" falla al entrar.
/// - El correo "ya@existe.co" ya está registrado.
class MockAuthRepository implements AuthRepository {
  MockAuthRepository({required this.latency});

  final Duration latency;

  static const demoCode = '123456';

  String? _name;
  String? _email;
  bool _business = false;
  String? _phone;

  @override
  Future<void> startSignUp({
    required String fullName,
    required String email,
    required String password,
    required bool hasBusiness,
  }) async {
    await Future<void>.delayed(latency);
    if (email.trim().toLowerCase() == 'ya@existe.co') {
      throw const AuthFailure('Ya hay una cuenta con este correo.');
    }
    _name = fullName.trim();
    _email = email.trim();
    _business = hasBusiness;
  }

  @override
  Future<void> sendCode(String phone) async {
    await Future<void>.delayed(latency);
    _phone = phone;
  }

  @override
  CodeSent? get codeSent => const CodeSent(CodeChannel.sms);

  @override
  Future<AccessDraft?> waitingSignUp() async => null;

  @override
  Future<AppUser> verifyCode(String code) async {
    await Future<void>.delayed(latency);
    if (code != demoCode) {
      throw const AuthFailure('El código no coincide. Revísalo en el SMS.');
    }
    return AppUser(
      fullName: _name ?? 'Camilo Restrepo Gómez',
      email: _email ?? 'camilo.restrepo@inti.app',
      phone: '+57 ${_phone ?? '310 555 0142'}',
      hasBusiness: _business,
    );
  }

  @override
  Future<AppUser> signIn({
    required String email,
    required String password,
  }) async {
    await Future<void>.delayed(latency);
    if (password == 'error1234') {
      throw const AuthFailure('El correo o la contraseña no coinciden.');
    }
    return AppUser(
      fullName: 'Camilo Restrepo Gómez',
      email: email.trim(),
      phone: '+57 310 555 0142',
      hasBusiness: true,
    );
  }

  @override
  Future<void> sendPasswordReset(String email) async {
    await Future<void>.delayed(latency);
  }

  @override
  Future<void> deleteAccount() async {
    await Future<void>.delayed(latency);
  }
}

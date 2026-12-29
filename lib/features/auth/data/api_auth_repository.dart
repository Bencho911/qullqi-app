import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'package:inti/core/api/api_client.dart';
import 'package:inti/core/api/api_exception.dart';
import 'package:inti/core/api/json.dart';
import 'package:inti/core/format/phone.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/features/auth/data/access_draft.dart';
import 'package:inti/features/auth/data/auth_repository.dart';
import 'package:inti/features/auth/data/this_phone.dart';

/// Versión de los textos que se aceptan al registrarse. Cambia con ellos: el
/// servidor guarda cuál aceptó cada persona.
const String consentVersion = '2026-12';

/// Cuánto se guarda un registro que espera su código.
const Duration _waitForCode = Duration(hours: 1);

/// Registro y entrada en el servidor.
///
/// Estas rutas no pasan por "si venció la sesión, renuévala": una contraseña
/// equivocada gastaría la sesión de quien estuviera adentro.
class ApiAuthRepository implements AuthRepository {
  ApiAuthRepository({
    required this._api,
    required this._phone,
    required this._storage,
  });

  final ApiClient _api;
  final ThisPhone _phone;
  final FlutterSecureStorage _storage;

  static const _key = 'sign_up';

  /// El registro que va en curso.
  ///
  /// También queda en el almacén seguro: el código llega al correo, y mientras
  /// la persona lo busca el teléfono puede cerrar Inti.
  Json? _signUp;

  @override
  CodeSent? codeSent;

  @override
  Future<void> startSignUp({
    required String fullName,
    required String email,
    required String password,
    required bool hasBusiness,
  }) => _explained(() async {
    final answer = await _api.unsigned('/auth/sign-up', {
      'fullName': fullName.trim(),
      'email': email.trim(),
      'password': password,
      'hasBusiness': hasBusiness,
      'consents': [
        for (final doc in const ['terms', 'data'])
          {'doc': doc, 'version': consentVersion},
      ],
    });
    codeSent = null;
    _signUp = {
      'id': (answer! as Json)['signUpId'],
      'name': fullName.trim(),
      'email': email.trim(),
      'business': hasBusiness,
    };
  });

  @override
  Future<void> sendCode(String phone) => _explained(() async {
    final signUp = await _current();
    final answer =
        (await _api.unsigned('/auth/sign-up/${signUp['id']}/code', {
              'phone': phoneDigits(phone),
            }))!
            as Json;
    codeSent = CodeSent(
      answer.pick('channel', const {
        'sms': CodeChannel.sms,
        'email': CodeChannel.email,
      }, orElse: CodeChannel.other),
      to: answer['to'] as String?,
      wait: Duration(seconds: answer['resendAfter'] as int? ?? 30),
    );
    await _remember({
      ...signUp,
      'phone': phone,
      'channel': codeSent!.channel.name,
      'to': codeSent!.to,
      'sentAt': DateTime.now().toIso8601String(),
    });
  });

  @override
  Future<AppUser> verifyCode(String code) => _explained(() async {
    final signUp = await _current();
    return await _enter(
      await _api.unsigned('/auth/sign-up/${signUp['id']}/verify', {
        'code': code,
        'device': await _phone.describe(),
      }),
    );
  });

  @override
  Future<AppUser> signIn({required String email, required String password}) =>
      _explained(
        () async => await _enter(
          await _api.unsigned('/auth/sign-in', {
            'email': email.trim(),
            'password': password,
            'device': await _phone.describe(),
          }),
        ),
      );

  /// La sesión queda guardada antes de seguir: lo próximo es pedir los datos.
  Future<AppUser> _enter(Object? answer) async {
    final session = answer! as Json;
    await _api.openSession(session);
    await _remember(null);
    return AppUser.fromServer(session['user']! as Json);
  }

  @override
  Future<void> sendPasswordReset(String email) => _explained(
    () => _api.unsigned('/auth/password/forgot', {'email': email.trim()}),
  );

  @override
  Future<void> deleteAccount() async {
    // Con permisos nuevos: si se pierde la respuesta hay que poder repetirlo, y
    // cuando la cuenta ya no exista no habrá cómo renovarlos.
    await _api.renew();
    await _api.send('DELETE', '/me');
    await _api.forgetSession();
  }

  @override
  Future<AccessDraft?> waitingSignUp() async {
    try {
      final saved = await _storage.read(key: _key);
      if (saved == null) return null;
      final signUp = jsonDecode(saved) as Json;
      final sentAt = DateTime.parse(signUp['sentAt']! as String);
      if (DateTime.now().difference(sentAt) > _waitForCode) {
        await _remember(null);
        return null;
      }
      _signUp = signUp;
      codeSent = CodeSent(
        signUp.pick(
          'channel',
          CodeChannel.values.asNameMap(),
          orElse: CodeChannel.other,
        ),
        to: signUp['to'] as String?,
      );
      return AccessDraft(
        name: signUp['name']! as String,
        email: signUp['email']! as String,
        phone: signUp['phone']! as String,
        hasBusiness: signUp['business'] == true,
      );
    } on Object catch (e) {
      debugPrint('No se pudo leer el registro en curso: ${e.runtimeType}');
      return null;
    }
  }

  Future<Json> _current() async {
    if (_signUp == null) await waitingSignUp();
    return _signUp ??
        (throw const AuthFailure(
          'No encontramos tu registro. Empieza de nuevo.',
          code: AuthFailure.startOver,
        ));
  }

  Future<void> _remember(Json? signUp) async {
    _signUp = signUp;
    try {
      await (signUp == null
          ? _storage.delete(key: _key)
          : _storage.write(key: _key, value: jsonEncode(signUp)));
    } on Object catch (e) {
      // Sigue en la memoria, que alcanza si el teléfono no cierra la app.
      debugPrint('No se pudo guardar el registro: ${e.runtimeType}');
    }
  }

  /// Lo que el servidor sabe explicar llega con sus palabras. Lo demás (la red,
  /// una falla nuestra) lo dice la pantalla, sin culpar a la persona.
  static Future<T> _explained<T>(Future<T> Function() ask) async {
    try {
      return await ask();
    } on ApiException catch (e) {
      if (e.explanation == null && !_known.contains(e.code)) rethrow;
      throw AuthFailure(e.message, code: e.code);
    } on TimeoutException {
      // Repetir estas rutas no hace daño: no hay nada que "pudo quedar".
      throw const ApiException.offline();
    }
  }

  static const _known = {
    'bad_credentials',
    'bad_email',
    'weak_password',
    'consent_missing',
    'mail_unavailable',
  };
}

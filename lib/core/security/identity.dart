import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'package:local_auth_android/local_auth_android.dart';
import 'package:local_auth_darwin/local_auth_darwin.dart';

/// Cómo salió pedirle al teléfono la huella o el rostro.
///
/// "No se pudo" no le sirve a nadie: cada motivo se arregla en un sitio
/// distinto, y uno (la persona prefirió su PIN) ni siquiera es una falla.
enum BiometricResult {
  recognized,

  /// El lector miró y no era.
  notRecognized,

  /// La persona cerró la pregunta del teléfono para escribir su PIN.
  dismissed,

  /// Este teléfono no tiene lector.
  noSensor,

  /// Tiene lector, pero ninguna huella ni rostro registrados.
  notEnrolled,

  /// No le dio permiso a Inti (Face ID).
  denied,

  /// Demasiados intentos: el teléfono lo apagó un rato.
  lockedOut,

  /// El lector no respondió.
  unavailable;

  bool get ok => this == recognized;

  /// Volver a pedirla no cambia nada: hay que arreglarlo en el teléfono.
  bool get needsSetup => switch (this) {
    noSensor || notEnrolled || denied => true,
    recognized ||
    notRecognized ||
    dismissed ||
    lockedOut ||
    unavailable => false,
  };

  /// Lo que se dice donde el PIN también sirve. [sensor] es su nombre en este
  /// teléfono. `null` si no hay nada que decir.
  String? usePin(String sensor) => switch (this) {
    recognized || dismissed => null,
    notRecognized => 'No pudimos reconocerte. Escribe tu PIN.',
    noSensor => 'Este teléfono no tiene lector. Escribe tu PIN.',
    notEnrolled =>
      'Tu teléfono ya no tiene ninguna huella ni rostro. Escribe tu PIN.',
    denied => 'Inti no tiene permiso para usar $sensor. Escribe tu PIN.',
    lockedOut =>
      'Tu teléfono apagó el lector un rato, por varios intentos. Escribe tu '
          'PIN.',
    unavailable => 'El lector no respondió. Escribe tu PIN.',
  };
}

/// Comprueba que quien usa el teléfono es la persona dueña de la cuenta:
/// biometría del sistema (huella, Face ID) y un PIN de 6 dígitos de Inti.
abstract interface class IdentityVerifier {
  /// Si se puede usar la huella o el rostro ahora mismo: hay lector, hay algo
  /// registrado y el teléfono deja que Inti lo use.
  Future<bool> hasBiometrics();

  /// Pide la huella o el rostro.
  Future<BiometricResult> verifyBiometrics(String reason);

  /// Si ya hay un PIN creado en este teléfono.
  Future<bool> hasPin();

  /// Guarda el PIN (reemplaza el anterior).
  Future<void> setPin(String pin);

  /// Revisa el PIN de 6 dígitos de Inti. No cuenta los intentos: para eso está
  /// `PinGuard`.
  Future<bool> checkPin(String pin);

  /// Borra el PIN (al cerrar sesión).
  Future<void> clearPin();
}

/// Intentos seguidos de PIN antes de pedir el correo.
const int maxPinAttempts = 3;

/// Largo del PIN.
const int pinLength = 6;

/// Implementación del teléfono. Las pruebas la reemplazan por
/// [MockIdentityVerifier].
final identityVerifierProvider = Provider<IdentityVerifier>(
  (ref) => DeviceIdentityVerifier(),
);

/// Biometría real (`local_auth`) y PIN guardado cifrado
/// (`flutter_secure_storage`). El PIN nunca se guarda en claro: solo su
/// huella SHA-256 con sal.
class DeviceIdentityVerifier implements IdentityVerifier {
  DeviceIdentityVerifier({
    LocalAuthentication? auth,
    FlutterSecureStorage? storage,
  }) : _auth = auth ?? LocalAuthentication(),
       _storage = storage ?? const FlutterSecureStorage();

  final LocalAuthentication _auth;
  final FlutterSecureStorage _storage;

  static const _hashKey = 'pin_hash';

  /// Donde iba la sal antes. Lo guardado así todavía se entiende.
  static const _oldSaltKey = 'pin_salt';

  @override
  Future<bool> hasBiometrics() async {
    try {
      // `canCheckBiometrics` no sirve: dice que sí con solo tener el lector,
      // aunque no haya ninguna huella o Inti no tenga permiso.
      return (await _auth.getAvailableBiometrics()).isNotEmpty;
    } on Exception {
      return false;
    }
  }

  @override
  Future<BiometricResult> verifyBiometrics(String reason) async {
    try {
      final ok = await _auth.authenticate(
        localizedReason: reason,
        // Sin esto el diálogo del sistema sale en inglés.
        authMessages: const [
          AndroidAuthMessages(
            signInTitle: 'Confirma que eres tú',
            signInHint: '',
            cancelButton: 'Usar PIN',
          ),
          IOSAuthMessages(cancelButton: 'Usar PIN', localizedFallbackTitle: ''),
        ],
        biometricOnly: true,
      );
      return ok ? BiometricResult.recognized : BiometricResult.notRecognized;
    } on LocalAuthException catch (e) {
      return switch (e.code) {
        LocalAuthExceptionCode.userCanceled ||
        LocalAuthExceptionCode.systemCanceled ||
        LocalAuthExceptionCode.timeout ||
        LocalAuthExceptionCode.userRequestedFallback ||
        LocalAuthExceptionCode.authInProgress => BiometricResult.dismissed,
        LocalAuthExceptionCode.temporaryLockout ||
        LocalAuthExceptionCode.biometricLockout => BiometricResult.lockedOut,
        // Sin clave en el teléfono tampoco puede haber huella registrada.
        LocalAuthExceptionCode.noBiometricsEnrolled ||
        LocalAuthExceptionCode.noCredentialsSet => BiometricResult.notEnrolled,
        // iPhone contesta esto mismo cuando se le negó Face ID a la app.
        LocalAuthExceptionCode.noBiometricHardware =>
          await _hasSensor()
              ? BiometricResult.denied
              : BiometricResult.noSensor,
        _ => BiometricResult.unavailable,
      };
    } on Exception {
      return BiometricResult.unavailable;
    }
  }

  Future<bool> _hasSensor() async {
    try {
      return await _auth.canCheckBiometrics;
    } on Exception {
      return false;
    }
  }

  @override
  Future<bool> hasPin() async => await _storage.read(key: _hashKey) != null;

  @override
  Future<void> setPin(String pin) async {
    final salt = base64Encode(
      List<int>.generate(16, (_) => Random.secure().nextInt(256)),
    );
    // La sal y la huella van en un solo valor: si se guardaran por separado y
    // la segunda fallara, el PIN de antes dejaría de servir sin que haya otro.
    await _storage.write(key: _hashKey, value: '$salt:${_hash(pin, salt)}');
  }

  @override
  Future<bool> checkPin(String pin) async {
    final saved = await _storage.read(key: _hashKey);
    if (saved == null) return false;
    final parts = saved.split(':');
    final salt = parts.length == 2
        ? parts.first
        : await _storage.read(key: _oldSaltKey);
    return salt != null && _hash(pin, salt) == parts.last;
  }

  @override
  Future<void> clearPin() async {
    await _storage.delete(key: _hashKey);
    await _storage.delete(key: _oldSaltKey);
  }

  static String _hash(String pin, String salt) =>
      sha256.convert(utf8.encode('$salt:$pin')).toString();
}

/// Simulación para pruebas y demostraciones: la biometría siempre reconoce
/// y el PIN de prueba es 123456 (hasta que se cree otro).
class MockIdentityVerifier implements IdentityVerifier {
  MockIdentityVerifier({required this.latency, this.withPin = true});

  final Duration latency;
  final bool withPin;

  static const demoPin = '123456';

  late String? _pin = withPin ? demoPin : null;

  @override
  Future<bool> hasBiometrics() async => true;

  @override
  Future<BiometricResult> verifyBiometrics(String reason) async {
    await Future<void>.delayed(latency);
    return BiometricResult.recognized;
  }

  @override
  Future<bool> hasPin() async => _pin != null;

  @override
  Future<void> setPin(String pin) async => _pin = pin;

  @override
  Future<bool> checkPin(String pin) async {
    await Future<void>.delayed(latency ~/ 2);
    return pin == _pin;
  }

  @override
  Future<void> clearPin() async => _pin = null;
}

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/security/identity.dart';
import 'package:inti/core/security/pin_attempts.dart';
import 'package:inti/core/session/session.dart';

/// Qué dijo la revisión de un PIN.
enum PinAnswer {
  /// Es el PIN: la cuenta vuelve a cero.
  right,

  /// No es, y quedan intentos.
  wrong,

  /// No es y era el último: ya no hay PIN y la app quedó bloqueada.
  last,
}

/// El único que revisa el PIN: al desbloquear, al confirmar que eres tú y al
/// cambiarlo.
///
/// Los tres llevan la misma cuenta. Si cada pantalla contara por su lado, quien
/// toma un teléfono abierto podría probar sin límite: basta cerrar la hoja y
/// abrirla otra vez. Al tercero seguido el PIN se borra y la app se bloquea;
/// para volver hay que entrar con el correo.
class PinGuard {
  const PinGuard(this._ref);

  final Ref _ref;

  IdentityVerifier get _identity => _ref.read(identityVerifierProvider);
  PinAttemptsNotifier get _attempts => _ref.read(pinAttemptsProvider.notifier);

  /// Cuántos intentos quedan.
  int get left => maxPinAttempts - _ref.read(pinAttemptsProvider);

  Future<PinAnswer> check(String pin) async {
    if (await _identity.checkPin(pin)) {
      await _attempts.reset();
      return PinAnswer.right;
    }
    await _attempts.fail();
    if (left > 0) return PinAnswer.wrong;
    // El PIN se borra ya, y la cuenta sigue hasta entrar de nuevo: cerrar la
    // app aquí tampoco regala más.
    await forgetPin(_identity);
    _ref.read(sessionProvider.notifier).lock();
    return PinAnswer.last;
  }

  /// "Te quedan 2 intentos". `null` si no se ha fallado ninguno.
  String? get warning => switch (left) {
    maxPinAttempts || <= 0 => null,
    1 => 'Te queda 1 intento: si falla, entras con tu correo.',
    final n => 'Te quedan $n intentos.',
  };

  /// Lo que se le dice a quien falló y puede seguir probando.
  String get wrong => ['El PIN no coincide.', ?warning].join(' ');
}

final pinGuardProvider = Provider<PinGuard>(PinGuard.new);

/// Borra el PIN de este teléfono. Si no se deja (pasa al restaurar un teléfono)
/// se sigue igual: el próximo que se cree lo reemplaza.
Future<void> forgetPin(IdentityVerifier identity) async {
  try {
    await identity.clearPin();
  } on Object {
    // Quedarse trabado aquí sería peor.
  }
}

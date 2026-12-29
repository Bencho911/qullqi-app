import 'package:inti/core/security/identity.dart';

/// Por qué un PIN se adivina fácil, dicho para quien lo está creando. `null` si
/// sirve.
///
/// No es un regaño: es lo primero que probaría alguien que tomó el teléfono.
String? easyPin(String pin) {
  final digits = [for (final d in pin.split('')) int.parse(d)];
  if (digits.toSet().length == 1) {
    return 'Un solo número repetido se adivina de una. Prueba con otro.';
  }
  if (_consecutive(digits, 1) || _consecutive(digits, -1)) {
    return 'Los números seguidos son lo primero que alguien probaría. Prueba '
        'con otro.';
  }
  if (digits.toSet().length == 2 || _repeats(pin) || _onThePad.contains(pin)) {
    return 'Ese PIN tiene un orden fácil de adivinar. Prueba con otro.';
  }
  if (_looksLikeDate(pin)) {
    return 'Parece una fecha, y las fechas se adivinan fácil. Prueba con otro.';
  }
  return null;
}

/// 123456, 654321 y también 890123.
bool _consecutive(List<int> digits, int step) {
  for (var i = 1; i < digits.length; i++) {
    if (digits[i] != (digits[i - 1] + step) % 10) return false;
  }
  return true;
}

/// 123123: la mitad escrita dos veces.
bool _repeats(String pin) =>
    pin.substring(0, pinLength ~/ 2) == pin.substring(pinLength ~/ 2);

/// Dibujos sobre las teclas y escaleras: están en todas las listas de los PIN
/// más usados.
const Set<String> _onThePad = {
  '112233', '332211', '445566', '778899', //
  '123321', '321123', '456654', '789987', //
  '123654', '456123', '789456', '321654', '987321', //
  '147258', '147852', '147369', '258369', '258147', '369258', '963852', //
  '159753', '159357', '753159', '357159', '951753', '951357', //
  '142536', '124578', '102030', '010203', '246810', '135790',
};

/// Si alguien leería ahí una fecha: 241026 (día, mes, año), 901024 (al revés),
/// 199010 o 101990 (mes y año).
bool _looksLikeDate(String pin) {
  int at(int from, int to) => int.parse(pin.substring(from, to));
  bool month(int m) => m >= 1 && m <= 12;
  // Con 2000, que fue bisiesto, el 29 de febrero también cuenta.
  bool day(int m, int d) =>
      month(m) && d >= 1 && d <= DateTime(2000, m + 1, 0).day;
  bool year(int y) => y >= 1900 && y < 2100;
  return day(at(2, 4), at(0, 2)) ||
      day(at(2, 4), at(4, 6)) ||
      (year(at(0, 4)) && month(at(4, 6))) ||
      (month(at(0, 2)) && year(at(2, 6)));
}

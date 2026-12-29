import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/format/sentences.dart';
import 'package:inti/core/money/money.dart';

void main() {
  test('une frases sin repetir el punto', () {
    expect(
      sentences(['Café Origen S.A.S.', 'Factura F-0041', '', 'Vence hoy']),
      'Café Origen S.A.S. Factura F-0041. Vence hoy',
    );
    expect(sentences(['¿Es tuya?', 'Dinos']), '¿Es tuya? Dinos');
    expect(sentences(const []), '');
  });

  test('una fila se oye con sus montos y cuentas como se dicen', () {
    expect(
      Cop.spokenRow(['Visa •• 4521', 'Vence en 3 días', r'$1.320.000']),
      'Visa terminada en 4521. Vence en 3 días. 1.320.000 pesos',
    );
  });
}

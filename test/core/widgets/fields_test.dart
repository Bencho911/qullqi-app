import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/widgets/widgets.dart';

TextEditingValue _type(String text, {int? caret}) =>
    const CopInputFormatter().formatEditUpdate(
      TextEditingValue.empty,
      TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: caret ?? text.length),
      ),
    );

/// Lo que queda al teclear [keys] de a una, como en el teléfono.
String _keys(String keys, {required bool cents}) {
  final formatter = CopInputFormatter(withCents: cents);
  var value = TextEditingValue.empty;
  for (final key in keys.split('')) {
    final text = '${value.text}$key';
    value = formatter.formatEditUpdate(
      value,
      TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      ),
    );
  }
  return value.text;
}

void main() {
  group('Puntos de miles al escribir', () {
    test('los pone solo', () {
      expect(_type('1250000').text, '1.250.000');
      expect(_type('900').text, '900');
      expect(_type('').text, '');
    });

    test('ignora lo que no es número, como al pegar desde el banco', () {
      expect(_type(r'$ 1.250.000 COP').text, '1.250.000');
    });

    test('no deja ceros a la izquierda', () {
      expect(_type('0050').text, '50');
    });

    test('el cursor se queda donde se estaba escribiendo', () {
      // "12|50000" pasa a "1.2|50.000": siguen quedando dos cifras antes.
      final v = _type('1250000', caret: 2);
      final before = v.text.substring(0, v.selection.baseOffset);
      expect(before.replaceAll('.', ''), '12');
    });
  });

  group('Corregir un monto', () {
    TextEditingValue change(
      String before,
      TextSelection selected,
      String after, {
      int? caret,
      bool cents = false,
    }) => CopInputFormatter(withCents: cents).formatEditUpdate(
      TextEditingValue(text: before, selection: selected),
      TextEditingValue(
        text: after,
        selection: TextSelection.collapsed(offset: caret ?? after.length),
      ),
    );
    TextSelection all(String s) =>
        TextSelection(baseOffset: 0, extentOffset: s.length);

    test('pegar encima de otro se entiende igual que en un campo vacío', () {
      const before = '2.500.000';
      for (final (pasted, expected) in [
        ('4500000.50', '4.500.000,50'),
        ('3,500,000', '3.500.000'),
        ('3.500.000,00', '3.500.000'),
        ('1234567', '1.234.567'),
      ]) {
        expect(
          change(before, all(before), pasted, cents: true).text,
          expected,
          reason: pasted,
        );
      }
      // Escribir una cifra encima de todo no es pegar.
      expect(change(before, all(before), '7').text, '7');
    });

    test('borrar justo después de un punto borra la cifra de antes', () {
      final value = change(
        '1.234.567',
        const TextSelection.collapsed(offset: 6),
        '1.234567',
        caret: 5,
      );
      expect(value.text, '123.567');
      // Sigue entre las mismas cifras.
      expect(value.text.substring(value.selection.end), '567');
    });
  });

  group('Centavos al escribir', () {
    test('van después de la coma, y son dos', () {
      expect(_keys('300,50', cents: true), '300,50');
      expect(_keys('1250,5', cents: true), '1.250,5');
      expect(_keys('300,509', cents: true), '300,50');
    });

    test('el punto también sirve: hay teclados que no traen la coma', () {
      expect(_keys('300.50', cents: true), '300,50');
      expect(_keys('1250.5', cents: true), '1.250,5');
      // Los puntos de miles que ya estaban no son centavos.
      expect(_keys('1250000', cents: true), '1.250.000');
      // Una segunda separación no cambia nada.
      expect(_keys('300,5.', cents: true), '300,5');
    });

    test('en pesos el punto es de miles, y no cambia la cifra', () {
      expect(_keys('1.250.000', cents: false), '1.250.000');
      expect(_keys('300.50', cents: false), '30.050');
    });
  });
}

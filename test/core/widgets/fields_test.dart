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
}

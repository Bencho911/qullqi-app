import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/data/request_key.dart';

void main() {
  test('reintentar lo mismo lleva el mismo número; si cambia algo, otro', () {
    final request = RequestKey();
    final first = request.of(('Café Origen', 900000));
    expect(request.of(('Café Origen', 900000)), first);
    final other = request.of(('Café Origen', 950000));
    expect(other, isNot(first));
    expect(request.of(('Café Origen', 950000)), other);
  });

  test('dos pantallas no comparten número', () {
    expect(RequestKey().of('a'), isNot(RequestKey().of('a')));
  });
}

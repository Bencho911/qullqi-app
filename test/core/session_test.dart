import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/session/session.dart';

void main() {
  test('las iniciales salen de letras, nunca de medio emoji', () {
    String of(String name) => AppUser(
      fullName: name,
      email: 'a@b.co',
      phone: '',
      hasBusiness: false,
    ).initials;
    expect(of('Camilo Restrepo Gómez'), 'CR');
    expect(of('  ángela   ñustes '), 'ÁÑ');
    expect(of('Ana 🌸'), 'A');
    expect(of('🌸 Ana María'), 'AM');
    expect(of('🌸'), '');
  });
}

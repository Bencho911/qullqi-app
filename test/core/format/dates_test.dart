import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/format/dates.dart';

void main() {
  test('una fecha en un renglón angosto solo se parte antes del año', () {
    expect(Dates.whole('12 de enero'), '12\u00A0de\u00A0enero');
    expect(
      Dates.whole('12 de enero de 2027'),
      '12\u00A0de\u00A0enero de\u00A02027',
    );
  });

  final now = DateTime(2026, 10, 24, 14, 45); // sábado

  test('día largo en español', () {
    expect(Dates.longDay(now, now), 'Sábado, 24 de octubre');
    expect(
      Dates.longDay(DateTime(2025, 10, 24), now),
      'Viernes, 24 de octubre de 2025',
    );
  });

  test('hoy, ayer y fecha', () {
    expect(Dates.relativeDay(DateTime(2026, 10, 24, 1), now), 'Hoy');
    expect(Dates.relativeDay(DateTime(2026, 10, 23, 23, 59), now), 'Ayer');
    expect(Dates.relativeDay(DateTime(2026, 10, 20), now), '20 de octubre');
    expect(
      Dates.relativeDay(DateTime(2025, 10, 20), now),
      '20 de octubre de 2025',
    );
    expect(Dates.relativeDay(DateTime(2025, 12, 31), DateTime(2026)), 'Ayer');
  });

  test('vencimientos', () {
    expect(Dates.dueLabel(DateTime(2026, 10, 24), now), 'Vence hoy');
    expect(Dates.dueLabel(DateTime(2026, 10, 25), now), 'Vence mañana');
    expect(Dates.dueLabel(DateTime(2026, 10, 27), now), 'Vence en 3 días');
    expect(Dates.dueLabel(DateTime(2026, 10, 23), now), 'Venció hace 1 día');
    expect(Dates.dueLabel(DateTime(2026, 10, 20), now), 'Venció hace 4 días');
  });

  test('hora con dos dígitos', () {
    expect(Dates.time(DateTime(2026, 1, 1, 9, 5)), '09:05');
  });
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/api/api_config.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/clock/colombia.dart';

void main() {
  test('un gasto de la noche se queda en su día y en su mes', () {
    // En UTC ya es noviembre.
    final t = readInstant('2026-11-01T01:30:00.000Z');
    expect(t, DateTime(2026, 10, 31, 20, 30));
    // Con otra zona, el mismo instante.
    expect(readInstant('2026-11-01T02:30:00+01:00'), t);
  });

  test('lo que se manda es el instante, no la hora sin zona', () {
    expect(
      writeInstant(DateTime(2026, 10, 31, 20, 30)),
      '2026-11-01T01:30:00.000Z',
    );
    for (final t in [
      DateTime(2026),
      DateTime(2026, 12, 31, 23, 59, 59, 999),
      DateTime(2028, 2, 29, 19),
    ]) {
      expect(readInstant(writeInstant(t)), t);
    }
  });

  test('un día no se corre', () {
    expect(readDay('2026-11-01'), DateTime(2026, 11));
    expect(writeDay(DateTime(2026, 11, 1, 23)), '2026-11-01');
  });

  test('con el servidor, la app anda con la hora de Colombia', () {
    ProviderContainer app(Uri? server) => ProviderContainer(
      overrides: [apiBaseUrlProvider.overrideWithValue(server)],
    );
    final colombia = app(Uri.parse('https://api.inti.app'));
    addTearDown(colombia.dispose);
    final now = colombia.read(clockProvider)();
    // Cinco horas menos que en UTC, esté donde esté el teléfono.
    final utc = DateTime.utc(now.year, now.month, now.day, now.hour + 5);
    expect(DateTime.now().difference(utc).inMinutes, inInclusiveRange(0, 60));
    final demo = app(null);
    addTearDown(demo.dispose);
    expect(demo.read(clockProvider), DateTime.now);
  });

  test('entre dos días cuenta días, aunque uno tenga 23 horas', () {
    for (var d = 0; d < 366; d++) {
      expect(
        daysBetween(DateTime(2026, 1, 1, 13), DateTime(2026, 1, 1 + d)),
        d,
      );
    }
    expect(daysBetween(DateTime(2026, 3, 30), DateTime(2026, 3, 28)), -2);
  });
}

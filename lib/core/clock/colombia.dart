/// La hora de Colombia, aunque el teléfono esté en otro país.
///
/// Es el único sitio donde un instante del servidor se vuelve una fecha de la
/// app, y al revés. Dentro de la app una fecha es lo que marca un reloj en
/// Colombia: con la zona del teléfono, un gasto del 31 a las 8 de la noche
/// caería, visto desde España, en el mes siguiente.
library;

/// Colombia no cambia la hora: siempre va cinco horas detrás de UTC.
const Duration _behindUtc = Duration(hours: 5);

/// Lo que marca un reloj en Colombia en ese [instant].
DateTime inColombia(DateTime instant) {
  final t = instant.toUtc().subtract(_behindUtc);
  return DateTime(
    t.year,
    t.month,
    t.day,
    t.hour,
    t.minute,
    t.second,
    t.millisecond,
    t.microsecond,
  );
}

/// El instante en que un reloj en Colombia marca [time]: lo contrario de
/// [inColombia].
DateTime instantOf(DateTime time) => DateTime.utc(
  time.year,
  time.month,
  time.day,
  time.hour,
  time.minute,
  time.second,
  time.millisecond,
  time.microsecond,
).add(_behindUtc);

DateTime colombiaNow() => inColombia(DateTime.now());

/// "2026-12-28T19:45:12.000Z", como llega del servidor.
DateTime readInstant(String iso) => inColombia(DateTime.parse(iso));

/// Como se le manda al servidor.
String writeInstant(DateTime time) => instantOf(time).toIso8601String();

/// "2026-11-01": un día, sin hora ni zona.
DateTime readDay(String day) {
  final d = DateTime.parse(day);
  return DateTime(d.year, d.month, d.day);
}

String writeDay(DateTime day) =>
    '${'${day.year}'.padLeft(4, '0')}-${'${day.month}'.padLeft(2, '0')}-'
    '${'${day.day}'.padLeft(2, '0')}';

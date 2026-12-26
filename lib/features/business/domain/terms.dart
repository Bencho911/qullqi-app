import 'package:inti/core/clock/clock.dart';

/// [n] días después de [day]. Cuenta días de calendario y no horas: donde
/// cambian la hora, sumar 24 horas puede caer en el día anterior.
DateTime daysAfter(DateTime day, int n) =>
    DateTime(day.year, day.month, day.day + n);

/// El vencimiento cuando cambia el día desde el que corre el plazo, de [was] a
/// [to].
///
/// Un plazo de los de siempre ("a los 15 días") se vuelve a contar. Una fecha
/// elegida en el calendario se queda, salvo que ya no sea posible: nada vence
/// antes de existir.
DateTime dueWhenMoved(
  DateTime due, {
  required DateTime was,
  required DateTime to,
  required List<int> usual,
}) {
  final term = daysBetween(was, due);
  return usual.contains(term) || due.isBefore(to) ? daysAfter(to, term) : due;
}

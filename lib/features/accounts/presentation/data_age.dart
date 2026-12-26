import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';

/// Qué tan reciente es un dato, para ponerlo después de su nombre: "Saldo
/// **de hace 5 min**", "Valor **del 22 de octubre**".
String dataAge(DateTime last, DateTime now) {
  final minutes = now.difference(last).inMinutes;
  if (minutes < 1) return 'de hace un momento';
  if (minutes < 60) return 'de hace $minutes min';
  final days = daysBetween(last, now);
  if (days == 0) {
    final hours = minutes ~/ 60;
    return 'de hace $hours ${hours == 1 ? 'hora' : 'horas'}';
  }
  return days == 1 ? 'de ayer' : 'del ${Dates.day(last, now)}';
}

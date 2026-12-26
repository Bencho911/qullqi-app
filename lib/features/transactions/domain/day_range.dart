import 'package:inti/core/format/dates.dart';

/// Dos días dentro de una frase: "20 al 24 de octubre", "28 de octubre al 3 de
/// noviembre" o, si es uno solo, "24 de octubre".
///
/// Si no es de este año lo dice, y si son dos años distintos, los dos: "24 de
/// octubre de 2024 al 24 de octubre de 2025".
String dayRange(DateTime from, DateTime to, DateTime now) {
  final end = Dates.day(to, now);
  if (from.year != to.year) {
    String full(DateTime d) => '${Dates.dayMonth(d)} de ${d.year}';
    return '${full(from)} al ${full(to)}';
  }
  if (from.month != to.month) return '${Dates.dayMonth(from)} al $end';
  return from.day == to.day ? end : '${from.day} al $end';
}

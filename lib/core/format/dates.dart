import 'package:inti/core/clock/clock.dart';

/// Fechas en español de Colombia, sin depender de cargar datos regionales.
abstract final class Dates {
  static const _months = [
    'enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', //
    'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre',
  ];
  static const _weekdays = [
    'lunes',
    'martes',
    'miércoles',
    'jueves',
    'viernes',
    'sábado',
    'domingo',
  ];

  static String month(DateTime d) => _months[d.month - 1];

  /// "marzo de 2027".
  static String monthYear(DateTime d) => '${month(d)} de ${d.year}';

  /// "octubre" o, si es de otro año que [now], "octubre de 2025".
  static String monthOf(DateTime d, DateTime now) =>
      d.year == now.year ? month(d) : monthYear(d);

  /// "24 de octubre". Para lo que la persona ya sabe de qué año es; si no,
  /// [day].
  static String dayMonth(DateTime d) => '${d.day} de ${month(d)}';

  /// "24 de octubre" o, si es de otro año que [now], "24 de octubre de 2025".
  static String day(DateTime d, DateTime now) =>
      d.year == now.year ? dayMonth(d) : '${dayMonth(d)} de ${d.year}';

  /// Una fecha dentro de un renglón angosto: "12 de enero" no se parte y, si
  /// lleva el año, "de 2027" baja entero.
  static String whole(String date) => date
      .replaceAll(' ', '\u00A0')
      .replaceFirst(RegExp(r'\u00A0(?=de\u00A0\d{4}$)'), ' ');

  /// "Sábado, 24 de octubre", también con el año si es otro.
  static String longDay(DateTime d, DateTime now) {
    final w = _weekdays[d.weekday - 1];
    return '${w[0].toUpperCase()}${w.substring(1)}, ${day(d, now)}';
  }

  /// "14:32".
  static String time(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}:'
      '${d.minute.toString().padLeft(2, '0')}';

  /// "Hoy", "Ayer", "22 de octubre" o "22 de octubre de 2025".
  static String relativeDay(DateTime d, DateTime now) {
    final diff = daysBetween(d, now);
    if (diff == 0) return 'Hoy';
    if (diff == 1) return 'Ayer';
    return day(d, now);
  }

  /// "10 meses", "1 año y 2 meses".
  static String span(int months) {
    String m(int n) => n == 1 ? '1 mes' : '$n meses';
    if (months < 12) return m(months);
    final y = months ~/ 12;
    final rest = months % 12;
    final years = y == 1 ? '1 año' : '$y años';
    return rest == 0 ? years : '$years y ${m(rest)}';
  }

  /// "Vence hoy", "Vence mañana", "Vence en 5 días", "Venció hace 2 días".
  static String dueLabel(DateTime due, DateTime now) {
    final days = daysBetween(now, due);
    if (days < 0) {
      final n = -days;
      return 'Venció hace $n ${n == 1 ? 'día' : 'días'}';
    }
    if (days == 0) return 'Vence hoy';
    if (days == 1) return 'Vence mañana';
    return 'Vence en $days días';
  }
}

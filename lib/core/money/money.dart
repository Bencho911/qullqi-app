import 'package:inti/core/format/sentences.dart';
import 'package:intl/intl.dart';

/// Formato de pesos colombianos: punto de miles, sin decimales.
///
/// El dinero se maneja siempre como `int` en pesos para evitar errores de
/// redondeo de `double`. El signo negativo es el menos tipográfico (U+2212):
/// mide lo mismo que el "+" y los dígitos quedan en columna.
abstract final class Cop {
  static final NumberFormat _grouped = NumberFormat('#,##0', 'es_CO');

  /// 1200000 -> "$1.200.000"; -85400 -> "−$85.400".
  static String format(int pesos, {bool signed = false}) {
    final abs = _grouped.format(pesos.abs());
    if (pesos < 0) return '−\$$abs';
    if (signed && pesos > 0) return '+\$$abs';
    return '\$$abs';
  }

  /// [format] para una frase que puede bajar de línea: el menos no se queda
  /// solo al final del renglón, con la cifra debajo como si fuera a favor.
  static String inText(int pesos) =>
      format(pesos).replaceFirst(r'−$', '−\u2060\$');

  /// Versión compacta para chips y ejes.
  ///
  /// 1250000 -> "$1,3 M"; 85400 -> "$85 mil". Primero redondea y después elige
  /// la unidad: 999.500 es "$1 M" y no "$1000 mil".
  static String compact(int pesos) {
    final a = pesos.abs();
    final sign = pesos < 0 ? '−' : '';
    if (a < 1000) return format(pesos);
    final thousands = (a / 1000).round();
    if (thousands < 1000) return '$sign\$$thousands mil';
    final tenths = (a / 100000).round();
    final millions = tenths < 100 && tenths % 10 != 0
        ? '${tenths ~/ 10},${tenths % 10}'
        : _grouped.format((a / 1000000).round());
    return '$sign\$$millions M';
  }

  /// Texto para lectores de pantalla: "menos 85.400 pesos".
  static String spoken(int pesos) {
    final n = _grouped.format(pesos.abs());
    return '${pesos < 0 ? 'menos ' : ''}$n pesos';
  }

  static final RegExp _inText = RegExp(
    r'([−-]?)\u2060?\+?\$(\d{1,3}(?:\.\d{3})*(?:,\d+)?)'
    r'( mil\b| M\b| millones\b)?',
  );

  static final RegExp _ending = RegExp('•{2,}[ \u00A0]');

  /// Una frase como se dice en voz alta, para el lector de pantalla: "Aquí
  /// sueles gastar $35.000." -> "Aquí sueles gastar 35.000 pesos.", "Visa ••
  /// 4521" -> "Visa terminada en 4521". `null` si no trae montos ni números de
  /// cuenta: se lee como está escrita.
  static String? spokenIn(String text) {
    if (!text.contains(r'$') && !text.contains('••')) return null;
    return text
        .replaceAllMapped(_inText, (m) {
          final unit = switch (m[3]) {
            ' mil' => ' mil pesos',
            ' M' || ' millones' => ' millones de pesos',
            _ => ' pesos',
          };
          return '${m[1]!.isEmpty ? '' : 'menos '}${m[2]}$unit';
        })
        .replaceAll(_ending, 'terminada en ');
  }

  /// Los datos de una fila en una sola frase para el lector de pantalla, con
  /// los montos y las cuentas como se dicen: "Café Origen S.A.S. Factura
  /// F-0041. Venció hace 4 días. 1.071.000 pesos".
  static String spokenRow(Iterable<String> parts) =>
      sentences(parts.map((s) => spokenIn(s) ?? s));

  /// Porcentaje con coma decimal: 3.7 -> "3,7 %".
  static String percent(double value, {int decimals = 0}) =>
      '${value.toStringAsFixed(decimals).replaceAll('.', ',')} %';
}

/// Lógica del teclado numérico: los dígitos se guardan como texto sin formato,
/// y los centavos, en las monedas que los usan, después de una coma.
abstract final class AmountInput {
  static const int maxDigits = 11;

  /// Centavos que se pueden escribir.
  static const int maxCents = 2;

  static String press(String digits, String key) {
    if (key == 'del') {
      return digits.isEmpty ? '' : digits.substring(0, digits.length - 1);
    }
    final comma = digits.indexOf(',');
    if (key == ',') {
      return comma >= 0 ? digits : '${digits.isEmpty ? '0' : digits},';
    }
    if (comma >= 0) {
      final next = '$digits$key';
      return next.length - comma - 1 > maxCents ? digits : next;
    }
    if (digits.isEmpty && (key == '0' || key == '000')) return '';
    final next = '$digits$key';
    // Si no cabe, la tecla no hace nada: nunca se recorta lo ya escrito.
    return next.length > maxDigits ? digits : next;
  }

  /// La parte entera.
  static int value(String digits) {
    final whole = digits.split(',').first;
    return whole.isEmpty ? 0 : int.parse(whole);
  }

  /// Con los centavos. "20," todavía es 20.
  static double exact(String digits) => digits.contains(',')
      ? double.parse('${digits.replaceAll(',', '.')}0')
      : value(digits).toDouble();

  /// Como se ve: "1234,5" -> "1.234,5".
  static String shown(String digits) {
    final parts = digits.split(',');
    final whole = Cop.format(value(digits)).substring(1);
    return parts.length < 2 ? whole : '$whole,${parts[1]}';
  }
}

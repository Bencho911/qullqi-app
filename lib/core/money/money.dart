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

  /// Versión compacta para chips y ejes.
  ///
  /// 1250000 -> "$1,3 M"; 85400 -> "$85 mil".
  static String compact(int pesos) {
    final a = pesos.abs();
    final sign = pesos < 0 ? '−' : '';
    if (a >= 1000000) {
      final m = a / 1000000;
      final txt = m >= 10 || m == m.roundToDouble()
          ? m.round().toString()
          : m.toStringAsFixed(1).replaceAll('.', ',');
      return '$sign\$$txt M';
    }
    if (a >= 1000) return '$sign\$${(a / 1000).round()} mil';
    return format(pesos);
  }

  /// Texto para lectores de pantalla: "menos 85.400 pesos".
  static String spoken(int pesos) {
    final n = _grouped.format(pesos.abs());
    return '${pesos < 0 ? 'menos ' : ''}$n pesos';
  }

  static final RegExp _inText = RegExp(
    r'([−-]?)\+?\$(\d{1,3}(?:\.\d{3})*(?:,\d+)?)( mil\b| M\b)?',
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
            ' M' => ' millones de pesos',
            _ => ' pesos',
          };
          return '${m[1]!.isEmpty ? '' : 'menos '}${m[2]}$unit';
        })
        .replaceAll(_ending, 'terminada en ');
  }

  /// Porcentaje con coma decimal: 3.7 -> "3,7 %".
  static String percent(double value, {int decimals = 0}) =>
      '${value.toStringAsFixed(decimals).replaceAll('.', ',')} %';
}

/// Lógica del teclado numérico: los dígitos se guardan como texto sin formato.
abstract final class AmountInput {
  static const int maxDigits = 11;

  static String press(String digits, String key) {
    if (key == 'del') {
      return digits.isEmpty ? '' : digits.substring(0, digits.length - 1);
    }
    if (digits.isEmpty && (key == '0' || key == '000')) return '';
    final next = '$digits$key';
    // Si no cabe, la tecla no hace nada: nunca se recorta lo ya escrito.
    return next.length > maxDigits ? digits : next;
  }

  static int value(String digits) => digits.isEmpty ? 0 : int.parse(digits);
}

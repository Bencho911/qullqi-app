import 'package:inti/core/money/money.dart';

/// Una tasa anual en palabras de la calle: 0.098 -> "9,8 % al año".
String perYear(double rate) {
  // Redondeado a un decimal, para que 0.27 * 100 no dé "27,0".
  final tenths = (rate * 1000).round();
  return '${Cop.percent(tenths / 10, decimals: tenths % 10 == 0 ? 0 : 1)} al '
      'año';
}

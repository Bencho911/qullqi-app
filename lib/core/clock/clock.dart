import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/api/api_config.dart';
import 'package:inti/core/clock/colombia.dart';

/// Hora actual inyectable: las pruebas fijan una fecha y todo lo que depende
/// de "hoy" (vencimientos, "Ayer", saludos) se vuelve reproducible.
///
/// Con el servidor es la de Colombia, como la de todo lo que llega de él.
///
/// Es para anotar cuándo pasó algo. Para mostrar o calcular con la fecha de
/// hoy se observa [nowProvider].
final clockProvider = Provider<DateTime Function()>(
  (ref) => ref.watch(apiBaseUrlProvider) == null ? DateTime.now : colombiaNow,
);

/// La fecha con la que se hacen las cuentas en pantalla ("vence en 3 días").
///
/// La app la refresca al volver de segundo plano y a medianoche: con Inti
/// abierta desde ayer, lo que vence hoy no puede seguir diciendo "mañana".
final nowProvider = NotifierProvider<NowNotifier, DateTime>(NowNotifier.new);

class NowNotifier extends Notifier<DateTime> {
  @override
  DateTime build() => ref.watch(clockProvider)();

  void refresh() => state = ref.read(clockProvider)();
}

/// Fecha sin hora (medianoche local).
DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

/// La medianoche con que empieza el día [days] después de [d] (antes, si es
/// negativo).
DateTime dayAfter(DateTime d, [int days = 1]) =>
    DateTime(d.year, d.month, d.day + days);

/// Días calendario entre dos fechas (sin importar la hora).
///
/// Para escoger entre todos los movimientos, mejor sacar una vez las dos puntas
/// con [dayAfter] y comparar: armar fechas por cada uno, con miles, se siente.
///
/// En UTC, donde todos los días tienen 24 horas: en un teléfono que está en un
/// país que cambia la hora, un día al año tiene 23.
int daysBetween(DateTime from, DateTime to) => DateTime.utc(
  to.year,
  to.month,
  to.day,
).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Hora actual inyectable: las pruebas fijan una fecha y todo lo que depende
/// de "hoy" (vencimientos, "Ayer", saludos) se vuelve reproducible.
///
/// Es para anotar cuándo pasó algo. Para mostrar o calcular con la fecha de
/// hoy se observa [nowProvider].
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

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
int daysBetween(DateTime from, DateTime to) =>
    dateOnly(to).difference(dateOnly(from)).inDays;

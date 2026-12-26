import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/features/sharing/domain/sharing.dart';

// Cómo se habla de las personas en toda el área.
//
// "Tú" cambia el verbo y la preposición ("Pagaste tú", "Te toca a ti"); los
// demás van por su nombre. Cada frase se arma aquí para que ninguna pantalla
// diga "Pagó Tú".

/// Cómo se escribe un monto: [Cop.format] para leer, [Cop.spoken] para oír.
typedef Pesos = String Function(int pesos);

/// "Ana", "Ana y Beto", "Ana, Beto e Inés".
String joinNames(List<String> names) {
  if (names.length < 2) return names.join();
  final last = names.last;
  // La "y" cambia antes del sonido i: "Laura e Inés".
  final and = RegExp('^(i|í|hi(?!e))', caseSensitive: false).hasMatch(last)
      ? 'e'
      : 'y';
  // Espacio duro: el último nombre no queda solo en otra línea.
  return '${names.sublist(0, names.length - 1).join(', ')} $and\u00A0$last';
}

/// Los primeros [max] y cuántos faltan: "Casa, Viaje a Cartagena y 2 más".
String someOf(List<String> names, {int max = 3}) => names.length <= max
    ? joinNames(names)
    : '${names.take(max - 1).join(', ')} y ${names.length - max + 1} más';

/// Primera letra en mayúscula, para empezar una línea con una frase.
String capital(String s) =>
    s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';

/// El nombre de un grupo donde no cabe completo: la primera palabra que dice
/// algo. "La oficina" es "Oficina", no "La".
String shortGroupName(String name) {
  const fillers = {
    'el', 'la', 'los', 'las', 'un', 'una', 'mi', 'mis', //
    'de', 'del', 'en', 'con', 'para',
  };
  final words = name.trim().split(RegExp(r'\s+'));
  return capital(
    words.firstWhere(
      (w) => !fillers.contains(w.toLowerCase()),
      orElse: () => words.first,
    ),
  );
}

/// "Laura, Andrés y tú": los demás primero y tú de último. Si son más de
/// [max], el resto se cuenta: "Laura, Andrés y 5 más".
String namesOf(Iterable<Person> people, {int max = 4}) {
  return someOf([
    for (final p in people)
      if (!p.isMe) p.name,
    if (people.any((p) => p.isMe)) 'tú',
  ], max: max);
}

/// "hoy", "ayer", "21 de octubre" o, si es de otro año, "21 de octubre de
/// 2025".
String dayOf(DateTime d, DateTime now) =>
    Dates.relativeDay(d, now).toLowerCase();

/// "hoy", "ayer" o "el 21 de octubre": cuándo pasó algo.
String onDay(DateTime d, DateTime now) {
  final day = dayOf(d, now);
  return day.contains(' ') ? 'el $day' : day;
}

/// "2 personas", "1 persona".
String peopleCount(int n) => n == 1 ? '1 persona' : '$n personas';

/// "Te deben $74.500", "Debes $30.000" o "Estás a mano".
String myBalanceLine(int balance, {Pesos pesos = Cop.format}) => balance > 0
    ? 'Te deben ${pesos(balance)}'
    : balance < 0
    ? 'Debes ${pesos(-balance)}'
    : 'Estás a mano';

/// Lo mismo, pero hablando de cualquier persona.
String balanceLineOf(Person p, int balance, {Pesos pesos = Cop.format}) {
  if (p.isMe) return myBalanceLine(balance, pesos: pesos);
  return balance > 0
      ? 'Le deben ${pesos(balance)}'
      : balance < 0
      ? 'Debe ${pesos(-balance)}'
      : 'A mano';
}

/// "Laura te debe $30.000", "Le debes $30.000 a Laura".
String owesLine(
  Person from,
  Person to,
  int amount, {
  Pesos pesos = Cop.format,
}) => to.isMe
    ? '${from.name} te debe ${pesos(amount)}'
    : from.isMe
    ? 'Le debes ${pesos(amount)} a ${to.name}'
    : '${from.name} le debe ${pesos(amount)} a ${to.name}';

/// "Laura te pagó $30.000", "Le pagaste $30.000 a Laura". Sin [amount], solo
/// quién le pagó a quién.
String paidBackLine(
  Person from,
  Person to, [
  int? amount,
  Pesos pesos = Cop.format,
]) {
  final much = amount == null ? '' : ' ${pesos(amount)}';
  return to.isMe
      ? '${from.name} te pagó$much'
      : from.isMe
      ? 'Le pagaste$much a ${to.name}'
      : '${from.name} le pagó$much a ${to.name}';
}

/// "Pagaste tú", "Pagó Laura".
String paidByLine(Person p) => p.isMe ? 'Pagaste tú' : 'Pagó ${p.name}';

/// "Te toca a ti", "Le toca a Laura".
String shareLine(Person p) => p.isMe ? 'Te toca a ti' : 'Le toca a ${p.name}';

/// "Te tocan $120.000": lo tuyo de un gasto que pagó cualquiera.
String myShareLine(int share, {Pesos pesos = Cop.format}) =>
    share == 0 ? 'No te toca' : 'Te tocan ${pesos(share)}';

/// "Separaste $500.000", "Anotamos $500.000 de Laura": lo que quedó para una
/// meta, con el mismo verbo del botón que lo anotó.
String putLine(Person p, int amount, {Pesos pesos = Cop.format}) => p.isMe
    ? 'Separaste ${pesos(amount)}'
    : 'Anotamos ${pesos(amount)} de ${p.name}';

/// Recordatorio de una deuda, para mandar por chat. Amable: es alguien
/// cercano, no un cobro.
String debtReminder(PersonDebt d) =>
    'Hola, ${d.person}. Te recuerdo los ${Cop.format(d.amount)}'
    '${d.concept.isEmpty ? '' : ' (${d.concept})'}. Me los puedes pasar '
    'cuando te quede fácil. ¡Gracias!';

/// Lo mismo con las cuentas de un grupo.
String groupReminder(SharedGroup group, Person who, int amount) =>
    'Hola, ${who.name}. Hice las cuentas de ${group.name} y para quedar a '
    'mano faltan ${Cop.format(amount)}. Me los puedes pasar cuando te quede '
    'fácil. ¡Gracias!';

/// Cuánto pone cada quien, para mandar al grupo de la salida.
String splitMessage(BillSplit s, {required int tipPercent}) {
  final bill = tipPercent == 0
      ? 'La cuenta fue de ${Cop.format(s.bill)}.'
      : 'La cuenta fue de ${Cop.format(s.bill)} y con propina del '
            '$tipPercent % queda en ${Cop.format(s.total)}.';
  return '$bill Entre ${s.people}, cada persona pone '
      '${Cop.format(s.perPerson)}.';
}

/// "Laura: le deben $530.000", para enumerar cómo va cada quien.
String balanceSentence(Person p, int balance, {Pesos pesos = Cop.format}) {
  final line = balanceLineOf(p, balance, pesos: pesos);
  return '${p.label}: ${line[0].toLowerCase()}${line.substring(1)}';
}

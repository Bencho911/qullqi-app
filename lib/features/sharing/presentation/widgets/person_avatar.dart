import 'package:flutter/material.dart';

import 'package:inti/core/theme/app_colors.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/rows.dart';
import 'package:inti/features/sharing/domain/sharing.dart';

/// Los tonos de las personas. Ni verde ni rojo: aquí se habla de quién debe, y
/// esos dos ya significan plata que entra y algo vencido.
const List<Hue> _hues = [Hue.blue, Hue.violet, Hue.ochre, Hue.orange];

/// El tono de una persona. Sale de su nombre: es el mismo en un grupo, en las
/// deudas y en las metas, y no cambia aunque alguien se vaya.
Hue personHue(String name) {
  var h = 0;
  for (final unit in name.trim().toLowerCase().codeUnits) {
    h = (h * 33 + unit) % 1000003;
  }
  return _hues[h % _hues.length];
}

/// Color sólido de una persona en una barra. El tuyo es el de la tierra.
Color personColor(BuildContext context, Person p) {
  final c = context.colors;
  return p.isMe ? c.ground : c.hue(personHue(p.name)).ink;
}

/// "Juan Pérez" es "JP"; "Laura", "L".
String initialsOf(String name) {
  final words = name.trim().split(RegExp(r'\s+'));
  final letters = [
    words.first,
    if (words.length > 1) words.last,
  ].map((w) => w.characters.isEmpty ? '' : w.characters.first);
  return letters.join().toUpperCase();
}

/// El nombre con el que uno llama a alguien, para donde no cabe completo.
String firstName(String name) => name.trim().split(RegExp(r'\s+')).first;

/// Una persona: sus iniciales en su color. Tú siempre vas con el color de la
/// tierra.
class PersonAvatar extends StatelessWidget {
  const PersonAvatar(
    this.name, {
    super.key,
    this.isMe = false,
    this.size = AppSize.leading,
  });

  PersonAvatar.of(Person p, {super.key, this.size = AppSize.leading})
    : name = p.label,
      isMe = p.isMe;

  final String name;
  final bool isMe;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return LeadingText(
      isMe ? 'Tú' : initialsOf(name),
      size: size,
      tint: isMe ? Tint(c.onGround, c.ground) : c.hue(personHue(name)),
    );
  }
}

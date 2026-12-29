/// Versión que se muestra al final del perfil.
const String appVersion = '0.1.0';

/// Correo de ayuda.
const String supportEmail = 'ayuda@inti.app';

/// Un correo que, si no cabe en la línea, se parte donde se puede leer: después
/// de la @ o de un punto del nombre, y no en la mitad de una palabra. El
/// dominio solo se parte si es largo: "gmail." y "com" no dicen nada sueltos.
String breakableEmail(String email) {
  final at = email.lastIndexOf('@');
  if (at < 0) return email;
  String parts(String s) =>
      s.replaceAllMapped(RegExp('[._-]'), (m) => '${m[0]}\u200B');
  final domain = email.substring(at + 1);
  return '${parts(email.substring(0, at))}@\u200B'
      '${domain.length > 16 ? parts(domain) : domain}';
}

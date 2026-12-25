/// Versión que se muestra al final del perfil.
const String appVersion = '0.1.0';

/// Correo de ayuda.
const String supportEmail = 'ayuda@inti.app';

/// Un correo que, si no cabe en la línea, se parte después de la @ y no en la
/// mitad de una palabra.
String breakableEmail(String email) => email.replaceFirst('@', '@\u200B');

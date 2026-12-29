import 'dart:math';

final Random _random = Random.secure();

/// Un identificador que no se repite entre teléfonos (UUID versión 4).
String newUuid() {
  final bytes = List.generate(16, (_) => _random.nextInt(256));
  bytes[6] = bytes[6] & 0x0f | 0x40;
  bytes[8] = bytes[8] & 0x3f | 0x80;
  final hex = [for (final b in bytes) b.toRadixString(16).padLeft(2, '0')]
      .join();
  return [
    for (final (from, to) in const [(0, 8), (8, 12), (12, 16), (16, 20)])
      hex.substring(from, to),
    hex.substring(20),
  ].join('-');
}

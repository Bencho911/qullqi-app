import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:inti/core/api/api_client.dart';
import 'package:inti/core/api/json.dart';
import 'package:path_provider/path_provider.dart';

/// Dónde queda la copia del servidor cuando se cierra la app.
abstract interface class CopyStore {
  /// La que hay, o `null` si no hay ninguna o no se puede leer. Una dañada se
  /// bota: se baja otra vez.
  Future<Json?> read();

  Future<void> write(Json copy);

  Future<void> delete();
}

final copyStoreProvider = Provider<CopyStore>(
  (ref) => EncryptedCopyStore(
    storage: ref.watch(secureStorageProvider),
    folder: getApplicationSupportDirectory,
  ),
);

/// Un archivo cifrado, con la llave en el almacén seguro del teléfono: sin ella
/// no se puede leer, y borrarla es borrar la copia.
class EncryptedCopyStore implements CopyStore {
  const EncryptedCopyStore({required this.storage, required this.folder});

  final FlutterSecureStorage storage;
  final Future<Directory> Function() folder;

  static const _key = 'copy_key';

  Future<File> _file() async => File('${(await folder()).path}/inti.copy');

  @override
  Future<Json?> read() async {
    final file = await _file();
    if (!file.existsSync()) return null;
    // Si el almacén no responde, la copia puede estar bien: falla sin botarla.
    final key = await storage.read(key: _key);
    try {
      final sealed = await file.readAsBytes();
      // En otro hilo: con años de movimientos, la pantalla se quedaría quieta.
      return await Isolate.run(
        () =>
            jsonDecode(utf8.decode(gzip.decode(unseal(sealed, key!)))) as Json,
      );
    } on Object {
      await delete();
      return null;
    }
  }

  @override
  Future<void> write(Json copy) async {
    var key = await storage.read(key: _key);
    if (key == null) {
      key = base64Encode(_randomBytes(32));
      await storage.write(key: _key, value: key);
    }
    final secret = key;
    final sealed = await Isolate.run(
      () => seal(gzip.encode(utf8.encode(jsonEncode(copy))), secret),
    );
    // Primero aparte y después en su lugar: si el teléfono cierra la app en la
    // mitad, queda la anterior completa.
    final file = await _file();
    final draft = await File('${file.path}.new')
        .writeAsBytes(sealed, flush: true);
    await draft.rename(file.path);
  }

  @override
  Future<void> delete() async {
    await storage.delete(key: _key);
    final file = await _file();
    if (file.existsSync()) await file.delete();
  }
}

// Cifrado con HMAC-SHA256, que es lo que trae `crypto`: numera bloques para
// sacar un relleno que nadie puede adivinar sin la llave, y firma el resultado
// para notar si algo cambió. Con un paquete de AES solo cambiarían estas dos
// funciones.

const int _version = 1;
const int _nonceLength = 16;

/// Lo que mide cada bloque del relleno, y también la firma.
const int _digestLength = 32;

List<int> _randomBytes(int count) {
  final random = math.Random.secure();
  return List.generate(count, (_) => random.nextInt(256));
}

/// Cifra [plain] con [key] (32 bytes en base64).
Uint8List seal(List<int> plain, String key) {
  final nonce = _randomBytes(_nonceLength);
  final body = BytesBuilder(copy: false)
    ..addByte(_version)
    ..add(nonce)
    ..add(_mix(plain, key, nonce));
  final signed = body.toBytes();
  return Uint8List.fromList([...signed, ..._tag(signed, key)]);
}

/// Lo contrario de [seal]. Falla si no es la llave o si algo cambió.
Uint8List unseal(Uint8List sealed, String key) {
  final end = sealed.length - _digestLength;
  if (end < 1 + _nonceLength || sealed.first != _version) {
    throw const FormatException('No es una copia de Inti');
  }
  final signed = Uint8List.sublistView(sealed, 0, end);
  if (Digest(Uint8List.sublistView(sealed, end)) != Digest(_tag(signed, key))) {
    throw const FormatException('La copia está dañada');
  }
  final nonce = Uint8List.sublistView(sealed, 1, 1 + _nonceLength);
  return _mix(Uint8List.sublistView(sealed, 1 + _nonceLength, end), key, nonce);
}

/// Una llave para cada uso, sacada de la guardada.
Hmac _use(String key, String use) => Hmac(
  sha256,
  Hmac(sha256, base64Decode(key)).convert(utf8.encode(use)).bytes,
);

List<int> _tag(List<int> signed, String key) =>
    _use(key, 'firmar').convert(signed).bytes;

/// Cifra y descifra: es la misma cuenta.
Uint8List _mix(List<int> bytes, String key, List<int> nonce) {
  final hmac = _use(key, 'cifrar');
  final block = Uint8List(_nonceLength + 8)..setAll(0, nonce);
  final counter = ByteData.sublistView(block, _nonceLength);
  final out = Uint8List(bytes.length);
  for (var at = 0; at < bytes.length; at += _digestLength) {
    counter.setUint64(0, at);
    final pad = hmac.convert(block).bytes;
    final end = math.min(at + _digestLength, bytes.length);
    for (var i = at; i < end; i++) {
      out[i] = bytes[i] ^ pad[i - at];
    }
  }
  return out;
}

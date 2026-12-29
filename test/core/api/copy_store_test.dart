import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/api/copy_store.dart';
import 'package:inti/core/api/json.dart';

import '../../helpers/fake_phone.dart';

void main() {
  late Directory folder;
  late MemoryVault vault;
  late EncryptedCopyStore store;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('inti_copia');
    vault = MemoryVault();
    store = EncryptedCopyStore(storage: vault, folder: () async => folder);
  });

  tearDown(() => folder.deleteSync(recursive: true));

  final copy = <String, Object?>{
    'owner': 'ana',
    'lists': {
      'transactions': {
        'm-1': [
          7,
          {'title': 'Droguería Ñuñez', 'amount': 85400},
        ],
      },
    },
  };

  File file() => folder.listSync().whereType<File>().single;

  test('vuelve igual, y en el archivo no se lee nada', () async {
    await store.write(copy);
    expect(await store.read(), copy);
    final bytes = file().readAsBytesSync();
    final text = latin1.decode(bytes);
    for (final secret in ['Droguer', '85400', 'transactions', 'ana']) {
      expect(text, isNot(contains(secret)));
    }
    // Ni comprimido: lo que gzip pone al comienzo tampoco está.
    expect(bytes.sublist(0, 40), isNot(containsAllInOrder([0x1f, 0x8b])));
  });

  test('guardar lo mismo dos veces no deja el mismo archivo', () async {
    await store.write(copy);
    final first = file().readAsBytesSync();
    await store.write(copy);
    expect(file().readAsBytesSync(), isNot(first));
    expect(await store.read(), copy);
  });

  test('sin haber guardado nada, no hay nada', () async {
    expect(await store.read(), isNull);
    await store.delete();
  });

  test('una copia dañada, o recortada, se bota', () async {
    for (final damage in [
      (Uint8List b) => b..[b.length ~/ 2] ^= 1,
      (Uint8List b) => b..[b.length - 1] ^= 1,
      (Uint8List b) => Uint8List.sublistView(b, 0, b.length ~/ 2),
      (Uint8List b) => Uint8List(0),
    ]) {
      await store.write(copy);
      final f = file()..writeAsBytesSync(damage(file().readAsBytesSync()));
      expect(await store.read(), isNull);
      expect(f.existsSync(), isFalse);
      expect(vault.values, isEmpty);
      // Y se puede volver a guardar.
      await store.write(copy);
      expect(await store.read(), copy);
    }
  });

  test('con otra llave, o sin llave, no se abre', () async {
    await store.write(copy);
    vault.values['copy_key'] = base64Encode(List.filled(32, 1));
    expect(await store.read(), isNull);
    await store.write(copy);
    vault.values.clear();
    expect(await store.read(), isNull);
  });

  test('si el almacén no responde, no la bota', () async {
    await store.write(copy);
    vault.broken = true;
    await expectLater(store.read(), throwsException);
    vault.broken = false;
    expect(await store.read(), copy);
  });

  test('borrarla se lleva también la llave', () async {
    await store.write(copy);
    await store.delete();
    expect(folder.listSync(), isEmpty);
    expect(vault.values, isEmpty);
  });

  test('si la app se cerró a mitad de guardar, queda la anterior', () async {
    await store.write(copy);
    File('${folder.path}/inti.copy.new').writeAsBytesSync([1, 2, 3]);
    expect(await store.read(), copy);
    await store.write({...copy, 'owner': 'luis'});
    expect((await store.read())!['owner'], 'luis');
  });

  test('años de movimientos caben y se abren rápido', () async {
    final big = <String, Object?>{
      'lists': {
        'transactions': {
          for (var i = 0; i < 20000; i++)
            'm-$i': [
              i,
              {
                'id': 'm-$i',
                'title': 'Compra $i',
                'amount': i * 37,
                'note': null,
              },
            ],
        },
      },
    };
    final watch = Stopwatch()..start();
    await store.write(big);
    expect((await store.read())!['lists'], isA<Json>());
    expect(watch.elapsed, lessThan(const Duration(seconds: 20)));
    expect(file().lengthSync(), lessThan(1 << 20));
  });
}

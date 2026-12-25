// Genera los íconos de Inti y las imágenes de arranque de iOS y Android con el
// mismo dibujo que se ve dentro de la app (`IntiMarkPainter`).
//
//   flutter test tool/iconos_test.dart
//
// Se corre a mano cuando cambia el símbolo; las imágenes quedan en el repo.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/widgets/inti_logo.dart';

const _android = 'android/app/src/main/res';
const _ios = 'ios/Runner/Assets.xcassets';

/// Píxeles por dp en cada densidad de Android.
const _densities = {
  'mdpi': 1.0,
  'hdpi': 1.5,
  'xhdpi': 2.0,
  'xxhdpi': 3.0,
  'xxxhdpi': 4.0,
};

/// El símbolo sobre el cielo de día y sobre el de noche.
const _dayMark = IntiMarkPainter(MarkStyle.badge, sky: IntiMarkPainter.deepSky);
const _nightMark = IntiMarkPainter(MarkStyle.badge);

typedef _Draw = void Function(Canvas canvas, Size size);

/// El símbolo de [mark] puntos en el centro de un lienzo mayor.
_Draw _centered(IntiMarkPainter painter, double mark, double canvas) =>
    (c, size) {
      final side = size.width * mark / canvas;
      c
        ..save()
        ..translate((size.width - side) / 2, (size.height - side) / 2);
      painter.paint(c, Size.square(side));
      c.restore();
    };

Future<void> _write(
  WidgetTester tester,
  String path,
  double px,
  _Draw draw, {
  bool opaque = false,
}) async {
  final side = px.round();
  final recorder = ui.PictureRecorder();
  draw(Canvas(recorder), Size.square(side.toDouble()));
  final bytes = await tester.runAsync(() async {
    final image = await recorder.endRecording().toImage(side, side);
    final data = await image.toByteData(
      format: opaque ? ui.ImageByteFormat.rawRgba : ui.ImageByteFormat.png,
    );
    image.dispose();
    return data!.buffer.asUint8List();
  });
  File(path)
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(opaque ? _rgbPng(bytes!, side) : bytes!);
}

/// PNG sin canal de transparencia: la App Store rechaza el ícono si lo trae,
/// aunque sea opaco.
Uint8List _rgbPng(Uint8List rgba, int side) {
  final rows = BytesBuilder();
  for (var y = 0; y < side; y++) {
    rows.addByte(0);
    for (var x = 0; x < side; x++) {
      final i = (y * side + x) * 4;
      rows.add([rgba[i], rgba[i + 1], rgba[i + 2]]);
    }
  }
  List<int> word(int v) => [
    v >> 24 & 255,
    v >> 16 & 255,
    v >> 8 & 255,
    v & 255,
  ];
  int crc(List<int> data) {
    var c = 0xffffffff;
    for (final b in data) {
      c ^= b;
      for (var k = 0; k < 8; k++) {
        c = c.isOdd ? 0xedb88320 ^ (c >> 1) : c >> 1;
      }
    }
    return c ^ 0xffffffff;
  }

  List<int> chunk(String type, List<int> data) {
    final body = [...ascii.encode(type), ...data];
    return [...word(data.length), ...body, ...word(crc(body))];
  }

  return Uint8List.fromList([
    0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, //
    ...chunk('IHDR', [...word(side), ...word(side), 8, 2, 0, 0, 0]),
    ...chunk('IDAT', ZLibCodec(level: 9).encode(rows.takeBytes())),
    ...chunk('IEND', const []),
  ]);
}

void main() {
  testWidgets('ícono de iOS', (tester) async {
    const dir = '$_ios/AppIcon.appiconset';
    final contents = jsonDecode(
      File('$dir/Contents.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final done = <String>{};
    for (final item
        in (contents['images'] as List).cast<Map<String, dynamic>>()) {
      final name = item['filename'] as String?;
      if (name == null || !done.add(name)) continue;
      final points = double.parse((item['size'] as String).split('x').first);
      final scale = double.parse((item['scale'] as String).replaceAll('x', ''));
      await _write(
        tester,
        '$dir/$name',
        points * scale,
        const IntiMarkPainter(MarkStyle.full).paint,
        opaque: true,
      );
    }
    expect(done, isNotEmpty);
  });

  testWidgets('imagen de arranque de iOS', (tester) async {
    for (final (suffix, scale) in [('', 1.0), ('@2x', 2.0), ('@3x', 3.0)]) {
      for (final (night, mark) in [('', _dayMark), ('Night', _nightMark)]) {
        await _write(
          tester,
          '$_ios/LaunchImage.imageset/LaunchImage$night$suffix.png',
          120 * scale,
          mark.paint,
        );
      }
    }
  });

  testWidgets('íconos y arranque de Android', (tester) async {
    for (final MapEntry(key: name, value: k) in _densities.entries) {
      // Android 7 y anteriores.
      await _write(
        tester,
        '$_android/mipmap-$name/ic_launcher.png',
        48 * k,
        const IntiMarkPainter(MarkStyle.badge).paint,
      );
      // Ícono adaptable: el lanzador recorta el centro (72 de 108 dp).
      await _write(
        tester,
        '$_android/mipmap-$name/ic_launcher_foreground.png',
        108 * k,
        _centered(const IntiMarkPainter(MarkStyle.foreground), 72, 108),
      );
      // Ícono temático (Android 13).
      await _write(
        tester,
        '$_android/mipmap-$name/ic_launcher_monochrome.png',
        108 * k,
        _centered(const IntiMarkPainter(MarkStyle.themed), 72, 108),
      );
      // Barra de estado: Android solo usa la silueta.
      await _write(
        tester,
        '$_android/drawable-$name/ic_stat_inti.png',
        24 * k,
        _centered(const IntiMarkPainter(MarkStyle.glyph), 22, 24),
      );
      // Arranque: Android 12 recorta un círculo de 192 de los 288 dp. De día
      // el cielo del símbolo es más profundo que el del fondo.
      for (final (night, mark) in [('', _dayMark), ('night-', _nightMark)]) {
        await _write(
          tester,
          '$_android/drawable-$night$name/splash_mark.png',
          288 * k,
          _centered(mark, 128, 288),
        );
      }
    }
  });
}

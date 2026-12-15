import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:smart_farming/leaf/engine_tflite.dart' as engine;

/// The Android leaf model's input: 224 x 224 x 3 floats in 0..255, RGB order,
/// whatever kind of photo the phone gives.
void main() {
  const n = 224 * 224 * 3;

  img.Image solid(img.Image im, int r, int g, int b) {
    for (final p in im) {
      p
        ..r = r * im.maxChannelValue ~/ 255
        ..g = g * im.maxChannelValue ~/ 255
        ..b = b * im.maxChannelValue ~/ 255;
      if (im.numChannels == 4) p.a = im.maxChannelValue;
    }
    return im;
  }

  void expectColour(Float32List? x, int r, int g, int b, {double tol = 3}) {
    expect(x, isNotNull);
    expect(x!.length, n);
    for (final i in [0, n ~/ 2 - (n ~/ 2) % 3, n - 3]) {
      expect(x[i], closeTo(r, tol));
      expect(x[i + 1], closeTo(g, tol));
      expect(x[i + 2], closeTo(b, tol));
    }
    expect(x.every((v) => v >= 0 && v <= 255), isTrue);
  }

  test('JPEG photo from the camera', () {
    final jpg = img.encodeJpg(solid(img.Image(width: 1024, height: 768), 30, 140, 60), quality: 95);
    expectColour(engine.pixels(Uint8List.fromList(jpg)), 30, 140, 60, tol: 4);
  });

  test('PNG with transparency', () {
    final png = img.encodePng(solid(img.Image(width: 300, height: 500, numChannels: 4), 200, 40, 10));
    expectColour(engine.pixels(png), 200, 40, 10);
  });

  test('16-bit PNG', () {
    final png = img.encodePng(solid(img.Image(width: 256, height: 256, format: img.Format.uint16), 10, 250, 128));
    expectColour(engine.pixels(png), 10, 250, 128);
  });

  test('palette PNG', () {
    final rgb = solid(img.Image(width: 64, height: 64), 90, 60, 220);
    final png = img.encodePng(img.quantize(rgb, numberOfColors: 4));
    expectColour(engine.pixels(png), 90, 60, 220, tol: 8);
  });

  test('a file that is not a photo', () {
    expect(engine.pixels(Uint8List.fromList(List.filled(100, 7))), isNull);
  });
}

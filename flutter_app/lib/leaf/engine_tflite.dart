import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:tflite_flutter/tflite_flutter.dart';

/// Input side of the leaf model: [1, 224, 224, 3] float32 RGB in 0..255
/// (the model rescales to -1..1 itself). Output: one float32 per class.
const _side = 224;

Interpreter? _it;
Future<void>? _loading;

/// Photos are classified one at a time: the native interpreter is shared.
Future<void> _queue = Future.value();

/// Loads leaf.tflite once (CPU, 4 threads). A failed load is tried again next time.
Future<void> load() => _loading ??= () async {
  try {
    _it = await Interpreter.fromAsset('assets/model/leaf.tflite', options: InterpreterOptions()..threads = 4);
  } catch (_) {
    _loading = null;
    rethrow;
  }
}();

/// Decodes, resizes and classifies a photo in a background isolate, so the
/// screen keeps drawing while a 1024 px photo is decoded and the model runs.
Future<List<double>> predict(Uint8List bytes) async {
  await load();
  final address = _it!.address;
  final run = _queue.then((_) => Isolate.run(() => _classify(address, bytes)));
  _queue = run.then((_) {}, onError: (_) {});
  final probs = await run;
  if (probs == null) throw const FormatException('Could not read this photo');
  return probs;
}

/// Runs in the background isolate. Returns null when the photo can't be decoded.
Float32List? _classify(int address, Uint8List bytes) {
  final input = pixels(bytes);
  if (input == null) return null;
  final it = Interpreter.fromAddress(address, allocated: true);
  final out = Float32List(it.getOutputTensor(0).shape.last);
  // Raw buffers go straight to the native tensors (no nested Dart lists).
  it.run(input.buffer, out.buffer);
  return out;
}

/// The model input for a photo: 224 x 224 RGB (bilinear resize like the web
/// app, EXIF rotation applied), as float32 0..255. Null when it can't be decoded.
@visibleForTesting
Float32List? pixels(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return null;
  var im = img.resize(img.bakeOrientation(decoded), width: _side, height: _side, interpolation: img.Interpolation.linear);
  // Plain 8-bit RGB, whatever the photo was (PNG with alpha, 16-bit, palette).
  if (im.hasPalette || im.format != img.Format.uint8 || im.numChannels != 3) {
    im = im.convert(format: img.Format.uint8, numChannels: 3);
  }
  final rgb = im.getBytes(order: img.ChannelOrder.rgb);
  final input = Float32List(_side * _side * 3);
  for (var i = 0; i < input.length; i++) {
    input[i] = rgb[i].toDouble();
  }
  return input;
}

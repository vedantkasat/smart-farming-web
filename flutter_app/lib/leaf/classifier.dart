import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../data/rules.dart';
import 'diseases.dart';
import 'engine_stub.dart' if (dart.library.js_interop) 'engine_web.dart' if (dart.library.io) 'engine_tflite.dart' as engine;

/// The photo could not be decoded. The model itself is fine.
class PhotoUnreadable implements Exception {
  const PhotoUnreadable();
}

/// The model has no classes for the chosen crop (a crop key).
class CropNotInModel implements Exception {
  final String crop;
  const CropNotInModel(this.crop);
}

class LeafResult {
  final String label, crop, name, advice;
  final double p; // renormalised within the chosen crop
  const LeafResult(this.label, this.crop, this.name, this.advice, this.p);
}

/// Leaf model from model/, 38 PlantVillage classes. Android runs leaf.tflite
/// (MobileNetV3Large) with TFLite, the web build runs model.json (MobileNetV2,
/// same classes) with TensorFlow.js.
class LeafClassifier {
  static final instance = LeafClassifier._();
  LeafClassifier._();

  List<String>? labels;
  Map? metrics;
  bool ready = false;

  /// The model's class labels, read once from model/labels.json. The leaf
  /// check takes its crop list and class count from them.
  Future<List<String>> loadLabels() async =>
      labels ??= (jsonDecode(await rootBundle.loadString('assets/model/labels.json')) as List).cast<String>();

  Future<void> load() async {
    if (ready) return;
    await loadLabels();
    await engine.load();
    ready = true;
  }

  /// The web build runs model.json (MobileNetV2: TF.js can't run MobileNetV3's
  /// hard-swish), Android runs leaf.tflite (MobileNetV3Large). Each has its own results.
  static String get metricsAsset => kIsWeb ? 'assets/model/metrics_web.json' : 'assets/model/metrics.json';

  Future<Map?> loadMetrics() async {
    try {
      return metrics ??= jsonDecode(await rootBundle.loadString(metricsAsset)) as Map;
    } catch (_) {
      return null;
    }
  }

  /// Classifies a photo, keeping only the chosen crop's classes (then renormalised).
  Future<List<LeafResult>> classify(Uint8List imageBytes, String crop) async {
    await load();
    final List<double> probs;
    try {
      probs = await engine.predict(imageBytes);
    } on FormatException {
      throw const PhotoUnreadable();
    }
    final idx = <int>[];
    for (var i = 0; i < labels!.length; i++) {
      if (describe(labels![i]).$1 == crop) idx.add(i);
    }
    if (idx.isEmpty) throw CropNotInModel(crop);
    final sum = idx.fold<double>(0, (a, i) => a + probs[i]);
    final out = idx.map((i) {
      final d = describe(labels![i]);
      return LeafResult(labels![i], d.$1, d.$2, d.$3, sum > 0 ? probs[i] / sum : 0);
    }).toList()..sort((a, b) => b.p.compareTo(a.p));
    return out;
  }

  static bool accepted(LeafResult r) => r.p >= minLeafConfidence;
}

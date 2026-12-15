import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_farming/i18n.dart';
import 'package:smart_farming/i18n_strings.dart';
import 'package:smart_farming/leaf/diseases.dart';

/// The 38 PlantVillage classes that train_local.py --all-classes produces.
const allPlantVillage = [
  'Apple___Apple_scab',
  'Apple___Black_rot',
  'Apple___Cedar_apple_rust',
  'Apple___healthy',
  'Blueberry___healthy',
  'Cherry_(including_sour)___Powdery_mildew',
  'Cherry_(including_sour)___healthy',
  'Corn_(maize)___Cercospora_leaf_spot Gray_leaf_spot',
  'Corn_(maize)___Common_rust_',
  'Corn_(maize)___Northern_Leaf_Blight',
  'Corn_(maize)___healthy',
  'Grape___Black_rot',
  'Grape___Esca_(Black_Measles)',
  'Grape___Leaf_blight_(Isariopsis_Leaf_Spot)',
  'Grape___healthy',
  'Orange___Haunglongbing_(Citrus_greening)',
  'Peach___Bacterial_spot',
  'Peach___healthy',
  'Pepper,_bell___Bacterial_spot',
  'Pepper,_bell___healthy',
  'Potato___Early_blight',
  'Potato___Late_blight',
  'Potato___healthy',
  'Raspberry___healthy',
  'Soybean___healthy',
  'Squash___Powdery_mildew',
  'Strawberry___Leaf_scorch',
  'Strawberry___healthy',
  'Tomato___Bacterial_spot',
  'Tomato___Early_blight',
  'Tomato___Late_blight',
  'Tomato___Leaf_Mold',
  'Tomato___Septoria_leaf_spot',
  'Tomato___Spider_mites Two-spotted_spider_mite',
  'Tomato___Target_Spot',
  'Tomato___Tomato_Yellow_Leaf_Curl_Virus',
  'Tomato___Tomato_mosaic_virus',
  'Tomato___healthy',
];

void main() {
  test('every PlantVillage class has a crop, a name and, if diseased, advice, in all three languages', () {
    for (final l in allPlantVillage) {
      expect(kDiseaseKeys.containsKey(l), isTrue, reason: l);
      final (crop, name, advice) = describe(l);
      for (final k in [crop, name, if (advice.isNotEmpty) advice]) {
        for (final lang in ['en', 'hi', 'mr']) {
          expect(kStrings[k]?[lang], isNotNull, reason: '$l $k $lang');
        }
      }
      expect(name == 'disHealthy' ? advice.isEmpty : advice.isNotEmpty, isTrue, reason: l);
    }
  });

  test('no advice gives a product or a dose', () {
    final dose = RegExp(r'\d\s*(ml|g|kg|l)\b|per litre|per acre|dose', caseSensitive: false);
    for (final d in kDiseaseKeys.values.where((d) => d.$3.isNotEmpty)) {
      final en = kStrings[d.$3]!['en']!;
      expect(dose.hasMatch(en), isFalse, reason: en);
    }
  });

  test('crop list comes from the shipped labels file, field crops first', () {
    final labels = (jsonDecode(File('../model/labels.json').readAsStringSync()) as List).cast<String>();
    expect(labels, allPlantVillage);
    expect(leafCropsOf(labels), leafCropsOf(allPlantVillage));
    final all = leafCropsOf(allPlantVillage);
    expect(all.take(5), defaultLeafCrops);
    expect(all, hasLength(14));
    expect(all.skip(5).first, 'cropApple');
    expect(all.last, 'cropStrawberry');
  });

  test('the leaf note names the crops in the chosen language', () {
    expect(cropList('en', defaultLeafCrops), 'tomato, potato, maize, grape, bell pepper');
    expect(cropList('hi', defaultLeafCrops), 'टमाटर, आलू, मक्का, अंगूर, शिमला मिर्च');
    final vals = {'model': 'MobileNetV2', 'n': 38, 'crops': 'x', 'where': 'y', 'acc': '99.1 %', 'field': '66.9 %'};
    expect(
      tr('en', 'leafNote', vals),
      startsWith('MobileNetV2, trained on PlantVillage lab photos and PlantDoc field photos (38 classes: x)'),
    );
    for (final l in ['en', 'hi', 'mr']) {
      final s = tr(l, 'leafNote', vals);
      expect(s, allOf(contains('MobileNetV2'), contains('99.1 %'), contains('66.9 %'), isNot(contains('{'))), reason: l);
    }
  });

  test('every shipped label has its crop and disease name in English, Hindi and Marathi', () {
    final labels = (jsonDecode(File('../model/labels.json').readAsStringSync()) as List).cast<String>();
    for (final label in labels) {
      final d = kDiseaseKeys[label];
      expect(d, isNotNull, reason: label);
      for (final key in [d!.$1, d.$2]) {
        for (final l in ['en', 'hi', 'mr']) {
          expect(kStrings[key]?[l], isNotEmpty, reason: '$label $key $l');
        }
      }
    }
  });

  test('each model has its own results file covering every label', () {
    final labels = (jsonDecode(File('../model/labels.json').readAsStringSync()) as List).cast<String>();
    for (final (file, base) in [('metrics.json', 'MobileNetV3Large'), ('metrics_web.json', 'MobileNetV2')]) {
      final m = jsonDecode(File('../model/$file').readAsStringSync()) as Map;
      expect('${m['base']}'.split(' ').first, base, reason: file);
      expect((m['per_class_recall'] as Map).keys.toSet(), labels.toSet(), reason: file);
      expect(m['test_accuracy'], isA<num>(), reason: file);
      expect(m['field_test_accuracy'], isA<num>(), reason: file);
    }
    final topology = jsonDecode(File('../model/model.json').readAsStringSync())['modelTopology'] as Map;
    expect(jsonEncode(topology), contains('"units":${labels.length}'));
  });

  test('an unknown label still gets a crop and a name', () {
    expect(describe('Mango___Powdery_mildew'), ('Mango', 'Powdery mildew', ''));
    expect(describe('Mango___healthy').$2, 'disHealthy');
    expect(leafCropsOf(['Mango___healthy', 'Tomato___healthy']), ['cropTomato', 'Mango']);
  });
}

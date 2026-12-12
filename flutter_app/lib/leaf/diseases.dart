import '../i18n_strings.dart';

/// Leaf model classes (keys match model/labels.json) as translation keys:
/// crop, disease name and advice. The names and the advice, general guidance
/// only with no products or doses (report 7.4), are in i18n/strings.json.
const leafCrops = ['cropTomato', 'cropPotato', 'cropMaize', 'cropGrape', 'cropBellPepper'];

/// Crop, name and advice keys for a label. A class added by retraining with
/// --all-classes has no keys yet, so it gets its own words from the label,
/// which tr() shows as they are.
(String, String, String) describe(String label) {
  final d = kDiseaseKeys[label];
  if (d != null) return d;
  final parts = label.split('___');
  final crop = parts.first.replaceAll('_', ' ').trim();
  final name = parts.length > 1 ? parts[1].replaceAll('_', ' ').trim() : label;
  return (crop, name.toLowerCase() == 'healthy' ? 'disHealthy' : name, '');
}

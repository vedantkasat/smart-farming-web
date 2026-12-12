import '../i18n.dart';
import '../i18n_strings.dart';

/// Leaf model classes (keys match model/labels.json) as translation keys:
/// crop, disease name and advice. The names and the advice, general guidance
/// only with no products or doses (report 7.4), are in i18n/strings.json.
/// Field crops, listed first. Before the labels file has loaded these are the
/// only crops shown; after that the crops come from the 38 labels.
const defaultLeafCrops = ['cropTomato', 'cropPotato', 'cropMaize', 'cropGrape', 'cropBellPepper'];

/// The crops a model knows, from its labels: field crops first, then the rest
/// A to Z. Each is a key, or the crop word from the label for a class that has
/// no keys yet.
List<String> leafCropsOf(List<String> labels) {
  final all = <String>{for (final l in labels) describe(l).$1};
  final rest = all.where((c) => !defaultLeafCrops.contains(c)).toList()..sort((a, b) => _bare(a).compareTo(_bare(b)));
  return [...defaultLeafCrops.where(all.contains), ...rest];
}

/// The crops for the leaf note, in [lang]: "tomato, potato, maize" in English.
String cropList(String lang, List<String> crops) => crops.map((c) => lang == 'en' ? tr(lang, c).toLowerCase() : tr(lang, c)).join(', ');

String _bare(String c) => c.startsWith('crop') ? c.substring(4) : c;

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

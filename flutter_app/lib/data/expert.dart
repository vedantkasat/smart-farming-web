import '../i18n.dart';
import 'farm.dart';
import 'rules.dart';

// The farmer may ask in English, Hindi, Marathi, or Hindi and Marathi typed
// in Latin letters. Same patterns as the web app's chat.
final _dose = RegExp(
  r'dose|dosage|how much.*(spray|pesticide|fungicide)|spray|pesticide|fungicide|herbicide|chemical|insecticide|medicine|'
  r'दवा|दवाई|कीटनाशक|छिड़काव|छिडकाव|रसायन|फवारणी|औषध|कीडनाशक|कीटकनाशक|बुरशीनाशक|dawa|dawai|fawarni|aushadh',
);

/// True when a question asks for a spray, chemical, product or dose, in
/// English, Hindi or Marathi. Those questions never go to the AI model and
/// always get the Kisan Call Centre answer.
bool asksForProducts(String question) => _dose.hasMatch(question.toLowerCase());
final _pump = RegExp(r'why.*pump|pump.*(start|on|run)'), _pumpLocal = RegExp(r'पंप|pamp|pump.*(chalu|chal|suru|band)');
final _weatherLocal = RegExp(r'हवा|आर्द्रता|तापमान|मौसम|हवामान|गर्मी|उष्णता|ठंड|थंडी');
final _dry = RegExp(
  r'dry limit|threshold|when.*water|moist|soil|पानी|नमी|मिट्टी|ओलावा|माती|पाणी|सिंचाई|सिंचन|कोरड|सूख|paani|pani|nami|mitti|olava|mati',
);
final _fault = RegExp(r'fault|sensor|error|offline|सेंसर|सेन्सर|खराबी|बिघाड|गड़बड़|गडबड|त्रुटि|त्रुटी|kharab|bighad');
final _disease = RegExp(
  r'disease|leaf|spot|blight|virus|last scan|रोग|बीमारी|पत्ती|पत्ता|पान|धब्बा|ठिपके|करपा|झुलसा|विषाणु|विषाणू|जांच|जाँच|तपासणी|rog|bimari|patti|paan',
);
final _weather = RegExp(r'temp|humid|weather|mausam|havaman');

/// "Ask an expert": answers only from the app's own data, in the chosen
/// language, and never gives pesticide products or doses.
String answer(Farm f, String question) {
  final q = question.toLowerCase(), L = f.lang;
  final t = f.t, c = f.cfg;
  String tx(String key, [Map<String, Object?> v = const {}]) => tr(L, key, v);
  if (asksForProducts(q)) return tx('ansDose', {'kcc': kccNumber});
  // "पंप" alone is a pump question unless it also names a fault.
  if (_pump.hasMatch(q) || (_pumpLocal.hasMatch(q) && !_fault.hasMatch(q))) {
    return f.pump
        ? tx('ansPumpOn', {'mode': tx(f.mode == 'auto' ? 'modeAuto' : 'modeManual'), 'dry': fmtNum(t.dry), 'fc': fmtNum(t.fc)})
        : tx('ansPumpOff', {'dry': fmtNum(t.dry), 'soil': fmtNum(f.soil)});
  }
  // before the soil words: "हवा की नमी" (humidity) has "नमी" in it
  if (_weatherLocal.hasMatch(q)) return tx('ansWeather', {'t': fmtNum(f.temp), 'h': fmtNum(f.hum)});
  if (_dry.hasMatch(q)) {
    final stage = tx(c.stageInfo.name);
    return tx('ansDry', {
      'soil': fmtNum(f.soil),
      'crop': tx(c.cropInfo.name),
      'stage': L == 'en' ? stage.toLowerCase() : stage,
      'soilType': tx(c.soilInfo.line),
      'p': fmtNum(t.p),
      'fc': fmtNum(t.fc),
      'wp': fmtNum(t.wp),
      'dry': fmtNum(t.dry),
    });
  }
  if (_fault.hasMatch(q)) return tx('ansFault', {'now': f.fault.ok ? tx('faultNone') : trMsg(L, f.fault.msg)});
  if (_disease.hasMatch(q)) {
    final s = f.lastScan;
    if (s == null) return tx('ansNoScan');
    final p = (s.confidence * 100).toStringAsFixed(0);
    if (!s.accepted) return tx('ansScanLow');
    if (s.disease == 'disHealthy') return tx('ansScanHealthy', {'crop': tx(s.crop), 'p': p});
    return tx('ansScan', {'disease': tx(s.disease), 'crop': tx(s.crop), 'p': p});
  }
  if (_weather.hasMatch(q)) return tx('ansWeather', {'t': fmtNum(f.temp), 'h': fmtNum(f.hum)});
  return tx('ansDefault', {'kcc': kccNumber});
}

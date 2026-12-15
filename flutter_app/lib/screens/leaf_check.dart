import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../data/rules.dart';
import '../i18n.dart';
import '../leaf/classifier.dart';
import '../leaf/diseases.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/common.dart';

class LeafCheckScreen extends StatefulWidget {
  const LeafCheckScreen({super.key});
  @override
  State<LeafCheckScreen> createState() => _LeafCheckScreenState();
}

class _LeafCheckScreenState extends State<LeafCheckScreen> {
  String crop = 'cropTomato'; // a key from crops
  // The crops and class count come from the model's labels, so a retrained
  // model with more crops needs no code change.
  List<String> crops = defaultLeafCrops;
  int? classCount;
  Uint8List? photo;
  bool busy = false;
  String modelStatus = 'mstatFirst'; // translation key
  ChipKind modelKind = ChipKind.plain;
  String? acc, fieldAcc, modelName; // from the model's metrics file
  List<LeafResult>? result;
  // A failure as a translation key and its values, so it follows the language picker.
  (String, Map<String, String>)? error;
  int? when;

  @override
  void initState() {
    super.initState();
    // The app reads both files at start-up, so they are usually here already:
    // use them straight away, with no placeholder frame.
    final c = LeafClassifier.instance;
    if (c.labels != null) {
      _useLabels(c.labels!);
    } else {
      c.loadLabels().then((l) {
        if (mounted) setState(() => _useLabels(l));
      }, onError: (_) {}); // the shipped list stays; analyze reports the load error
    }
    if (c.metrics != null) {
      _useMetrics(c.metrics!);
    } else {
      c.loadMetrics().then((m) {
        if (m != null && mounted) setState(() => _useMetrics(m));
      });
    }
  }

  void _useLabels(List<String> l) {
    final cs = leafCropsOf(l);
    classCount = l.length;
    if (cs.isNotEmpty) crops = cs;
    if (!crops.contains(crop)) crop = crops.first;
  }

  void _useMetrics(Map m) {
    String? pct(Object? v) => v is num ? '${(v * 100).toStringAsFixed(1)} %' : null;
    acc = pct(m['test_accuracy']);
    fieldAcc = pct(m['field_test_accuracy']);
    final base = '${m['base'] ?? ''}'.split(' ').first;
    if (base.isNotEmpty) modelName = base;
  }

  Future<void> _pick(ImageSource src) async {
    try {
      final x = await ImagePicker().pickImage(source: src, maxWidth: 1024, maxHeight: 1024, imageQuality: 92);
      if (x == null) return;
      final b = await x.readAsBytes();
      setState(() {
        photo = b;
        result = null;
        error = null;
      });
      _warmUp();
    } catch (e) {
      setState(() => error = (src == ImageSource.camera ? 'pickErrCamera' : 'pickErrGallery', {'err': '$e'}));
    }
  }

  Future<void> _warmUp() async {
    if (LeafClassifier.instance.ready) return;
    setState(() => modelStatus = 'mstatLoading');
    try {
      await LeafClassifier.instance.load();
      if (mounted) {
        setState(() {
          modelStatus = 'mstatReady';
          modelKind = ChipKind.ok;
        });
      }
    } catch (_) {}
  }

  Future<void> _analyze() async {
    final f = FarmScope.of(context);
    setState(() => busy = true);
    try {
      final res = await LeafClassifier.instance.classify(photo!, crop);
      final top = res.first, ok = LeafClassifier.accepted(top);
      when = DateTime.now().millisecondsSinceEpoch;
      f.recordScan(LeafScan(crop: top.crop, disease: top.name, label: top.label, confidence: top.p, accepted: ok, time: when!));
      if (!mounted) return;
      setState(() {
        result = res;
        error = null;
        modelStatus = 'mstatReady';
        modelKind = ChipKind.ok;
      });
    } on PhotoUnreadable {
      if (mounted) setState(() => error = ('photoErr', const {}));
    } on CropNotInModel catch (e) {
      if (mounted) setState(() => error = ('cropNoClasses', {'crop': e.crop}));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        error = ('modelErr', {'err': '$e'});
        modelStatus = 'mstatFail';
        modelKind = ChipKind.bad;
      });
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final f = FarmScope.of(context), lang = f.lang;
    final input = Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DropdownButtonFormField<String>(
            isExpanded: true,
            key: ValueKey(crops.join()), // rebuilds with the model's crops once they load
            initialValue: crop,
            decoration: InputDecoration(labelText: tr(lang, 'crop')),
            items: [for (final c in crops) DropdownMenuItem(value: c, child: Text(tr(lang, c)))],
            onChanged: (v) => setState(() {
              crop = v ?? crop;
              result = null;
            }),
          ),
          const SizedBox(height: 12),
          InkWell(
            borderRadius: BorderRadius.circular(Furrow.radiusCard),
            onTap: () => _pick(ImageSource.gallery),
            child: Container(
              constraints: const BoxConstraints(minHeight: 220),
              alignment: Alignment.center,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Furrow.paper,
                border: Border.all(color: Furrow.muted),
                borderRadius: BorderRadius.circular(Furrow.radiusCard),
              ),
              child: photo == null
                  ? Text(
                      tr(lang, 'dropPromptApp'),
                      style: Furrow.body(15, color: Furrow.muted),
                      textAlign: TextAlign.center,
                    )
                  : ClipRRect(
                      borderRadius: BorderRadius.circular(Furrow.radiusCard),
                      child: Image.memory(photo!, height: 260, fit: BoxFit.contain, semanticLabel: tr(lang, 'leafAlt')),
                    ),
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (!kIsWeb || defaultTargetPlatform == TargetPlatform.android)
                OutlinedButton.icon(
                  onPressed: () => _pick(ImageSource.camera),
                  icon: const Icon(Icons.photo_camera_outlined, size: 18),
                  label: Text(tr(lang, 'camera')),
                ),
              OutlinedButton.icon(
                onPressed: () => _pick(ImageSource.gallery),
                icon: const Icon(Icons.photo_library_outlined, size: 18),
                label: Text(tr(lang, 'gallery')),
              ),
              FilledButton(onPressed: photo == null || busy ? null : _analyze, child: Text(tr(lang, busy ? 'checking' : 'analyze'))),
            ],
          ),
          Note(
            tr(lang, 'leafNote', {
              'model': modelName ?? 'MobileNet',
              'n': classCount ?? 38,
              'crops': cropList(lang, crops),
              'where': tr(lang, 'whereDevice'),
              'acc': acc ?? '--',
              'field': fieldAcc ?? '--',
            }),
          ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ScreenHead(tr(lang, 'leaf'), trailing: StatusChip(tr(lang, modelStatus), kind: modelKind)),
        Columns([(6, input), (6, _result(context))]),
      ],
    );
  }

  Widget _result(BuildContext context) {
    final lang = FarmScope.of(context).lang;
    final grid = BoxDecoration(color: Furrow.paper2, image: null);
    Widget notebook(List<Widget> c) => CustomPaint(
      painter: const _NotebookGrid(),
      child: Container(
        constraints: const BoxConstraints(minHeight: 180),
        padding: const EdgeInsets.all(20),
        decoration: grid.copyWith(color: Colors.transparent),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: c),
      ),
    );
    if (error != null) {
      return EntryCard(
        head: Text(tr(lang, 'couldNotCheck')),
        headTrailing: const Text('--'),
        children: [
          notebook([
            Text(
              tr(lang, error!.$1, {...error!.$2, if (error!.$2['crop'] != null) 'crop': tr(lang, error!.$2['crop']!)}),
              style: Furrow.body(15),
            ),
          ]),
        ],
      );
    }
    final res = result;
    if (res == null) {
      return EntryCard(
        head: Text(tr(lang, 'result')),
        headTrailing: const Text('--'),
        children: [
          notebook([
            Text(tr(lang, 'resultEmptyApp', {'btn': tr(lang, 'analyze')}), style: Furrow.body(15, color: Furrow.muted)),
          ]),
        ],
      );
    }
    final top = res.first, ok = LeafClassifier.accepted(top), healthy = top.name == 'disHealthy';
    return EntryCard(
      head: Text(ok ? tr(lang, top.name) : tr(lang, 'notSure')),
      headTrailing: Text(fmtTime(when, lang)),
      children: [
        notebook([
          if (ok) ...[
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                StatusChip(tr(lang, top.crop), kind: healthy ? ChipKind.ok : ChipKind.warn),
                Text('${(top.p * 100).toStringAsFixed(1)} %', style: Furrow.mono(15)),
                Text(tr(lang, 'confidence'), style: Furrow.body(15)),
              ],
            ),
            const SizedBox(height: 12),
            if (top.advice.isNotEmpty) ...[
              Text(tr(lang, top.advice), style: Furrow.body(15)),
              const SizedBox(height: 12),
              Text(tr(lang, 'sprayWarn', {'kcc': kccNumber}), style: Furrow.body(13.5, color: Furrow.muted)),
            ] else
              Text(tr(lang, healthy ? 'noDisease' : 'noCare'), style: Furrow.body(15)),
          ] else
            Text(tr(lang, 'lowConf'), style: Furrow.body(15)),
          const SizedBox(height: 16),
          for (final r in res.take(3))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tr(lang, r.name), style: Furrow.body(13.5, color: Furrow.muted)),
                  Row(
                    children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(2),
                          child: LinearProgressIndicator(
                            value: r.p,
                            minHeight: 8,
                            color: Furrow.water,
                            backgroundColor: Colors.transparent,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 56,
                        child: Text('${(r.p * 100).toStringAsFixed(0)} %', textAlign: TextAlign.right, style: Furrow.mono(13.5)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          if (ok && !healthy) ...[
            const SizedBox(height: 16),
            OutlinedButton(onPressed: () => context.findAncestorStateOfType<ShellState>()?.go(4), child: Text(tr(lang, 'ask'))),
          ],
        ]),
      ],
    );
  }
}

class _NotebookGrid extends CustomPainter {
  const _NotebookGrid();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Furrow.paper2);
    final p = Paint()..color = Furrow.grid;
    for (var x = 0.0; x < size.width; x += 8) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), p);
    }
    for (var y = 0.0; y < size.height; y += 8) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), p);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

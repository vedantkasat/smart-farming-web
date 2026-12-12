import 'package:material_ui/material_ui.dart';

import '../data/rules.dart';
import '../i18n.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/common.dart';

class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key});
  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  final _loc = TextEditingController(), _maxRun = TextEditingController();
  final _locF = FocusNode(), _maxF = FocusNode();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final c = FarmScope.of(context).cfg;
    // Keep text fields in step with config from Firebase unless the user is typing.
    if (!_locF.hasFocus) _loc.text = c.loc;
    if (!_maxF.hasFocus) _maxRun.text = '${c.maxRunMin}';
  }

  @override
  void dispose() {
    for (final x in [_loc, _maxRun]) {
      x.dispose();
    }
    for (final x in [_locF, _maxF]) {
      x.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final f = FarmScope.of(context), c = f.cfg, th = f.t, st = c.stageInfo, lang = f.lang;
    Widget gap() => const SizedBox(height: 12);
    final form = Panel(
      title: tr(lang, 'thisPlot'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DropdownButtonFormField<String>(
            isExpanded: true,
            key: ValueKey('crop-${c.crop}'),
            initialValue: c.crop,
            decoration: InputDecoration(labelText: tr(lang, 'crop')),
            items: [for (final e in crops.entries) DropdownMenuItem(value: e.key, child: Text(tr(lang, e.value.name)))],
            onChanged: (v) => f.saveConfig((c) => c.crop = v!),
          ),
          gap(),
          DropdownButtonFormField<String>(
            isExpanded: true,
            key: ValueKey('stage-${c.crop}-${c.stage}'),
            initialValue: c.stage,
            decoration: InputDecoration(labelText: tr(lang, 'stageLabel')),
            items: [
              for (final s in c.cropInfo.stages)
                DropdownMenuItem(value: s.key, child: Text('${tr(lang, s.name)}${s.sensitive ? ' ${tr(lang, 'sensitiveTag')}' : ''}')),
            ],
            onChanged: (v) => f.saveConfig((c) => c.stage = v!),
          ),
          gap(),
          DropdownButtonFormField<String>(
            isExpanded: true,
            key: ValueKey('soil-${c.soil}'),
            initialValue: c.soil,
            decoration: InputDecoration(labelText: tr(lang, 'soilType')),
            items: [for (final e in soils.entries) DropdownMenuItem(value: e.key, child: Text(tr(lang, e.value.name)))],
            onChanged: (v) => f.saveConfig((c) => c.soil = v!),
          ),
          gap(),
          TextField(
            controller: _loc,
            focusNode: _locF,
            decoration: InputDecoration(labelText: tr(lang, 'location'), hintText: tr(lang, 'locHint')),
            onSubmitted: (v) => f.saveConfig((c) => c.loc = v.trim()),
            onTapOutside: (_) {
              if (_locF.hasFocus) {
                _locF.unfocus();
                f.saveConfig((c) => c.loc = _loc.text.trim());
              }
            },
          ),
          gap(),
          TextField(
            controller: _maxRun,
            focusNode: _maxF,
            keyboardType: TextInputType.number,
            style: Furrow.mono(15),
            decoration: InputDecoration(labelText: tr(lang, 'maxRunLabel')),
            onSubmitted: (v) => f.saveConfig((c) => c.maxRunMin = (int.tryParse(v) ?? defaultMaxRunMin).clamp(1, 120)),
            onTapOutside: (_) {
              if (_maxF.hasFocus) {
                _maxF.unfocus();
                f.saveConfig((c) => c.maxRunMin = (int.tryParse(_maxRun.text) ?? defaultMaxRunMin).clamp(1, 120));
              }
            },
          ),
        ],
      ),
    );

    Widget row(String k, Widget v, {bool total = false}) => Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        border: Border(
          top: total ? const BorderSide(color: Furrow.ink, width: 2) : BorderSide.none,
          bottom: const BorderSide(color: Furrow.rule),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(k, style: Furrow.body(14, weight: FontWeight.w500)),
          ),
          Flexible(child: v),
        ],
      ),
    );
    final mono = Furrow.mono(14);
    final calc = Panel(
      sheet: true,
      title: tr(lang, 'thresholdTitle'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          row(tr(lang, 'crop'), Text('${tr(lang, c.cropInfo.name)}, p ${fmtNum(c.cropInfo.p)}', style: Furrow.body(14))),
          row(
            tr(lang, 'rowStage'),
            Text('${tr(lang, st.name)}${st.sensitive ? ', ${tr(lang, 'sensitiveP')}' : ''}', style: Furrow.body(14)),
          ),
          row(tr(lang, 'rowP'), Text(fmtNum(th.p), style: mono)),
          row(tr(lang, 'rowFc'), Text('${fmtNum(th.fc)} %', style: mono)),
          row(tr(lang, 'rowWp'), Text('${fmtNum(th.wp)} %', style: mono)),
          row(tr(lang, 'rowDry'), Text('${fmtNum(th.dry)} %', style: Furrow.mono(14, weight: FontWeight.w500)), total: true),
          row(tr(lang, 'stops'), Text('${fmtNum(th.stop)} % (FC)', style: Furrow.mono(14, weight: FontWeight.w500))),
          row(tr(lang, 'rowMax'), Text(tr(lang, 'minutes', {'n': c.maxRunMin}), style: mono)),
          Note(tr(lang, 'calcNote')),
          Note(tr(lang, 'configNote', {'path': 'config'})),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ScreenHead(tr(lang, 'setup')),
        Columns([(5, form), (7, calc)]),
      ],
    );
  }
}

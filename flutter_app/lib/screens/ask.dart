import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/ai_expert.dart';
import '../data/rules.dart';
import '../i18n.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/common.dart';

class AskScreen extends StatefulWidget {
  const AskScreen({super.key});

  /// Stands in for Gemini in tests; null in the app.
  @visibleForTesting
  static ExpertModel? model;

  @override
  State<AskScreen> createState() => _AskScreenState();
}

class _AskScreenState extends State<AskScreen> {
  final _q = TextEditingController();
  final _scroll = ScrollController();
  final _focus = FocusNode();
  // The opening line is drawn from askIntro, so it follows the language picker.
  final _msgs = <(bool user, String text)>[];
  // _busy while an answer is on its way; _ai when the last answer came from Gemini.
  bool _busy = false, _ai = false;
  // Positions in _msgs of answers that came from Gemini (they get a Report
  // button), and of those already reported.
  final _aiAnswers = <int>{}, _reported = <int>{};
  // What the last answer was about, so "why?" or "and now?" follow on from it.
  String? _topic;

  /// Sends what is typed, or [text] from a quick-question button.
  Future<void> _send([String? text]) async {
    final v = (text ?? _q.text).trim();
    if (v.isEmpty || _busy) return;
    final f = FarmScope.of(context);
    final history = List.of(_msgs); // the opening line is not part of the conversation
    if (text == null) {
      _q.clear();
      _focus.requestFocus(); // keep typing after Enter
    }
    setState(() {
      _msgs.add((true, v));
      _busy = true;
    });
    _toEnd();
    final r = await askExpert(f, v, prev: _topic, history: history, model: AskScreen.model);
    if (!mounted) return;
    setState(() {
      if (r.fromAi) _aiAnswers.add(_msgs.length);
      _msgs.add((false, r.text));
      _busy = false;
      _ai = r.fromAi;
      _topic = r.topic;
    });
    _toEnd();
  }

  Future<void> _report(int i) async {
    final f = FarmScope.of(context), lang = f.lang;
    final question = i > 0 && _msgs[i - 1].$1 ? _msgs[i - 1].$2 : '';
    setState(() => _reported.add(i));
    final ok = await f.reportAnswer(question: question, answer: _msgs[i].$2, model: geminiModel);
    if (!mounted) return;
    if (!ok) setState(() => _reported.remove(i));
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr(lang, ok ? 'reportSent' : 'reportFailed'))));
  }

  void _toEnd() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
  });

  @override
  void dispose() {
    _q.dispose();
    _scroll.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final f = FarmScope.of(context), lang = f.lang;
    final s = f.lastScan;
    final waText = s == null
        ? tr(lang, 'leaf')
        : s.accepted
        ? tr(lang, 'waShare', {'crop': tr(lang, s.crop), 'disease': tr(lang, s.disease), 'p': (s.confidence * 100).toStringAsFixed(0)})
        : tr(lang, 'waNotSure');
    final msgs = [(false, tr(lang, 'askIntro')), ..._msgs, if (_busy) (false, '…')];
    return Align(
      alignment: Alignment.topLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ScreenHead(tr(lang, 'ask'), trailing: StatusChip(tr(lang, _ai ? 'askChipAi' : 'askChip'), kind: ChipKind.plain)),
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    height: 320,
                    decoration: const BoxDecoration(
                      border: Border(top: BorderSide(color: Furrow.ink)),
                    ),
                    child: ListView.separated(
                      controller: _scroll,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      itemCount: msgs.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (_, i) {
                        final (user, text) = msgs[i];
                        final at = i - 1; // position in _msgs (msgs starts with the opening line)
                        final bubble = Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: user ? Furrow.ink : Furrow.paper,
                            border: user ? null : Border.all(color: Furrow.rule),
                            borderRadius: BorderRadius.circular(Furrow.radiusCard),
                          ),
                          child: Text(text, style: Furrow.body(15, color: user ? Furrow.paper2 : Furrow.ink)),
                        );
                        return Align(
                          alignment: user ? Alignment.centerRight : Alignment.centerLeft,
                          child: FractionallySizedBox(
                            widthFactor: .8,
                            alignment: user ? Alignment.centerRight : Alignment.centerLeft,
                            child: Align(
                              alignment: user ? Alignment.centerRight : Alignment.centerLeft,
                              child: !_aiAnswers.contains(at)
                                  ? bubble
                                  : Column(
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        bubble,
                                        TextButton.icon(
                                          onPressed: _reported.contains(at) ? null : () => _report(at),
                                          icon: Icon(_reported.contains(at) ? Icons.flag : Icons.outlined_flag, size: 18),
                                          label: Text(tr(lang, _reported.contains(at) ? 'reported' : 'reportAnswer')),
                                          style: TextButton.styleFrom(
                                            foregroundColor: Furrow.muted,
                                            visualDensity: VisualDensity.compact,
                                            textStyle: Furrow.body(13),
                                          ),
                                        ),
                                      ],
                                    ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Semantics(
                      container: true,
                      label: tr(lang, 'askQsAria'),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final k in const ['askQ1', 'askQ2', 'askQ3', 'askQ4'])
                            OutlinedButton(
                              onPressed: _busy ? null : () => _send(tr(lang, k)),
                              style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                              child: Text(tr(lang, k)),
                            ),
                        ],
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _q,
                          focusNode: _focus,
                          onSubmitted: (_) => _send(),
                          textInputAction: TextInputAction.send,
                          decoration: InputDecoration(hintText: tr(lang, 'askHint'), isDense: true),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(onPressed: _busy ? null : _send, child: Text(tr(lang, 'send'))),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Panel(
              title: tr(lang, 'talkTitle'),
              child: Column(
                children: [
                  RuledRow(
                    top: true,
                    label: Text(tr(lang, 'kccLine')),
                    value: TextButton(
                      onPressed: () => launchUrl(Uri.parse('tel:18001801551')),
                      child: Text(kccNumber, style: Furrow.mono(15)),
                    ),
                  ),
                  RuledRow(
                    label: Text(tr(lang, 'waLine')),
                    value: TextButton(
                      onPressed: () =>
                          launchUrl(Uri.parse('https://wa.me/?text=${Uri.encodeComponent(waText)}'), mode: LaunchMode.externalApplication),
                      child: Text(tr(lang, 'openWa')),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

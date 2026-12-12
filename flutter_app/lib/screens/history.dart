import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/line_chart.dart';

class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final f = FarmScope.of(context), lang = f.lang;
    final runs = f.runs.take(10).toList();
    TextStyle th = Furrow.body(13, color: Furrow.muted, weight: FontWeight.w500);
    TextStyle td = Furrow.mono(13.5);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ScreenHead(
          tr(lang, 'hist'),
          trailing: Text(tr(lang, 'histNote', {'path': 'sensors/history'}), style: Furrow.body(13, color: Furrow.muted)),
        ),
        Panel(
          title: tr(lang, 'soil'),
          child: LineChart(
            data: f.hist,
            value: (p) => p.moisture,
            color: Furrow.water,
            ref: f.t.dry,
            shadePump: true,
            label: tr(lang, 'ariaSoilHist'),
            lang: lang,
          ),
        ),
        const SizedBox(height: 16),
        Columns([
          (
            6,
            Panel(
              title: tr(lang, 'temp'),
              child: LineChart(
                data: f.hist,
                value: (p) => p.temperature,
                color: Furrow.contour,
                label: tr(lang, 'ariaTempHist'),
                lang: lang,
              ),
            ),
          ),
          (
            6,
            Panel(
              title: tr(lang, 'hum'),
              child: LineChart(data: f.hist, value: (p) => p.humidity, color: Furrow.green, label: tr(lang, 'ariaHumHist'), lang: lang),
            ),
          ),
        ]),
        const SizedBox(height: 16),
        Panel(
          sheet: true,
          title: tr(lang, 'runsTitle'),
          child: runs.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Text(tr(lang, 'runsEmpty'), style: Furrow.body(14, color: Furrow.muted)),
                )
              : SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                    headingRowHeight: 36,
                    horizontalMargin: 0,
                    columnSpacing: 28,
                    dividerThickness: 1,
                    border: const TableBorder(horizontalInside: BorderSide(color: Furrow.rule)),
                    headingTextStyle: th,
                    columns: [
                      DataColumn(label: Text(tr(lang, 'thStarted'))),
                      DataColumn(label: Text(tr(lang, 'thDuration'))),
                      DataColumn(label: Text(tr(lang, 'thMode'))),
                      DataColumn(label: Text(tr(lang, 'thMoistStart'))),
                    ],
                    rows: [
                      for (final r in runs)
                        DataRow(
                          cells: [
                            DataCell(Text(fmtTime(r.t, lang), style: td)),
                            DataCell(Text(tr(lang, 'minutes', {'n': r.dur}), style: td)),
                            DataCell(
                              Text(
                                '${trWord(lang, r.mode)}${r.why.isNotEmpty ? ', ${trWord(lang, r.why)}' : ''}',
                                style: Furrow.body(13.5),
                              ),
                            ),
                            DataCell(Text(r.moistureAtStart == null ? '--' : '${r.moistureAtStart!.toStringAsFixed(1)} %', style: td)),
                          ],
                        ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_farming/widgets/line_chart.dart';

void main() {
  test('gridlines fall on round values', () {
    expect(niceStep(7.4), 2);
    expect(niceStep(5.4), 2); // 1.35 per line rounds up to 2
    expect(niceStep(0.8), .2);
    expect(niceStep(37), 10);
    expect(niceTicks(18.3, 26.2, 2), [20, 22, 24, 26]);
    expect(niceTicks(28.1, 33.9, 2), [30, 32]);
  });

  test('time marks count back from now at 5 minutes a point', () {
    // 6 points = 25 minutes: marks every 10 min
    expect(timeTicks(6), [(3.0, 10), (1.0, 20)]);
    // 400 points = 1995 minutes (about 33 h): marks every 12 h
    expect(timeTicks(400).map((t) => t.$2), [720, 1440]);
    // 37 points = 3 h: marks every hour
    expect(timeTicks(37), [(24.0, 60), (12.0, 120), (0.0, 180)]);
    // 25 points = 2 h: marks every 30 min
    expect(timeTicks(25).map((t) => t.$2), [30, 60, 90, 120]);
    expect(timeTicks(1), isEmpty);
  });

  test('time marks read in the chosen language', () {
    expect(agoLabel('en', 10), '−10 min');
    expect(agoLabel('en', 60), '−1 h');
    expect(agoLabel('en', 90), '−1 h 30 min');
    expect(agoLabel('hi', 120), '−2 घं.');
    expect(agoLabel('mr', 30), '−30 मि.');
  });
}

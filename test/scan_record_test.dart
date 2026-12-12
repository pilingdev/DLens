import 'package:DengueLens/models/scan_record.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  ScanRecord record({required bool isPositive, String result = ''}) {
    return ScanRecord(
      id: 'scan-1',
      mosquitoType: 'Aedes aegypti',
      result: result,
      isPositive: isPositive,
      confidence: 0.9,
      date: DateTime(2026, 12, 9),
    );
  }

  test('round-trips isPositive through JSON', () {
    final positive = ScanRecord.fromJson(
      record(isPositive: true, result: 'Dengue vector').toJson(),
    );
    final negative = ScanRecord.fromJson(
      record(isPositive: false, result: 'Not a dengue vector').toJson(),
    );

    expect(positive.isPositive, isTrue);
    expect(negative.isPositive, isFalse);
  });

  test('migrates legacy display-string results', () {
    final positive = ScanRecord.fromJson({
      'id': 'legacy-positive',
      'mosquitoType': 'Aedes aegypti',
      'result': 'Dengue vector',
      'confidence': 0.8,
      'date': '2026-12-09T00:00:00.000',
    });
    final negative = ScanRecord.fromJson({
      'id': 'legacy-negative',
      'mosquitoType': 'Culex',
      'result': 'Not a dengue vector',
      'confidence': 0.8,
      'date': '2026-12-09T00:00:00.000',
    });

    expect(positive.isPositive, isTrue);
    expect(negative.isPositive, isFalse);
  });

  test('migrates legacy positive/negative results', () {
    expect(
      ScanRecord.fromJson({
        'id': 'legacy-p',
        'mosquitoType': 'Aedes aegypti',
        'result': 'positive',
        'confidence': 0.8,
        'date': '2026-12-09T00:00:00.000',
      }).isPositive,
      isTrue,
    );
    expect(
      ScanRecord.fromJson({
        'id': 'legacy-n',
        'mosquitoType': 'Culex',
        'result': 'negative',
        'confidence': 0.8,
        'date': '2026-12-09T00:00:00.000',
      }).isPositive,
      isFalse,
    );
  });
}

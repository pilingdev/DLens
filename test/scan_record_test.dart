import 'package:DengueLens/models/scan_record.dart';
import 'package:DengueLens/utils/constants.dart';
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

  test('round-trips outcome and source through JSON', () {
    for (final outcome in ScanOutcome.values) {
      for (final source in ScanSource.values) {
        final original = ScanRecord(
          id: '${outcome.name}-${source.name}',
          mosquitoType: outcome == ScanOutcome.noDetection
              ? 'No Mosquito Detected'
              : 'Aedes albopictus',
          result: outcome == ScanOutcome.uncertain
              ? 'Uncertain - retake photo'
              : 'Not a dengue vector',
          isPositive: false,
          confidence: outcome == ScanOutcome.detected
              ? 0.82
              : outcome == ScanOutcome.uncertain
              ? 0.33
              : 0.0,
          date: DateTime(2026, 12, 18, 10, 30),
          detectionCount: outcome == ScanOutcome.detected ? 1 : 0,
          outcome: outcome,
          source: source,
        );
        final decoded = ScanRecord.fromJson(original.toJson());
        expect(decoded.outcome, outcome);
        expect(decoded.source, source);
        expect(decoded.confidence, original.confidence);
      }
    }
  });

  test('defaults missing outcome and source using legacy rule', () {
    final atThreshold = ScanRecord.fromJson({
      'id': 'old-1',
      'mosquitoType': 'Aedes aegypti',
      'result': 'Dengue vector',
      'confidence': AppConstants.defaultConfidenceThreshold,
      'date': '2026-12-01T00:00:00.000',
    });
    expect(atThreshold.outcome, ScanOutcome.detected);
    expect(atThreshold.source, ScanSource.camera);

    final belowThreshold = ScanRecord.fromJson({
      'id': 'old-2',
      'mosquitoType': 'Aedes aegypti',
      'result': 'Not a dengue vector',
      'confidence': AppConstants.defaultConfidenceThreshold - 0.01,
      'date': '2026-12-01T00:00:00.000',
    });
    expect(belowThreshold.outcome, ScanOutcome.noDetection);
    expect(belowThreshold.source, ScanSource.camera);

    final noMosquito = ScanRecord.fromJson({
      'id': 'old-3',
      'mosquitoType': 'No Mosquito Detected',
      'result': 'Not a dengue vector',
      'confidence': 0.9,
      'date': '2026-12-01T00:00:00.000',
    });
    expect(noMosquito.outcome, ScanOutcome.noDetection);
  });

  test('forces isPositive false for persisted uncertain records', () {
    final decoded = ScanRecord.fromJson({
      'id': 'u-1',
      'mosquitoType': 'Aedes aegypti',
      'result': 'Uncertain - retake photo',
      'isPositive': true,
      'confidence': 0.37,
      'date': '2026-12-18T00:00:00.000',
      'outcome': 'uncertain',
      'source': 'gallery',
    });
    expect(decoded.outcome, ScanOutcome.uncertain);
    expect(decoded.isPositive, isFalse);
    expect(decoded.source, ScanSource.gallery);
  });

  test('copyWith updates outcome, source, and nullable fields', () {
    final base = ScanRecord(
      id: 'c-1',
      mosquitoType: 'Culex',
      result: 'Not a dengue vector',
      confidence: 0.75,
      date: DateTime(2026, 12, 18),
      location: '14.6, 121.0',
    );
    final updated = base.copyWith(
      outcome: ScanOutcome.uncertain,
      source: ScanSource.gallery,
      confidence: 0.33,
      clearLocation: true,
    );
    expect(updated.outcome, ScanOutcome.uncertain);
    expect(updated.source, ScanSource.gallery);
    expect(updated.confidence, 0.33);
    expect(updated.location, isNull);
    expect(updated.mosquitoType, 'Culex');
  });
}

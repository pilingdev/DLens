import 'dart:ui' show Rect;

import 'package:DengueLens/models/prediction_result.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Detection det(String label, double confidence) => Detection(
    label: label,
    confidence: confidence,
    boundingBox: const Rect.fromLTRB(0, 0, 100, 100),
  );

  group('PredictionResult primary selection', () {
    test('pairs confidence with the winning dengue vector, not a higher non-vector', () {
      final result = PredictionResult(
        detections: [det('Culex', 0.93), det('Aegypti', 0.56)],
      );

      expect(result.isDengueVector, isTrue);
      expect(result.displayName, 'Aedes aegypti');
      expect(result.primaryConfidence, 0.56);
      expect(result.confidence, 0.56);
    });

    test('picks highest-confidence vector when multiple vectors are present', () {
      final result = PredictionResult(
        detections: [det('Albopictus', 0.88), det('Aegypti', 0.72)],
      );

      expect(result.displayName, 'Aedes albopictus');
      expect(result.primaryConfidence, 0.88);
    });

    test('picks highest-confidence non-vector when no dengue vector exists', () {
      final result = PredictionResult(
        detections: [det('Culex', 0.82), det('Anopheles', 0.91)],
      );

      expect(result.isDengueVector, isFalse);
      expect(result.displayName, 'Anopheles');
      expect(result.primaryConfidence, 0.91);
    });

    test('handles empty detections safely', () {
      const result = PredictionResult(detections: []);

      expect(result.isDengueVector, isFalse);
      expect(result.primaryDetection, isNull);
      expect(result.displayName, 'No Mosquito Detected');
      expect(result.primaryConfidence, 0.0);
    });
  });
}

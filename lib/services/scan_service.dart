import 'dart:io';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../Screens/result_screen.dart';
import '../models/prediction_result.dart';
import 'location_service.dart';
import 'tflite_service.dart';

/// Outcome of a single image analysis: the model prediction plus the GPS
/// position captured at (or near) the moment of capture.
class ScanOutcome {
  final PredictionResult prediction;
  final Position? capturedPosition;

  const ScanOutcome({required this.prediction, this.capturedPosition});

  /// Best detection box for the overlay, preferring dengue vectors.
  Rect? get primaryBoundingBox {
    final detections = prediction.detections;
    if (detections.isEmpty) return null;
    final vectors = detections.where((d) => d.isDengueVector).toList();
    if (vectors.isNotEmpty) {
      vectors.sort((a, b) => b.confidence.compareTo(a.confidence));
      return vectors.first.boundingBox;
    }
    final sorted = List<Detection>.from(detections)
      ..sort((a, b) => b.confidence.compareTo(a.confidence));
    return sorted.first.boundingBox;
  }
}

/// Shared scan pipeline used by the Home and History tabs.
///
/// Runs TFLite inference and location lookup concurrently so the user only
/// waits as long as the slower of the two operations.
Future<ScanOutcome> runScan(File imageFile) async {
  final results = await Future.wait([
    TfliteService().predict(imageFile),
    LocationService().getCurrentPosition(),
  ]);
  return ScanOutcome(
    prediction: results[0] as PredictionResult,
    capturedPosition: results[1] as Position?,
  );
}

/// Opens the shared [ResultScreen] for a completed scan.
Future<void> openScanResult(
  BuildContext context, {
  required File imageFile,
  required ScanOutcome outcome,
  required String sampleType,
}) {
  final prediction = outcome.prediction;
  return Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => ResultScreen(
        imagePath: imageFile,
        testDate: DateTime.now(),
        result: prediction.isDengueVector ? 'positive' : 'negative',
        confidence: prediction.confidence,
        sampleType: sampleType,
        mosquitoType: prediction.displayName,
        boundingBox: outcome.primaryBoundingBox,
        detections: prediction.detections,
        imageSize: prediction.imageSize,
        savedDetectionCount: prediction.detections.length,
        capturedPosition: outcome.capturedPosition,
      ),
    ),
  );
}

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../Screens/result_screen.dart';
import '../models/prediction_result.dart';
import '../models/scan_record.dart';
import 'tflite_service.dart';

/// Raw result of a single image analysis.
class ScanRunResult {
  final PredictionResult prediction;

  /// Optional GPS fix if already acquired (not fetched during [runScan]).
  final Position? capturedPosition;

  const ScanRunResult({required this.prediction, this.capturedPosition});

  /// Best detection box for the overlay, preferring dengue vectors.
  Rect? get primaryBoundingBox => prediction.primaryDetection?.boundingBox;
}

/// Shared scan pipeline used by the Home and History tabs.
///
/// Runs on-device TFLite inference only without requesting GPS so offline and
/// indoor scans return immediately and do not prompt for location before the
/// user opts to share a sighting.
Future<ScanRunResult> runScan(File imageFile) async {
  final prediction = await TfliteService().predict(imageFile);
  return ScanRunResult(prediction: prediction);
}

/// Opens the shared [ResultScreen] for a completed scan.
///
/// Returns `true` if the user chose to retake/pick another photo from an
/// uncertain result screen.
Future<bool?> openScanResult(
  BuildContext context, {
  required File imageFile,
  required ScanRunResult outcome,
  required String sampleType,
  ScanSource source = ScanSource.camera,
  bool? allowSharing,
}) {
  final prediction = outcome.prediction;
  final isGallery = source == ScanSource.gallery;
  final derivedOutcome = prediction.detections.isNotEmpty
      ? ScanOutcome.detected
      : prediction.hasUncertainDetection
      ? ScanOutcome.uncertain
      : ScanOutcome.noDetection;
  final scanDate = isGallery
      ? (prediction.imageCapturedAt ?? DateTime.now())
      : DateTime.now();

  return Navigator.push<bool>(
    context,
    MaterialPageRoute(
      builder: (_) => ResultScreen(
        imagePath: imageFile,
        testDate: scanDate,
        result: prediction.isDengueVector ? 'positive' : 'negative',
        confidence: prediction.primaryConfidence,
        sampleType: sampleType,
        mosquitoType: prediction.displayName,
        boundingBox: outcome.primaryBoundingBox,
        detections: prediction.detections,
        imageSize: prediction.imageSize,
        savedDetectionCount: prediction.detections.length,
        scanOutcome: derivedOutcome,
        source: source,
        hasUncertainDetection: prediction.hasUncertainDetection,
        maxUncertainConfidence: prediction.maxUncertainConfidence,
        uncertainLabel: prediction.maxUncertainLabel,
        allowSharing: isGallery ? false : (allowSharing ?? true),
        capturedPosition: isGallery ? null : outcome.capturedPosition,
        canRetry: true,
      ),
    ),
  );
}

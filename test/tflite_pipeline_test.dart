import 'dart:typed_data';

import 'package:DengueLens/services/tflite_service.dart';
import 'package:DengueLens/utils/constants.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

const _labels = ['Aegypti', 'Albopictus', 'Anopheles', 'Culex', 'non-mosquito'];

/// Builds a channel-major `[1, numChannels, numAnchors]` flat Float32List
/// from a list of per-anchor channel vectors `[cx, cy, w, h, c0, c1, ...]`.
Float32List _channelMajor(List<List<double>> anchors) {
  final int numAnchors = anchors.length;
  final int numChannels = anchors.first.length;
  final data = Float32List(numChannels * numAnchors);
  for (int a = 0; a < numAnchors; a++) {
    for (int c = 0; c < numChannels; c++) {
      data[c * numAnchors + a] = anchors[a][c];
    }
  }
  return data;
}

void main() {
  group('computeLetterbox', () {
    test('computes landscape letterbox for 4000x3000 -> 960', () {
      final lb = computeLetterbox(4000, 3000, 960);
      expect(lb.ratio, closeTo(0.24, 1e-6));
      expect(lb.newUnpadW, 960);
      expect(lb.newUnpadH, 720);
      expect(lb.dx, 0);
      expect(lb.dy, 120);
    });

    test('computes portrait letterbox for 3000x4000 -> 960', () {
      final lb = computeLetterbox(3000, 4000, 960);
      expect(lb.ratio, closeTo(0.24, 1e-6));
      expect(lb.newUnpadW, 720);
      expect(lb.newUnpadH, 960);
      expect(lb.dx, 120);
      expect(lb.dy, 0);
    });
  });

  group('decodeYoloOutput', () {
    test('un-letterboxes normalized channel-major box to original image space', () {
      final lb = computeLetterbox(4000, 3000, 960);
      // Center of 960x960 (0.5, 0.5), width 96 px (0.1), height 72 px (0.075).
      final output = _channelMajor([
        [0.5, 0.5, 0.1, 0.075, 0.85, 0.05, 0.01, 0.02, 0.01],
      ]);

      final res = decodeYoloOutput(
        output: output,
        outputAnchorMajor: false,
        numAnchors: 1,
        numChannels: 9,
        targetSize: 960,
        letterbox: lb,
        imgW: 4000,
        imgH: 3000,
        labels: _labels,
        confidenceThreshold: 0.70,
      );

      expect(res.normalizedCoordinates, isTrue);
      expect(res.boxes, hasLength(1));
      final box = res.boxes.single;
      expect(box[0], closeTo(1800, 1.0));
      expect(box[1], closeTo(1350, 1.0));
      expect(box[2], closeTo(2200, 1.0));
      expect(box[3], closeTo(1650, 1.0));
      expect(box[4], closeTo(0.85, 1e-4));
      expect(box[5], 0.0); // Aegypti
      expect(res.hasUncertainDetection, isFalse);
    });

    test('does not collapse oversized normalized width > 1.0 to pixels', () {
      final lb = computeLetterbox(960, 960, 960);
      final output = _channelMajor([
        [0.5, 0.5, 1.05, 0.8, 0.90, 0.01, 0.01, 0.01, 0.01],
      ]);

      final res = decodeYoloOutput(
        output: output,
        outputAnchorMajor: false,
        numAnchors: 1,
        numChannels: 9,
        targetSize: 960,
        letterbox: lb,
        imgW: 960,
        imgH: 960,
        labels: _labels,
        confidenceThreshold: 0.70,
      );

      expect(res.normalizedCoordinates, isTrue);
      final box = res.boxes.single;
      // 1.05 * 960 = 1008 centered at 480 -> clamped to [0, 960].
      expect(box[0], 0.0);
      expect(box[2], 960.0);
      expect(box[2] - box[0], 960.0);
    });

    test('supports pixel-space coordinates when anchors exceed 2.0', () {
      final lb = computeLetterbox(960, 960, 960);
      final output = _channelMajor([
        [480.0, 480.0, 100.0, 80.0, 0.01, 0.88, 0.01, 0.01, 0.01],
      ]);

      final res = decodeYoloOutput(
        output: output,
        outputAnchorMajor: false,
        numAnchors: 1,
        numChannels: 9,
        targetSize: 960,
        letterbox: lb,
        imgW: 960,
        imgH: 960,
        labels: _labels,
        confidenceThreshold: 0.70,
      );

      expect(res.normalizedCoordinates, isFalse);
      final box = res.boxes.single;
      expect(box[0], closeTo(430.0, 1e-2));
      expect(box[2], closeTo(530.0, 1e-2));
      expect(box[5], 1.0); // Albopictus
    });

    test('applies per-class NMS, filters non-mosquito, and caps maxDetections', () {
      final lb = computeLetterbox(1000, 1000, 1000);
      final output = _channelMajor([
        // Aegypti #1 (kept)
        [0.2, 0.2, 0.2, 0.2, 0.95, 0, 0, 0, 0],
        // Aegypti duplicate overlapping #1 (suppressed)
        [0.21, 0.21, 0.2, 0.2, 0.82, 0, 0, 0, 0],
        // Culex overlapping Aegypti #1 (kept because per-class NMS)
        [0.2, 0.2, 0.2, 0.2, 0, 0, 0, 0.90, 0],
        // non-mosquito (dropped)
        [0.5, 0.5, 0.2, 0.2, 0, 0, 0, 0, 0.99],
        // Albopictus (kept)
        [0.8, 0.8, 0.1, 0.1, 0, 0.80, 0, 0, 0],
        // Anopheles (dropped due to maxDetections = 3)
        [0.8, 0.2, 0.1, 0.1, 0, 0, 0.75, 0, 0],
      ]);

      final res = decodeYoloOutput(
        output: output,
        outputAnchorMajor: false,
        numAnchors: 6,
        numChannels: 9,
        targetSize: 1000,
        letterbox: lb,
        imgW: 1000,
        imgH: 1000,
        labels: _labels,
        confidenceThreshold: 0.70,
        nmsIouThreshold: 0.50,
        maxDetections: 3,
      );

      expect(res.boxes, hasLength(3));
      expect(res.boxes.map((b) => b[5].toInt()).toList(), [0, 3, 1]);
    });

    test('flags uncertain detection only for borderline mosquito classes', () {
      final lb = computeLetterbox(960, 960, 960);

      final borderlineMosquito = decodeYoloOutput(
        output: _channelMajor([
          [0.5, 0.5, 0.2, 0.2, 0.48, 0.1, 0.01, 0.01, 0.01],
        ]),
        outputAnchorMajor: false,
        numAnchors: 1,
        numChannels: 9,
        targetSize: 960,
        letterbox: lb,
        imgW: 960,
        imgH: 960,
        labels: _labels,
        confidenceThreshold: 0.70,
        uncertainThreshold: 0.25,
      );
      expect(borderlineMosquito.boxes, isEmpty);
      expect(borderlineMosquito.hasUncertainDetection, isTrue);
      expect(borderlineMosquito.maxUncertainConfidence, closeTo(0.48, 1e-4));
      expect(borderlineMosquito.maxUncertainLabel, 'Aegypti');

      final borderlineNonMosquito = decodeYoloOutput(
        output: _channelMajor([
          [0.5, 0.5, 0.2, 0.2, 0.10, 0.05, 0.01, 0.01, 0.52],
        ]),
        outputAnchorMajor: false,
        numAnchors: 1,
        numChannels: 9,
        targetSize: 960,
        letterbox: lb,
        imgW: 960,
        imgH: 960,
        labels: _labels,
        confidenceThreshold: 0.70,
        uncertainThreshold: 0.25,
      );
      expect(borderlineNonMosquito.boxes, isEmpty);
      expect(borderlineNonMosquito.hasUncertainDetection, isFalse);
      expect(borderlineNonMosquito.maxUncertainConfidence, isNull);
      expect(borderlineNonMosquito.maxUncertainLabel, isNull);
    });

    test('treats score equal to defaultConfidenceThreshold as detected', () {
      final lb = computeLetterbox(960, 960, 960);
      final res = decodeYoloOutput(
        output: _channelMajor([
          [
            0.5,
            0.5,
            0.2,
            0.2,
            0.0,
            AppConstants.defaultConfidenceThreshold,
            0.0,
            0.0,
            0.0,
          ],
        ]),
        outputAnchorMajor: false,
        numAnchors: 1,
        numChannels: 9,
        targetSize: 960,
        letterbox: lb,
        imgW: 960,
        imgH: 960,
        labels: _labels,
      );
      expect(res.boxes, hasLength(1));
      expect(res.hasUncertainDetection, isFalse);
    });
  });

  group('EXIF capture date parsing', () {
    test('parses valid EXIF strings and rejects placeholders/invalid dates', () {
      expect(
        parseExifDateTime('2026:11:15 09:30:45\u0000'),
        DateTime(2026, 11, 15, 9, 30, 45),
      );
      expect(parseExifDateTime('0000:00:00 00:00:00'), isNull);
      expect(parseExifDateTime('2026:02:31 12:00:00'), isNull);
      expect(parseExifDateTime('not-a-date'), isNull);
      expect(parseExifDateTime(null), isNull);
    });

    test('prefers DateTimeOriginal over DateTimeDigitized and DateTime', () {
      final exif = img.ExifData();
      exif.imageIfd[0x0132] = '2026:12:01 08:00:00';
      exif.exifIfd[0x9004] = '2026:11:20 07:00:00';
      expect(
        extractExifCaptureDate(exif),
        DateTime(2026, 11, 20, 7, 0, 0),
      );

      exif.exifIfd[0x9003] = '2026:10:10 06:15:30';
      expect(
        extractExifCaptureDate(exif),
        DateTime(2026, 10, 10, 6, 15, 30),
      );
      expect(extractExifCaptureDate(img.ExifData()), isNull);
    });
  });
}

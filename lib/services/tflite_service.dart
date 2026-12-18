import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:tflite_flutter/tflite_flutter.dart';
import '../models/prediction_result.dart';
import '../utils/constants.dart';

// ─────────────────────────────────────────────────────────────────────────
// Pure-Dart pipeline helpers (top-level so they cross isolate boundaries
// safely and can be unit-tested without native TFLite binaries).
// ─────────────────────────────────────────────────────────────────────────

/// Geometry computed when letterboxing an image of size `(srcW, srcH)` into
/// a square canvas of `targetSize × targetSize`.
@visibleForTesting
class LetterboxParams {
  final double ratio;
  final int newUnpadW;
  final int newUnpadH;
  final int dx;
  final int dy;

  const LetterboxParams({
    required this.ratio,
    required this.newUnpadW,
    required this.newUnpadH,
    required this.dx,
    required this.dy,
  });
}

/// Computes aspect-ratio-preserving letterbox resize parameters matching
/// Ultralytics preprocessing.
@visibleForTesting
LetterboxParams computeLetterbox(int srcW, int srcH, int targetSize) {
  final double ratio = targetSize / math.max(srcW, srcH);
  final int newUnpadW = (srcW * ratio).round();
  final int newUnpadH = (srcH * ratio).round();
  final int dx = ((targetSize - newUnpadW) / 2).round();
  final int dy = ((targetSize - newUnpadH) / 2).round();
  return LetterboxParams(
    ratio: ratio,
    newUnpadW: newUnpadW,
    newUnpadH: newUnpadH,
    dx: dx,
    dy: dy,
  );
}

/// Result of decoding raw YOLO float32 outputs into final primitive boxes.
/// Each entry in [boxes] is `[left, top, right, bottom, confidence, classIdx]`.
@visibleForTesting
class DecodedYoloResult {
  final List<List<double>> boxes;
  final int candidateCount;
  final bool hasUncertainDetection;
  final double? maxUncertainConfidence;
  final String? maxUncertainLabel;
  final bool normalizedCoordinates;

  const DecodedYoloResult({
    required this.boxes,
    required this.candidateCount,
    required this.hasUncertainDetection,
    required this.maxUncertainConfidence,
    this.maxUncertainLabel,
    required this.normalizedCoordinates,
  });
}

class _PreprocessResult {
  final Float32List float32Buffer;
  final LetterboxParams letterbox;
  final int imgW;
  final int imgH;
  final String? capturedAtIso;

  const _PreprocessResult({
    required this.float32Buffer,
    required this.letterbox,
    required this.imgW,
    required this.imgH,
    this.capturedAtIso,
  });
}

class _InferencePayload {
  final Uint8List imageBytes;
  final int interpreterAddress;
  final int targetSize;
  final bool isNchw;
  final bool outputAnchorMajor;
  final int numAnchors;
  final int numChannels;
  final List<String> labels;
  final double confidenceThreshold;
  final double uncertainThreshold;
  final double nmsIouThreshold;
  final int maxDetections;

  const _InferencePayload({
    required this.imageBytes,
    required this.interpreterAddress,
    required this.targetSize,
    required this.isNchw,
    required this.outputAnchorMajor,
    required this.numAnchors,
    required this.numChannels,
    required this.labels,
    required this.confidenceThreshold,
    required this.uncertainThreshold,
    required this.nmsIouThreshold,
    required this.maxDetections,
  });
}

class _InferenceResult {
  final DecodedYoloResult decoded;
  final int imgW;
  final int imgH;
  final int inferenceMs;
  final String? capturedAtIso;

  const _InferenceResult({
    required this.decoded,
    required this.imgW,
    required this.imgH,
    required this.inferenceMs,
    this.capturedAtIso,
  });
}

/// Parses a standard EXIF timestamp (`YYYY:MM:DD HH:MM:SS`) into a local
/// [DateTime], returning `null` for missing, placeholder (`0000:00:00`), or
/// out-of-range values.
@visibleForTesting
DateTime? parseExifDateTime(String? raw) {
  if (raw == null) return null;
  final cleaned = raw.replaceAll('\u0000', '').trim();
  final match = RegExp(
    r'^(\d{4})[:\-](\d{2})[:\-](\d{2})[ T](\d{2}):(\d{2}):(\d{2})',
  ).firstMatch(cleaned);
  if (match == null) return null;
  final year = int.parse(match.group(1)!);
  final month = int.parse(match.group(2)!);
  final day = int.parse(match.group(3)!);
  final hour = int.parse(match.group(4)!);
  final minute = int.parse(match.group(5)!);
  final second = int.parse(match.group(6)!);
  if (year < 1970 ||
      month < 1 ||
      month > 12 ||
      day < 1 ||
      day > 31 ||
      hour > 23 ||
      minute > 59 ||
      second > 59) {
    return null;
  }
  final parsed = DateTime(year, month, day, hour, minute, second);
  if (parsed.year != year || parsed.month != month || parsed.day != day) {
    return null;
  }
  return parsed;
}

/// Extracts the capture date from decoded EXIF metadata, checking
/// `DateTimeOriginal` (`0x9003`), `DateTimeDigitized` (`0x9004`), and
/// `DateTime` (`0x0132`) in priority order.
@visibleForTesting
DateTime? extractExifCaptureDate(img.ExifData exif) {
  if (exif.isEmpty) return null;
  final candidates = <String?>[
    exif.exifIfd[0x9003]?.toString(),
    exif.exifIfd[0x9004]?.toString(),
    exif.imageIfd[0x0132]?.toString(),
  ];
  for (final candidate in candidates) {
    final parsed = parseExifDateTime(candidate);
    if (parsed != null) return parsed;
  }
  return null;
}

_PreprocessResult _preprocessImage(
  Uint8List imageBytes,
  int targetSize,
  bool isNchw,
) {
  img.Image? original = img.decodeImage(imageBytes);
  if (original == null) throw Exception('Could not decode image');
  final DateTime? capturedAt = extractExifCaptureDate(original.exif);
  // Applies EXIF orientation for both camera and gallery images before resize.
  original = img.bakeOrientation(original);

  final letterbox = computeLetterbox(
    original.width,
    original.height,
    targetSize,
  );

  final resized = img.copyResize(
    original,
    width: letterbox.newUnpadW,
    height: letterbox.newUnpadH,
    interpolation: img.Interpolation.linear,
  );

  // Fill canvas with grey (114) matching Ultralytics training and paste centred.
  final padded = img.Image(width: targetSize, height: targetSize);
  img.fill(padded, color: img.ColorRgb8(114, 114, 114));
  img.compositeImage(padded, resized, dstX: letterbox.dx, dstY: letterbox.dy);

  final int width = padded.width;
  final int height = padded.height;
  const int channels = 3;
  final Float32List buffer = Float32List(channels * height * width);

  if (isNchw) {
    final int planeSize = height * width;
    for (int y = 0; y < height; y++) {
      final int rowOffset = y * width;
      for (int x = 0; x < width; x++) {
        final pixel = padded.getPixel(x, y);
        final int idx = rowOffset + x;
        buffer[idx] = pixel.r / 255.0;
        buffer[planeSize + idx] = pixel.g / 255.0;
        buffer[2 * planeSize + idx] = pixel.b / 255.0;
      }
    }
  } else {
    for (int y = 0; y < height; y++) {
      final int rowOffset = y * width;
      for (int x = 0; x < width; x++) {
        final pixel = padded.getPixel(x, y);
        final int base = (rowOffset + x) * channels;
        buffer[base] = pixel.r / 255.0;
        buffer[base + 1] = pixel.g / 255.0;
        buffer[base + 2] = pixel.b / 255.0;
      }
    }
  }

  return _PreprocessResult(
    float32Buffer: buffer,
    letterbox: letterbox,
    imgW: original.width,
    imgH: original.height,
    capturedAtIso: capturedAt?.toIso8601String(),
  );
}

double _readFlatOutput(
  Float32List output,
  int channel,
  int anchor,
  bool outputAnchorMajor,
  int numChannels,
  int numAnchors,
) {
  final int index = outputAnchorMajor
      ? (anchor * numChannels + channel)
      : (channel * numAnchors + anchor);
  return output[index];
}

/// Determines once across sampled anchors whether the model emits normalized
/// coordinates (Ultralytics `_NormalizeCoords`, typically `[0, 1]` with
/// occasional oversized boxes slightly `> 1.0`) or input-pixel coordinates.
///
/// Deciding at the tensor level instead of per scalar prevents a single
/// macro close-up box with normalized `w = 1.02` from collapsing to `1.02 px`.
bool _detectNormalizedCoords(
  Float32List output,
  bool outputAnchorMajor,
  int numChannels,
  int numAnchors,
) {
  if (numAnchors <= 0 || numChannels < 4) return true;
  final int step = math.max(1, numAnchors ~/ 200);
  for (int anchor = 0; anchor < numAnchors; anchor += step) {
    for (int c = 0; c < 4; c++) {
      final double v = _readFlatOutput(
        output,
        c,
        anchor,
        outputAnchorMajor,
        numChannels,
        numAnchors,
      );
      if (v > 2.0 || v < -2.0) return false;
    }
  }
  return true;
}

/// Non-Maximum Suppression. [boxes] must be sorted by confidence descending,
/// with each box formatted as `[left, top, right, bottom, conf, classIdx]`.
/// Returns kept indices.
@visibleForTesting
List<int> runNms(List<List<double>> boxes, double iouThreshold) {
  final List<int> kept = [];

  for (int i = 0; i < boxes.length; i++) {
    bool suppress = false;
    final a = boxes[i];
    final double areaA = (a[2] - a[0]) * (a[3] - a[1]);
    for (final kIdx in kept) {
      final b = boxes[kIdx];
      final double iLeft = math.max(a[0], b[0]);
      final double iTop = math.max(a[1], b[1]);
      final double iRight = math.min(a[2], b[2]);
      final double iBottom = math.min(a[3], b[3]);

      if (iRight > iLeft && iBottom > iTop) {
        final double inter = (iRight - iLeft) * (iBottom - iTop);
        final double union = areaA + (b[2] - b[0]) * (b[3] - b[1]) - inter;
        if (union > 0 && inter / union > iouThreshold) {
          suppress = true;
          break;
        }
      }
    }
    if (!suppress) kept.add(i);
  }
  return kept;
}

/// Decodes a flat float32 YOLO output tensor into per-class NMS-filtered boxes
/// mapped back to the original image dimensions, plus an uncertain-band flag
/// when no detection exceeds [confidenceThreshold] but a mosquito class anchor
/// falls within `[uncertainThreshold, confidenceThreshold]`.
@visibleForTesting
DecodedYoloResult decodeYoloOutput({
  required Float32List output,
  required bool outputAnchorMajor,
  required int numAnchors,
  required int numChannels,
  required int targetSize,
  required LetterboxParams letterbox,
  required int imgW,
  required int imgH,
  required List<String> labels,
  double confidenceThreshold = AppConstants.defaultConfidenceThreshold,
  double uncertainThreshold = AppConstants.uncertainConfidenceThreshold,
  double nmsIouThreshold = AppConstants.nmsIouThreshold,
  int maxDetections = 3,
}) {
  // YOLOv11 emits [cx, cy, w, h, cls0, ...] without an objectness channel.
  // Support legacy YOLOv5 [cx, cy, w, h, obj, cls0, ...] only when exact.
  final int numLabelClasses = labels.length;
  final bool hasObjectness =
      numLabelClasses > 0 && numChannels == 5 + numLabelClasses;
  final int classOffset = hasObjectness ? 5 : 4;
  final int yoloClasses = numChannels - classOffset;

  final bool isNormalized = _detectNormalizedCoords(
    output,
    outputAnchorMajor,
    numChannels,
    numAnchors,
  );
  final double coordScale = isNormalized ? targetSize.toDouble() : 1.0;

  final double imgWd = imgW.toDouble();
  final double imgHd = imgH.toDouble();

  final List<List<double>> rawBoxes = [];
  double maxUncertain = -1.0;
  String? maxUncertainLabel;

  for (int anchor = 0; anchor < numAnchors; anchor++) {
    final double objectness = hasObjectness
        ? _readFlatOutput(
            output,
            4,
            anchor,
            outputAnchorMajor,
            numChannels,
            numAnchors,
          ).clamp(0.0, 1.0)
        : 1.0;

    double maxScore = -1.0;
    int bestClass = 0;
    for (int cls = 0; cls < yoloClasses; cls++) {
      // Ultralytics Detect head already applies sigmoid inside the graph.
      final double score = _readFlatOutput(
        output,
        classOffset + cls,
        anchor,
        outputAnchorMajor,
        numChannels,
        numAnchors,
      ).clamp(0.0, 1.0);
      final double combined = objectness * score;
      if (combined > maxScore) {
        maxScore = combined;
        bestClass = cls;
      }
    }

    if (maxScore >= confidenceThreshold) {
      final double cx =
          _readFlatOutput(
            output,
            0,
            anchor,
            outputAnchorMajor,
            numChannels,
            numAnchors,
          ) *
          coordScale;
      final double cy =
          _readFlatOutput(
            output,
            1,
            anchor,
            outputAnchorMajor,
            numChannels,
            numAnchors,
          ) *
          coordScale;
      final double w =
          _readFlatOutput(
            output,
            2,
            anchor,
            outputAnchorMajor,
            numChannels,
            numAnchors,
          ) *
          coordScale;
      final double h =
          _readFlatOutput(
            output,
            3,
            anchor,
            outputAnchorMajor,
            numChannels,
            numAnchors,
          ) *
          coordScale;

      final double origCx = (cx - letterbox.dx) / letterbox.ratio;
      final double origCy = (cy - letterbox.dy) / letterbox.ratio;
      final double origW = w / letterbox.ratio;
      final double origH = h / letterbox.ratio;

      rawBoxes.add([
        (origCx - origW / 2).clamp(0.0, imgWd),
        (origCy - origH / 2).clamp(0.0, imgHd),
        (origCx + origW / 2).clamp(0.0, imgWd),
        (origCy + origH / 2).clamp(0.0, imgHd),
        maxScore,
        bestClass.toDouble(),
      ]);
    } else if (maxScore >= uncertainThreshold) {
      final String label = bestClass < labels.length
          ? labels[bestClass]
          : 'Unknown';
      if (label.toLowerCase() != 'non-mosquito' && maxScore > maxUncertain) {
        maxUncertain = maxScore;
        maxUncertainLabel = label;
      }
    }
  }

  // Per-class NMS sorted by confidence descending.
  rawBoxes.sort((a, b) => b[4].compareTo(a[4]));

  final Map<int, List<int>> classGroups = {};
  for (int i = 0; i < rawBoxes.length; i++) {
    final int cls = rawBoxes[i][5].toInt();
    classGroups.putIfAbsent(cls, () => []).add(i);
  }

  final List<int> keptIndices = [];
  for (final entry in classGroups.entries) {
    final List<int> groupGlobalIdx = entry.value;
    final List<List<double>> groupBoxes = groupGlobalIdx
        .map((gi) => rawBoxes[gi])
        .toList();
    final List<int> keptLocal = runNms(groupBoxes, nmsIouThreshold);
    keptIndices.addAll(keptLocal.map((k) => groupGlobalIdx[k]));
  }

  keptIndices.sort((a, b) => rawBoxes[b][4].compareTo(rawBoxes[a][4]));

  final List<List<double>> finalBoxes = [];
  for (final idx in keptIndices) {
    if (finalBoxes.length >= maxDetections) break;
    final box = rawBoxes[idx];
    final int clsIdx = box[5].toInt();
    final String label = clsIdx < labels.length ? labels[clsIdx] : 'Unknown';
    if (label.toLowerCase() == 'non-mosquito') continue;
    finalBoxes.add(box);
  }

  final bool hasUncertain =
      finalBoxes.isEmpty && maxUncertain >= uncertainThreshold;

  return DecodedYoloResult(
    boxes: finalBoxes,
    candidateCount: rawBoxes.length,
    hasUncertainDetection: hasUncertain,
    maxUncertainConfidence: hasUncertain ? maxUncertain : null,
    maxUncertainLabel: hasUncertain ? maxUncertainLabel : null,
    normalizedCoordinates: isNormalized,
  );
}

/// Runs preprocessing, TFLite inference, decoding, and NMS inside a single
/// background isolate so the UI thread stays responsive and large float32
/// tensors never cross isolate boundaries or get boxed into nested `List`s.
_InferenceResult _runInferenceIsolate(_InferencePayload payload) {
  final prep = _preprocessImage(
    payload.imageBytes,
    payload.targetSize,
    payload.isNchw,
  );

  // Borrow the native interpreter owned by TfliteService; never close it here.
  // In tflite_flutter, `allocated` defaults to false and overrides the internal
  // flag set during construction, causing `invoke()` to throw unless passed.
  final interpreter = Interpreter.fromAddress(
    payload.interpreterAddress,
    allocated: true,
  );
  final inputTensor = interpreter.getInputTensor(0);
  final outputTensor = interpreter.getOutputTensor(0);

  final Uint8List inputBytes = prep.float32Buffer.buffer.asUint8List(
    prep.float32Buffer.offsetInBytes,
    prep.float32Buffer.lengthInBytes,
  );
  if (inputTensor.numBytes() != inputBytes.lengthInBytes) {
    throw StateError(
      'TFLite input byte mismatch: tensor expects ${inputTensor.numBytes()}, '
      'got ${inputBytes.lengthInBytes}',
    );
  }

  final Float32List outputFloats = Float32List(
    payload.numChannels * payload.numAnchors,
  );
  final Uint8List outputBytes = outputFloats.buffer.asUint8List(
    outputFloats.offsetInBytes,
    outputFloats.lengthInBytes,
  );
  if (outputTensor.numBytes() != outputBytes.lengthInBytes) {
    throw StateError(
      'TFLite output byte mismatch: tensor expects ${outputTensor.numBytes()}, '
      'got ${outputBytes.lengthInBytes}',
    );
  }

  final sw = Stopwatch()..start();
  // Copy bytes directly to/from native tensor buffers to avoid the extra
  // calloc/sublist and byte-by-byte _duplicateList loop in setTo()/copyTo().
  inputTensor.data = inputBytes;
  interpreter.invoke();
  outputBytes.setRange(0, outputBytes.length, outputTensor.data);
  sw.stop();

  final decoded = decodeYoloOutput(
    output: outputFloats,
    outputAnchorMajor: payload.outputAnchorMajor,
    numAnchors: payload.numAnchors,
    numChannels: payload.numChannels,
    targetSize: payload.targetSize,
    letterbox: prep.letterbox,
    imgW: prep.imgW,
    imgH: prep.imgH,
    labels: payload.labels,
    confidenceThreshold: payload.confidenceThreshold,
    uncertainThreshold: payload.uncertainThreshold,
    nmsIouThreshold: payload.nmsIouThreshold,
    maxDetections: payload.maxDetections,
  );

  return _InferenceResult(
    decoded: decoded,
    imgW: prep.imgW,
    imgH: prep.imgH,
    inferenceMs: sw.elapsedMilliseconds,
    capturedAtIso: prep.capturedAtIso,
  );
}

/// Spawns the inference isolate from a top-level function so the closure only
/// captures [payload] and never an enclosing [TfliteService] instance (whose
/// `_activePredict` `Future` and native `Interpreter` are unsendable).
Future<_InferenceResult> _spawnInferenceIsolate(_InferencePayload payload) {
  return Isolate.run(() => _runInferenceIsolate(payload));
}

// ─────────────────────────────────────────────────────────────────────────
// TfliteService
// ─────────────────────────────────────────────────────────────────────────

/// Singleton service wrapping the float32 YOLOv11 TFLite mosquito detector.
///
/// Preprocessing, `Interpreter.invoke()`, output decoding, and per-class NMS
/// all run inside a single background [Isolate] via [Interpreter.fromAddress]
/// using typed `Float32List` byte views. Calls to [predict] are serialized so
/// the underlying native interpreter is never accessed concurrently.
class TfliteService {
  static final TfliteService _instance = TfliteService._internal();
  factory TfliteService() => _instance;
  TfliteService._internal();

  late Interpreter _interpreter;
  late List<String> _labels;
  bool _initialized = false;
  Future<void>? _initFuture;
  Future<void>? _activePredict;
  bool _disposeRequested = false;

  late bool _outputAnchorMajor;
  late int _numAnchors;
  late int _numChannels;
  late bool _isNchw;

  static const int _inputSize = AppConstants.modelInputSize;
  static const int _maxDetections = 3;

  Future<void> init() {
    if (_initialized) return Future<void>.value();
    return _initFuture ??= _initModel().whenComplete(() {
      _initFuture = null;
    });
  }

  Future<void> _initModel() async {
    final data = await rootBundle.load(AppConstants.modelPath);
    final modelBytes = data.buffer.asUint8List(
      data.offsetInBytes,
      data.lengthInBytes,
    );

    final options = InterpreterOptions()
      ..threads = AppConstants.tfliteThreadCount;
    _interpreter = Interpreter.fromBuffer(modelBytes, options: options);
    _interpreter.allocateTensors();

    final inTensor = _interpreter.getInputTensor(0);
    final outTensor = _interpreter.getOutputTensor(0);
    final List<int> inShape = inTensor.shape;
    _isNchw = (inShape.length == 4 && inShape[1] == 3);

    debugPrint(
      'TfliteService: loaded ${AppConstants.modelPath} '
      '(threads=${AppConstants.tfliteThreadCount}, '
      'in=$inShape ${inTensor.type} ${_isNchw ? "NCHW" : "NHWC"}, '
      'out=${outTensor.shape} ${outTensor.type})',
    );

    if (inTensor.type != TensorType.float32 ||
        outTensor.type != TensorType.float32) {
      _interpreter.close();
      throw StateError(
        'TfliteService requires float32 I/O tensors '
        '(found in=${inTensor.type}, out=${outTensor.type}).',
      );
    }

    try {
      final raw = await rootBundle.loadString('Model/labels_classifier.txt');
      _labels = raw
          .split(RegExp(r'[\r\n]+'))
          .where((l) => l.trim().isNotEmpty)
          .toList();
    } catch (e) {
      debugPrint('TfliteService: labels not found: $e');
      _labels = <String>[];
    }

    final outShape = outTensor.shape;
    if (outShape.length >= 3) {
      _outputAnchorMajor = outShape[1] > outShape[2];
      _numAnchors = _outputAnchorMajor ? outShape[1] : outShape[2];
      _numChannels = _outputAnchorMajor ? outShape[2] : outShape[1];
    } else {
      _outputAnchorMajor = false;
      _numAnchors = 18900;
      _numChannels = 4 + _labels.length;
    }

    _disposeRequested = false;
    _initialized = true;
  }

  /// Runs YOLOv11 inference on [imageFile] off the UI thread.
  Future<PredictionResult> predict(File imageFile) async {
    while (_activePredict != null) {
      await _activePredict!.catchError((_) {});
    }

    final completer = Completer<void>();
    _activePredict = completer.future;

    try {
      if (!_initialized) {
        await init();
      }

      final bytes = await imageFile.readAsBytes();
      final payload = _InferencePayload(
        imageBytes: bytes,
        interpreterAddress: _interpreter.address,
        targetSize: _inputSize,
        isNchw: _isNchw,
        outputAnchorMajor: _outputAnchorMajor,
        numAnchors: _numAnchors,
        numChannels: _numChannels,
        labels: List<String>.of(_labels, growable: false),
        confidenceThreshold: AppConstants.defaultConfidenceThreshold,
        uncertainThreshold: AppConstants.uncertainConfidenceThreshold,
        nmsIouThreshold: AppConstants.nmsIouThreshold,
        maxDetections: _maxDetections,
      );

      final _InferenceResult result;
      try {
        result = await _spawnInferenceIsolate(payload);
      } catch (e, st) {
        debugPrint('TfliteService: inference failed: $e\n$st');
        throw Exception('TFLite inference failed: $e');
      }

      final decoded = result.decoded;
      debugPrint(
        '>>> INFERENCE LATENCY: ${result.inferenceMs} ms | '
        'candidates=${decoded.candidateCount} | '
        'final=${decoded.boxes.length} | '
        'uncertain=${decoded.hasUncertainDetection} | '
        'normalized=${decoded.normalizedCoordinates}',
      );

      final detections = decoded.boxes.map((box) {
        final int clsIdx = box[5].toInt();
        final String label = clsIdx < _labels.length
            ? _labels[clsIdx]
            : 'Unknown';
        return Detection(
          label: label,
          confidence: box[4],
          boundingBox: Rect.fromLTRB(box[0], box[1], box[2], box[3]),
        );
      }).toList();

      return PredictionResult(
        detections: detections,
        imageSize: Size(result.imgW.toDouble(), result.imgH.toDouble()),
        hasUncertainDetection: decoded.hasUncertainDetection,
        maxUncertainConfidence: decoded.maxUncertainConfidence,
        maxUncertainLabel: decoded.maxUncertainLabel != null
            ? Detection.formatDisplayName(decoded.maxUncertainLabel!)
            : null,
        imageCapturedAt: result.capturedAtIso != null
            ? DateTime.tryParse(result.capturedAtIso!)
            : null,
      );
    } finally {
      completer.complete();
      if (identical(_activePredict, completer.future)) {
        _activePredict = null;
      }
      if (_disposeRequested) {
        _closeInterpreterNow();
      }
    }
  }

  /// Releases the native TFLite interpreter. Safe to call while an inference is
  /// in flight (defers closing until the active isolate returns).
  void dispose() {
    if (_activePredict != null) {
      _disposeRequested = true;
      return;
    }
    _closeInterpreterNow();
  }

  void _closeInterpreterNow() {
    _disposeRequested = false;
    if (!_initialized) return;
    try {
      _interpreter.close();
    } catch (e) {
      debugPrint('TfliteService: error closing interpreter: $e');
    } finally {
      _initialized = false;
    }
  }

  List<String> get labels => List.unmodifiable(_labels);
  bool get isInitialized => _initialized;
}

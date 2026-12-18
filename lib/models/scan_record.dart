import 'dart:io';
import '../utils/constants.dart';
import 'prediction_result.dart';

/// Derived outcome of a scan based on shared confidence thresholds in
/// [AppConstants] (not a separate ML model class).
enum ScanOutcome { detected, uncertain, noDetection }

/// Origin of the scanned image.
enum ScanSource { camera, gallery }

class ScanRecord {
  final String id;
  final String mosquitoType;
  final String result;

  /// Whether the scan detected a dengue vector.
  ///
  /// Persisted directly so the UI no longer has to infer it from the legacy
  /// [result] string. Older records are migrated in [ScanRecord.fromJson].
  final bool isPositive;
  final double confidence;
  final DateTime date;
  final File? imageFile;
  final String? location;

  /// Number of mosquitoes detected by the ML pipeline (saved so history can display it).
  final int detectionCount;
  final List<Detection>? detections;
  final double? imageWidth;
  final double? imageHeight;

  /// Derived scan outcome (`detected`, `uncertain`, or `noDetection`).
  final ScanOutcome outcome;

  /// Whether the scanned photo came from the camera or gallery.
  final ScanSource source;

  ScanRecord({
    required this.id,
    required this.mosquitoType,
    required this.result,
    required this.confidence,
    required this.date,
    this.isPositive = false,
    this.imageFile,
    this.location,
    this.detectionCount = 1,
    this.detections,
    this.imageWidth,
    this.imageHeight,
    ScanOutcome? outcome,
    this.source = ScanSource.camera,
  }) : outcome =
           outcome ??
           inferLegacyOutcome(
             confidence: confidence,
             mosquitoType: mosquitoType,
           );

  /// Returns [imageFile] only if it exists on disk, otherwise null.
  File? get imageFileIfExists =>
      (imageFile != null && imageFile!.existsSync()) ? imageFile : null;

  ScanRecord copyWith({
    String? id,
    String? mosquitoType,
    String? result,
    bool? isPositive,
    double? confidence,
    DateTime? date,
    File? imageFile,
    bool clearImageFile = false,
    String? location,
    bool clearLocation = false,
    int? detectionCount,
    List<Detection>? detections,
    double? imageWidth,
    double? imageHeight,
    ScanOutcome? outcome,
    ScanSource? source,
  }) {
    return ScanRecord(
      id: id ?? this.id,
      mosquitoType: mosquitoType ?? this.mosquitoType,
      result: result ?? this.result,
      isPositive: isPositive ?? this.isPositive,
      confidence: confidence ?? this.confidence,
      date: date ?? this.date,
      imageFile: clearImageFile ? null : (imageFile ?? this.imageFile),
      location: clearLocation ? null : (location ?? this.location),
      detectionCount: detectionCount ?? this.detectionCount,
      detections: detections ?? this.detections,
      imageWidth: imageWidth ?? this.imageWidth,
      imageHeight: imageHeight ?? this.imageHeight,
      outcome: outcome ?? this.outcome,
      source: source ?? this.source,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'mosquitoType': mosquitoType,
      'result': result,
      'isPositive': isPositive,
      'confidence': confidence,
      'date': date.toIso8601String(),
      'imageFilePath': imageFile?.path,
      'location': location,
      'detectionCount': detectionCount,
      'detections': detections?.map((d) => d.toJson()).toList(),
      'imageWidth': imageWidth,
      'imageHeight': imageHeight,
      'outcome': outcome.name,
      'source': source.name,
    };
  }

  factory ScanRecord.fromJson(Map<dynamic, dynamic> json) {
    final confidenceValue = json['confidence'];
    double confidenceParsed;
    if (confidenceValue is double) {
      confidenceParsed = confidenceValue;
    } else if (confidenceValue is int) {
      confidenceParsed = confidenceValue.toDouble();
    } else if (confidenceValue is String) {
      confidenceParsed = double.tryParse(confidenceValue) ?? 0.0;
    } else {
      confidenceParsed = 0.0;
    }

    List<Detection>? parsedDetections;
    if (json['detections'] != null) {
      parsedDetections = (json['detections'] as List)
          .map((e) => Detection.fromJson(e as Map<dynamic, dynamic>))
          .toList();
    }

    final rawResult = (json['result'] ?? '').toString();
    final parsedMosquitoType = (json['mosquitoType'] ?? '').toString();
    final parsedOutcome = _parseOutcome(
      json['outcome'],
      confidence: confidenceParsed,
      mosquitoType: parsedMosquitoType,
    );
    final parsedIsPositive = parsedOutcome == ScanOutcome.uncertain
        ? false
        : _parseIsPositive(json['isPositive'], rawResult);

    return ScanRecord(
      id: (json['id'] ?? '').toString(),
      mosquitoType: parsedMosquitoType,
      result: rawResult,
      isPositive: parsedIsPositive,
      confidence: confidenceParsed,
      date: json['date'] != null
          ? (DateTime.tryParse(json['date'].toString()) ?? DateTime.now())
          : DateTime.now(),
      imageFile: json['imageFilePath'] is String
          ? File(json['imageFilePath'] as String)
          : null,
      location: json['location'] as String?,
      detectionCount: (json['detectionCount'] as int?) ?? 1,
      detections: parsedDetections,
      imageWidth: (json['imageWidth'] as num?)?.toDouble(),
      imageHeight: (json['imageHeight'] as num?)?.toDouble(),
      outcome: parsedOutcome,
      source: _parseSource(json['source']),
    );
  }

  /// Returns true when [label] represents a mosquito class rather than a
  /// placeholder (`No Mosquito Detected`, `Unknown`, `None`) or `non-mosquito`.
  static bool isMosquitoLabel(String label) {
    final normalized = label.trim().toLowerCase();
    if (normalized.isEmpty ||
        normalized == 'unknown' ||
        normalized == 'none' ||
        normalized.contains('no mosquito') ||
        normalized.contains('non-mosquito') ||
        normalized.contains('non mosquito')) {
      return false;
    }
    return true;
  }

  /// Backward-compatible outcome rule for saved records that predate [outcome]:
  /// `confidence >= AppConstants.defaultConfidenceThreshold` with a mosquito
  /// label -> [ScanOutcome.detected]; otherwise -> [ScanOutcome.noDetection].
  static ScanOutcome inferLegacyOutcome({
    required double confidence,
    required String mosquitoType,
  }) {
    if (confidence >= AppConstants.defaultConfidenceThreshold &&
        isMosquitoLabel(mosquitoType)) {
      return ScanOutcome.detected;
    }
    return ScanOutcome.noDetection;
  }

  static ScanOutcome _parseOutcome(
    dynamic stored, {
    required double confidence,
    required String mosquitoType,
  }) {
    if (stored is String) {
      for (final value in ScanOutcome.values) {
        if (value.name == stored) return value;
      }
    }
    return inferLegacyOutcome(
      confidence: confidence,
      mosquitoType: mosquitoType,
    );
  }

  static ScanSource _parseSource(dynamic stored) {
    if (stored is String && stored == ScanSource.gallery.name) {
      return ScanSource.gallery;
    }
    return ScanSource.camera;
  }

  /// Backward-compatible migration for records saved before [isPositive]
  /// was persisted. Legacy scans stored either `positive`/`negative` or the
  /// display strings `Dengue vector`/`Not a dengue vector`.
  static bool _parseIsPositive(dynamic stored, String rawResult) {
    if (stored is bool) return stored;
    final normalized = rawResult.toLowerCase();
    if (normalized == 'positive') return true;
    if (normalized == 'negative') return false;
    return normalized.contains('dengue vector') && !normalized.contains('not');
  }
}

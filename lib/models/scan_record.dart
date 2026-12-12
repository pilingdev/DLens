import 'dart:io';
import 'prediction_result.dart';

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
  });

  /// Returns [imageFile] only if it exists on disk, otherwise null.
  File? get imageFileIfExists =>
      (imageFile != null && imageFile!.existsSync()) ? imageFile : null;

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

    return ScanRecord(
      id: json['id'] ?? '',
      mosquitoType: json['mosquitoType'] ?? '',
      result: rawResult,
      isPositive: _parseIsPositive(json['isPositive'], rawResult),
      confidence: confidenceParsed,
      date: json['date'] != null
          ? DateTime.parse(json['date'])
          : DateTime.now(),
      imageFile: json['imageFilePath'] is String
          ? File(json['imageFilePath'])
          : null,
      location: json['location'] as String?,
      detectionCount: (json['detectionCount'] as int?) ?? 1,
      detections: parsedDetections,
      imageWidth: (json['imageWidth'] as num?)?.toDouble(),
      imageHeight: (json['imageHeight'] as num?)?.toDouble(),
    );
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

import 'package:flutter/material.dart';

class Detection {
  final String label;
  final double confidence;
  final Rect boundingBox;

  Detection({
    required this.label,
    required this.confidence,
    required this.boundingBox,
  });

  Map<String, dynamic> toJson() {
    return {
      'label': label,
      'confidence': confidence,
      'left': boundingBox.left,
      'top': boundingBox.top,
      'right': boundingBox.right,
      'bottom': boundingBox.bottom,
    };
  }

  factory Detection.fromJson(Map<dynamic, dynamic> json) {
    return Detection(
      label: json['label'] as String,
      confidence: (json['confidence'] as num).toDouble(),
      boundingBox: Rect.fromLTRB(
        (json['left'] as num).toDouble(),
        (json['top'] as num).toDouble(),
        (json['right'] as num).toDouble(),
        (json['bottom'] as num).toDouble(),
      ),
    );
  }

  /// Formats a raw model label (e.g. `'aegypti'`) into its display name.
  static String formatDisplayName(String label) {
    switch (label.toLowerCase()) {
      case 'albopictus':
        return 'Aedes albopictus';
      case 'anopheles':
        return 'Anopheles';
      case 'culex':
        return 'Culex';
      case 'aegypti':
        return 'Aedes aegypti';
      case 'non-mosquito':
        return 'Non-Mosquito';
      default:
        return label;
    }
  }

  String get displayName => formatDisplayName(label);

  /// True if this mosquito is any dengue vector (aegypti OR albopictus).
  bool get isDengueVector =>
      label.toLowerCase() == 'aegypti' || label.toLowerCase() == 'albopictus';

  /// 'high' for Aedes aegypti, 'moderate' for Aedes albopictus, 'none' otherwise.
  String get riskLevel {
    switch (label.toLowerCase()) {
      case 'aegypti':
        return 'high';
      case 'albopictus':
        return 'moderate';
      default:
        return 'none';
    }
  }
}

class PredictionResult {
  final List<Detection> detections;
  final Size? imageSize;

  /// True when no detection met [AppConstants.defaultConfidenceThreshold],
  /// but at least one mosquito class anchor fell inside the uncertain band
  /// (`[uncertainConfidenceThreshold, defaultConfidenceThreshold)`).
  final bool hasUncertainDetection;

  /// Highest borderline mosquito class score when [hasUncertainDetection] is true.
  final double? maxUncertainConfidence;

  /// Display name of the top predicted mosquito class when
  /// [hasUncertainDetection] is true (never `'No Mosquito Detected'`).
  final String? maxUncertainLabel;

  /// EXIF capture date extracted from the image file, if available.
  final DateTime? imageCapturedAt;

  const PredictionResult({
    required this.detections,
    this.imageSize,
    this.hasUncertainDetection = false,
    this.maxUncertainConfidence,
    this.maxUncertainLabel,
    this.imageCapturedAt,
  });

  bool get isDengueVector => detections.any((d) => d.isDengueVector);

  /// The highest-priority detection: prefers the highest-confidence dengue
  /// vector, falling back to the highest-confidence detection overall.
  Detection? get primaryDetection {
    if (detections.isEmpty) return null;
    final vectors = detections.where((d) => d.isDengueVector).toList();
    final pool = vectors.isNotEmpty ? vectors : List<Detection>.from(detections);
    pool.sort((a, b) => b.confidence.compareTo(a.confidence));
    return pool.first;
  }

  /// Confidence paired with [primaryDetection] so displayed and uploaded
  /// confidence always matches [displayName].
  double get primaryConfidence => primaryDetection?.confidence ?? 0.0;

  /// Alias for [primaryConfidence] kept for backward compatibility.
  double get confidence => primaryConfidence;

  String get displayName => primaryDetection?.displayName ?? 'No Mosquito Detected';
}

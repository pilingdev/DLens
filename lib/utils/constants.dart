/// Centralized app constants for DengueLens.
class AppConstants {
  AppConstants._();

  // ML Model Constants
  static const String modelPath = 'Model/USEDMODEL/best.tflite';
  static const int modelInputSize = 960;
  static const double maxPickedImageDimension = 1920.0;
  static const int pickedImageQuality = 92;
  static const double defaultConfidenceThreshold = 0.50;

  /// Lower bound for flagging borderline non-background detections as uncertain
  /// instead of reporting "No Mosquito Detected".
  static const double uncertainConfidenceThreshold = 0.25;
  static const double nmsIouThreshold = 0.50;
  static const int tfliteThreadCount = 4;

  // Map & Geo Constants
  /// Fixed community sighting radius per documentation: 100 m.
  static const double communityRadiusMeters = 100.0;

  /// Grid size used to snap uploaded sightings so exact home coordinates are
  /// not stored or broadcast publicly while keeping pins inside the 100 m ring.
  static const double sightingFuzzGridMeters = 50.0;
  static const int sightingMaxAgeHours = 12;

  // Rate Limiting
  /// Maximum sighting uploads allowed per device per calendar day.
  static const int maxDailySightingUploads = 10;

  // App Identity
  static const String packageName = 'com.denguelens.app';
}

/// Centralized app constants for DengueLens.
class AppConstants {
  AppConstants._();

  // ML Model Constants
  static const String modelPath = 'Model/USEDMODEL/best.tflite';
  static const int modelInputSize = 960;
  static const double defaultConfidenceThreshold = 0.55;
  static const double defaultIouThreshold = 0.45;

  // Map & Geo Constants
  /// Fixed community sighting radius per documentation: 100 m.
  static const double communityRadiusMeters = 110.0;
  static const int sightingMaxAgeHours = 12;

  // Rate Limiting
  /// Maximum sighting uploads allowed per device per calendar day.
  static const int maxDailySightingUploads = 20;

  // App Identity
  static const String packageName = 'com.denguelens.app';
}

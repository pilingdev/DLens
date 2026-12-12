/// Centralized app constants for DengueLens.
class AppConstants {
  AppConstants._();

  // ML Model Constants
  static const String modelPath = 'Model/USEDMODEL/best.tflite';
  static const int modelInputSize = 960;
  static const double defaultConfidenceThreshold = 0.70;
  static const double nmsIouThreshold = 0.50;

  // Map & Geo Constants
  /// Fixed community sighting radius per documentation: 100 m.
  static const double communityRadiusMeters = 100.0;
  static const int sightingMaxAgeHours = 12;

  // Rate Limiting
  /// Maximum sighting uploads allowed per device per calendar day.
  static const int maxDailySightingUploads = 10;

  // App Identity
  static const String packageName = 'com.denguelens.app';
}
